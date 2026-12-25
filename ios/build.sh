#!/usr/bin/env bash
# Builds the experimental iOS app bundle and .ipa (arm64) on macOS.
#
# Needs:
#   - macOS with Xcode 26+ (AppleClang 17+ for C++23), CMake 3.28+, Ninja.
#   - A ReXGlue SDK v0.12.0 checkout with its submodules in REXGLUE_SRC. This script applies
#     ios/rexglue-0.12.0-ios.patch to it once.
#   - Optional: MOLTENVK_FRAMEWORK pointing to MoltenVK.framework (ios-arm64 slice from
#     MoltenVK.xcframework) to embed Vulkan-over-Metal inside the .app bundle.
#   - For a full game .ipa: recompiled game code in ewj/generated/default (produced by rexglue
#     codegen from your own Earthworm Jim HD XBLA package). Set SDK_ONLY=1 to build only the iOS
#     ReXGlue SDK without generated game code.
#
# Usage:
#   REXGLUE_SRC=~/rexglue-sdk MOLTENVK_FRAMEWORK=~/MoltenVK.xcframework/ios-arm64/MoltenVK.framework ios/build.sh [version]
#   SDK_ONLY=1 REXGLUE_SRC=~/rexglue-sdk ios/build.sh
#
# Signing (optional):
#   Set CODE_SIGN_IDENTITY (e.g. "Apple Development: ...") and optionally PROVISIONING_PROFILE
#   to sign the .app before packaging the .ipa. Without them, an unsigned .ipa is produced for
#   sideloading tools (AltStore, SideStore, TrollStore) or Xcode re-signing.
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: ios/build.sh must be run on macOS with Xcode installed." >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-2.1.0}"
SDK_ONLY="${SDK_ONLY:-0}"
# libc++ floating-point std::to_chars requires iOS 16.3.
IOS_DEPLOYMENT_TARGET="${IOS_DEPLOYMENT_TARGET:-16.3}"
IOS_SYSROOT="${IOS_SYSROOT:-iphoneos}"
IOS_ARCH="${IOS_ARCH:-arm64}"
BUNDLE_ID="${BUNDLE_ID:-com.lumonezonalu.earthwormjimhd}"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"

: "${REXGLUE_SRC:?set REXGLUE_SRC to a ReXGlue SDK v0.12.0 checkout}"

B="$ROOT/ios/build"
mkdir -p "$B"
SDK="$B/rexglue-ios-$IOS_ARCH"

IOS_CMAKE_ARGS=(
  -G Ninja
  -DCMAKE_SYSTEM_NAME=iOS
  -DCMAKE_OSX_SYSROOT="$IOS_SYSROOT"
  -DCMAKE_OSX_ARCHITECTURES="$IOS_ARCH"
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$IOS_DEPLOYMENT_TARGET"
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
  -DREXGLUE_ENABLE_TRACY=OFF
)

echo "== Applying ReXGlue SDK iOS patch"
PATCH="$ROOT/ios/rexglue-0.12.0-ios.patch"
if git -C "$REXGLUE_SRC" apply --ignore-whitespace --check "$PATCH" 2>/dev/null; then
  git -C "$REXGLUE_SRC" apply --ignore-whitespace "$PATCH"
elif ! git -C "$REXGLUE_SRC" apply --ignore-whitespace --check --reverse "$PATCH" 2>/dev/null; then
  echo "error: the iOS patch neither applies to $REXGLUE_SRC nor is already applied (expected v0.12.0)" >&2
  exit 1
fi

echo "== Building ReXGlue SDK for iOS ($IOS_SYSROOT / $IOS_ARCH)"
cmake -S "$REXGLUE_SRC" -B "$B/sdk-$IOS_ARCH" "${IOS_CMAKE_ARGS[@]}" \
  -DCMAKE_CXX_STANDARD=23 \
  -DREXGLUE_BUILD_TESTS=OFF \
  -DCMAKE_INSTALL_PREFIX="$SDK" \
  > "$B/sdk-configure-$IOS_ARCH.log" 2>&1 || { tail -40 "$B/sdk-configure-$IOS_ARCH.log"; exit 1; }
cmake --build "$B/sdk-$IOS_ARCH" -j "$JOBS" 2>&1 | tail -10
cmake --install "$B/sdk-$IOS_ARCH" > /dev/null

if [[ "$SDK_ONLY" == "1" ]]; then
  echo "== SDK_ONLY=1: ReXGlue iOS SDK installed to $SDK"
  exit 0
fi

if [[ ! -f "$ROOT/ewj/generated/default/earthworm_jim_hd_init.h" ]]; then
  echo "error: ewj/generated/default/earthworm_jim_hd_init.h not found." >&2
  echo "Run rexglue codegen with your own Earthworm Jim HD XBLA package first, or set SDK_ONLY=1." >&2
  exit 1
fi

