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

# A hosted Mac has no private keys from a previous run. Do not ask Xcode
# to create or revoke a development certificate on this disposable machine.
# Apple distribution signing happens at export, using the API key below.
xcodebuild -project VazheKey.xcodeproj -scheme VazheKey -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$archive" \
    "BASE_ID=$bundle" "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" "CURRENT_PROJECT_VERSION=$build" \
    "AppIdentifierPrefix=$APPLE_TEAM_ID." CODE_SIGNING_ALLOWED=NO archive

app="$archive/Products/Applications/VazheKey.app"
extension="$app/PlugIns/VazheKeyboard.appex"
# Verify the offline language data and its attribution in the actual archive.
cmp Resources/fa-vazhe.vkd "$extension/fa-vazhe.vkd"
cmp Resources/VazheDB.txt "$extension/VazheDB.txt"
cmp Resources/VazheDB.txt "$app/VazheDB.txt"
cmp Resources/fa-context.tsv "$extension/fa-context.tsv"
test -s "$extension/fa.txt"
test -s "$app/PerDT.txt"
# Keep the app's requested capabilities in the intermediate archive so that
# Xcode can match both App IDs and sign them with their distribution profiles.
# This local ad hoc seal is never installed or sent directly to TestFlight.
for file in "$extension" "$app"; do
    expected=$bundle
    if [[ $file == "$extension" ]]; then expected="$bundle.keyboard"; fi
    test "$(plutil -extract CFBundleIdentifier raw "$file/Info.plist")" = "$expected"
    test "$(plutil -extract CFBundleVersion raw "$file/Info.plist")" = "$build"
    test "$(plutil -extract SharedGroup raw "$file/Info.plist")" = "group.$bundle"
    test "$(plutil -extract KeyGroup raw "$file/Info.plist")" = "$APPLE_TEAM_ID.$bundle.shared"
    entitlements="$work/$expected.entitlements"
    python3 - "$bundle" "$expected" "$entitlements" <<'PY'
import os, plistlib, sys
from pathlib import Path
bundle, identifier, output = sys.argv[1:]
team = os.environ["APPLE_TEAM_ID"]
source = Path("Config/Shared.entitlements").read_text()
source = source.replace("$(SHARED_GROUP)", "group." + bundle)
source = source.replace("$(AppIdentifierPrefix)", team + ".").replace("$(BASE_ID)", bundle)
if "$(" in source:
    raise SystemExit("Unresolved entitlement in Config/Shared.entitlements")
values = plistlib.loads(source.encode())
values["application-identifier"] = team + "." + identifier
values["com.apple.developer.team-identifier"] = team
Path(output).write_bytes(plistlib.dumps(values))
PY
    codesign --force --sign - --generate-entitlement-der --entitlements "$entitlements" "$file"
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
