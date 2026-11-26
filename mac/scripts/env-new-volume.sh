# Lokaler Bau auf dieser VM: temporäre Dateien und Compiler-Cache auf die große Platte /Volumes/New legen
# (die Startplatte ist knapp), dazu das SDK 26.5 der Command Line Tools (das SDK 27 braucht ein SwiftUI-Plugin,
# das nur in Xcode steckt). Nutzung:  . scripts/env-new-volume.sh  (vor swift build / release.sh / publish-dmg.sh)
export TMPDIR=/Volumes/New/tmp-build/
export CLANG_MODULE_CACHE_PATH=/Volumes/New/tmp-build/clang
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
mkdir -p "$CLANG_MODULE_CACHE_PATH"
