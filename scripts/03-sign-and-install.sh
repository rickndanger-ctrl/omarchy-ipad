#!/usr/bin/env bash
# 03-sign-and-install.sh — Re-sign UTM v5.0.9+ (preserving CFBundleDisplayName="UTM") + StikDebug 3.2.2 and install to iPad
set -euo pipefail

TEAM_ID=""
BUNDLE_PREFIX=""
SIGN_IDENTITY=""
DEVICE_ID=""
UTM_IPA=""
STIK_IPA=""
UTM_APP_SUFFIX="omarchy-utm"
STIK_APP_SUFFIX="stikdebug"
WORK_DIR=""

usage() {
  cat <<'EOF'
Usage: 03-sign-and-install.sh --team-id <TEAM> --bundle-prefix <com.yourorg> --cert "<SHA1 or Identity>" --device <COREDEVICE_UUID> --utm-ipa <UTM.ipa> [options]

Required:
  --team-id <id>          Apple Developer Team ID (10-char)
  --bundle-prefix <rev>   Reverse-DNS bundle prefix (e.g., com.example)
  --cert <sha1_or_name>   Code signing identity SHA1 or common name from `security find-identity -v -p codesigning`
  --device <uuid>         Target iPad CoreDevice UUID from `xcrun devicectl list devices`
  --utm-ipa <path>        Path to upstream UTM v5.0.9+ .ipa

Options:
  --stikdebug-ipa <path>  Optional path to StikDebug 3.2.2+ .ipa to sign & install alongside UTM
  --utm-suffix <name>     Bundle ID suffix for UTM (default: omarchy-utm)
  --stik-suffix <name>    Bundle ID suffix for StikDebug (default: stikdebug)
  --work-dir <path>       Working directory for signing artifacts (default: mktemp -d)
  -h, --help              Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --team-id)       TEAM_ID="${2:?}"; shift 2 ;;
    --bundle-prefix) BUNDLE_PREFIX="${2:?}"; shift 2 ;;
    --cert)          SIGN_IDENTITY="${2:?}"; shift 2 ;;
    --device)        DEVICE_ID="${2:?}"; shift 2 ;;
    --utm-ipa)       UTM_IPA="${2:?}"; shift 2 ;;
    --stikdebug-ipa) STIK_IPA="${2:?}"; shift 2 ;;
    --utm-suffix)    UTM_APP_SUFFIX="${2:?}"; shift 2 ;;
    --stik-suffix)   STIK_APP_SUFFIX="${2:?}"; shift 2 ;;
    --work-dir)      WORK_DIR="${2:?}"; shift 2 ;;
    -h|--help)       usage; exit 0 ;;
    *)               echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ -z "$TEAM_ID" || -z "$BUNDLE_PREFIX" || -z "$SIGN_IDENTITY" || -z "$DEVICE_ID" || -z "$UTM_IPA" ]]; then
  usage >&2
  exit 1
fi

for req in codesign plutil unzip xcrun xcodebuild xcodegen security; do
  if ! command -v "$req" >/dev/null 2>&1; then
    echo "Error: required tool '$req' not found in PATH." >&2
    exit 1
  fi
done

if [[ ! -f "$UTM_IPA" ]]; then
  echo "Error: UTM IPA not found: $UTM_IPA" >&2
  exit 1
fi

if [[ -n "$STIK_IPA" && ! -f "$STIK_IPA" ]]; then
  echo "Error: StikDebug IPA not found: $STIK_IPA" >&2
  exit 1
fi

CLEANUP_WORK=0
if [[ -z "$WORK_DIR" ]]; then
  WORK_DIR="$(mktemp -d /tmp/omarchy-ipad-sign.XXXXXX)"
  CLEANUP_WORK=1
else
  mkdir -p "$WORK_DIR"
fi

cleanup() {
  if [[ "$CLEANUP_WORK" -eq 1 && -d "$WORK_DIR" ]]; then
    rm -rf "$WORK_DIR"
  fi
}
trap cleanup EXIT

