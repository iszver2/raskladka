#!/bin/bash
# Стенд проверок установщика scripts/install.sh против спецификации docs/12-release-protocol.md.
#   scripts/test-install.sh [--keep] [--strict] [-v] [путь-к-установщику]
#   (-v — печатать первую строку stderr при отказах; --strict — пропущенная проверка считается провалом)
# Запускается на Маке (с Linux: scripts/remote.sh scripts/test-install.sh). Сеть и ключ выпуска не нужны.
# Источник истины — спецификация; проверку, которую установщик не проходит, не ослаблять — это находка.
# Всё создаётся в /tmp/raskladka-install-test.XXXXXX и убирается при выходе (--keep оставляет каталог).
# Связка ключей — тестовая, внутри каталога стенда; список поиска пользователя сохраняется и возвращается.
# Пропущенная проверка пройденной не считается: итог «Все проверки пройдены: N» печатается только без
# пропусков, иначе «Пройдено: N, пропущено: K» и список пропущенных.
# Код возврата: 0 — провалов нет (пропуски допустимы, если нет --strict), 1 — есть провалы
# (или пропуски при --strict), 2 — неверные аргументы или нет окружения.
# Только bash 3.2: без mapfile, ассоциативных массивов, ${x,,}.
set -u
export LC_ALL=C
umask 077

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEEP=0
VERBOSE=0
STRICT=0
TARGET=""
for arg in "$@"; do
    case "$arg" in
        --keep) KEEP=1 ;;
        --strict) STRICT=1 ;;
        -v|--verbose) VERBOSE=1 ;;
        -h|--help)
            echo "Использование: scripts/test-install.sh [--keep] [--strict] [-v] [путь-к-установщику]"
            exit 0
            ;;
        -*)
            echo "Неизвестный ключ: ${arg}" >&2
            exit 2
            ;;
        *)
            if [ -n "$TARGET" ]; then
                echo "Путь к установщику указан дважды" >&2
                exit 2
            fi
            TARGET="$arg"
            ;;
    esac
done
[ -n "$TARGET" ] || TARGET="$ROOT/scripts/install.sh"
if [ ! -f "$TARGET" ]; then
    echo "Нет файла установщика: ${TARGET}" >&2
    exit 2
fi
TARGET="$(cd "$(dirname "$TARGET")" && pwd)/$(basename "$TARGET")"
if [ "$(uname -s)" != "Darwin" ]; then
    echo "Стенд рассчитан на macOS" >&2
    exit 2
fi

# --- состояние стенда -----------------------------------------------------------------------

T=""
KC=""
KCPW=""
ORIG_LIST=()
KC_ORIG_RAW=""
KC_DEF_ORIG=""
BGPIDS=""
NTOT=0
NFAIL=0
NSKIP=0
FAILMSG=""
SKIPMSG=""
FAILED_NAMES=""
SKIPPED_LIST=""

BUNDLE="io.github.iszver2.raskladka"
BASE_VER="1.0.0"
BASE_REL="10"
COMMIT_OK="0123456789abcdef0123456789abcdef01234567"

# --- завершение --------------------------------------------------------------------------------

kill_pid() {  # kill_pid <pid>: только свой процесс, только по номеру
    local p="$1" n=0
    [ -n "$p" ] || return 0
    kill -TERM "$p" 2>/dev/null || true
    while proc_alive "$p" && [ "$n" -lt 20 ]; do
        n=$((n + 1))
        sleep 0.1
    done
    if proc_alive "$p"; then
        kill -KILL "$p" 2>/dev/null || true
    fi
    { wait "$p"; } 2>/dev/null || true
    untrack "$p"
}

proc_alive() {
    local st
    kill -0 "$1" 2>/dev/null || return 1
    st="$(ps -o stat= -p "$1" 2>/dev/null || true)"
    case "$st" in
        ""|Z*) return 1 ;;
    esac
    return 0
}

# Возвращает исходный список связок; код — код security (ошибка не подавляется).
restore_kc_list() {
    if [ "${#ORIG_LIST[@]}" -gt 0 ]; then
        security list-keychains -d user -s "${ORIG_LIST[@]}" >/dev/null
    fi
}

kc_on() {
    security list-keychains -d user -s "${ORIG_LIST[@]}" "$KC" >/dev/null
}

cleanup() {
    local rc=$? p
    for p in $BGPIDS; do
        kill_pid "$p"
    done
    if ! restore_kc_list; then
        echo "ОШИБКА: не удалось вернуть список связок ключей; верните его вручную: security list-keychains -d user -s ${KC_ORIG_RAW}" >&2
        [ "$rc" -ne 0 ] || rc=1
    fi
    if [ -n "$KC" ]; then
        security delete-keychain "$KC" >/dev/null 2>&1 || echo "Внимание: связка ${KC} не удалена командой security (каталог стенда убирается ниже)" >&2
    fi
    if [ -n "$T" ]; then
        if [ "$KEEP" -eq 1 ]; then
            echo "Каталог стенда оставлен: ${T}"
        else
            case "$T" in
                /tmp/raskladka-install-test.*) rm -rf "$T" ;;
            esac
        fi
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

track() {
    BGPIDS="$BGPIDS $1"
}

untrack() {  # untrack <pid>: завершённый процесс снимается с учёта
    local p keep=""
    for p in $BGPIDS; do
        [ "$p" = "$1" ] || keep="$keep $p"
    done
    BGPIDS="$keep"
}

# --- учёт проверок ------------------------------------------------------------------------------

bad() {
    if [ -n "$FAILMSG" ]; then
        FAILMSG="${FAILMSG}; $1"
    else
        FAILMSG="$1"
    fi
}

GREP_OUT=""
grep_into() {  # grep_into <аргументы grep>: вывод в GREP_OUT; код 0 — есть совпадения, 1 — нет, 2 — сбой grep (уже в bad)
    local rc=0
    GREP_OUT="$(grep "$@")" || rc=$?
    case "$rc" in
        0|1) return "$rc" ;;
    esac
    bad "стенд: grep завершился с кодом ${rc}"
    return 2
}

has_text() {  # has_text <файл> <строка>: 0 — строка есть в файле, 1 — нет, 2 — сбой grep
    grep_into -F -- "$2" "$1" >/dev/null
}

check() {  # check <имя> <функция> [аргументы…]
    local name="$1"
    shift
    FAILMSG=""
    SKIPMSG=""
    local rc=0
    NTOT=$((NTOT + 1))
    "$@" || rc=$?
    # Неожиданный код возврата функции проверки — провал, даже если она не выставила сообщение.
    if [ "$rc" -ne 0 ]; then
        bad "функция проверки завершилась с кодом ${rc}"
    fi
    if [ -n "$SKIPMSG" ] && [ -z "$FAILMSG" ]; then
        echo "SKIP ${name}: ${SKIPMSG}"
        NSKIP=$((NSKIP + 1))
        SKIPPED_LIST="${SKIPPED_LIST}  ${name}: ${SKIPMSG}
"
    elif [ -n "$FAILMSG" ]; then
        echo "FAIL ${name}: ${FAILMSG}"
        NFAIL=$((NFAIL + 1))
        FAILED_NAMES="${FAILED_NAMES} ${name}"
    else
        echo "OK   ${name}"
    fi
}

# --- подготовка: каталоги, ключи, связка, тестовая программа -------------------------------------------

mk_key() {  # mk_key <имя> <CN>
    local n="$1" cn="$2"
    cat > "$K/${n}.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = ${cn}
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    openssl req -x509 -newkey rsa:3072 -nodes -days 30 -config "$K/${n}.cnf" \
        -keyout "$K/${n}.key" -out "$K/${n}.crt" >/dev/null 2>&1 || return 1
    openssl pkcs12 -export -inkey "$K/${n}.key" -in "$K/${n}.crt" -name "$cn" \
        -out "$K/${n}.p12" -passout "pass:${KCPW}" >/dev/null 2>&1 || return 1
    security import "$K/${n}.p12" -k "$KC" -P "$KCPW" -T /usr/bin/codesign >/dev/null 2>&1 || return 1
    return 0
}

