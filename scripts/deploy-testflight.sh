#!/usr/bin/env bash
# Archives the app, signs it with Xcode's automatic signing and uploads it to
# App Store Connect for TestFlight. Signing certificates and profiles are
# created or reused through the App Store Connect API key, so none live here.
#
# Required environment:
#   APP_STORE_CONNECT_KEY_PATH   path to the AuthKey_<key id>.p8 file
#   APP_STORE_CONNECT_KEY_ID     the key's ID
#   APP_STORE_CONNECT_ISSUER_ID  the issuer ID shown above the keys list
# Optional environment:
#   BUILD_NUMBER                 defaults to the UTC date and time, which only grows
#   UPLOAD_TO_APP_STORE_CONNECT  "false" signs and exports the .ipa without uploading
set -euo pipefail

: "${APP_STORE_CONNECT_KEY_PATH:?Set APP_STORE_CONNECT_KEY_PATH to the .p8 key file}"
: "${APP_STORE_CONNECT_KEY_ID:?Set APP_STORE_CONNECT_KEY_ID}"
: "${APP_STORE_CONNECT_ISSUER_ID:?Set APP_STORE_CONNECT_ISSUER_ID}"

project_root_dir=$(git rev-parse --show-toplevel)
cd "$project_root_dir"

build_number="${BUILD_NUMBER:-}"
if [[ -z "$build_number" ]]; then
  build_number=$(date -u +%Y%m%d.%H%M)
fi
if [[ ! "$build_number" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  echo "Build number must be one to three whole numbers separated by periods: $build_number" >&2
  exit 1
fi

upload_to_app_store_connect="${UPLOAD_TO_APP_STORE_CONNECT:-true}"
export_destination=upload
if [[ "$upload_to_app_store_connect" == "false" ]]; then
  export_destination=export
fi

archive_path="$project_root_dir/build/Introspective.xcarchive"
export_path="$project_root_dir/build/export"
logs_path="$project_root_dir/build/logs"
export_options_path="$project_root_dir/build/ExportOptions.plist"
rm -rf "$archive_path" "$export_path"
mkdir -p "$logs_path"

sed "s|<string>upload</string>|<string>$export_destination</string>|" \
  config/test-flight-options.plist > "$export_options_path"

authentication_arguments=(
  -allowProvisioningUpdates
  -authenticationKeyPath "$APP_STORE_CONNECT_KEY_PATH"
  -authenticationKeyID "$APP_STORE_CONNECT_KEY_ID"
  -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID"
)

./scripts/create-git-version-swift-file.sh

echo "Archiving build $build_number"
xcodebuild archive \
  -workspace Introspective.xcworkspace \
  -scheme CI-CD \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$archive_path" \
  "${authentication_arguments[@]}" \
  CURRENT_PROJECT_VERSION="$build_number" \
  2>&1 | tee "$logs_path/archive.log"

echo "Exporting with destination: $export_destination"
xcodebuild -exportArchive \
  -archivePath "$archive_path" \
  -exportOptionsPlist "$export_options_path" \
  -exportPath "$export_path" \
  "${authentication_arguments[@]}" \
  2>&1 | tee "$logs_path/export.log"

if [[ "$export_destination" == "upload" ]]; then
  echo "Uploaded build $build_number. It appears in TestFlight once App Store Connect finishes processing it."
else
  echo "Exported build $build_number to $export_path without uploading."
fi
