#!/usr/bin/env bash
set -euo pipefail

: "${GH_TOKEN:?A repository workflow token is required}"
: "${RELEASE_REPO:?}"
cd delivery
apk=UsbInternetBridge-Android.apk
msi=UsbInternetBridge-Windows-x64.msi
release=current
android_code=$(jq -er 'select(.schema == 1) | .androidVersionCode | select(type == "number" and . > 100 and floor == .)' updates.json)
printf '%s  %s\n' "$(jq -er '.androidSha256' updates.json)" "$apk" \
  "$(jq -er '.windowsSha256' updates.json)" "$msi" | sha256sum --check --strict

if ! draft=$(gh release view "$release" --repo "$RELEASE_REPO" --json isDraft --jq .isDraft 2>/dev/null); then
  gh release create "$release" "$apk" "$msi" updates.json --repo "$RELEASE_REPO" \
    --title 'USB Internet Bridge' --notes 'Current Android and Windows installers.' --target main --latest
  exit 0
fi

if [[ "$draft" == true ]]; then
  gh release upload "$release" "$apk" "$msi" updates.json --repo "$RELEASE_REPO" --clobber
  gh release edit "$release" --repo "$RELEASE_REPO" --draft=false --latest
  exit 0
fi

backup=$(mktemp -d)
trap 'rm -rf -- "$backup"' EXIT
gh release download "$release" --repo "$RELEASE_REPO" --dir "$backup" \
  --pattern "$apk" --pattern "$msi" --pattern updates.json
for name in "$apk" "$msi" updates.json; do test -s "$backup/$name"; done
previous=$(jq -er '.androidVersionCode' "$backup/updates.json")
if (( android_code <= previous )); then
  echo 'This build has already been published or superseded.'
  exit 0
fi

if ! gh release upload "$release" "$apk" "$msi" --repo "$RELEASE_REPO" --clobber ||
   ! gh release upload "$release" updates.json --repo "$RELEASE_REPO" --clobber; then
  gh release upload "$release" "$backup/$apk" "$backup/$msi" "$backup/updates.json" \
    --repo "$RELEASE_REPO" --clobber || echo 'Release rollback failed.' >&2
  exit 1
fi
