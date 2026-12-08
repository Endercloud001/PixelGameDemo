"""Assemble the four previews or export and sample the demo on MuMu 12."""

import argparse
import hashlib
import json
import os
import queue
import re
import shutil
import subprocess
import tempfile
import threading
import time
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
REPORTS = ROOT / "reports" / "prototype-ui-clarity"
BASE = "eaf0793d19ed331e03b8505377f7efdf211706bf"
SCENE = "res://scenes/prototype/ui_clarity_prototype.tscn"
GODOT = Path("E:/Godot_4.3/Godot_v4.3-stable_win64.exe")
SDK = Path("E:/Tools/android-sdk")
JDK = Path("E:/Tools/jdk17/jdk-17.0.21.1+2")
ADB = SDK / "platform-tools" / "adb.exe"
PACKAGE = "org.pixelgamedemo.uiclarity"
LABELS = (
    "P0   320x180 / viewport   Fusion Pixel",
    "P1   640x360 / viewport   ChillBitmap 16px",
    "P2   640x360 / viewport   Noto Sans SC",
    "P3   320x180 / canvas_items   Noto Sans SC",
)


def montage(folder: Path) -> None:
    for view, name in (("cards", "ui_cards"), ("battle", "battle")):
        frames = [Image.open(folder / f"p{i}_{view}.png").convert("RGB") for i in range(4)]
        width, height = frames[0].size
        header, gap = 52, 8
        comparison = Image.new("RGB", (width * 2 + gap, (height + header) * 2 + gap), "#101620")
        draw = ImageDraw.Draw(comparison)
        font = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 25)
        for index, frame in enumerate(frames):
            x = (index % 2) * (width + gap)
            y = (index // 2) * (height + header + gap)
            draw.text((x + 16, y + header // 2), LABELS[index], fill="#f0f4fa", font=font, anchor="lm")
            comparison.paste(frame, (x, y + header))
        comparison.save(folder / f"compare_{name}_2x2.png")


def export_apks(folder: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="pixel-ui-clarity-") as temporary:
        stage = Path(temporary)
        archive = stage / "base.zip"
        subprocess.run(
            ["git", "archive", f"--output={archive}", BASE], cwd=ROOT, check=True, timeout=60
        )
        with zipfile.ZipFile(archive) as snapshot:
            snapshot.extractall(stage)
        archive.unlink()
        env = os.environ | {
            "JAVA_HOME": str(JDK),
            "ANDROID_HOME": str(SDK),
            "GRADLE_OPTS": "-Dorg.gradle.daemon=false",
            "PIXEL_GAME_BUILD_INFO": f"BUILD_SHA={BASE}\nBUILD_DIRTY=false\n",
        }

        def run_godot(log_name: str, *args: str) -> None:
            log = folder / f"{log_name}.log"
            # The console wrapper may wait on handles inherited by the SDK's adb daemon.
            subprocess.run(
                [GODOT, "--headless", "--log-file", log, "--path", stage, *args],
                env=env, check=True, timeout=480,
            )
            print(f"{log_name}: exit 0", flush=True)

        run_godot("baseline-import", "--import")
        run_godot("baseline-export", "--install-android-build-template", "--export-debug",
                  "Android debug", str(folder / "baseline.apk"))
        for relative in ("assets/fonts/prototype", "scenes/prototype", "scripts/prototype"):
            shutil.copytree(ROOT / relative, stage / relative, dirs_exist_ok=True)
        project = stage / "project.godot"
        project.write_text(re.sub(r'^run/main_scene=.*$', f'run/main_scene="{SCENE}"',
                                  project.read_text(encoding="utf-8"), flags=re.M), encoding="utf-8")
        preset = stage / "export_presets.cfg"
        settings = preset.read_text(encoding="utf-8")
        settings = settings.replace('[preset.1]\n', '[preset.1]\ncustom_features="ui_clarity_capture"\n')
        settings = settings.replace("org.pixelgamedemo.vs1", PACKAGE)
        preset.write_text(settings, encoding="utf-8")
        env["PIXEL_GAME_BUILD_INFO"] = f"BUILD_SHA={BASE}\nBUILD_DIRTY=true\n"
        run_godot("prototype-import", "--import")
        run_godot("prototype-export", "--export-debug", "Android debug", str(folder / "prototype.apk"))


def apk_info(apk: Path) -> dict:
    with zipfile.ZipFile(apk) as archive:
        fonts = {
            entry.filename.rsplit("/", 1)[-1]: {
                "fontdata_bytes": entry.file_size,
                "apk_entry_bytes": entry.compress_size,
            }
            for entry in archive.infolist()
            if entry.filename.endswith(".fontdata")
        }
    with apk.open("rb") as stream:
        digest = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"raw_bytes": apk.stat().st_size, "sha256": digest.hexdigest(), "fonts": fonts}


def capture_android(folder: Path, serial: str) -> None:
    def adb(*args: str) -> bytes:
        return subprocess.check_output([ADB, "-s", serial, *args], timeout=35)

    subprocess.run([ADB, "connect", serial], check=True, timeout=20)
    assert adb("get-state").strip() == b"device"
    print(adb("install", "-r", str(folder / "prototype.apk")).decode().strip(), flush=True)
    adb("shell", "am", "force-stop", PACKAGE)
    device_model = adb("shell", "getprop", "ro.product.model").decode().strip()
    device_api = adb("shell", "getprop", "ro.build.version.sdk").decode().strip()
    installed_path = adb("shell", "pm", "path", PACKAGE).decode().strip().removeprefix("package:")
    installed_sha = adb("shell", "sha256sum", installed_path).decode().split()[0]

    metrics = {
        "device": {"serial": serial, "model": device_model, "api": device_api},
        "fps_source": "Godot RenderingServer.frame_post_draw",
        "pss_source": "adb shell dumpsys meminfo TOTAL PSS (KiB)",
        "baseline_apk": apk_info(folder / "baseline.apk"),
        "installed_apk": apk_info(folder / "prototype.apk"),
        "device_apk_sha256": installed_sha,
        "samples": {},
    }
    if installed_sha != metrics["installed_apk"]["sha256"]:
        raise RuntimeError("Installed APK SHA-256 differs from the exported APK")
    metrics["apk_raw_delta_bytes"] = metrics["installed_apk"]["raw_bytes"] - metrics["baseline_apk"]["raw_bytes"]
    messages: queue.Queue = queue.Queue()
    with subprocess.Popen([ADB, "-s", serial, "logcat", "-T", "1", "-s", "godot:V"],
                          stdout=subprocess.PIPE, text=True, encoding="utf-8", errors="replace") as logger:
        assert logger.stdout is not None

        def read_log() -> None:
            for line in logger.stdout:
                messages.put(line)
            messages.put(None)

        threading.Thread(target=read_log, daemon=True).start()
        try:
            launch = adb("shell", "am", "start", "-W", "-n", f"{PACKAGE}/com.godot.game.GodotApp")
            (folder / "launch.log").write_bytes(launch)
            results = metrics["samples"]
            deadline = time.monotonic() + 100
            with (folder / "capture.log").open("w", encoding="utf-8") as log:
                while True:
                    line = messages.get(timeout=max(0.0, min(35, deadline - time.monotonic())))
                    if time.monotonic() >= deadline:
                        raise TimeoutError("Android capture exceeded 100 seconds")
                    if line is None:
                        raise RuntimeError("adb logcat ended before UI_CLARITY_DONE")
                    log.write(line)
                    marker = re.search(r"UI_CLARITY_(SAMPLE|RESULT|CAPTURE|DONE) (.+)", line)
                    if not marker:
                        continue
                    event, payload = marker.groups()
                    if event == "SAMPLE":
                        pss = []
                        for attempt in range(3):
                            meminfo = adb("shell", "dumpsys", "meminfo", PACKAGE).decode()
                            (folder / f"{payload}_meminfo_{attempt + 1}.txt").write_text(meminfo, encoding="utf-8")
                            total = re.search(r"TOTAL PSS:\s*(\d+)", meminfo)
                            if not total:
                                raise RuntimeError(f"TOTAL PSS missing for {payload}")
                            pss.append(int(total[1]))
                            time.sleep(0.20)
                        results[payload] = {"pss_kib": pss}
                    elif event == "RESULT":
                        render = json.loads(payload)
                        results[render["key"]].update(render)
                    elif event == "CAPTURE":
                        screenshot = folder / f"{payload}.png"
                        screenshot.write_bytes(adb("exec-out", "screencap", "-p"))
                        with Image.open(screenshot) as png:
                            results[payload]["screencap_px"] = list(png.size)
                            png.verify()
                        print(f"{payload}: {results[payload]['fps_complete_seconds']}", flush=True)
                    else:
                        metrics["capture_exit"] = int(payload)
                        break
        finally:
            logger.terminate()
    (folder / "android_metrics.json").write_text(json.dumps(metrics, indent=2) + "\n", encoding="utf-8")
    expected = {f"p{i}_{view}" for i in range(4) for view in ("battle", "cards")}
    if metrics["capture_exit"] or set(metrics["samples"]) != expected:
        raise RuntimeError("Android capture did not complete all eight views")
    montage(folder)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("montage", "android"))
    parser.add_argument("--out-dir", type=Path, default=REPORTS)
    parser.add_argument("--serial", default="127.0.0.1:7555")
    parser.add_argument("--reuse-apks", action="store_true")
    args = parser.parse_args()
    folder = args.out_dir.resolve()
    if args.mode == "montage":
        montage(folder)
    else:
        folder = folder / "android"
        folder.mkdir(parents=True, exist_ok=True)
        if not args.reuse_apks:
            export_apks(folder)
        capture_android(folder, args.serial)


if __name__ == "__main__":
    main()
