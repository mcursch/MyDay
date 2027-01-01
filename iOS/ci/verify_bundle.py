#!/usr/bin/env python3
"""Reject an iOS archive without the Info.plist metadata Apple requires."""

import plistlib
import sys
from pathlib import Path


EXPECTED_BUNDLE_ID = "com.mcursch.MyDayMobile"
PORTRAIT = "UIInterfaceOrientationPortrait"
IPAD = {
    PORTRAIT,
    "UIInterfaceOrientationPortraitUpsideDown",
    "UIInterfaceOrientationLandscapeLeft",
    "UIInterfaceOrientationLandscapeRight",
}


def validate(path: Path) -> None:
    with path.open("rb") as file:
        info = plistlib.load(file)
    if info.get("CFBundleIdentifier") != EXPECTED_BUNDLE_ID:
        raise ValueError("Unexpected or missing CFBundleIdentifier")
    if info.get("ITSAppUsesNonExemptEncryption") is not False:
        raise ValueError("Missing ITSAppUsesNonExemptEncryption=false declaration")
    for key in ("NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription", "NSCalendarsFullAccessUsageDescription"):
        if not info.get(key):
            raise ValueError(f"Missing {key}; required by iOS or App Store Connect")
    orientations = info.get("UISupportedInterfaceOrientations")
    if not isinstance(orientations, list) or PORTRAIT not in orientations:
        raise ValueError("Missing iPhone UISupportedInterfaceOrientations array")
    ipad = info.get("UISupportedInterfaceOrientations~ipad")
    if not isinstance(ipad, list) or not IPAD.issubset(set(ipad)):
        raise ValueError("Missing or incomplete iPad orientation array")
    with (path.parent / "PlugIns/MyDayWidget.appex/Info.plist").open("rb") as file:
        widget = plistlib.load(file)
    if widget.get("CFBundleIdentifier") != EXPECTED_BUNDLE_ID + ".Widget":
        raise ValueError("Unexpected or missing widget CFBundleIdentifier")
    if widget.get("NSExtension", {}).get("NSExtensionPointIdentifier") != "com.apple.widgetkit-extension":
        raise ValueError("The widget does not declare the WidgetKit extension point")
    for key in ("CFBundleVersion", "CFBundleShortVersionString"):
        if not widget.get(key) or widget.get(key) != info.get(key):
            raise ValueError(f"The widget's {key} must match the app's")
    print("Archived app bundle ID, encryption declaration, and orientation arrays verified")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: verify_bundle.py path/to/MyDayMobile.app/Info.plist")
    try:
        validate(Path(sys.argv[1]))
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        raise SystemExit(f"App bundle validation failed: {error}") from None
