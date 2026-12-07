#!/bin/zsh
# Minimal, fully automated iOS Simulator-only bootstrap inside the macOS runtime.
# - Downloads Xcode directly from Apple via `xcodes --experimental-unxip` (no Mac App Store!)
#   or expands a local .xip if passed as $1.
# - Runs CoreSimulator first-launch setup.
# - Strips ~10-15 GB of non-iOS platforms (watchOS, tvOS, visionOS, DriverKit, Docs, Instruments).
# - Downloads ONLY the iOS Simulator runtime (`xcodebuild -downloadPlatform iOS`).
# - Boots a default iPhone simulator, applies aggressive wsm-sim-tune.sh, and opens Simulator.app.
set -euo pipefail

XIP_PATH="${1:-}"
XCODE_APP="/Applications/Xcode.app"

echo "[sim-bootstrap] Checking Xcode installation..."
if [[ ! -d "$XCODE_APP" ]]; then
    if [[ -n "$XIP_PATH" && -f "$XIP_PATH" ]]; then
        echo "[sim-bootstrap] Expanding local $XIP_PATH into /Applications..."
        cd /Applications
        xip --expand "$XIP_PATH"
        if [[ ! -d "$XCODE_APP" ]]; then
            FOUND=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -n 1 || true)
            [[ -n "$FOUND" ]] && sudo mv "$FOUND" "$XCODE_APP"
        fi
    else
        echo "[sim-bootstrap] Installing xcodes CLI (fast direct Apple CDN downloader + unxip)..."
        mkdir -p ~/Library/Caches/WSM/bin
        XCODES_BIN=~/Library/Caches/WSM/bin/xcodes
        if [[ ! -x "$XCODES_BIN" ]]; then
            curl -fsSL -L "https://github.com/XcodesOrg/xcodes/releases/latest/download/xcodes.zip" -o /tmp/xcodes.zip
            unzip -qo /tmp/xcodes.zip -d ~/Library/Caches/WSM/bin
            chmod +x "$XCODES_BIN"
            rm -f /tmp/xcodes.zip
        fi
        echo "[sim-bootstrap] Downloading & fast-extracting Xcode 26.6 [Universal x86_64] (bypassing App Store)..."
        "$XCODES_BIN" install 26.6 --experimental-unxip --no-superuser --empty-trash --directory /Applications
        if [[ ! -d "$XCODE_APP" ]]; then
            FOUND=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -n 1 || true)
            [[ -n "$FOUND" ]] && sudo mv "$FOUND" "$XCODE_APP"
        fi
    fi
fi

echo "[sim-bootstrap] Selecting Xcode and running CoreSimulator first-launch setup..."
sudo xcode-select -s "$XCODE_APP/Contents/Developer"
sudo xcodebuild -license accept
sudo xcodebuild -runFirstLaunch

echo "[sim-bootstrap] Stripping non-iOS platforms & bloat from Xcode.app..."
PLAT="$XCODE_APP/Contents/Developer/Platforms"
for p in AppleTVOS.platform AppleTVSimulator.platform WatchOS.platform WatchSimulator.platform \
         XROS.platform XRSimulator.platform DriverKit.platform; do
    if [[ -d "$PLAT/$p" ]]; then
        echo "  removing $p"
        sudo rm -rf "$PLAT/$p"
    fi
done
for extra in \
    "$XCODE_APP/Contents/Developer/Documentation" \
    "$XCODE_APP/Contents/Applications/Instruments.app" \
    "$XCODE_APP/Contents/Applications/RealityComposerPro.app" \
    "$XCODE_APP/Contents/SharedFrameworks/DocumentationCache.framework"; do
    [[ -e "$extra" ]] && sudo rm -rf "$extra"
done

echo "[sim-bootstrap] Checking iOS Simulator runtime..."
if ! xcrun simctl list runtimes 2>/dev/null | grep -qi "iOS"; then
    echo "[sim-bootstrap] Downloading ONLY the iOS Simulator runtime..."
    xcodebuild -downloadPlatform iOS
fi

echo "[sim-bootstrap] Ensuring a default iPhone simulator device exists..."
UDID=$(xcrun simctl list devices available 2>/dev/null | sed -nE 's/.*iPhone.*\(([0-9A-F-]{36})\).*/\1/p' | head -n 1 || true)
if [[ -z "$UDID" ]]; then
    RT=$(xcrun simctl list runtimes -j 2>/dev/null | plutil -extract runtimes.0.identifier raw - 2>/dev/null || true)
    if [[ -n "$RT" ]]; then
        UDID=$(xcrun simctl create "iPhone-Sim" "com.apple.CoreSimulator.SimDeviceType.iPhone-16" "$RT" 2>/dev/null || true)
    fi
fi

if [[ -n "$UDID" ]]; then
    echo "[sim-bootstrap] Booting simulator $UDID..."
    xcrun simctl boot "$UDID" 2>/dev/null || true
fi

if [[ -f ~/Library/Caches/WSM/wsm-sim-tune.sh ]]; then
    echo "[sim-bootstrap] Applying aggressive iOS Simulator tuning..."
    zsh ~/Library/Caches/WSM/wsm-sim-tune.sh || true
fi

echo "[sim-bootstrap] Opening Simulator.app..."
open -a "$XCODE_APP/Contents/Developer/Applications/Simulator.app"
echo "[sim-bootstrap] DONE"
