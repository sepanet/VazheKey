#!/bin/bash
# Called only from the manually dispatched TestFlight job on a hosted Mac.
set -euo pipefail
umask 077

: "${RUNNER_TEMP:?}" "${GITHUB_RUN_NUMBER:?}" "${GITHUB_RUN_ATTEMPT:?}"
: "${APPLE_TEAM_ID:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_PRIVATE_KEY:?}"
bundle=${APPLE_BUNDLE_ID:-com.sepanet.VazheKey}
if [[ ! $bundle =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] ||
   [[ ! $APPLE_TEAM_ID =~ ^[A-Z0-9]{10}$ || ! $ASC_KEY_ID =~ ^[A-Z0-9]{10}$ ]] ||
   [[ ! $ASC_ISSUER_ID =~ ^[0-9a-fA-F-]{36}$ ]]; then
    echo "::error::Invalid bundle identifier, Team ID, key ID or issuer ID. See docs/testflight.fa.md."
    exit 1
fi

work=$(mktemp -d "$RUNNER_TEMP/vazhekey.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
key="$work/AuthKey_$ASC_KEY_ID.p8"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$key"
unset ASC_PRIVATE_KEY
if ! grep -q '^-----BEGIN PRIVATE KEY-----' "$key"; then
    echo "::error::ASC_PRIVATE_KEY must contain the complete .p8 file, including its header."
    exit 1
fi
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key"
      -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
build="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
archive="$work/VazheKey.xcarchive"

xcodebuild -project VazheKey.xcodeproj -scheme VazheKey -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$archive" \
    "BASE_ID=$bundle" "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" "CURRENT_PROJECT_VERSION=$build" \
    "${auth[@]}" archive

app="$archive/Products/Applications/VazheKey.app"
extension="$app/PlugIns/VazheKeyboard.appex"
for file in "$app" "$extension"; do
    expected=$bundle
    if [[ $file == "$extension" ]]; then expected="$bundle.keyboard"; fi
    test "$(plutil -extract CFBundleIdentifier raw "$file/Info.plist")" = "$expected"
    test "$(plutil -extract CFBundleVersion raw "$file/Info.plist")" = "$build"
    codesign --verify --strict "$file"
done

options="$work/ExportOptions.plist"
plutil -create xml1 "$options"
plutil -insert method -string app-store-connect "$options"
plutil -insert destination -string upload "$options"
plutil -insert signingStyle -string automatic "$options"
plutil -insert teamID -string "$APPLE_TEAM_ID" "$options"
plutil -insert manageAppVersionAndBuildNumber -bool NO "$options"
plutil -insert uploadSymbols -bool YES "$options"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
    -exportOptionsPlist "$options" "${auth[@]}"

printf 'Uploaded build %s to App Store Connect. Check TestFlight for processing and compliance.\n' "$build" >> "$GITHUB_STEP_SUMMARY"
