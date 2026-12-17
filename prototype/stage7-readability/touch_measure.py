"""触控补测：预警逐列对比、图标原样保留与方向标记可见性。"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image
from measure import contrast

ROOT = Path("reports/stage7-g2-touch")
OLD = Path("reports/stage7-g2-readability")


def frame(name):
    with Image.open(ROOT / (name + ".png")) as image:
        assert image.size == (640, 360)
        return np.asarray(image.convert("RGB"))


def analyze():
    prior = OLD / "C_hud_after.png"
    digest = hashlib.sha256((ROOT / "idle_base.png").read_bytes()).hexdigest()
    if prior.exists():
        assert digest == hashlib.sha256(prior.read_bytes()).hexdigest()
    bullets = np.array(json.loads((ROOT / "bullets.json").read_text()))
    assert len(bullets) == 160
    result = {}
    for state in ("idle", "stick", "attack", "both"):
        base = frame(state + "_base")
        marks = frame(state + "_marks") > 0
        occlusion = np.any(frame(state + "_base_thumb") != base, axis=2)
        for mode in ("base", "arrows", "core"):
            name = state + "_" + mode
            img = frame(name)
            change = np.any(img != base, axis=2)
            assert not change[:243].any() and not change[270:].any()
            for thumb in (False, True):
                key = name + ("_thumb" if thumb else "")
                src = frame(key)
                hidden = occlusion if thumb else np.zeros_like(occlusion)
                assert np.array_equal(src[~hidden], img[~hidden])
                center = src[268, 12:628]
                score = np.minimum(contrast(center, src[266, 12:628]),
                                   contrast(center, src[270, 12:628]))
                visible = ~hidden[265:272, 12:628].any(axis=0)
                low = np.flatnonzero((score < 3) & visible) + 12
                runs = np.split(low, np.where(np.diff(low) > 1)[0] + 1)
                changed = np.any(src != base, axis=2)
                icons = {}
                for index, role in enumerate(("knob", "attack", "jump")):
                    mask = marks[:, :, index]
                    icons[role] = dict(total=int(mask.sum()), lost=int((mask & changed).sum()))
                arrows = []
                if mode == "arrows":
                    for x in (186, 414):
                        roi = np.s_[243:264, x-14:x+14]
                        glyph = np.all(img[roi] == [255, 244, 100], axis=2)
                        assert glyph.any()
                        arrows.append(dict(total=int(glyph.sum()),
                                           visible=int((glyph & ~hidden[roi]).sum()),
                                           contrast=float(contrast(img[roi][glyph][0], img[roi][0, 0]))))
                result[key] = dict(passed=int(((score >= 3) & visible).sum()),
                                   visible=int(visible.sum()), minimum=float(score[visible].min()),
                                   low_x=[[int(t[0]), int(t[-1])] for t in runs if t.size],
                                   icons=icons, arrows=arrows,
                                   changed_bullet_centers=bullets[changed[bullets[:, 1], bullets[:, 0]]].tolist())
    assert result["idle_base"]["passed"] == 565
    (ROOT / "metrics.json").write_text(json.dumps(dict(idle_sha256=digest, frames=result), indent=2))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--compact", action="store_true")
    parser.add_argument("--only-failing", action="store_true")
    args = parser.parse_args()
    rows = analyze()
    for state in ("idle", "stick", "attack", "both"):
        group = {k: v for k, v in rows.items() if k.startswith(state)}
        if args.only_failing:
            print(state, {k: v["visible"] - v["passed"] for k, v in group.items()
                          if v["visible"] > v["passed"]})
        else:
            print(state, " ".join(f"{k}={v['passed']}/{v['visible']}" for k, v in group.items()))
            if not args.compact:
                print("core", group[state + "_core"]["icons"], "arrows", group[state + "_arrows"]["arrows"])