setup() {
    local line
    KC_ORIG_RAW="$(security list-keychains -d user)" || { echo "Не удалось прочитать список связок ключей пользователя: стенд не начинает работу" >&2; exit 2; }
    KC_DEF_ORIG="$(security default-keychain -d user)" || { echo "Не удалось прочитать связку по умолчанию: стенд не начинает работу" >&2; exit 2; }
    if [ -z "$KC_ORIG_RAW" ] || [ -z "$KC_DEF_ORIG" ]; then
        echo "Список связок ключей или связка по умолчанию пусты: стенд не начинает работу" >&2
        exit 2
    fi
    while IFS= read -r line; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%\"}"
        line="${line#\"}"
        if [ -n "$line" ]; then
            ORIG_LIST[${#ORIG_LIST[@]}]="$line"
        fi
    done <<EOF
${KC_ORIG_RAW}
EOF
    if [ "${#ORIG_LIST[@]}" -eq 0 ]; then
        echo "Список связок ключей пользователя пуст: стенд не может его восстановить" >&2
        exit 2
    fi

    T="$(mktemp -d /tmp/raskladka-install-test.XXXXXX)" || exit 2
    K="$T/keys"
    SRC="$T/src"
    SRV="$T/srv"
    BOX="$T/box"
    APPS="$BOX/Applications"
    STATE="$BOX/Library/Application Support/Raskladka"
    W="$T/w"
    MARK="$W/signal.mark"
    CACHE="$T/cache"
    OTHER="$T/other"
    ELSE="$T/elsewhere"
    mkdir -p "$K" "$SRC" "$SRV" "$BOX" "$W" "$CACHE" "$OTHER" "$ELSE" || exit 2

    KCPW="$(openssl rand -hex 16)"
    KC="$T/test.keychain-db"
    security create-keychain -p "$KCPW" "$KC" >/dev/null 2>&1 || { echo "не создалась связка" >&2; exit 2; }
    restore_kc_list || { echo "не удалось вернуть список связок" >&2; exit 2; }
    security set-keychain-settings "$KC" >/dev/null 2>&1
    security unlock-keychain -p "$KCPW" "$KC" >/dev/null 2>&1 || { echo "связка не открылась" >&2; exit 2; }
    mk_key own "Raskladka Install Test Own" || { echo "не создался свой ключ" >&2; exit 2; }
    mk_key foreign "Raskladka Install Test Foreign" || { echo "не создался чужой ключ" >&2; exit 2; }
    security set-key-partition-list -S apple-tool:,apple: -s -k "$KCPW" "$KC" >/dev/null 2>&1 || true
    restore_kc_list || { echo "не удалось вернуть список связок" >&2; exit 2; }

    OWN_H="$(openssl x509 -in "$K/own.crt" -outform DER | shasum -a 1 | awk '{print $1}')"
    FOR_H="$(openssl x509 -in "$K/foreign.crt" -outform DER | shasum -a 1 | awk '{print $1}')"
    REQ_OWN="identifier \"${BUNDLE}\" and certificate leaf = H\"${OWN_H}\""

    # Тестовая программа: сообщает о готовности (файл argv[1]) и ждёт. Получив TERM, INT или HUP, пишет
    # файл-метку argv[2] и продолжает работать: так стенд видит, что установщик ей сигналов не посылал.
    cat > "$SRC/prog.c" <<'C'
#include <fcntl.h>
#include <signal.h>
#include <unistd.h>
static const char *mark = 0;
static void on_sig(int s) {
    (void)s;
    if (mark) {
        int fd = open(mark, O_CREAT | O_WRONLY, 0600);
        if (fd >= 0) close(fd);
    }
}
int main(int argc, char **argv) {
    if (argc > 2) mark = argv[2];
    signal(SIGTERM, on_sig);
    signal(SIGINT, on_sig);
    signal(SIGHUP, on_sig);
    if (argc > 1) {
        int fd = open(argv[1], O_CREAT | O_WRONLY, 0600);
        if (fd >= 0) close(fd);
    }
    unsigned left = 120;
    while (left > 0) left = sleep(left);
    return 0;
}
C
    clang -o "$SRC/prog-sleep" "$SRC/prog.c" >/dev/null 2>&1 || { echo "clang не собрал тестовую программу" >&2; exit 2; }
}

# --- тестовый экземпляр установщика --------------------------------------------------------------------

BLOCK_START='^# >>> ПАРАМЕТРЫ$'
BLOCK_END='^# <<< ПАРАМЕТРЫ$'

strip_block() {  # файл без блока параметров
    awk '/^# >>> ПАРАМЕТРЫ$/{s=1} !s{print} /^# <<< ПАРАМЕТРЫ$/{s=0}' "$1"
}

make_installer() {  # make_installer <куда> <LAUNCH> [файл сертификата | NONE]
    local out="$1" launch="$2" cert="${3:-$K/own.crt}" pem=""
    if [ "$cert" != "NONE" ]; then
        pem="$(cat "$cert")"
    fi
    {
        awk '{print} /^# >>> ПАРАМЕТРЫ$/{exit}' "$TARGET"
        awk '/^# >>> ПАРАМЕТРЫ$/{f=1; next} /^# <<< ПАРАМЕТРЫ$/{f=0} f && /^BUNDLE_ID=/{print}' "$TARGET"
        printf 'API_LATEST="file://%s/latest.json"\n' "$SRV"
        printf 'DOWNLOAD_BASE="file://%s/download"\n' "$SRV"
        printf 'CURL_PROTO="=file"\n'
        printf 'APPS_DIR="%s"\n' "$APPS"
        printf 'STATE_DIR="%s"\n' "$STATE"
        printf 'LAUNCH=%s\n' "$launch"
        printf "CERT_PEM='%s'\n" "$pem"
        awk '/^# <<< ПАРАМЕТРЫ$/{f=1} f{print}' "$TARGET"
    } > "$out"
}

# --- запуск установщика --------------------------------------------------------------------------------------

IRC=0
T_START=0
T_END=0

now() {
    perl -MTime::HiRes=time -e 'printf "%.3f\n", time'
}

run_inst_with() {  # run_inst_with <установщик> <аргументы…>
    local inst="$1" p n=0
    shift
    : > "$W/out"
    : > "$W/err"
    T_START="$(now)"
    bash "$inst" "$@" > "$W/out" 2> "$W/err" < /dev/null &
    p=$!
    while proc_alive "$p"; do
        n=$((n + 1))
        if [ "$n" -gt 1500 ]; then
            kill -TERM "$p" 2>/dev/null || true
            bad "установщик завис дольше 150 секунд"
            break
        fi
        sleep 0.1
    done
    { wait "$p"; } 2>/dev/null
    IRC=$?
    T_END="$(now)"
}

CUR_INST=""   # другой тестовый экземпляр установщика для одной проверки; пусто — обычный

run_inst() {
    run_inst_with "${CUR_INST:-$INST}" "$@"
}

# --- мир проверки -------------------------------------------------------------------------------------------------

KIND="snap"          # baseline — стоит исправная базовая программа; snap — только снимок каталога установки
ALLOW_LEFT=0         # 1 — остатки (previous, broken, рабочий каталог) допустимы
EXPECT_LOCK=0        # 1 — замок должен остаться
SNAP_EXTRA=""
SNAP_LOOSE=0         # 1 — снимок без номеров inode и времён (каталог программы пересоздаётся самой проверкой)

R_VER="" R_REL="" R_KEY="" R_ID="" R_CFSV="" R_CFBV="" R_INSTALLER=""
R_TAG="" R_PRESIGN="" R_POSTSIGN="" R_ZIPFN="" R_ZIPPOST="" R_MANFN="" R_MANPOST="" R_SIGMODE="" R_LATEST=""

rel_defaults() {
    R_VER="1.1.0"
    R_REL="11"
    R_KEY="own"
    R_ID="$BUNDLE"
    R_CFSV=""
    R_CFBV=""
    R_INSTALLER=""
    R_TAG=""
    R_PRESIGN=""
    R_POSTSIGN=""
    R_ZIPFN="pack_zip"
    R_ZIPPOST=""
    R_MANFN=""
    R_MANPOST=""
    R_SIGMODE="own"
    R_LATEST=""
}

world_reset() {
    rm -rf "$SRV" "$BOX" "$ELSE" "$OTHER"
    mkdir -p "$SRV" "$APPS" "$ELSE" "$OTHER"
    rel_defaults
    KIND="snap"
    ALLOW_LEFT=0
    EXPECT_LOCK=0
    SNAP_EXTRA=""
    SNAP_LOOSE=0
    CUR_INST=""
}

world_base() {  # исправная базовая программа на месте установки
    world_reset
    cp -Rp "$CACHE/base-sleep/Raskladka.app" "$APPS/" || bad "стенд: не скопировалась базовая программа"
    KIND="baseline"
}

# --- сборка программы и выпуска ----------------------------------------------------------------------------------------

sign_app() {  # sign_app <программа> <own|foreign> <идентификатор>
    local h
    case "$2" in
        own) h="$OWN_H" ;;
        foreign) h="$FOR_H" ;;
        *) bad "стенд: неизвестный ключ $2"; return 1 ;;
    esac
    if ! kc_on; then
        restore_kc_list || bad "стенд: не удалось вернуть список связок ключей"
        bad "стенд: не удалось подключить тестовую связку"
        return 1
    fi
    security unlock-keychain -p "$KCPW" "$KC" >/dev/null 2>&1
    if ! codesign --force --sign "$h" --keychain "$KC" --identifier "$3" --timestamp=none "$1" >/dev/null 2>&1; then
        restore_kc_list || bad "стенд: не удалось вернуть список связок ключей"
        bad "стенд: codesign не подписал тестовую программу"
        return 1
    fi
    restore_kc_list || { bad "стенд: не удалось вернуть список связок ключей"; return 1; }
    return 0
}

write_plist() {  # write_plist <файл>
    cat > "$1" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>${R_ID}</string>
<key>CFBundleShortVersionString</key><string>${R_CFSV:-$R_VER}</string>
<key>CFBundleVersion</key><string>${R_CFBV:-$R_REL}</string>
<key>CFBundleExecutable</key><string>raskladka</string>
<key>CFBundleName</key><string>Raskladka</string>
</dict></plist>
PLIST
}

build_app() {  # build_app <каталог>: создаёт <каталог>/Raskladka.app по R_*
    local a="$1/Raskladka.app"
    rm -rf "$a"
    mkdir -p "$a/Contents/MacOS" "$a/Contents/Resources"
    cp "$SRC/prog-sleep" "$a/Contents/MacOS/raskladka"
    if [ -n "$R_INSTALLER" ]; then
        cp "$R_INSTALLER" "$a/Contents/Resources/install.sh"
    else
        printf '# тестовый установщик\n' > "$a/Contents/Resources/install.sh"
    fi
    write_plist "$a/Contents/Info.plist"
    if [ -n "$R_PRESIGN" ]; then
        "$R_PRESIGN" "$a"
    fi
    if [ "$R_KEY" != "none" ]; then
        sign_app "$a" "$R_KEY" "$R_ID"
    fi
    if [ -n "$R_POSTSIGN" ]; then
        "$R_POSTSIGN" "$a"
    fi
}

pack_zip() {  # pack_zip <каталог со сборкой> <zip>
    ditto -c -k --norsrc --noextattr --noacl --keepParent "$1/Raskladka.app" "$2" || bad "стенд: ditto не собрал архив"
}

gen_manifest() {  # gen_manifest <zip> <файл>
    local size sha
    size="$(stat -f %z "$1")"
    sha="$(shasum -a 256 "$1" | awk '{print $1}')"
    printf '%s\n' \
        "Raskladka release manifest v1" \
        "bundle_id=${BUNDLE}" \
        "version=${R_VER}" \
        "release=${R_REL}" \
        "archive=Raskladka-${R_VER}.zip" \
        "size=${size}" \
        "sha256=${sha}" \
        "arch=arm64" \
        "min_macos=14.0" \
        "commit=${COMMIT_OK}" > "$2"
}

flip_byte() {  # flip_byte <файл> <смещение>: меняет один бит
    perl -0777 -pe 'BEGIN{$o=shift @ARGV} substr($_,$o,1)=chr(ord(substr($_,$o,1))^1)' "$2" "$1" > "$1.flip" \
        && mv "$1.flip" "$1"
}

