#!/usr/bin/env bash
# Builds the release APK for the live server, signed with one permanent key. Run it through `make apk`.
# API_BASE  API address in the app (default: the server that `make aws` uses, else DOMAIN from .env)
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${API_BASE:-}" ]]; then
  domain=$(sed -n 's/^DOMAIN=//p' .aws-server 2>/dev/null || true)
  domain=${domain:-$(sed -n 's/^DOMAIN=//p' .env 2>/dev/null || true)}
  API_BASE="https://${domain:-localhost}/api/v1"
fi

# Phones accept an update only when it has the same key, so the key is made once and never replaced.
keys="$HOME/keys"
props=apps/app/android/key.properties
if [[ ! -f "$props" ]]; then
  mkdir -p "$keys" && chmod 700 "$keys"
  if [[ ! -f "$keys/farm2home.properties" ]]; then
    if [[ -f "$keys/farm2home.jks" ]]; then echo "$keys/farm2home.jks exists. Create $props for it (see apps/README.md)."; exit 1; fi
    pass=$(openssl rand -hex 20)
    KEYPASS="$pass" keytool -genkeypair -keystore "$keys/farm2home.jks" -storetype PKCS12 -alias farm2home -keyalg RSA -keysize 2048 \
      -validity 10000 -dname "CN=Farm2Home" -storepass:env KEYPASS 2>/dev/null
    (umask 077; printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=farm2home\nstoreFile=%s\n' \
      "$pass" "$pass" "$keys/farm2home.jks" > "$keys/farm2home.properties")
  fi
  cp "$keys/farm2home.properties" "$props"
fi

echo "Building for $API_BASE"
(cd apps/app && flutter build apk --release --split-per-abi --dart-define=API_BASE="$API_BASE")
out=apps/app/build/app/outputs/flutter-apk
cp "$out/app-arm64-v8a-release.apk" Farm2Home.apk
cp "$out/app-armeabi-v7a-release.apk" Farm2Home-old-phones.apk
ls -lh Farm2Home.apk Farm2Home-old-phones.apk
[[ ! -d "$keys" ]] || echo "Keep a safe copy of $keys. Without it the installed app can never be updated."
