#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only

import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile


def prepare_for_resigning(app: Path) -> None:
    # Exercise the actual app decoder on the packaged resource before signing.
    whisp = app / "WhispMotionV2.plist"
    decoder = Path(__file__).resolve().parents[1] / "Signal/src/Whisp/WhispAsset.swift"
    check = decoder.read_text(encoding="utf-8") + """
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let asset = try WhispAsset.read(url)
print("Whisp preview verified", asset.motions.count, "clips")
"""
    subprocess.run(["xcrun", "swift", "-", str(whisp)], input=check, text=True, check=True)

    info_path = app / "Info.plist"
    with info_path.open("rb") as info_file:
        info = plistlib.load(info_file)

    bundle_id = info["CFBundleIdentifier"]
    if bundle_id != "com.koda.preview.signal":
        raise ValueError(f"Unexpected preview bundle identifier: {bundle_id}")

    info["KodaPersonalPreview"] = True
    info["WhispeloSourceRevision"] = os.environ["GITHUB_SHA"]
    # Continue above the prior private preview sequence when Actions starts at 1.
    info["CFBundleVersion"] = str(56 + int(os.environ["GITHUB_RUN_NUMBER"]))
    with info_path.open("wb") as info_file:
        plistlib.dump(info, info_file, fmt=plistlib.FMT_BINARY)

    # Extensions depend on a shared App Group, which the sideload preview omits.
    for extension in (app / "PlugIns").glob("*.appex"):
        shutil.rmtree(extension)

    nested_code = [*app.rglob("*.framework"), *app.rglob("*.dylib")]
    for binary in sorted(nested_code, key=lambda path: len(path.parts), reverse=True):
        subprocess.run(["codesign", "--force", "--sign", "-", str(binary)], check=True)

    # Sideloadly replaces the ad-hoc signature and team with the user's own.
    placeholder_team = "KODAPREV00"
    app_identifier = f"{placeholder_team}.{bundle_id}"
    entitlements = {
        "application-identifier": app_identifier,
        "com.apple.developer.team-identifier": placeholder_team,
        "keychain-access-groups": [app_identifier],
    }
    with tempfile.TemporaryDirectory() as temporary:
        entitlements_path = Path(temporary) / "Entitlements.plist"
        with entitlements_path.open("wb") as entitlements_file:
            plistlib.dump(entitlements, entitlements_file)
        subprocess.run(
            ["codesign", "--force", "--sign", "-", "--generate-entitlement-der",
             "--entitlements", str(entitlements_path), str(app)],
            check=True,
        )
    subprocess.run(["codesign", "--verify", "--deep", str(app)], check=True)


if __name__ == "__main__":
    prepare_for_resigning(Path(sys.argv[1]))
