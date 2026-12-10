#!/usr/bin/env python3
"""Builds the signed release Android App Bundle (.aab) for Google Play Store upload."""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = "/home/roy/Downloads/Godot_v4.7.2-stable_linux.x86_64"
JAVA_HOME = "/home/roy/Android/jdk-17"
CRED_FILE = os.path.expanduser("~/.local/share/godot/keystores/intentdev_pocketking_upload_creds.txt")


def _preset_export_path() -> str:
    cfg = os.path.join(ROOT, "export_presets.cfg")
    with open(cfg, encoding="utf-8") as fh:
        m = re.search(r'^export_path="([^"]+)"', fh.read(), re.MULTILINE)
    rel = m.group(1) if m else "build/com.intentdev.pocketking.aab"
    return rel if os.path.isabs(rel) else os.path.join(ROOT, rel)


def _load_creds() -> dict[str, str]:
    creds: dict[str, str] = {}
    with open(CRED_FILE, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if "=" in line:
                k, v = line.split("=", 1)
                creds[k.strip()] = v.strip()
    for req in ("keystore", "alias", "password"):
        if not creds.get(req):
            raise RuntimeError(f"Missing {req} in {CRED_FILE}")
    return creds


def build_aab(out_path: str | None = None) -> None:
    out_aab = out_path or _preset_export_path()
    os.makedirs(os.path.dirname(out_aab), exist_ok=True)
    creds = _load_creds()

    with tempfile.TemporaryDirectory(prefix="godot_aab_") as tmpdir:
        cfg_dir = os.path.join(tmpdir, "godot")
        os.makedirs(cfg_dir, exist_ok=True)
        src_cfg = os.path.expanduser("~/.config/godot/editor_settings-4.7.tres")
        txt = open(src_cfg, encoding="utf-8").read()
        txt = txt.replace('export/android/java_sdk_path = ""', f'export/android/java_sdk_path = "{JAVA_HOME}"')
        with open(os.path.join(cfg_dir, "editor_settings-4.7.tres"), "w", encoding="utf-8") as fh:
            fh.write(txt)

        env = os.environ.copy()
        env["JAVA_HOME"] = JAVA_HOME
        env["XDG_CONFIG_HOME"] = tmpdir
        env["XDG_DATA_HOME"] = os.path.expanduser("~/.local/share")
        env["GODOT_ANDROID_KEYSTORE_RELEASE_PATH"] = creds["keystore"]
        env["GODOT_ANDROID_KEYSTORE_RELEASE_USER"] = creds["alias"]
        env["GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD"] = creds["password"]

        subprocess.run(
            [GODOT, "--headless", "--path", ROOT, "--export-release", "Android", out_aab],
            env=env,
            check=True,
        )

    print("Built signed Play Store AAB:", out_aab)


if __name__ == "__main__":
    build_aab(sys.argv[1] if len(sys.argv) > 1 else None)
