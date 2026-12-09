#!/usr/bin/env python3
"""Exports Pocket Chess Android APK and patches Godot 4.7 binary manifest defects.

Fixes:
- Godot 4.7.2 non-Gradle APK exporter bug that rewrites InitializationProvider
  authority to `<package>.fileprovider` instead of `<package>.androidx-startup`.
- Ensures 16 KB page alignment via `zipalign -P 16` for Android 15/16/17 devices.
- Signs cleanly with `apksigner` using the configured debug keystore.
"""

from __future__ import annotations

import os
import shutil
import struct
import subprocess
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = "/home/roy/Downloads/Godot_v4.7.2-stable_linux.x86_64"
JAVA_HOME = "/home/roy/Android/jdk-17"
BUILD_TOOLS = "/home/roy/Android/Sdk/build-tools/35.0.0"
KEYSTORE = "/home/roy/.local/share/godot/keystores/debug.keystore"
KEY_ALIAS = "androiddebugkey"
KEY_PASS = "android"
OUT_APK = os.path.join(ROOT, "build", "pocket_chess.apk")


def _read_axml_strings(axml: bytes) -> tuple[list[str], int, int, bytes, int]:
    """Parse AXML StringPool chunk, returning (strings, flags, styles_cnt, tail_after_sp, styles_bytes)."""
    sp_type, sp_hdr_sz, sp_sz, str_cnt, style_cnt, flags, strs_off, styles_off = struct.unpack_from(
        "<HHIIIIII", axml, 8
    )
    assert sp_type == 0x0001, f"Unexpected chunk type 0x{sp_type:04x}"
    offsets = struct.unpack_from(f"<{str_cnt}I", axml, 8 + sp_hdr_sz)
    str_base = 8 + strs_off
    strings: list[str] = []
    for off in offsets:
        pos = str_base + off
        if flags & 0x100:
            char_len = axml[pos]
            byte_len = axml[pos + 1]
            strings.append(axml[pos + 2 : pos + 2 + byte_len].decode("utf-8"))
        else:
            char_len = struct.unpack_from("<H", axml, pos)[0]
            strings.append(axml[pos + 2 : pos + 2 + char_len * 2].decode("utf-16le"))

    styles_bytes = b""
    if style_cnt > 0 and styles_off > 0:
        styles_bytes = axml[8 + styles_off : 8 + sp_sz]
    tail_after_sp = axml[8 + sp_sz :]
    return strings, flags, style_cnt, tail_after_sp, styles_bytes


def _rebuild_axml(
    strings: list[str],
    flags: int,
    style_cnt: int,
    tail_after_sp: bytes,
    styles_bytes: bytes,
) -> bytes:
    """Serialize modified StringPool and XML tail into valid binary AXML."""
    sp_hdr_sz = 28
    str_cnt = len(strings)
    offsets: list[int] = []
    str_chunks: list[bytes] = []
    cur = 0
    for s in strings:
        offsets.append(cur)
        if flags & 0x100:
            raw = s.encode("utf-8")
            entry = bytes([len(s) & 0x7F, len(raw) & 0x7F]) + raw + b"\x00"
        else:
            raw = s.encode("utf-16le")
            entry = struct.pack("<H", len(s)) + raw + b"\x00\x00"
        str_chunks.append(entry)
        cur += len(entry)

    str_blob = b"".join(str_chunks)
    pad_len = (4 - (len(str_blob) % 4)) % 4
    str_blob += b"\x00" * pad_len

    strs_off = sp_hdr_sz + str_cnt * 4
    styles_off = (strs_off + len(str_blob)) if style_cnt > 0 else 0
    sp_sz = strs_off + len(str_blob) + len(styles_bytes)

    sp_hdr = struct.pack(
        "<HHIIIIII",
        0x0001,
        sp_hdr_sz,
        sp_sz,
        str_cnt,
        style_cnt,
        flags,
        strs_off,
        styles_off,
    )
    off_table = struct.pack(f"<{str_cnt}I", *offsets)
    total_size = 8 + sp_sz + len(tail_after_sp)
    xml_hdr = struct.pack("<HHI", 0x0003, 8, total_size)
    return xml_hdr + sp_hdr + off_table + str_blob + styles_bytes + tail_after_sp


