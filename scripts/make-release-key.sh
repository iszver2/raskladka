#!/bin/bash
# Создаёт ключ выпуска и самоподписанный сертификат. Запускается человеком на Маке один раз.
#   scripts/make-release-key.sh [--key-dir <каталог>]     (по умолчанию $HOME/.raskladka-release)
# Файлы: release-key.pem (RSA 3072, PKCS#8, зашифрован AES-256-CBC паролем, права 600),
#        release-cert.pem (самоподписанный сертификат, 3650 дней, подпись кода).
# Пароль: с терминала дважды без эха либо одна строка из стандартного ввода (не короче 24 знаков).
# Пароль живёт только в переменной оболочки (не экспортируется) и уходит в openssl через
# стандартный ввод по конвейеру из встроенной printf: ни в аргументах процессов, ни в файлах.
# Пароль должен быть случайным, из менеджера паролей: штатный openssl в macOS шифрует ключ слабо
# (PBKDF2, 2048 итераций), и короткий или придуманный пароль подбирается.
# Если любой из двух файлов уже есть — отказ, ничего не меняется. Постоянных связок не создаёт.
# Спецификация: docs/12-release-protocol.md, «Ключ выпуска». Только bash 3.2.
set -euo pipefail
umask 077

KEY_DIR="$HOME/.raskladka-release"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --key-dir)
            [[ $# -ge 2 && -n "$2" ]] || { echo "Ошибка: у --key-dir нет значения" >&2; exit 2; }
            KEY_DIR="$2"
            shift 2
            ;;
        -h|--help)
            echo "Использование: scripts/make-release-key.sh [--key-dir <каталог>]"
            exit 0
            ;;
        *)
            echo "Ошибка: неизвестный аргумент: $1" >&2
            exit 2
            ;;
    esac
done

die() {
    echo "Ошибка: $*" >&2
    exit 1
}

KEY_FILE="$KEY_DIR/release-key.pem"
CERT_FILE="$KEY_DIR/release-cert.pem"
TMP=""
PW=""
PW2=""
MOVED_KEY=0
CREATED_DIR=0

cleanup() {
    local rc=$?
    PW=""
    PW2=""
    if [[ -n "$TMP" && -d "$TMP" ]]; then
        rm -rf "$TMP"
    fi
    if [[ $rc -ne 0 && $MOVED_KEY -eq 1 && ! -e "$CERT_FILE" ]]; then
        rm -f "$KEY_FILE"
    fi
    if [[ $rc -ne 0 && $CREATED_DIR -eq 1 ]]; then
        rmdir "$KEY_DIR" 2>/dev/null || true
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if [[ -e "$KEY_FILE" || -L "$KEY_FILE" || -e "$CERT_FILE" || -L "$CERT_FILE" ]]; then
    die "ключ выпуска уже есть в ${KEY_DIR}; перезаписи нет. Ничего не изменено."
fi

[[ -d "$KEY_DIR" ]] || CREATED_DIR=1
mkdir -p "$KEY_DIR"
chmod 700 "$KEY_DIR"
TMP="$(mktemp -d "$KEY_DIR/.work.XXXXXX")" || die "не удалось создать рабочий каталог"
chmod 700 "$TMP"

# --- пароль ---------------------------------------------------------------------------------

if [[ -t 0 ]]; then
    printf 'Пароль ключа выпуска (случайный, из менеджера паролей, не короче 24 знаков): ' >&2
    IFS= read -r -s PW || die "пароль не прочитан"
    printf '\n' >&2
    printf 'Повторите пароль: ' >&2
    IFS= read -r -s PW2 || die "пароль не прочитан"
    printf '\n' >&2
    [[ "$PW" == "$PW2" ]] || die "пароли не совпали"
    PW2=""
else
    IFS= read -r PW || [[ -n "$PW" ]] || die "в стандартном вводе нет пароля"
fi
case "$PW" in
    *$'\r'*) die "в пароле есть возврат каретки (CR); уберите его" ;;