sign_manifest() {  # sign_manifest <описание> <подпись> <режим>
    local m="$1" s="$2" mode="$3" key="$K/own.key"
    [ "$mode" = "foreign" ] && key="$K/foreign.key"
    openssl dgst -sha256 -sign "$key" -out "$s" "$m" >/dev/null 2>&1 || bad "стенд: openssl не подписал описание"
    case "$mode" in
        own|foreign) ;;
        flip) flip_byte "$s" 100 ;;
        short) head -c 383 "$s" > "$s.cut" && mv "$s.cut" "$s" ;;
        long) printf 'x' >> "$s" ;;
        empty) : > "$s" ;;
        *) bad "стенд: неизвестный режим подписи ${mode}" ;;
    esac
}

publish() {  # собирает выпуск по R_* и кладёт в «сервер»
    local d="$W/rel" tagv tver
    rm -rf "$d"
    mkdir -p "$d"
    tagv="${R_TAG:-v${R_VER}}"
    tver="${tagv#v}"
    build_app "$d"
    "$R_ZIPFN" "$d" "$d/archive.zip"
    gen_manifest "$d/archive.zip" "$d/manifest"
    if [ -n "$R_MANFN" ]; then
        "$R_MANFN" "$d/manifest"
    fi
    sign_manifest "$d/manifest" "$d/manifest.sig" "$R_SIGMODE"
    if [ -n "$R_MANPOST" ]; then
        "$R_MANPOST" "$d/manifest"
    fi
    if [ -n "$R_ZIPPOST" ]; then
        "$R_ZIPPOST" "$d/archive.zip"
    fi
    mkdir -p "$SRV/download/${tagv}"
    cp "$d/manifest" "$SRV/download/${tagv}/Raskladka-${tver}.manifest"
    cp "$d/manifest.sig" "$SRV/download/${tagv}/Raskladka-${tver}.manifest.sig"
    cp "$d/archive.zip" "$SRV/download/${tagv}/Raskladka-${R_VER}.zip"
    if [ -n "$R_LATEST" ]; then
        printf '%s' "$R_LATEST" > "$SRV/latest.json"
    else
        printf '{"tag_name":"%s"}' "$tagv" > "$SRV/latest.json"
    fi
}

# Варианты архива.
zip_extra_root() {  # лишний файл в корне
    local st="$1/stage"
    rm -rf "$st"
    mkdir -p "$st"
    cp -Rp "$1/Raskladka.app" "$st/"
    echo extra > "$st/extra.txt"
    ditto -c -k --norsrc --noextattr --noacl "$st" "$2" || bad "стенд: ditto не собрал архив"
}

zip_other_dir() {  # в корне каталог с другим именем
    local st="$1/stage"
    rm -rf "$st"
    mkdir -p "$st"
    cp -Rp "$1/Raskladka.app" "$st/Other.app"
    ditto -c -k --norsrc --noextattr --noacl --keepParent "$st/Other.app" "$2" || bad "стенд: ditto не собрал архив"
}

zip_not_zip() {
    printf 'это не архив zip, а просто текст, и он не короткий\n' > "$2"
}

pre_symlink() {  # символическая ссылка внутри программы (подписывается вместе с ней)
    ln -s ../MacOS/raskladka "$1/Contents/Resources/link" || bad "стенд: не создалась ссылка"
}

post_script() {  # после подписи изменён вложенный install.sh
    printf '# дописано после подписи\n' >> "$1/Contents/Resources/install.sh"
}

post_exe() {  # после подписи изменён исполняемый файл
    printf 'x' >> "$1/Contents/MacOS/raskladka"
}

post_manifest_flip() {  # после подписи изменён один знак описания, формат остаётся верным
    perl -0777 -pe 's/(.)\n\z/(($1 eq "a") ? "b" : "a") . "\n"/se' "$1" > "$1.new" && mv "$1.new" "$1"
}

post_zip_flip() {  # тот же размер, другой SHA-256
    local sz
    sz="$(stat -f %z "$1")"
    flip_byte "$1" $((sz / 2))
}

# --- изменения описания (до подписи) ----------------------------------------------------------------------------------------

mline() {  # mline <файл> <номер строки> <новый текст>
    awk -v n="$2" -v t="$3" 'NR==n{print t; next} {print}' "$1" > "$1.new" && mv "$1.new" "$1"
}

mline_get() {  # mline_get <файл> <номер строки>
    sed -n "${2}p" "$1"
}

mm_extra_line() { echo "extra=1" >> "$1"; }
mm_nine_lines() { sed '$d' "$1" > "$1.new" && mv "$1.new" "$1"; }
mm_dup_key() { mline "$1" 10 "$(mline_get "$1" 4)"; }
mm_swap() {
    awk 'NR==3{a=$0; next} NR==4{print $0; print a; next} {print}' "$1" > "$1.new" && mv "$1.new" "$1"
}
mm_crlf() { awk '{printf "%s\r\n", $0}' "$1" > "$1.new" && mv "$1.new" "$1"; }
mm_no_final_lf() {
    local sz
    sz="$(stat -f %z "$1")"
    head -c $((sz - 1)) "$1" > "$1.new" && mv "$1.new" "$1"
}
mm_trailing_space() { mline "$1" 3 "version=${R_VER} "; }
mm_leading_space() { mline "$1" 3 " version=${R_VER}"; }
mm_spaces_eq() { mline "$1" 3 "version = ${R_VER}"; }
mm_header() { mline "$1" 1 "Raskladka release manifest v2"; }
mm_bundle() { mline "$1" 2 "bundle_id=io.github.other.app"; }
mm_ver_zero() { mline "$1" 3 "version=0.04.0"; mline "$1" 5 "archive=Raskladka-0.04.0.zip"; }
mm_ver_two() { mline "$1" 3 "version=1.1"; mline "$1" 5 "archive=Raskladka-1.1.zip"; }
mm_ver_big() { mline "$1" 3 "version=10000.0.0"; mline "$1" 5 "archive=Raskladka-10000.0.0.zip"; }
mm_rel_0() { mline "$1" 4 "release=0"; }
mm_rel_01() { mline "$1" 4 "release=01"; }
mm_rel_big() { mline "$1" 4 "release=1000000"; }
mm_rel_neg() { mline "$1" 4 "release=-1"; }
mm_arch_path() { mline "$1" 5 "archive=../x.zip"; }
mm_arch_other() { mline "$1" 5 "archive=Raskladka-other.zip"; }
mm_size_0() { mline "$1" 6 "size=0"; }
mm_size_big() { mline "$1" 6 "size=52428801"; }
mm_size_plus1() {
    local s
    s="$(sed -n '6p' "$1")"
    s="${s#size=}"
    mline "$1" 6 "size=$((s + 1))"
}
mm_sha_63() {
    local s
    s="$(sed -n '7p' "$1")"
    mline "$1" 7 "${s%?}"
}
mm_sha_upper() {
    awk 'NR==7{print "sha256=" toupper(substr($0,8)); next} {print}' "$1" > "$1.new" && mv "$1.new" "$1"
}
mm_arch_x86() { mline "$1" 8 "arch=x86_64"; }
mm_minmac_999() { mline "$1" 9 "min_macos=999.0"; }
mm_minmac_14() { mline "$1" 9 "min_macos=14"; }
mm_commit_39() { mline "$1" 10 "commit=${COMMIT_OK%?}"; }
mm_nul() {
    perl -pe 's/^(commit=[0-9a-f]{10})/$1\0/' "$1" > "$1.new" && mv "$1.new" "$1"
}
mm_over_1024() {
    local pad
    pad="$(printf '%01100d' 0 | tr 0 a)"
    mline "$1" 10 "commit=${COMMIT_OK}${pad}"
}

# --- утверждения ---------------------------------------------------------------------------------------------------------------

app_info() {  # app_info <программа> <ключ>
    /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null
}

assert_app() {  # assert_app <программа> <версия> <выпуск> <подпись для сообщений>
    local v r
    if [ ! -d "$1" ]; then
        bad "$4: программы нет на месте"
        return 0
    fi
    v="$(app_info "$1" CFBundleShortVersionString)"
    r="$(app_info "$1" CFBundleVersion)"
    if [ "$v" != "$2" ] || [ "$r" != "$3" ]; then
        bad "$4: версия ${v}, выпуск ${r}; ожидалось ${2}, ${3}"
    fi
    if ! codesign --verify --strict "-R=${REQ_OWN}" "$1" >/dev/null 2>&1; then
        bad "$4: codesign --verify --strict с требованием по своему сертификату не проходит"
    fi
}

snap_dir() {  # snap_dir <каталог> <минимальная глубина>: метаданные и SHA-256 каждого файла; код — сбой любой команды
    local d="$1" md="$2" meta sums fmt='%i %p %m %z %Y %N'
    [ "$SNAP_LOOSE" -eq 0 ] || fmt='%p %z %Y %N'
    meta="$(find "$d" -mindepth "$md" -exec stat -f "$fmt" {} +)" || return 1
    sums="$(find "$d" -mindepth "$md" -type f -exec shasum -a 256 {} +)" || return 1
    printf '%s\n%s\n' "$meta" "$sums"
}

snap() {  # снимок каталога установки (и дополнительного); ненулевой код — снять снимок не удалось
    local all part
    part="$(snap_dir "$APPS" 1)" || return 1
    all="$part"
    if [ -n "$SNAP_EXTRA" ]; then
        part="$(snap_dir "$SNAP_EXTRA" 0)" || return 1
        all="${all}
${part}"
    fi
    # sort — последний в конвейере, но данные уже получены с проверкой кодов выше.
    printf '%s\n' "$all" | sort
}

assert_no_leftovers() {
    local f
    if [ "$ALLOW_LEFT" -eq 0 ]; then
        for f in "$APPS"/.raskladka-install.* "$APPS"/Raskladka.app.previous "$APPS"/Raskladka.app.broken.*; do
            if [ -e "$f" ] || [ -L "$f" ]; then
                bad "остался ${f##*/}"
            fi
        done
    fi
    if [ "$EXPECT_LOCK" -eq 0 ] && [ -e "$STATE/install.lock" ]; then
        bad "остался замок install.lock"
    fi
}