def fix_manifest_providers(axml: bytes) -> bytes:
    """Ensure InitializationProvider uses `<package>.androidx-startup` instead of duplicate `.fileprovider`."""
    strings, flags, style_cnt, tail_after_sp, styles_bytes = _read_axml_strings(axml)
    pkg = next((s for s in strings if s == "com.pocketgames.pocketchess"), "com.pocketgames.pocketchess")
    desired_auth = f"{pkg}.androidx-startup"

    # Find InitializationProvider StartElement in XML tail and locate its `authorities` attribute
    pos = 0
    target_str_idx = -1
    fileprovider_str_idx = -1
    init_attr_ddata_pos = -1

    while pos < len(tail_after_sp):
        ctype, hdr_sz, csize = struct.unpack_from("<HHI", tail_after_sp, pos)
        if ctype == 0x0102:  # RES_XML_START_ELEMENT_TYPE
            tag_idx = struct.unpack_from("<I", tail_after_sp, pos + 20)[0]
            if tag_idx < len(strings) and strings[tag_idx] == "provider":
                attr_start, attr_sz, attr_cnt = struct.unpack_from("<HHH", tail_after_sp, pos + 24)
                pname = ""
                pauth_idx = -1
                pauth_off = -1
                for i in range(attr_cnt):
                    aoff = pos + hdr_sz + attr_start + i * attr_sz
                    _ns, aname, raw_val, _tsz, _r0, dtype, ddata = struct.unpack_from("<IIIHBBi", tail_after_sp, aoff)
                    attr_name = strings[aname] if aname < len(strings) else ""
                    if attr_name == "name" and dtype == 3:
                        pname = strings[ddata]
                    elif attr_name == "authorities" and dtype == 3:
                        pauth_idx = ddata
                        pauth_off = aoff
                if pname == "androidx.core.content.FileProvider":
                    fileprovider_str_idx = pauth_idx
                elif pname == "androidx.startup.InitializationProvider":
                    target_str_idx = pauth_idx
                    init_attr_ddata_pos = pauth_off
        pos += csize

    if target_str_idx < 0:
        return axml

    if strings[target_str_idx] == desired_auth:
        return axml

    if target_str_idx != fileprovider_str_idx:
        strings[target_str_idx] = desired_auth
    else:
        # Append a dedicated string so FileProvider authority stays intact
        new_idx = len(strings)
        strings.append(desired_auth)
        tb = bytearray(tail_after_sp)
        struct.pack_into("<I", tb, init_attr_ddata_pos + 8, new_idx)
        struct.pack_into("<i", tb, init_attr_ddata_pos + 16, new_idx)
        tail_after_sp = bytes(tb)

    return _rebuild_axml(strings, flags, style_cnt, tail_after_sp, styles_bytes)


def export_apk() -> None:
    os.makedirs(os.path.dirname(OUT_APK), exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="godot_apk_") as tmpdir:
        cfg_dir = os.path.join(tmpdir, "godot")
        os.makedirs(cfg_dir, exist_ok=True)
        src_cfg = os.path.expanduser("~/.config/godot/editor_settings-4.7.tres")
        txt = open(src_cfg, encoding="utf-8").read()
        txt = txt.replace('export/android/java_sdk_path = ""', f'export/android/java_sdk_path = "{JAVA_HOME}"')
        with open(os.path.join(cfg_dir, "editor_settings-4.7.tres"), "w", encoding="utf-8") as fh:
            fh.write(txt)

        raw_apk = os.path.join(tmpdir, "raw.apk")
        env = os.environ.copy()
        env["XDG_CONFIG_HOME"] = tmpdir
        env["XDG_DATA_HOME"] = os.path.expanduser("~/.local/share")
        subprocess.run(
            [GODOT, "--headless", "--path", ROOT, "--export-debug", "Android", raw_apk],
            env=env,
            check=True,
        )

        patched_apk = os.path.join(tmpdir, "patched.apk")
        with zipfile.ZipFile(raw_apk, "r") as zin, zipfile.ZipFile(patched_apk, "w") as zout:
            for info in zin.infolist():
                if info.filename.startswith("META-INF/"):
                    continue
                data = zin.read(info.filename)
                if info.filename == "AndroidManifest.xml":
                    data = fix_manifest_providers(data)
                new_info = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                new_info.compress_type = info.compress_type
                new_info.external_attr = info.external_attr
                zout.writestr(new_info, data)

        aligned_apk = os.path.join(tmpdir, "aligned.apk")
        subprocess.run(
            [os.path.join(BUILD_TOOLS, "zipalign"), "-P", "16", "-f", "4", patched_apk, aligned_apk],
            check=True,
        )
        subprocess.run(
            [
                os.path.join(BUILD_TOOLS, "apksigner"),
                "sign",
                "--ks",
                KEYSTORE,
                "--ks-key-alias",
                KEY_ALIAS,
                "--ks-pass",
                f"pass:{KEY_PASS}",
                "--out",
                OUT_APK,
                aligned_apk,
            ],
            check=True,
        )
    print("Built and signed Android APK:", OUT_APK)


if __name__ == "__main__":
    export_apk()
