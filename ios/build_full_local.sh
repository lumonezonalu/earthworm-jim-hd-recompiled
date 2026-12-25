#!/usr/bin/env bash
# One-shot local macOS script: verify game assets -> rexglue codegen -> patch_setjmp -> build iOS .app/.ipa.
#
# Usage:
#   cd /Users/dingmac/myprojs/earthworm-jim-hd-recompiled
#   ./ios/build_full_local.sh
#
# Optional env vars (auto-detected under /Users/dingmac/myprojs and common paths if unset):
#   GAME_DIR=/Users/dingmac/Downloads/EarthwormJimHD/game
#   REXGLUE_SRC=/Users/dingmac/myprojs/rexglue-sdk
#   HOST_REXGLUE_BIN=/Users/dingmac/myprojs/rexglue-sdk/out/mac-arm64/bin/rexglue
#   MOLTENVK_FRAMEWORK=/path/to/MoltenVK.xcframework/ios-arm64/MoltenVK.framework
#   FORCE_CODEGEN=1
#   BUNDLE_ID=com.lumonezonalu.earthwormjimhd
#   CODE_SIGN_IDENTITY="Apple Development: ..."
#   PROVISIONING_PROFILE=/path/to/profile.mobileprovision
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: this script must be run on macOS." >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-2.1.0}"
GAME_DIR="${GAME_DIR:-/Users/dingmac/Downloads/EarthwormJimHD/game}"
FORCE_CODEGEN="${FORCE_CODEGEN:-0}"

# --- Auto-detect REXGLUE_SRC if not provided ---
if [[ -z "${REXGLUE_SRC:-}" ]]; then
  for cand in \
    "$ROOT/../rexglue-sdk" \
    "/Users/dingmac/myprojs/rexglue-sdk" \
    "$HOME/rexglue-sdk" \
    "$HOME/dev/rexglue-sdk"; do
    if [[ -d "$cand/.git" || -f "$cand/CMakeLists.txt" ]]; then
      REXGLUE_SRC="$cand"
      break
    fi
  done
fi
: "${REXGLUE_SRC:?set REXGLUE_SRC to your local rexglue-sdk v0.12.0 directory}"

# --- Auto-detect macOS HOST_REXGLUE_BIN if not provided ---
if [[ -z "${HOST_REXGLUE_BIN:-}" ]]; then
  for cand in \
    "$REXGLUE_SRC/out/mac-arm64/bin/rexglue" \
    "$REXGLUE_SRC/out/install/mac-arm64/bin/rexglue" \
    "$REXGLUE_SRC/out/build/mac-arm64/bin/rexglue" \
    "$REXGLUE_SRC/build/bin/rexglue" \
    "/Users/dingmac/myprojs/rexglue-sdk/out/mac-arm64/bin/rexglue" \
    "$(command -v rexglue 2>/dev/null || true)"; do
    if [[ -n "$cand" && -x "$cand" ]]; then
      HOST_REXGLUE_BIN="$cand"
      break
    fi
  done
fi
: "${HOST_REXGLUE_BIN:?set HOST_REXGLUE_BIN to your macOS rexglue executable path}"

# --- Auto-detect MoltenVK.framework (ios-arm64) if not provided ---
if [[ -z "${MOLTENVK_FRAMEWORK:-}" ]]; then
  for cand in \
    "$ROOT/../MoltenVK.xcframework/ios-arm64/MoltenVK.framework" \
    "/Users/dingmac/myprojs/MoltenVK.xcframework/ios-arm64/MoltenVK.framework" \
    "$HOME/MoltenVK.xcframework/ios-arm64/MoltenVK.framework" \
    "$HOME/Downloads/MoltenVK/MoltenVK/dynamic/MoltenVK.xcframework/ios-arm64/MoltenVK.framework"; do
    if [[ -d "$cand" ]]; then
      MOLTENVK_FRAMEWORK="$cand"
      break
    fi
  done
fi

echo "== Configuration"
echo "   ROOT               = $ROOT"
echo "   GAME_DIR           = $GAME_DIR"
echo "   REXGLUE_SRC        = $REXGLUE_SRC"
echo "   HOST_REXGLUE_BIN   = $HOST_REXGLUE_BIN"
echo "   MOLTENVK_FRAMEWORK = ${MOLTENVK_FRAMEWORK:-<not set>}"
echo "   VERSION            = $VERSION"

# --- Step 1: Verify default.xex (v1.0.0.11: 26726400 bytes, CRC32 D6366187) ---
XEX="$GAME_DIR/default.xex"
if [[ ! -f "$XEX" ]]; then
  echo "error: $XEX not found. Make sure GAME_DIR points to the unpacked game folder." >&2
  exit 1
fi

echo "== Step 1/3: Verifying default.xex and linking ewj/assets"
python3 - "$XEX" <<'PY'
import os, sys, zlib
path = sys.argv[1]
size = os.path.getsize(path)
crc = 0
with open(path, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        crc = zlib.crc32(chunk, crc)
crc &= 0xFFFFFFFF
print(f"   default.xex: {size} bytes, CRC32 {crc:08X}")
if size != 26726400 or crc != 0xD6366187:
    sys.exit("error: expected 26726400 bytes and CRC32 D6366187 (XBLA v1.0.0.11)")
PY

ln -sfn "$GAME_DIR" "$ROOT/ewj/assets"

# --- Step 2: Run rexglue codegen + patch_setjmp ---
echo "== Step 2/3: Running rexglue codegen and patch_setjmp"
if [[ "$FORCE_CODEGEN" == "1" || ! -f "$ROOT/ewj/generated/default/earthworm_jim_hd_init.h" ]]; then
  (cd "$ROOT/ewj" && "$HOST_REXGLUE_BIN" codegen earthworm_jim_hd_manifest.toml)
else
  echo "   ewj/generated/default/earthworm_jim_hd_init.h already exists (set FORCE_CODEGEN=1 to regenerate)"
fi
cmake "-DGENERATED=$ROOT/ewj/generated/default" -P "$ROOT/tools/patch_setjmp.cmake"

# --- Step 3: Build iOS .app and .ipa ---
echo "== Step 3/3: Building Earthworm Jim HD for iOS"
export REXGLUE_SRC HOST_REXGLUE_BIN
export SDK_ONLY=0
if [[ -n "${MOLTENVK_FRAMEWORK:-}" ]]; then
  export MOLTENVK_FRAMEWORK
fi

"$ROOT/ios/build.sh" "$VERSION"

echo ""
echo "== Done!"
echo "   .app bundle : $ROOT/ios/build/stage/Payload/EarthwormJimHD.app"
echo "   .ipa output : $ROOT/ios/build/EarthwormJimHD-v$VERSION-ios-arm64-*.ipa"
echo "   Next: install onto iPhone, then copy everything from:"
echo "     $GAME_DIR"
echo "   into iPhone Files app -> On My iPhone -> Earthworm Jim HD -> game/"
