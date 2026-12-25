# Earthworm Jim HD — iOS Port (Experimental)

iOS (arm64) port built on **ReXGlue SDK v0.12.0** (static PowerPC → C++ → native ARM64 recompilation, **no JIT required**), **SDL3**, and **Vulkan over Metal (MoltenVK)**.

## Prerequisites

1. **macOS + Xcode 26+** (AppleClang 17+ is required by ReXGlue SDK for C++23), CMake 3.28+, Ninja.
2. **ReXGlue SDK v0.12.0** source checkout (with submodules).
3. **MoltenVK for iOS** (`MoltenVK.framework` from `MoltenVK.xcframework/ios-arm64/`).
4. **Your own Xbox Live Arcade copy of Earthworm Jim HD** (`8510D3A10187458FD69203D1E4067E736923865658`) to generate `ewj/generated/default/` via `rexglue codegen` and to copy game assets onto the device.
5. **Virtual memory entitlements**: Xbox 360 recompilation maps a 4 GB guest virtual address space. `ios/entitlements.plist` enables:
   - `com.apple.developer.kernel.extended-virtual-addressing`
   - `com.apple.developer.kernel.increased-memory-limit`

## Building on macOS

### 1. Verify / build only the iOS ReXGlue SDK (no game package needed)

```bash
git clone --depth=1 --branch v0.12.0 --recurse-submodules https://github.com/rexglue/rexglue-sdk.git ~/rexglue-sdk
SDK_ONLY=1 REXGLUE_SRC=~/rexglue-sdk ./ios/build.sh
```

### 2. Build the full `.ipa` (after generating `ewj/generated/default/`)

```bash
REXGLUE_SRC=~/rexglue-sdk \
MOLTENVK_FRAMEWORK=~/MoltenVK.xcframework/ios-arm64/MoltenVK.framework \
./ios/build.sh 2.1.0
```

To sign with your Apple Developer certificate:

```bash
REXGLUE_SRC=~/rexglue-sdk \
MOLTENVK_FRAMEWORK=~/MoltenVK.xcframework/ios-arm64/MoltenVK.framework \
CODE_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" \
PROVISIONING_PROFILE=/path/to/profile.mobileprovision \
./ios/build.sh 2.1.0
```

## Building via GitHub Actions

Trigger **Actions → iOS Build (`workflow_dispatch`)**:
- Keep `sdk_only: true` to validate & build the iOS ReXGlue SDK without game files.
- Set `sdk_only: false` once `ewj/generated/default/` is present to produce an unsigned `.ipa` (or configure `IOS_P12_BASE64`, `IOS_P12_PASSWORD`, `IOS_PROVISION_PROFILE_BASE64`, and `IOS_CODE_SIGN_IDENTITY` secrets for a signed `.ipa`).

## Installing Game Files on iOS

`Info.plist` enables `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`. After installing the app:
1. Open the iOS **Files** app → **On My iPhone** → **Earthworm Jim HD** (or use Finder on macOS).
2. Copy the unpacked game folder contents (including `default.xex`) into `Earthworm Jim HD/game/`.
3. Optional extra launch flags can be placed one per line in `Earthworm Jim HD/args.txt`.
4. Pair a Bluetooth Xbox / PlayStation / MFi controller to play.
