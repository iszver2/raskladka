#!/usr/bin/env bash
# Создаёт на этом Маке постоянный самоподписанный сертификат для подписи Raskladka.app.
# Зачем: macOS привязывает разрешение «Универсальный доступ» к подписи. При подписи ad-hoc каждая
# пересборка — «новая программа», и разрешение приходится выдавать заново.
# Сертификат лежит в отдельной связке ключей, чтобы подпись работала и из SSH-сеанса
# (связка входа по SSH заблокирована). Пароль связки — в файле рядом; он защищает только
# самоподписанный сертификат, которому никто, кроме этого Мака, не доверяет.
# Повторный запуск ничего не меняет, если сертификат уже есть.
set -euo pipefail
NAME="Raskladka Local Signing"
DIR="$HOME/Library/Application Support/Raskladka/signing"
KEYCHAIN="$DIR/raskladka-signing.keychain-db"
PWFILE="$DIR/keychain-password"
mkdir -p "$DIR"; chmod 700 "$DIR"

if [[ -f "$KEYCHAIN" && -f "$PWFILE" ]] && security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "Сертификат уже есть: $KEYCHAIN"
    exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PW="$(openssl rand -hex 24)"
( umask 077; printf '%s' "$PW" > "$PWFILE" )

cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/id.p12" -passout "pass:$PW" 2>/dev/null

rm -f "$KEYCHAIN"
security create-keychain -p "$PW" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"          # без автоблокировки
security unlock-keychain -p "$PW" "$KEYCHAIN"
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PW" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PW" "$KEYCHAIN" >/dev/null
echo "Создан сертификат ${NAME}: ${KEYCHAIN}"