UTM_BUNDLE_ID="${BUNDLE_PREFIX}.${UTM_APP_SUFFIX}"
HELPER_BUNDLE_ID="${UTM_BUNDLE_ID}.iOSHelper"
HELPER_EXT_POINT="${UTM_BUNDLE_ID}.qemu-helper"
STIK_BUNDLE_ID="${BUNDLE_PREFIX}.${STIK_APP_SUFFIX}"
PB="/usr/libexec/PlistBuddy"

# Generate automatic Xcode provisioning profiles for the target bundle IDs
generate_utm_profiles() {
  local proj_dir="$WORK_DIR/signer-utm"
  mkdir -p "$proj_dir"

  cat > "$proj_dir/App.swift" <<'EOF'
import SwiftUI

@main
struct SignerApp: App {
    var body: some Scene {
        WindowGroup { Text("Signer") }
    }
}
EOF

  cat > "$proj_dir/iOSHelper.swift" <<'EOF'
import Foundation
import ExtensionFoundation

@main
struct DummyExtension: AppExtension {
    var configuration: some AppExtensionConfiguration {
        AppExtensionPoint.Configuration()
    }
}
EOF

  cat > "$proj_dir/UTM.entitlements" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.developer.kernel.increased-memory-limit</key>
	<true/>
	<key>com.apple.developer.kernel.extended-virtual-addressing</key>
	<true/>
</dict>
</plist>
EOF

  cat > "$proj_dir/iOSHelper.entitlements" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict/>
</plist>
EOF

  cat > "$proj_dir/iOSHelper-Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>\$(DEVELOPMENT_LANGUAGE)</string>
	<key>CFBundleExecutable</key>
	<string>\$(EXECUTABLE_NAME)</string>
	<key>CFBundleIdentifier</key>
	<string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>\$(PRODUCT_NAME)</string>
	<key>CFBundlePackageType</key>
	<string>XPC!</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>EXAppExtensionAttributes</key>
	<dict>
		<key>EXExtensionPointIdentifier</key>
		<string>${HELPER_EXT_POINT}</string>
	</dict>
</dict>
</plist>
EOF

  cat > "$proj_dir/project.yml" <<EOF
name: Signer
options:
  bundleIdPrefix: ${BUNDLE_PREFIX}
targets:
  Signer:
    type: application
    platform: iOS
    deploymentTarget: "15.0"
    sources:
      - App.swift
    dependencies:
      - target: iOSHelper
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: ${UTM_BUNDLE_ID}
        DEVELOPMENT_TEAM: ${TEAM_ID}
        CODE_SIGN_STYLE: Automatic
        CODE_SIGN_ENTITLEMENTS: UTM.entitlements
        GENERATE_INFOPLIST_FILE: YES
        TARGETED_DEVICE_FAMILY: "1,2"
  iOSHelper:
    type: app-extension
    platform: iOS
    deploymentTarget: "26.0"
    sources:
      - iOSHelper.swift
    info:
      path: iOSHelper-Info.plist
      properties:
        EXAppExtensionAttributes:
          EXExtensionPointIdentifier: ${HELPER_EXT_POINT}
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: ${HELPER_BUNDLE_ID}
        DEVELOPMENT_TEAM: ${TEAM_ID}
        CODE_SIGN_STYLE: Automatic
        CODE_SIGN_ENTITLEMENTS: iOSHelper.entitlements
        TARGETED_DEVICE_FAMILY: "1,2"
EOF

  (
    cd "$proj_dir"
    xcodegen generate >/dev/null
    xcodebuild -project Signer.xcodeproj -scheme Signer \
      -destination "generic/platform=iOS" \
      -configuration Debug \
      -derivedDataPath "$proj_dir/build" \
      -allowProvisioningUpdates \
      build >/dev/null
  )
}

sign_macho_tree() {
  local root_dir="$1"
  local file
  while IFS= read -r -d '' file; do
    codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$file"
  done < <(find "$root_dir" -type f \( -name "*.dylib" \) -print0)

  local fw
  while IFS= read -r -d '' fw; do
    codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$fw"
  done < <(find "$root_dir" -type d -name "*.framework" -print0)
}

echo "==> [1/5] Generating Xcode provisioning profiles for $UTM_BUNDLE_ID..."
generate_utm_profiles