expect_fail() {  # expect_fail <аргументы установщика…>
    local before after
    before="$(snap)" || { bad "не удалось снять снимок каталога установки до запуска"; return 0; }
    run_inst "$@"
    if [ "$IRC" -ne 1 ]; then
        bad "код возврата ${IRC} вместо 1"
    fi
    if [ ! -s "$W/err" ]; then
        bad "stderr пуст"
    fi
    if [ "$VERBOSE" -eq 1 ]; then
        echo "     stderr: $(head -n 1 "$W/err" | cut -c1-200)"
    fi
    if [ "$KIND" = "baseline" ]; then
        assert_app "$APPS/Raskladka.app" "$BASE_VER" "$BASE_REL" "прежняя программа"
    fi
    assert_no_leftovers
    after="$(snap)" || { bad "не удалось снять снимок каталога установки после запуска"; return 0; }
    if [ "$before" != "$after" ]; then
        bad "каталог установки изменился"
    fi
}

expect_ok() {  # expect_ok <аргументы установщика…>
    run_inst "$@"
    if [ "$IRC" -ne 0 ]; then
        bad "код возврата ${IRC} вместо 0: $(head -c 300 "$W/err" | tr '\n' ' ')"
    fi
    assert_no_leftovers
}

expect_installed() {  # expect_installed <версия> <выпуск>
    assert_app "$APPS/Raskladka.app" "$1" "$2" "установленная программа"
}

# --- запущенные программы ---------------------------------------------------------------------------------------------------------

SP_PID=""

wait_exec() {  # ждёт, пока процесс станет исполняемым файлом raskladka
    local p="$1" n=0 c
    while [ "$n" -lt 50 ]; do
        c="$(ps -o comm= -p "$p" 2>/dev/null || true)"
        case "$c" in
            *raskladka) return 0 ;;
        esac
        n=$((n + 1))
        sleep 0.1
    done
    return 1
}

MARK=""   # файл-метка (путь задаётся в setup): тестовая программа пишет его, получив TERM, INT или HUP

start_prog() {  # start_prog <исполняемый файл>: фоновый процесс, номер в SP_PID; ждёт готовности
    local n=0 ready="$W/ready.$$.$RANDOM"
    rm -f "$ready" "$MARK"
    "$1" "$ready" "$MARK" < /dev/null > /dev/null 2>&1 &
    SP_PID=$!
    track "$SP_PID"
    wait_exec "$SP_PID" || bad "стенд: процесс не стал исполняемым файлом raskladka"
    while [ ! -e "$ready" ] && [ "$n" -lt 100 ]; do
        n=$((n + 1))
        sleep 0.1
    done
    [ -e "$ready" ] || bad "стенд: программа не сообщила о готовности за 10 секунд"
    rm -f "$ready"
}

proc_paths() {  # proc_paths <pid>: все записи txt процесса, по одной в строке; код — код lsof
    local out
    out="$(lsof -a -p "$1" -d txt -Fn 2>/dev/null)" || return 1
    printf '%s\n' "$out" | awk '/^n/{print substr($0,2)}'
}

PIA_LIST=""
procs_in_apps() {  # procs_in_apps: в PIA_LIST — номера процессов, чей исполняемый файл лежит в каталоге установки; ненулевой код — измерить не удалось (причина уже в bad)
    local real p pids rc paths want
    PIA_LIST=""
    real="$(cd "$APPS" && pwd -P)" || { bad "стенд: нет каталога установки"; return 1; }
    want="$real/Raskladka.app/Contents/MacOS/raskladka"
    rc=0
    pids="$(pgrep -x raskladka)" || rc=$?
    case "$rc" in
        0) ;;
        1) return 0 ;;
        *) bad "стенд: pgrep завершился с кодом ${rc}"; return 1 ;;
    esac
    for p in $pids; do
        rc=0
        paths="$(proc_paths "$p")" || rc=$?
        if [ "$rc" -ne 0 ]; then
            # Процесс мог завершиться между pgrep и lsof; жив — значит, измерить не удалось.
            if proc_alive "$p"; then
                bad "стенд: lsof не ответил для процесса ${p}"
                return 1
            fi
            continue
        fi
        rc=0
        printf '%s\n' "$paths" | grep -qxF -- "$want" || rc=$?
        case "$rc" in
            0) PIA_LIST="${PIA_LIST} ${p}" ;;
            1) ;;
            *) bad "стенд: grep завершился с кодом ${rc}"; return 1 ;;
        esac
    done
    return 0
}

# =====================================================================================================================================
# Проверки
# =====================================================================================================================================

# --- выпускной файл ---------------------------------------------------------------------------------------------------------------

t_block_params() {
    local s e blk n
    s="$(grep -c '^# >>> ПАРАМЕТРЫ$' "$TARGET")"
    e="$(grep -c '^# <<< ПАРАМЕТРЫ$' "$TARGET")"
    n="$(grep -c 'ПАРАМЕТРЫ' "$TARGET")"
    [ "$s" = "1" ] && [ "$e" = "1" ] || bad "маркеров блока: начало ${s}, конец ${e}"
    [ "$n" = "2" ] || bad "слово ПАРАМЕТРЫ встречается ${n} раз вместо 2"
    blk="$(awk '/^# >>> ПАРАМЕТРЫ$/{f=1; next} /^# <<< ПАРАМЕТРЫ$/{f=0} f{print}' "$TARGET")"
    printf '%s\n' "$blk" | grep -qxF "BUNDLE_ID=\"${BUNDLE}\"" || bad "нет BUNDLE_ID=\"${BUNDLE}\""
    printf '%s\n' "$blk" | grep -qxF 'CURL_PROTO="=https"' || bad "нет CURL_PROTO=\"=https\""
    printf '%s\n' "$blk" | grep -qxF 'LAUNCH=1' || bad "нет LAUNCH=1"
    if has_text "$TARGET" 'STOP_TIMEOUT'; then
        bad "STOP_TIMEOUT остался в установщике"
    fi
    printf '%s\n' "$blk" | grep -q '^API_LATEST="https://' || bad "API_LATEST не начинается с https://"
    printf '%s\n' "$blk" | grep -q '^DOWNLOAD_BASE="https://' || bad "DOWNLOAD_BASE не начинается с https://"
    printf '%s\n' "$blk" | grep -qxF 'APPS_DIR="$HOME/Applications"' || bad "APPS_DIR не \$HOME/Applications"
    printf '%s\n' "$blk" | grep -qxF 'STATE_DIR="$HOME/Library/Application Support/Raskladka"' || bad "STATE_DIR не \$HOME/Library/Application Support/Raskladka"
    printf '%s\n' "$blk" | grep -q '^CERT_PEM=' || bad "в блоке нет CERT_PEM"
}

t_no_env_params() {
    local names re
    if has_text "$TARGET" 'RASKLADKA_'; then
        bad "есть вхождения RASKLADKA_"
    fi
    names="$(awk '/^# >>> ПАРАМЕТРЫ$/{f=1; next} /^# <<< ПАРАМЕТРЫ$/{f=0} f && /^[A-Z_][A-Z_0-9]*=/{sub(/=.*/, ""); print}' "$TARGET" | tr '\n' '|')"
    names="${names%|}"
    if [ -z "$names" ]; then
        bad "не нашлось имён параметров в блоке"
        return 0
    fi
    re="[$]\\{(${names})(:?[-=+?]|[#%/^,]|\\[)"
    if grep_into -nE -- "$re" "$TARGET"; then
        bad "параметры блока читаются через подстановку: $(printf '%s' "$GREP_OUT" | head -3 | tr '\n' '|')"
    fi
}

t_forbidden() {  # t_forbidden <ERE> [nocomments]
    local file="$TARGET" rc=0
    if [ "${2:-}" = "nocomments" ]; then
        file="$W/no-comments.sh"
        grep -vE '^[[:space:]]*#' "$TARGET" > "$file" || rc=$?
        if [ "$rc" -ne 0 ]; then
            bad "стенд: grep -v завершился с кодом ${rc}"
            return 0
        fi
    fi
    if grep_into -nE -- "$1" "$file"; then
        bad "найдено: $(printf '%s' "$GREP_OUT" | head -3 | tr '\n' '|')"
    fi
}

t_installer_identical() {
    local copy="$W/inst-compare.sh"
    make_installer "$copy" 0
    strip_block "$TARGET" > "$W/cmp-a" || { bad "стенд: не получился файл без блока (оригинал)"; return 0; }
    strip_block "$copy" > "$W/cmp-b" || { bad "стенд: не получился файл без блока (экземпляр)"; return 0; }
    if ! cmp -s "$W/cmp-a" "$W/cmp-b"; then
        bad "вне блока тестовый экземпляр отличается от оригинала"
    fi
    if [ "$(grep -c 'ПАРАМЕТРЫ' "$copy")" != "2" ]; then
        bad "в тестовом экземпляре нет двух маркеров блока"
    fi
}

t_cli() {  # t_cli <ожидаемый код> <аргументы…>
    local want="$1"
    shift
    run_inst_with "$INST_EMPTY" "$@"
    if [ "$IRC" -ne "$want" ]; then
        bad "код возврата ${IRC} вместо ${want}"
    fi
    if [ "$want" -ne 0 ] && [ ! -s "$W/err" ]; then
        bad "stderr пуст"
    fi
    if [ "$want" -eq 0 ] && [ ! -s "$W/out" ]; then
        bad "справка не напечатана"
    fi
    if [ -e "$STATE/install.lock" ]; then
        bad "остался замок"
    fi
}

# --- подпись ------------------------------------------------------------------------------------------------------------------------

t_first_install() {
    world_reset
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    publish
    expect_ok
    expect_installed "$BASE_VER" "$BASE_REL"
    if [ -z "$FAILMSG" ]; then
        mkdir -p "$CACHE/base-sleep"
        cp -Rp "$APPS/Raskladka.app" "$CACHE/base-sleep/" || bad "стенд: не сохранилась базовая программа"
    fi
}

t_sig_variant() {  # t_sig_variant <режим подписи> [функция изменения после подписи]
    world_base
    R_SIGMODE="$1"
    R_MANPOST="${2:-}"
    publish
    expect_fail 1.1.0
}