esac
(( ${#PW} >= 24 )) || die "пароль должен быть случайным, из менеджера паролей, не короче 24 знаков: штатный openssl в macOS шифрует ключ слабо (PBKDF2, 2048 итераций), и короткий или придуманный пароль подбирается"

# --- ключ и сертификат --------------------------------------------------------------------------
# Ключ: genrsa даёт незашифрованный PEM, pkcs8 сразу шифрует его (PBES2: PBKDF2 + AES-256-CBC).
# Незашифрованный ключ идёт по конвейеру через подстановку процесса (/dev/fd), на диск не попадает.
# Прямой genrsa -aes256 хуже: его шифрование PEM — один проход MD5 без растяжения пароля.
printf '%s\n' "$PW" | openssl pkcs8 -topk8 -v2 aes-256-cbc \
    -in <(openssl genrsa 3072 2>/dev/null) -passout stdin -out "$TMP/release-key.pem" 2>/dev/null \
    || die "не удалось создать ключ"
chmod 600 "$TMP/release-key.pem"
head -n 1 "$TMP/release-key.pem" | grep -q -x -e '-----BEGIN ENCRYPTED PRIVATE KEY-----' \
    || die "ключ получился не зашифрованным: остановка"

cat > "$TMP/cert.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Raskladka Release
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
printf '%s\n' "$PW" | openssl req -new -x509 -sha256 -days 3650 -config "$TMP/cert.cnf" \
    -key "$TMP/release-key.pem" -passin stdin -out "$TMP/release-cert.pem" 2>/dev/null \
    || die "не удалось создать сертификат"

# Сертификат и ключ — одна пара: открытые ключи совпадают.
cert_pub="$(openssl x509 -in "$TMP/release-cert.pem" -pubkey -noout)" || die "сертификат не читается"
key_pub="$(printf '%s\n' "$PW" | openssl pkey -in "$TMP/release-key.pem" -passin stdin -pubout)" \
    || die "ключ не расшифровывается собственным паролем"
[[ -n "$cert_pub" && "$cert_pub" == "$key_pub" ]] || die "сертификат не соответствует ключу"
PW=""

text="$(openssl x509 -in "$TMP/release-cert.pem" -noout -text)"
for want in 'CA:FALSE' 'Digital Signature' 'Code Signing' 'Public-Key: (3072 bit)'; do
    [[ "$text" == *"$want"* ]] || die "в сертификате нет «${want}»"
done
unset text

chmod 644 "$TMP/release-cert.pem"
rm -f "$TMP/cert.cnf"

# --- на место ----------------------------------------------------------------------------------------
if [[ -e "$KEY_FILE" || -e "$CERT_FILE" ]]; then
    die "пока шла работа, в ${KEY_DIR} появился ключ; ничего не изменено"
fi
mv "$TMP/release-key.pem" "$KEY_FILE"
MOVED_KEY=1
mv "$TMP/release-cert.pem" "$CERT_FILE"
rmdir "$TMP"
TMP=""

SHA1="$(openssl x509 -in "$CERT_FILE" -outform DER | shasum -a 1 | awk '{print $1}')"
SHA256="$(openssl x509 -in "$CERT_FILE" -outform DER | shasum -a 256 | awk '{print $1}')"

echo "Ключ выпуска создан."
echo "  закрытый ключ (зашифрован): $KEY_FILE"
echo "  сертификат:                 $CERT_FILE"
echo "Отпечатки сертификата (от DER):"
echo "  SHA-1:   $SHA1"
echo "  SHA-256: $SHA256"
echo "Сертификат (PEM) — его вшивают в scripts/install.sh (CERT_PEM):"
cat "$CERT_FILE"
echo
echo "СДЕЛАЙТЕ РЕЗЕРВНУЮ КОПИЮ файла release-key.pem и храните пароль отдельно от копии."
echo "Без файла и пароля выпуски подписать нельзя; восстановить ключ нечем."
