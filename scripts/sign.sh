#!/usr/bin/env bash
# Подписывает указанный файл или .app сертификатом из scripts/make-signing-cert.sh.
#   scripts/sign.sh build/Raskladka.app
# codesign находит сертификат, только если его связка ключей стоит в списке поиска пользователя
# (проверено на macOS 26.5.1: с одним --keychain — «no identity found»). Поэтому связка добавляется
# в список на время подписи и убирается обратно.
set -euo pipefail
TARGET="${1:?что подписывать}"
NAME="Raskladka Local Signing"
DIR="$HOME/Library/Application Support/Raskladka/signing"
KEYCHAIN="$DIR/raskladka-signing.keychain-db"
PWFILE="$DIR/keychain-password"
[[ -f "$KEYCHAIN" && -f "$PWFILE" ]] || { echo "Нет сертификата: сначала scripts/make-signing-cert.sh" >&2; exit 1; }

ORIGINAL=()
while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"; line="${line%\"}"; line="${line#\"}"
    [[ -n "$line" && "$line" != "$KEYCHAIN" ]] && ORIGINAL+=("$line")
done < <(security list-keychains -d user)
restore() { security list-keychains -d user -s "${ORIGINAL[@]}"; }
trap restore EXIT

security list-keychains -d user -s "${ORIGINAL[@]}" "$KEYCHAIN"
security unlock-keychain -p "$(cat "$PWFILE")" "$KEYCHAIN"
codesign --force --sign "$NAME" --keychain "$KEYCHAIN" --identifier io.github.iszver2.raskladka \
    --timestamp=none "$TARGET"
codesign --verify --strict "$TARGET"
codesign -dr - "$TARGET" 2>&1 | grep -E '^designated' || true