# --- формат описания -----------------------------------------------------------------------------------------------------------

t_fmt() {  # t_fmt <функция изменения описания>
    world_base
    R_MANFN="$1"
    publish
    expect_fail 1.1.0
}

t_fmt_boundaries_ok() {
    world_base
    R_VER="9999.9999.9999"
    R_REL="999999"
    publish
    expect_ok 9999.9999.9999
    expect_installed "9999.9999.9999" "999999"
}

# --- версии -----------------------------------------------------------------------------------------------------------------------------

t_update_higher() {
    world_base
    publish
    expect_ok
    expect_installed "1.1.0" "11"
    has_text "$W/out" 'Чтобы запустить: open' || bad "при LAUNCH=0 не напечатана команда запуска"
    procs_in_apps || return 0
    [ -z "$PIA_LIST" ] || bad "при LAUNCH=0 программа запущена:${PIA_LIST}"
}

t_same_release() {
    local m0 i0 m1 i1
    world_base
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    publish
    m0="$(stat -f %m "$APPS/Raskladka.app/Contents/Info.plist")"
    i0="$(stat -f %i "$APPS/Raskladka.app/Contents/Info.plist")"
    expect_ok
    m1="$(stat -f %m "$APPS/Raskladka.app/Contents/Info.plist")"
    i1="$(stat -f %i "$APPS/Raskladka.app/Contents/Info.plist")"
    if [ "$m0" != "$m1" ] || [ "$i0" != "$i1" ]; then
        bad "программа менялась (Info.plist: время ${m0} -> ${m1}, inode ${i0} -> ${i1})"
    fi
    if ! grep -qE '[Уу]же стоит' "$W/out"; then
        bad "нет сообщения «уже стоит»"
    fi
    expect_installed "$BASE_VER" "$BASE_REL"
}

t_same_release_force() {
    local i0 i1
    world_base
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    publish
    i0="$(stat -f %i "$APPS/Raskladka.app/Contents/MacOS/raskladka")"
    expect_ok --force
    i1="$(stat -f %i "$APPS/Raskladka.app/Contents/MacOS/raskladka")"
    if [ "$i0" = "$i1" ]; then
        bad "программа не заменена (inode исполняемого файла прежний)"
    fi
    expect_installed "$BASE_VER" "$BASE_REL"
}

t_lower_release() {  # t_lower_release [--force]
    world_base
    R_VER="0.9.0"
    R_REL="9"
    publish
    expect_fail "$@"
}

t_equal_other_version() {
    world_base
    R_VER="1.0.1"
    R_REL="$BASE_REL"
    publish
    expect_fail
}

t_tag_mismatch() {
    world_base
    R_TAG="v1.0.5"
    R_VER="1.0.6"
    R_REL="11"
    publish
    expect_fail 1.0.5
}

t_missing_version() {
    world_base
    publish
    expect_fail 7.7.7
    if ! grep -qE 'скач|загруз' "$W/err"; then
        bad "в сообщении нет слов о загрузке: $(head -c 200 "$W/err" | tr '\n' ' ')"
    fi
}

t_bad_latest() {  # t_bad_latest <содержимое latest.json>
    world_base
    R_LATEST="$1"
    publish
    expect_fail
}

# --- архив -----------------------------------------------------------------------------------------------------------------------------------

t_archive() {  # t_archive <переменная=значение…>: функция сборки/правки архива или описания
    world_base
    case "$1" in
        zipfn) R_ZIPFN="$2" ;;
        zippost) R_ZIPPOST="$2" ;;
        manfn) R_MANFN="$2" ;;
        presign) R_PRESIGN="$2" ;;
    esac
    publish
    expect_fail 1.1.0
}

# --- программа из архива ---------------------------------------------------------------------------------------------------------------------

t_prog() {  # t_prog <поле> <значение>
    world_base
    case "$1" in
        key) R_KEY="$2" ;;
        id) R_ID="$2" ;;
        cfbv) R_CFBV="$2" ;;
        cfsv) R_CFSV="$2" ;;
        postsign) R_POSTSIGN="$2" ;;
    esac
    publish
    expect_fail 1.1.0
}

# --- что стоит на месте установки --------------------------------------------------------------------------------------------------------------

t_installed_foreign_id() {
    world_reset
    R_ID="io.github.other.app"
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    build_app "$APPS"
    rel_defaults
    publish
    expect_fail 1.1.0
    [ -d "$APPS/Raskladka.app" ] || bad "чужая программа исчезла"
}

t_installed_foreign_key() {
    world_reset
    R_KEY="foreign"
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    build_app "$APPS"
    rel_defaults
    publish
    expect_fail 1.1.0
    [ -d "$APPS/Raskladka.app" ] || bad "программа исчезла"
}

t_installed_no_plist() {
    world_reset
    mkdir -p "$APPS/Raskladka.app/Contents/MacOS"
    publish
    expect_fail 1.1.0
    [ -d "$APPS/Raskladka.app/Contents/MacOS" ] || bad "каталог исчез"
}

t_installed_regular_file() {
    world_reset
    echo "не программа" > "$APPS/Raskladka.app"
    publish
    expect_fail 1.1.0
    [ -f "$APPS/Raskladka.app" ] || bad "файл исчез"
}

t_installed_symlink() {
    world_reset
    cp -Rp "$CACHE/base-sleep/Raskladka.app" "$ELSE/" || bad "стенд: не скопировалась программа"
    ln -s "$ELSE/Raskladka.app" "$APPS/Raskladka.app"
    SNAP_EXTRA="$ELSE"
    publish
    expect_fail 1.1.0
    [ -L "$APPS/Raskladka.app" ] || bad "ссылка исчезла"
    assert_app "$ELSE/Raskladka.app" "$BASE_VER" "$BASE_REL" "программа, на которую вела ссылка"
}

# --- остаток прерванной замены: отказ, ничего не тронуто ------------------------------------------------------------------------

# Во всех проверках expect_fail сравнивает снимок каталога установки (метаданные и SHA-256 каждого файла) до и после:
# обе копии остаются на месте с прежним содержимым. Здесь добавляется проверка команды в сообщении.
t_left_previous_only() {
    world_reset
    cp -Rp "$CACHE/base-sleep/Raskladka.app" "$APPS/Raskladka.app.previous" || bad "стенд: не скопировалась программа"
    ALLOW_LEFT=1
    publish
    expect_fail
    has_text "$W/err" "mv \"$APPS/Raskladka.app.previous\" \"$APPS/Raskladka.app\"" || bad "в stderr нет команды mv с верными путями"
    [ ! -e "$APPS/Raskladka.app" ] || bad "на месте установки появилась программа"
    [ -d "$APPS/Raskladka.app.previous" ] || bad "previous исчез"
}

t_left_previous_and_good() {
    world_base
    cp -Rp "$CACHE/base-sleep/Raskladka.app" "$APPS/Raskladka.app.previous" || bad "стенд: не скопировалась программа"
    ALLOW_LEFT=1
    publish
    expect_fail
    has_text "$W/err" "rm -rf \"$APPS/Raskladka.app.previous\"" || bad "в stderr нет команды rm -rf с верным путём"
    if has_text "$W/err" "mv \""; then
        bad "в stderr предложена команда mv, хотя программа на месте"
    fi
    [ -d "$APPS/Raskladka.app.previous" ] || bad "previous исчез"
}

t_left_broken() {
    local b="$APPS/Raskladka.app.broken.20260101-000000"
    world_base
    cp -Rp "$CACHE/base-sleep/Raskladka.app" "$b" || bad "стенд: не скопировалась программа"
    ALLOW_LEFT=1
    publish
    expect_fail
    has_text "$W/err" "rm -rf \"${b}\"" || bad "в stderr нет команды rm -rf с верным путём"
    [ -d "$b" ] || bad "broken исчез"
}

# Прерывание между двумя переименованиями шага 12 оставляет исправную программу под именем Raskladka.app.previous,
# а Raskladka.app нет. Запуск вложенного установщика по пути внутри previous — тоже отказ, ничего не тронуто.
t_left_run_from_previous() {
    local v1="$W/inst-prev.sh"
    world_reset
    cp "$INST" "$v1"
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    R_INSTALLER="$v1"
    publish
    expect_ok
    expect_installed "$BASE_VER" "$BASE_REL"
    [ -z "$FAILMSG" ] || return 0
    cmp -s "$v1" "$APPS/Raskladka.app/Contents/Resources/install.sh" || bad "вложенный тестовый установщик не на месте"
    mv "$APPS/Raskladka.app" "$APPS/Raskladka.app.previous" || { bad "стенд: не переименовалась программа"; return 0; }
    [ ! -e "$APPS/Raskladka.app" ] || bad "стенд: Raskladka.app всё ещё на месте"
    ALLOW_LEFT=1
    CUR_INST="$APPS/Raskladka.app.previous/Contents/Resources/install.sh"
    expect_fail
    CUR_INST=""
    has_text "$W/err" "mv \"$APPS/Raskladka.app.previous\" \"$APPS/Raskladka.app\"" || bad "в stderr нет команды mv с верными путями"
    [ ! -e "$APPS/Raskladka.app" ] || bad "на месте установки появилась программа"
    [ -d "$APPS/Raskladka.app.previous" ] || bad "previous исчез"
}

# Каталог установки нельзя прочитать (есть право входа и записи, нет права чтения списка):
# установщик обязан отказаться, а не посчитать, что остатков нет.
t_apps_dir_unreadable() {
    local before after
    world_base
    publish
    before="$(snap)" || { bad "не удалось снять снимок до запуска"; return 0; }
    chmod 300 "$APPS" || { bad "стенд: не удалось снять право чтения"; return 0; }
    run_inst
    chmod 700 "$APPS" || bad "стенд: не удалось вернуть права"
    [ "$IRC" -eq 1 ] || bad "код возврата ${IRC} вместо 1"
    has_text "$W/err" "не удалось прочитать каталог" || bad "в stderr нет сообщения о нечитаемом каталоге"
    assert_app "$APPS/Raskladka.app" "$BASE_VER" "$BASE_REL" "прежняя программа"
    assert_no_leftovers
    after="$(snap)" || { bad "не удалось снять снимок после запуска"; return 0; }
    [ "$before" = "$after" ] || bad "каталог установки изменился"
}

