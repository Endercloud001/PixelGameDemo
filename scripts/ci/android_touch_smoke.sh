#!/usr/bin/env bash
set -euo pipefail

apk=build/android/PixelGameDemo-debug.apk
evidence=reports/android-device
mkdir -p "$evidence"
trap 'adb exec-out screencap -p > "$evidence/ci-failure.png" || true; adb logcat -d > "$evidence/ci-logcat.txt" || true' ERR

expected_hash=$(python -c 'import json, sys; record = json.load(open(sys.argv[1], encoding="utf-8-sig")); assert record["build_sha"] == sys.argv[2] and record["build_dirty"] == "false"; print(record["apk_sha256"])' "$apk.json" "$(git rev-parse HEAD)")
printf '%s  %s\n' "${expected_hash,,}" "$apk" | sha256sum --check --strict
# The disposable Google APIs emulator uses Android's virtual input device for held battle keys.
adb root
timeout 15s adb wait-for-device
test "$(adb shell id -u | tr -d '\r')" = '0'
adb shell wm size 540x960
adb install "$apk"
cp "$apk.json" "$evidence/candidate.json"
timeout 20m python -B scripts/tools/run_android_24_nodes.py --gameplay-only --emulator-keyboard \
    --verify-force-stop-resume \
    --expected-apk-sha256 "$expected_hash" --device-label 'GitHub Actions Android API 34 x86_64' \
    --out-dir "$evidence"