BUILT_APP="$WORK_DIR/signer-utm/build/Build/Products/Debug-iphoneos/Signer.app"
UTM_PROV="$BUILT_APP/embedded.mobileprovision"
HELPER_PROV="$BUILT_APP/PlugIns/iOSHelper.appex/embedded.mobileprovision"

if [[ ! -f "$UTM_PROV" || ! -f "$HELPER_PROV" ]]; then
  echo "Error: expected provisioning profiles not generated under $BUILT_APP" >&2
  exit 1
fi

cat > "$WORK_DIR/utm_entitlements.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>application-identifier</key>
	<string>${TEAM_ID}.${UTM_BUNDLE_ID}</string>
	<key>com.apple.developer.kernel.extended-virtual-addressing</key>
	<true/>
	<key>com.apple.developer.kernel.increased-memory-limit</key>
	<true/>
	<key>com.apple.developer.team-identifier</key>
	<string>${TEAM_ID}</string>
	<key>get-task-allow</key>
	<true/>
	<key>keychain-access-groups</key>
	<array>
		<string>${TEAM_ID}.*</string>
		<string>com.apple.token</string>
	</array>
</dict>
</plist>
EOF

cat > "$WORK_DIR/helper_entitlements.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>application-identifier</key>
	<string>${TEAM_ID}.${HELPER_BUNDLE_ID}</string>
	<key>com.apple.developer.team-identifier</key>
	<string>${TEAM_ID}</string>
	<key>get-task-allow</key>
	<true/>
	<key>keychain-access-groups</key>
	<array>
		<string>${TEAM_ID}.*</string>
		<string>com.apple.token</string>
	</array>
</dict>
</plist>
EOF

echo "==> [2/5] Extracting and patching UTM.ipa..."
mkdir -p "$WORK_DIR/utm_extracted"
unzip -q "$UTM_IPA" -d "$WORK_DIR/utm_extracted"
UTM_APP="$WORK_DIR/utm_extracted/Payload/UTM.app"

if [[ ! -d "$UTM_APP" ]]; then
  echo "Error: Payload/UTM.app not found in $UTM_IPA" >&2
  exit 1
fi

# Keep CFBundleDisplayName and CFBundleName as "UTM" so StikDebug's AutoScriptAssignments matches legacy.js
"$PB" -c "Set :CFBundleIdentifier $UTM_BUNDLE_ID" "$UTM_APP/Info.plist"
"$PB" -c "Set :CFBundleDisplayName UTM" "$UTM_APP/Info.plist" 2>/dev/null || \
  "$PB" -c "Add :CFBundleDisplayName string UTM" "$UTM_APP/Info.plist"
"$PB" -c "Set :CFBundleName UTM" "$UTM_APP/Info.plist"
"$PB" -c "Set :CFBundleURLTypes:0:CFBundleURLName $UTM_BUNDLE_ID" "$UTM_APP/Info.plist" 2>/dev/null || true

if [[ -f "$UTM_APP/Extensions/UTM.appexpt" ]]; then
  cat > "$UTM_APP/Extensions/UTM.appexpt" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>${HELPER_EXT_POINT}</key>
	<dict>
		<key>EXExtensionPointName</key>
		<string>qemu-helper</string>
	</dict>
	<key>EXVersion</key>
	<integer>2</integer>
</dict>
</plist>
EOF
fi

HELPER_APPEX="$UTM_APP/Extensions/iOSHelper.appex"
if [[ -d "$HELPER_APPEX" ]]; then
  "$PB" -c "Set :CFBundleIdentifier $HELPER_BUNDLE_ID" "$HELPER_APPEX/Info.plist"
  "$PB" -c "Set :EXAppExtensionAttributes:EXExtensionPointIdentifier $HELPER_EXT_POINT" "$HELPER_APPEX/Info.plist"
  cp "$HELPER_PROV" "$HELPER_APPEX/embedded.mobileprovision"
fi

cp "$UTM_PROV" "$UTM_APP/embedded.mobileprovision"