# На месте программы — ссылка на остаток previous: совет удалить previous уничтожил бы единственную копию.
t_left_previous_app_is_symlink() {
    world_reset
    cp -Rp "$CACHE/base-sleep/Raskladka.app" "$APPS/Raskladka.app.previous" || bad "стенд: не скопировалась программа"
    ln -s "Raskladka.app.previous" "$APPS/Raskladka.app" || bad "стенд: не создалась ссылка"
    ALLOW_LEFT=1
    publish
    expect_fail
    if has_text "$W/err" "rm -rf \"$APPS/Raskladka.app.previous\""; then
        bad "в stderr предложено удалить previous, хотя программа — ссылка на него"
    fi
    has_text "$W/err" "Ничего не удаляйте" || bad "в stderr нет предупреждения ничего не удалять"
    [ -d "$APPS/Raskladka.app.previous" ] || bad "previous исчез"
    [ -L "$APPS/Raskladka.app" ] || bad "ссылка исчезла"
}

# Том не различает регистр букв: программа под именем raskladka.app лежит на том же месте, что и
# Raskladka.app. Установщик не должен счесть место свободным и переместить новую программу внутрь неё.
t_case_different_name() {
    local before after
    world_base
    mv "$APPS/Raskladka.app" "$APPS/raskladka.app.tmp" && mv "$APPS/raskladka.app.tmp" "$APPS/raskladka.app" \
        || { bad "стенд: не удалось переименовать программу"; return 0; }
    if [ ! -e "$APPS/Raskladka.app" ]; then
        SKIPMSG="том различает регистр букв: случай неприменим"
        return 0
    fi
    KIND=""
    publish
    before="$(snap)" || { bad "не удалось снять снимок до запуска"; return 0; }
    run_inst
    [ "$IRC" -eq 1 ] || bad "код возврата ${IRC} вместо 1"
    has_text "$W/err" "только регистром букв" || bad "в stderr нет сообщения про регистр: $(head -c 200 "$W/err" | tr '\n' ' ')"
    assert_no_leftovers
    after="$(snap)" || { bad "не удалось снять снимок после запуска"; return 0; }
    [ "$before" = "$after" ] || bad "каталог установки изменился"
    [ "$(ls -A "$APPS")" = "raskladka.app" ] || bad "в каталоге установки не только raskladka.app: $(ls -A "$APPS" | tr '\n' ' ')"
}

# На месте программы ссылка на копию в «сломанном» остатке: совет удалить остаток уничтожил бы единственную копию.
t_left_broken_app_is_symlink() {
    local b="$APPS/Raskladka.app.broken.20260101-000000"
    world_reset
    cp -Rp "$CACHE/base-sleep/Raskladka.app" "$b" || bad "стенд: не скопировалась программа"
    ln -s "Raskladka.app.broken.20260101-000000" "$APPS/Raskladka.app" || bad "стенд: не создалась ссылка"
    ALLOW_LEFT=1
    publish
    expect_fail
    if has_text "$W/err" "rm -rf"; then
        bad "в stderr предложено удаление, хотя программа — ссылка на остаток"
    fi
    has_text "$W/err" "Ничего не удаляйте" || bad "в stderr нет предупреждения ничего не удалять"
    [ -d "$b" ] || bad "остаток исчез"
}

t_rec_workdir() {
    local d="$APPS/.raskladka-install.abcdef"
    world_base
    mkdir -p "$d/unpacked" || bad "стенд: не создался каталог"
    echo x > "$d/unpacked/file"
    ALLOW_LEFT=1
    publish
    expect_fail
    has_text "$W/err" "rm -rf \"${d}\"" || bad "в stderr нет команды rm -rf с верным путём"
    [ -f "$d/unpacked/file" ] || bad "чужой рабочий каталог тронут"
    rm -rf "$d"
}

# --- блокировка ----------------------------------------------------------------------------------------------------------------------------------

lock_refused() {  # lock_refused <ожидаемое содержимое pid | NONE>: отказ, замок не тронут, в stderr команда rm -rf
    local want="$1" content
    expect_fail 1.1.0
    has_text "$W/err" "rm -rf \"$STATE/install.lock\"" || bad "в stderr нет команды rm -rf с путём замка"
    if [ ! -d "$STATE/install.lock" ]; then
        bad "замок убран"
        return 0
    fi
    if [ "$want" = "NONE" ]; then
        [ -z "$(ls -A "$STATE/install.lock")" ] || bad "в замке без pid что-то появилось"
    else
        content="$(cat "$STATE/install.lock/pid")" || { bad "не читается pid в замке"; return 0; }
        [ "$content" = "$want" ] || bad "содержимое замка изменено"
    fi
}

t_lock_live() {
    local lp
    world_base
    sleep 300 < /dev/null > /dev/null 2>&1 &
    lp=$!
    track "$lp"
    mkdir -p "$STATE/install.lock"
    printf '%s\n' "$lp" > "$STATE/install.lock/pid"
    EXPECT_LOCK=1
    publish
    lock_refused "$lp"
    kill_pid "$lp"
}

t_lock_dead() {
    local dp
    world_base
    ( : ) &
    dp=$!
    { wait "$dp"; } 2>/dev/null
    mkdir -p "$STATE/install.lock"
    printf '%s\n' "$dp" > "$STATE/install.lock/pid"
    EXPECT_LOCK=1
    publish
    lock_refused "$dp"
}

t_lock_nopid() {
    world_base
    mkdir -p "$STATE/install.lock"
    EXPECT_LOCK=1
    publish
    lock_refused NONE
}

# Замок создать нельзя по другой причине (нет прав на каталог состояния): отказ с другим сообщением, без совета про rm -rf.
t_lock_no_permission() {
    world_base
    mkdir -p "$STATE"
    chmod 555 "$STATE"
    publish
    expect_fail 1.1.0
    chmod 700 "$STATE"
    has_text "$W/err" 'не удалось создать замок' || bad "в stderr нет сообщения «не удалось создать замок»"
    if has_text "$W/err" 'rm -rf'; then
        bad "в stderr совет убрать замок, которого нет"
    fi
}

# --- программа должна быть закрыта -------------------------------------------------------------------------------------------------------------

t_running_installed() {
    local p
    world_base
    start_prog "$APPS/Raskladka.app/Contents/MacOS/raskladka"
    p="$SP_PID"
    publish
    expect_fail 1.1.0
    sleep 0.5
    has_text "$W/err" 'программа запущена' || bad "в сообщении нет «программа запущена»"
    has_text "$W/err" "$p" || bad "в сообщении нет номера процесса ${p}"
    proc_alive "$p" || bad "процесс программы завершён"
    [ ! -e "$MARK" ] || bad "процесс получил сигнал (есть файл-метка)"
    kill_pid "$p"
}

t_running_other_dir() {
    local p
    world_base
    cp "$APPS/Raskladka.app/Contents/MacOS/raskladka" "$OTHER/raskladka"
    codesign --force --sign - "$OTHER/raskladka" >/dev/null 2>&1
    start_prog "$OTHER/raskladka"
    p="$SP_PID"
    publish
    expect_fail 1.1.0
    sleep 0.5
    has_text "$W/err" 'программа запущена' || bad "в сообщении нет «программа запущена»"
    proc_alive "$p" || bad "чужой процесс с тем же именем завершён"
    [ ! -e "$MARK" ] || bad "процесс получил сигнал (есть файл-метка)"
    kill_pid "$p"
}

# Копия тестового установщика, в которой одна функция заменена. В самом установщике подмены нет (PATH там задан
# жёстко и лазеек для тестов не добавлено): стенд проверяет логику отказа на уровне функции.
strip_fn() {  # strip_fn <функция> <файл>: файл без этой функции
    awk -v fn="$1" '$0 ~ "^" fn "\\(\\) \\{" {s=1} !s{print} s && /^}$/{s=0}' "$2"
}

extract_fn() {  # extract_fn <функция> <файл>: только эта функция
    awk -v fn="$1" '$0 ~ "^" fn "\\(\\) \\{" {s=1} s{print} s && /^}$/{s=0}' "$2"
}

orig_body() {  # orig_body <функция> <файл>: тело функции без первой и последней строки
    awk -v fn="$1" '$0 ~ "^" fn "\\(\\) \\{" {s=1; next} s && /^}$/ {s=0} s{print}' "$2"
}

make_replaced_installer() {  # make_replaced_installer <функция> <комментарий> <файл с телом> <образец> <куда>
    awk -v fn="$1" -v cm="$2" -v body="$3" '
        $0 ~ "^" fn "\\(\\) \\{" {
            print fn "() {  # " cm
            while ((getline l < body) > 0) print l
            close(body)
            print "}"
            s = 1
            next
        }
        s { if ($0 == "}") s = 0; next }
        { print }
    ' "$4" > "$5"
}

