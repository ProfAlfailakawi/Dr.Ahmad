"""Check native parity, allowing documented Apple-only ActivityKit changes."""
import os
import re
import subprocess
import sys
from pathlib import PurePosixPath

DOCS = {".md", ".png", ".jpg", ".jpeg", ".gif", ".svg", ".webp", ".icns", ".pdf"}
# Only these reviewed files are exclusively involved in the radio Live Activity.
ACTIVITYKIT_FILES = {
    "apple/LiveActivityKit/MANIFEST.sha256",
    "apple/LiveActivityKit/Sources/LiveKitPatterns.swift",
    "apple/LiveActivityKit/Tests/LiveActivityKitTests/LiveKitPatternsTests.swift",
    "apple/ios/App/LiveAudio/DrAudioCard.swift",
    "apple/ios/App/LiveAudio/DrAudioCardViews.swift",
    "apple/ios/App/Shared/DrShared.swift",
    "apple/NativeTests/Tests/NativeCoreTests/DrLiveStateTests.swift",
}
GUARD_FILES = {
    ".github/workflows/windows-parity.yml",
    ".github/scripts/windows_parity.py",
    ".github/scripts/test_windows_parity.py",
}


# Home Screen widgets have no Windows counterpart. Exactly the files of this widget change, with a written reason.
WIDGET_FILES = {
    ".gitignore",
    "apple/NativeTests/Sources/DrLiveAudio/DrWidgetFeed.swift",
    "apple/NativeTests/Tests/NativeCoreTests/DrWidgetTests.swift",
    "apple/ios/App/App.xcodeproj/project.pbxproj",
    "apple/ios/App/App/DrWatchLink.swift",
    "apple/ios/App/App/Screens/DrCompanion.swift",
    "apple/ios/App/App/Screens/DrListen.swift",
    "apple/ios/App/DrWidgets/DrWidgets.swift",
    "apple/ios/App/Shared/DrPageViews.swift",
    "apple/ios/App/Shared/DrShared.swift",
    "apple/ios/App/Shared/DrWidgetFeed.swift",
    "firebase.json",
    "package.json",
    "scripts/build-listen-index.mjs",
    "scripts/lib/widget-feed.mjs",
    "scripts/test-widget-feed.mjs",
}


def allowed(changed, body):
    native = [p for p in changed if p.startswith(("apple/", "android/", "google/", "play/"))
              and PurePosixPath(p).suffix.lower() not in DOCS and ".xcassets/" not in p]
    windows = [p for p in changed if p.startswith("windows/")
               and PurePosixPath(p).suffix.lower() not in DOCS]
    if not native or windows:
        return True
    exception = re.search(r"(?im)^##\s+Windows exception\s*$([\s\S]*?)(?=^#{1,6}\s|\Z)", body)
    if (exception is not None and "WidgetKit-only" in exception.group(1) and len(exception.group(1).strip()) >= 60
            and all(p in WIDGET_FILES | GUARD_FILES or PurePosixPath(p).suffix.lower() in DOCS for p in changed)):
        return True
    section = re.search(r"(?im)^##\s+Windows\s*$([\s\S]*?)(?=^#{1,6}\s|\Z)", body)
    return (set(native) <= ACTIVITYKIT_FILES
            and all(p in ACTIVITYKIT_FILES | GUARD_FILES or PurePosixPath(p).suffix.lower() in DOCS for p in changed)
            and section is not None and "ActivityKit-only" in section.group(1)
            and len(section.group(1).strip()) >= 60)


if __name__ == "__main__":
    paths = subprocess.check_output(["git", "diff", "--name-only", os.environ["BASE_SHA"] + "..." + os.environ["HEAD_SHA"]], text=True).splitlines()
    if not allowed(paths, os.environ.get("PR_BODY", "")):
        sys.exit("Native changes require Windows parity or a documented ActivityKit-only exception.")
    print("Native parity verified.")