echo "==> [3/5] Signing UTM.app frameworks, extension, and main binary..."
sign_macho_tree "$UTM_APP/Frameworks"
if [[ -d "$HELPER_APPEX" ]]; then
  if [[ -d "$HELPER_APPEX/Frameworks" ]]; then
    sign_macho_tree "$HELPER_APPEX/Frameworks"
  fi
  codesign --force --sign "$SIGN_IDENTITY" --entitlements "$WORK_DIR/helper_entitlements.plist" --timestamp=none "$HELPER_APPEX"
fi
codesign --force --sign "$SIGN_IDENTITY" --entitlements "$WORK_DIR/utm_entitlements.plist" --timestamp=none "$UTM_APP"
codesign --verify --deep --strict --verbose=2 "$UTM_APP"

echo "==> [4/5] Installing signed UTM.app onto device $DEVICE_ID..."
xcrun devicectl device install app --device "$DEVICE_ID" "$UTM_APP"

if [[ -n "$STIK_IPA" ]]; then
  echo "==> [5/5] Signing and installing StikDebug..."
  local_stik_proj="$WORK_DIR/signer-stik"
  mkdir -p "$local_stik_proj"

  cat > "$local_stik_proj/App.swift" <<'EOF'
import SwiftUI

@main
struct StikSignerApp: App {
    var body: some Scene {
        WindowGroup { Text("StikSigner") }
    }
}
EOF
  cat > "$local_stik_proj/Stik.entitlements" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict/>
</plist>
EOF
  cat > "$local_stik_proj/project.yml" <<EOF
name: StikSigner
options:
  bundleIdPrefix: ${BUNDLE_PREFIX}
targets:
  StikSigner:
    type: application
    platform: iOS
    deploymentTarget: "17.4"
    sources:
      - App.swift
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: ${STIK_BUNDLE_ID}
        DEVELOPMENT_TEAM: ${TEAM_ID}
        CODE_SIGN_STYLE: Automatic
        CODE_SIGN_ENTITLEMENTS: Stik.entitlements
        GENERATE_INFOPLIST_FILE: YES
        TARGETED_DEVICE_FAMILY: "1,2"
EOF
  (
    cd "$local_stik_proj"
    xcodegen generate >/dev/null
    xcodebuild -project StikSigner.xcodeproj -scheme StikSigner \
      -destination "generic/platform=iOS" \
      -configuration Debug \
      -derivedDataPath "$local_stik_proj/build" \
      -allowProvisioningUpdates \
      build >/dev/null
  )

  STIK_PROV="$local_stik_proj/build/Build/Products/Debug-iphoneos/StikSigner.app/embedded.mobileprovision"
  cat > "$WORK_DIR/stik_entitlements.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>application-identifier</key>
	<string>${TEAM_ID}.${STIK_BUNDLE_ID}</string>
	<key>com.apple.developer.team-identifier</key>
	<string>${TEAM_ID}</string>
	<key>get-task-allow</key>
	<true/>
	<key>keychain-access-groups</key>
	<array>
		<string>${TEAM_ID}.*</string>
		<string>com.apple.token</string>
	</array>
</dict>
</plist>
EOF

  mkdir -p "$WORK_DIR/stik_extracted"
  unzip -q "$STIK_IPA" -d "$WORK_DIR/stik_extracted"
  STIK_APP="$WORK_DIR/stik_extracted/Payload/StikDebug.app"
  "$PB" -c "Set :CFBundleIdentifier $STIK_BUNDLE_ID" "$STIK_APP/Info.plist"
  cp "$STIK_PROV" "$STIK_APP/embedded.mobileprovision"
  if [[ -d "$STIK_APP/Frameworks" ]]; then
    sign_macho_tree "$STIK_APP/Frameworks"
  fi
  codesign --force --sign "$SIGN_IDENTITY" --entitlements "$WORK_DIR/stik_entitlements.plist" --timestamp=none "$STIK_APP"
  codesign --verify --deep --strict --verbose=2 "$STIK_APP"
  xcrun devicectl device install app --device "$DEVICE_ID" "$STIK_APP"
else
  echo "==> [5/5] Skipping StikDebug (pass --stikdebug-ipa to sign & install alongside UTM)"
fi

echo "Install complete."