# Проверяет, что копия отличается от экземпляра стенда ровно одной функцией и что в ней именно заданная подмена.
check_replaced_copy() {  # check_replaced_copy <функция> <комментарий> <копия> <файл с телом>
    local fn="$1" cm="$2" copy="$3" body="$4" n
    n="$(grep -c "^${fn}() {" "$INST")"
    [ "$n" = "1" ] || bad "в установщике функций ${fn} ${n} вместо 1"
    strip_fn "$fn" "$INST" > "$W/cmp-a" || bad "стенд: не получился файл без функции (экземпляр)"
    strip_fn "$fn" "$copy" > "$W/cmp-b" || bad "стенд: не получился файл без функции (копия)"
    cmp -s "$W/cmp-a" "$W/cmp-b" || bad "копия отличается от экземпляра стенда не только функцией ${fn}"
    { printf '%s\n' "${fn}() {  # ${cm}"; cat "$body"; printf '%s\n' "}"; } > "$W/cmp-a" || bad "стенд: не собралась ожидаемая функция"
    extract_fn "$fn" "$copy" > "$W/cmp-b" || bad "стенд: не извлеклась функция из копии"
    cmp -s "$W/cmp-a" "$W/cmp-b" || bad "в копии функция ${fn} не такая, как задумано"
}

# Поиск процессов отвечает так, что определить состояние нельзя: отказ, установка не начата.
t_procs_unknown() {  # t_procs_unknown <имя> <строки тела функции find_procs…>
    local nm="$1" cm="заменена стендом" copy body
    shift
    world_base
    publish
    copy="$W/install-test-${nm}.sh"
    body="$W/body.${nm}"
    printf '%s\n' "$@" > "$body"
    make_replaced_installer find_procs "$cm" "$body" "$INST" "$copy"
    check_replaced_copy find_procs "$cm" "$copy" "$body"
    CUR_INST="$copy"
    expect_fail 1.1.0
    CUR_INST=""
    has_text "$W/err" 'не удалось определить, запущена ли программа' \
        || bad "в сообщении нет «не удалось определить, запущена ли программа»: $(head -c 200 "$W/err" | tr '\n' ' ')"
    if has_text "$W/err" 'программа запущена'; then
        bad "установщик утверждает, что программа запущена"
    fi
}

# Программу запустили между первой и второй проверкой: первый вызов поиска отвечает «нет», второй — «есть».
t_procs_between_checks() {
    local cm="заменена стендом: первый вызов — нет, второй — есть" copy="$W/install-test-between.sh" body="$W/body.between" n
    world_base
    publish
    rm -f "$W/counter"
    cat > "$body" <<BODY
    local n=0
    if [ -f "$W/counter" ]; then
        n="\$(cat "$W/counter")"
    fi
    n=\$((n + 1))
    echo "\$n" > "$W/counter"
    if [ "\$n" -ge 2 ]; then
        echo 4242
        return 0
    fi
    return 1
BODY
    make_replaced_installer find_procs "$cm" "$body" "$INST" "$copy"
    check_replaced_copy find_procs "$cm" "$copy" "$body"
    CUR_INST="$copy"
    expect_fail 1.1.0
    CUR_INST=""
    has_text "$W/err" 'программа запущена (процессы: 4242)' || bad "в сообщении нет «программа запущена (процессы: 4242)»: $(head -c 200 "$W/err" | tr '\n' ' ')"
    n="$(cat "$W/counter")" || { bad "стенд: нет счётчика вызовов"; return 0; }
    [ "$n" = "2" ] || bad "поиск процессов вызван ${n} раз вместо 2"
}

# --- установленная программа изменилась за время работы ----------------------------------------------------------------------------------------

# Копия, в которой функция загрузки архива после успешной загрузки подменяет каталог установленной программы.
make_fetch_mutation() {  # make_fetch_mutation <имя> <строки мутации…>: путь копии — в MUT_COPY, комментарий — в MUT_CM, тело — в MUT_BODY
    local nm="$1"
    shift
    MUT_CM="заменена стендом: после загрузки меняет установленную программу"
    MUT_COPY="$W/install-test-${nm}.sh"
    MUT_BODY="$W/body.${nm}"
    { orig_body fetch_archive "$INST"; printf '%s\n' "$@"; } > "$MUT_BODY" || bad "стенд: не собралось тело функции"
    make_replaced_installer fetch_archive "$MUT_CM" "$MUT_BODY" "$INST" "$MUT_COPY"
    check_replaced_copy fetch_archive "$MUT_CM" "$MUT_COPY" "$MUT_BODY"
}

MUT_COPY=""
MUT_CM=""
MUT_BODY=""

# Обновление: каталог пересоздан (содержимое то же, inode другой) — отказ, новая программа не поставлена.
t_changed_update() {
    local i0 i1
    world_base
    publish
    make_fetch_mutation changed-update \
        '    { cp -Rp "$APP" "$APP.stend-copy" && rm -rf "$APP" && mv "$APP.stend-copy" "$APP"; } || exit 97'
    i0="$(stat -f %i "$APPS/Raskladka.app")"
    SNAP_LOOSE=1
    CUR_INST="$MUT_COPY"
    expect_fail 1.1.0
    CUR_INST=""
    i1="$(stat -f %i "$APPS/Raskladka.app")"
    [ "$i0" != "$i1" ] || bad "стенд: подмена каталога не произошла (inode прежний)"
    has_text "$W/err" 'изменилась' || bad "в сообщении нет «изменилась»: $(head -c 200 "$W/err" | tr '\n' ' ')"
}

# Первая установка: пока шла проверка, на месте установки появился каталог — отказ, появившийся каталог не тронут.
# Каталог на месте установки появляется уже после последней проверки состояния, перед самой заменой
# (второй вызов поиска процессов стоит между ними): замена обязана отказаться, а не переместить
# программу внутрь появившегося каталога.
t_dir_appears_before_replace() {
    local cm="заменена стендом: на втором вызове на месте установки появляется каталог" copy="$W/install-test-appear.sh" body="$W/body.appear"
    world_reset
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    publish
    rm -f "$W/counter"
    cat > "$body" <<BODY
    local n=0
    if [ -f "$W/counter" ]; then
        n="\$(cat "$W/counter")"
    fi
    n=\$((n + 1))
    echo "\$n" > "$W/counter"
    if [ "\$n" -ge 2 ]; then
        mkdir "$APPS/Raskladka.app" || exit 97
        echo mine > "$APPS/Raskladka.app/user-file" || exit 97
    fi
    return 1
BODY
    make_replaced_installer find_procs "$cm" "$body" "$INST" "$copy"
    check_replaced_copy find_procs "$cm" "$copy" "$body"
    CUR_INST="$copy"
    run_inst
    CUR_INST=""
    [ "$IRC" -eq 1 ] || bad "код возврата ${IRC} вместо 1"
    has_text "$W/err" 'появилась программа' || bad "в сообщении нет «появилась программа»: $(head -c 200 "$W/err" | tr '\n' ' ')"
    if [ "$(ls -A "$APPS/Raskladka.app" 2>/dev/null)" != "user-file" ]; then
        bad "появившийся каталог тронут или исчез"
    elif [ "$(cat "$APPS/Raskladka.app/user-file")" != "mine" ]; then
        bad "содержимое появившегося каталога изменено"
    fi
    assert_no_leftovers
}

t_changed_first_install() {
    world_reset
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    publish
    make_fetch_mutation changed-first \
        '    mkdir "$APP" || exit 97' \
        '    echo mine > "$APP/user-file" || exit 97'
    CUR_INST="$MUT_COPY"
    run_inst
    CUR_INST=""
    [ "$IRC" -eq 1 ] || bad "код возврата ${IRC} вместо 1"
    [ -s "$W/err" ] || bad "stderr пуст"
    has_text "$W/err" 'изменилась' || bad "в сообщении нет «изменилась»: $(head -c 200 "$W/err" | tr '\n' ' ')"
    if [ "$(ls -A "$APPS/Raskladka.app" 2>/dev/null)" != "user-file" ]; then
        bad "появившийся каталог тронут или исчез"
    elif [ "$(cat "$APPS/Raskladka.app/user-file")" != "mine" ]; then
        bad "содержимое появившегося каталога изменено"
    fi
    assert_no_leftovers
}

# --- запуск после установки ----------------------------------------------------------------------------------------------------------------------

# После установки (LAUNCH=1) программа запускается через open — при первой установке и при обновлении.
launch_check() {  # launch_check <версия> <выпуск>: ждёт процесс из каталога установки и завершает его
    local ps="" n=0 p
    while [ "$n" -lt 100 ]; do
        procs_in_apps || return 0
        ps="$PIA_LIST"
        [ -n "$ps" ] && break
        n=$((n + 1))
        sleep 0.1
    done
    if [ -n "$ps" ]; then
        for p in $ps; do
            track "$p"
            kill_pid "$p"
        done
        expect_installed "$1" "$2"
        return 0
    fi
    if has_text "$W/err" 'не удалось запустить' || has_text "$W/out" 'не удалось запустить'; then
        SKIPMSG="open в этом сеансе не работает: $(cat "$W/err" "$W/out" | grep -F 'не удалось запустить' | head -1)"
    else
        bad "установщик сообщил об успехе, но процесса из каталога установки нет"
    fi
}

t_launch_first() {
    world_reset
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    publish
    run_inst_with "$INST_L"
    if [ "$IRC" -ne 0 ]; then
        bad "код возврата ${IRC} вместо 0: $(head -c 300 "$W/err" | tr '\n' ' ')"
        return 0
    fi
    launch_check "$BASE_VER" "$BASE_REL"
}

t_launch_update() {
    world_base
    publish
    run_inst_with "$INST_L" 1.1.0
    if [ "$IRC" -ne 0 ]; then
        bad "код возврата ${IRC} вместо 0: $(head -c 300 "$W/err" | tr '\n' ' ')"
        return 0
    fi
    launch_check "1.1.0" "11"
}

# --- самообновление ---------------------------------------------------------------------------------------------------------------------------------

t_self_update() {
    local v1="$W/inst-v1.sh" v2="$W/inst-v2.sh"
    world_reset
    cp "$INST" "$v1"
    cp "$INST" "$v2"
    printf '\n# вторая версия установщика\n' >> "$v2"
    R_VER="$BASE_VER"
    R_REL="$BASE_REL"
    R_INSTALLER="$v1"
    publish
    expect_ok
    expect_installed "$BASE_VER" "$BASE_REL"
    cmp -s "$v1" "$APPS/Raskladka.app/Contents/Resources/install.sh" || bad "вложенный установщик первой версии не на месте"
    rel_defaults
    R_INSTALLER="$v2"
    publish
    run_inst_with "$APPS/Raskladka.app/Contents/Resources/install.sh"
    if [ "$IRC" -ne 0 ]; then
        bad "код возврата ${IRC} вместо 0: $(head -c 300 "$W/err" | tr '\n' ' ')"
    fi
    assert_no_leftovers
    expect_installed "1.1.0" "11"
    cmp -s "$v2" "$APPS/Raskladka.app/Contents/Resources/install.sh" || bad "вложенный установщик новой версии не на месте"
}

# --- связки ключей ---------------------------------------------------------------------------------------------------------------------------------------

t_keychain_list_restored() {
    local now def
    now="$(security list-keychains -d user)" || { bad "не удалось прочитать список поиска связок"; return 0; }
    if [ "$now" != "$KC_ORIG_RAW" ]; then
        bad "список поиска связок изменился: было [$(printf '%s' "$KC_ORIG_RAW" | tr '\n' ' ')], стало [$(printf '%s' "$now" | tr '\n' ' ')]"
    fi
    def="$(security default-keychain -d user)" || { bad "не удалось прочитать связку по умолчанию"; return 0; }
    if [ "$def" != "$KC_DEF_ORIG" ]; then
        bad "связка по умолчанию изменилась"
    fi
}

# =====================================================================================================================================
# Запуск
# =====================================================================================================================================

main() {
    setup

    INST="$W/install-test.sh"
    INST_L="$W/install-test-launch.sh"
    INST_EMPTY="$W/install-test-emptycert.sh"
    if [ "$(grep -c '^# >>> ПАРАМЕТРЫ$' "$TARGET")" != "1" ] || [ "$(grep -c '^# <<< ПАРАМЕТРЫ$' "$TARGET")" != "1" ]; then
        # Без одного блока тестовый экземпляр не собрать: сообщаем и проверяем только блок.
        check block_params t_block_params
        echo "Провалено: 1 из ${NTOT}"
        exit 1
    fi
    make_installer "$INST" 0
    make_installer "$INST_L" 1
    make_installer "$INST_EMPTY" 0 NONE
    world_reset

    # Выпускной файл.
    check release_block_params t_block_params
    check release_no_env_params t_no_env_params
    check release_no_eval t_forbidden '(^|[^A-Za-z0-9_])eval([^A-Za-z0-9_]|$)'
    check release_no_source t_forbidden '(^|[^A-Za-z0-9_])source[[:space:]]'
    check release_no_dot_exec t_forbidden '(^|[;&|({[:space:]])\.[[:space:]]+[^[:space:]]' nocomments
    check release_no_xattr t_forbidden 'xattr'
    check release_no_sudo t_forbidden 'sudo'
    check release_no_spctl t_forbidden 'spctl'
    check release_no_lsregister t_forbidden 'lsregister'
    check release_no_kill t_forbidden '(^|[^A-Za-z0-9_])kill([^A-Za-z0-9_]|$)'
    check release_no_lsof t_forbidden '(^|[^A-Za-z0-9_])lsof([^A-Za-z0-9_]|$)'
    check release_no_ps t_forbidden '(^|[^A-Za-z0-9_])ps[[:space:]]'
    check cli_no_args_empty_cert t_cli 1
    check cli_help t_cli 0 --help
    check cli_bogus_option t_cli 2 --bogus
    check cli_two_numbers t_cli 2 1.2
    check test_instance_identical_outside_block t_installer_identical

    # Подпись описания.
    check sig_good_first_install t_first_install
    if [ ! -d "$CACHE/base-sleep/Raskladka.app" ]; then
        echo "Базовая установка не получилась: остальные проверки невозможны"
        echo "Провалено: ${NFAIL} из ${NTOT}"
        exit 1
    fi

    check sig_manifest_one_byte_changed t_sig_variant own post_manifest_flip
    check sig_signature_one_byte_changed t_sig_variant flip
    check sig_foreign_key t_sig_variant foreign
    check sig_383_bytes t_sig_variant short
    check sig_385_bytes t_sig_variant long
    check sig_empty_file t_sig_variant empty

    # Формат описания (описание каждый раз подписано своим ключом).
    check fmt_11_lines t_fmt mm_extra_line
    check fmt_9_lines t_fmt mm_nine_lines
    check fmt_duplicate_key t_fmt mm_dup_key
    check fmt_lines_swapped t_fmt mm_swap
    check fmt_crlf t_fmt mm_crlf
    check fmt_no_final_lf t_fmt mm_no_final_lf
    check fmt_trailing_space t_fmt mm_trailing_space
    check fmt_leading_space t_fmt mm_leading_space
    check fmt_spaces_around_equals t_fmt mm_spaces_eq
    check fmt_other_header t_fmt mm_header
    check fmt_foreign_bundle_id t_fmt mm_bundle
    check fmt_version_leading_zero t_fmt mm_ver_zero
    check fmt_version_two_numbers t_fmt mm_ver_two
    check fmt_version_out_of_range t_fmt mm_ver_big
    check fmt_release_0 t_fmt mm_rel_0
    check fmt_release_01 t_fmt mm_rel_01
    check fmt_release_1000000 t_fmt mm_rel_big
    check fmt_release_minus1 t_fmt mm_rel_neg
    check fmt_archive_with_path t_fmt mm_arch_path
    check fmt_archive_other_name t_fmt mm_arch_other
    check fmt_size_0 t_fmt mm_size_0
    check fmt_size_over_50mb t_fmt mm_size_big
    check fmt_sha256_63 t_fmt mm_sha_63
    check fmt_sha256_uppercase t_fmt mm_sha_upper
    check fmt_arch_x86_64 t_fmt mm_arch_x86
    check fmt_min_macos_999 t_fmt mm_minmac_999
    check fmt_min_macos_one_number t_fmt mm_minmac_14
    check fmt_commit_39 t_fmt mm_commit_39
    check fmt_nul_byte t_fmt mm_nul
    check fmt_over_1024_bytes t_fmt mm_over_1024
    check fmt_boundaries_accepted t_fmt_boundaries_ok

    # Версии.
    check ver_update_higher t_update_higher
    check ver_same_release_unchanged t_same_release
    check ver_same_release_force t_same_release_force
    check ver_lower_release t_lower_release
    check ver_lower_release_force t_lower_release --force
    check ver_equal_release_other_version t_equal_other_version
    check ver_tag_not_equal_manifest_version t_tag_mismatch
    check ver_missing_version t_missing_version
    check ver_latest_tag_v1_0 t_bad_latest '{"tag_name":"v1.0"}'
    check ver_latest_tag_no_v t_bad_latest '{"tag_name":"1.0.0"}'
    check ver_latest_tag_injection t_bad_latest '{"tag_name":"v1.0.0; rm -rf ~"}'
    check ver_latest_no_tag_name t_bad_latest '{"name":"Raskladka 1.1.0"}'

    # Архив.
    check arc_size_mismatch t_archive manfn mm_size_plus1
    check arc_sha256_mismatch_same_size t_archive zippost post_zip_flip
    check arc_extra_file_in_root t_archive zipfn zip_extra_root
    check arc_other_dir_in_root t_archive zipfn zip_other_dir
    check arc_symlink_inside t_archive presign pre_symlink
    check arc_not_a_zip t_archive zipfn zip_not_zip

    # Программа из архива.
    check app_foreign_key t_prog key foreign
    check app_unsigned t_prog key none
    check app_foreign_identifier t_prog id io.github.other.app
    check app_bundle_version_mismatch t_prog cfbv 99
    check app_short_version_mismatch t_prog cfsv 1.1.9
    check app_script_changed_after_signing t_prog postsign post_script
    check app_executable_changed_after_signing t_prog postsign post_exe

    # Что стоит на месте установки.
    check installed_foreign_identifier t_installed_foreign_id
    check installed_ours_foreign_key t_installed_foreign_key
    check installed_dir_without_plist t_installed_no_plist
    check installed_regular_file t_installed_regular_file
    check installed_symlink_to_good_app t_installed_symlink

    # Остаток прерванной замены: отказ без изменений.
    check left_previous_only_refuses t_left_previous_only
    check left_previous_and_good_app_refuses t_left_previous_and_good
    check left_broken_refuses t_left_broken
    check left_run_from_previous_path_refuses t_left_run_from_previous
    check left_stale_workdir_refuses t_rec_workdir
    check left_previous_app_is_symlink_refuses t_left_previous_app_is_symlink
    check left_broken_app_is_symlink_refuses t_left_broken_app_is_symlink
    check installed_name_differs_by_case_refuses t_case_different_name
    check apps_dir_unreadable_refuses t_apps_dir_unreadable

    # Блокировка.
    check lock_live_pid_refuses t_lock_live
    check lock_dead_pid_refuses t_lock_dead
    check lock_without_pid_file_refuses t_lock_nopid
    check lock_no_permission_other_message t_lock_no_permission

    # Программа должна быть закрыта.
    check running_installed_refuses t_running_installed
    check running_same_name_other_dir_refuses t_running_other_dir
    check running_search_refused t_procs_unknown refused '    return 2'
    check running_search_code0_empty_output t_procs_unknown code0empty '    return 0'
    check running_search_code0_garbage_output t_procs_unknown garbage '    echo abc' '    return 0'
    check running_search_code0_partly_garbage t_procs_unknown partly '    echo 123' '    echo 12a' '    return 0'
    check running_search_code1_with_output t_procs_unknown code1out '    echo 123' '    return 1'
    check running_started_between_checks_refuses t_procs_between_checks

    # Установленная программа изменилась за время работы.
    check changed_installed_app_recreated_refuses t_changed_update
    check changed_dir_appeared_on_first_install_refuses t_changed_first_install
    check dir_appears_right_before_replace_refuses t_dir_appears_before_replace

    # Запуск и самообновление.
    check launch_after_first_install t_launch_first
    check launch_after_update t_launch_update
    check self_update_from_installed_app t_self_update

    # Список связок ключей.
    check keychain_list_restored t_keychain_list_restored

    echo
    if [ "$NFAIL" -gt 0 ]; then
        echo "Провалено: ${NFAIL} из ${NTOT}"
        if [ "$NSKIP" -gt 0 ]; then
            echo "Пропущено: ${NSKIP}"
        fi
    elif [ "$NSKIP" -gt 0 ]; then
        echo "Пройдено: $((NTOT - NSKIP)), пропущено: ${NSKIP}"
    else
        echo "Все проверки пройдены: ${NTOT}"
    fi
    if [ "$NSKIP" -gt 0 ]; then
        echo "Пропущенные проверки (пропуск пройденным не считается):"
        printf '%s' "$SKIPPED_LIST"
    fi
    if [ "$NFAIL" -gt 0 ]; then
        exit 1
    fi
    if [ "$NSKIP" -gt 0 ] && [ "$STRICT" -eq 1 ]; then
        echo "С ключом --strict пропуск считается провалом."
        exit 1
    fi
    exit 0
}

main