# Replace the cross-compiled iOS rexglue CLI binary with a host macOS rexglue wrapper if available.
if [[ -n "${HOST_REXGLUE_BIN:-}" && -x "$HOST_REXGLUE_BIN" ]]; then
  if [[ -f "$SDK/bin/rexglue" && ! -f "$SDK/bin/rexglue.ios" ]]; then
    mv "$SDK/bin/rexglue" "$SDK/bin/rexglue.ios"
  fi
  printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$HOST_REXGLUE_BIN" > "$SDK/bin/rexglue"
  chmod +x "$SDK/bin/rexglue"
fi

echo "== Building Earthworm Jim HD for iOS ($IOS_SYSROOT / $IOS_ARCH)"
cmake -S "$ROOT/ewj" -B "$B/game-$IOS_ARCH" "${IOS_CMAKE_ARGS[@]}" \
  -DCMAKE_PREFIX_PATH="$SDK" \
  -DCMAKE_FIND_ROOT_PATH="$SDK" \
  > "$B/game-configure-$IOS_ARCH.log" 2>&1 || { tail -40 "$B/game-configure-$IOS_ARCH.log"; exit 1; }
cmake --build "$B/game-$IOS_ARCH" -j "$JOBS" 2>&1 | tail -10

echo "== Packaging .app and .ipa"
APP="$B/stage/Payload/EarthwormJimHD.app"
rm -rf "$B/stage"
mkdir -p "$APP/Frameworks" "$APP/licenses"

if [[ -d "$B/game-$IOS_ARCH/EarthwormJimHD.app" ]]; then
  cp -R "$B/game-$IOS_ARCH/EarthwormJimHD.app/." "$APP/"
else
  cp "$B/game-$IOS_ARCH/EarthwormJimHD" "$APP/EarthwormJimHD"
  cp "$ROOT/ios/Info.plist" "$APP/Info.plist"
fi

# Update version and bundle identifier in Info.plist.
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Info.plist"

# Embed ReXGlue runtime dylibs and SDL3 into Frameworks/.
shopt -s nullglob
for lib in "$SDK/lib/"*.dylib; do
  # The SDK also stages runtime libraries beside the executable.
  staged="$APP/$(basename "$lib")"
  if [[ -f "$staged" ]] && cmp -s "$staged" "$lib"; then
    mv "$staged" "$APP/Frameworks/"
  else
    cp -L "$lib" "$APP/Frameworks/"
  fi
done
shopt -u nullglob

# Embed MoltenVK if provided.
if [[ -n "${MOLTENVK_FRAMEWORK:-}" ]]; then
  if [[ -d "$MOLTENVK_FRAMEWORK" ]]; then
    cp -R "$MOLTENVK_FRAMEWORK" "$APP/Frameworks/MoltenVK.framework"
  elif [[ -f "$MOLTENVK_FRAMEWORK" ]]; then
    cp -L "$MOLTENVK_FRAMEWORK" "$APP/Frameworks/libMoltenVK.dylib"
  else
    echo "warning: MOLTENVK_FRAMEWORK=$MOLTENVK_FRAMEWORK not found; skipping MoltenVK embed" >&2
  fi
fi

# Licenses
if [[ -n "${MOLTENVK_FRAMEWORK:-}" && -f "$REXGLUE_SRC/docs/licenses/MoltenVK/LICENSE" ]]; then
  mkdir -p "$APP/licenses/MoltenVK"
  cp "$REXGLUE_SRC/docs/licenses/MoltenVK/LICENSE" "$APP/licenses/MoltenVK/"
fi
if [[ -d "$SDK/licenses" ]]; then
  cp -R "$SDK/licenses/." "$APP/licenses/"
  [[ -f "$APP/licenses/LICENSE" ]] && mv "$APP/licenses/LICENSE" "$APP/licenses/ReXGlue-LICENSE"
fi
cp "$ROOT/LICENSE" "$APP/licenses/EarthwormJimHD-Recompiled-LICENSE"

if [[ -n "${PROVISIONING_PROFILE:-}" && -f "$PROVISIONING_PROFILE" ]]; then
  cp "$PROVISIONING_PROFILE" "$APP/embedded.mobileprovision"
fi

if [[ -n "${CODE_SIGN_IDENTITY:-}" ]]; then
  echo "== Signing frameworks and app bundle"
  for fw in "$APP/Frameworks/"*.dylib "$APP/Frameworks/"*.framework; do
    [[ -e "$fw" ]] || continue
    codesign --force --sign "$CODE_SIGN_IDENTITY" --timestamp=none "$fw"
  done
  codesign --force --sign "$CODE_SIGN_IDENTITY" \
    --entitlements "$ROOT/ios/entitlements.plist" \
    --timestamp=none "$APP"
  OUT="$B/EarthwormJimHD-v$VERSION-ios-$IOS_ARCH-signed.ipa"
else
  OUT="$B/EarthwormJimHD-v$VERSION-ios-$IOS_ARCH-unsigned.ipa"
fi

rm -f "$OUT"
(cd "$B/stage" && zip -qry "$OUT" Payload)
ls -lh "$OUT"
