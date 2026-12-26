#!/usr/bin/env bash
set -euo pipefail
umask 077

: "${ANDROID_KEYSTORE_PASSWORD:?Missing signing password}"
: "${ANDROID_KEYSTORE_BASE64:?Missing signing key}"
keystore=$(mktemp)
trap 'rm -- "$keystore"' EXIT
printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$keystore"
unset ANDROID_KEYSTORE_BASE64

apk="NutShellSignin-android-${GITHUB_REF_NAME}.apk"
apksigner sign --ks "$keystore" --ks-key-alias nutshell \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:ANDROID_KEYSTORE_PASSWORD \
  --v4-signing-enabled false --out "$apk" build/app/outputs/flutter-apk/app-release.apk
unset ANDROID_KEYSTORE_PASSWORD

expected=051e991f1ac26196412432e04fcdad9c0bb89fa0c0cf3a057ece6a1dcfa993f3
certs=$(apksigner verify --print-certs "$apk")
# Build Tools 37 reports the same signer per scheme (V2, V3, ...).
# Require exactly one distinct certificate fingerprint across all schemes.
digests=$(awk '/ certificate SHA-256 digest:/ {print $NF}' <<< "$certs" | sort -u)
if [[ "$digests" != "$expected" ]]; then
  echo "Unexpected Android signing certificate" >&2
  exit 1
fi
manifest=$(aapt dump badging "$apk")
if [[ "$manifest" != "package: name='cn.nutshell.nutshell_signin' versionCode='$VERSION_CODE' versionName='${GITHUB_REF_NAME#v}' "* ]]; then
  echo "APK package or version does not match the release" >&2
  exit 1
fi
