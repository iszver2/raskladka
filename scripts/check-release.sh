#!/bin/bash
# Проверяет готовые файлы выпуска так, как это может сделать посторонний: закрытый ключ не нужен.
#   scripts/check-release.sh <каталог с четырьмя файлами> <версия> [<build/Raskladka.app>]
# Третий аргумент — неподписанная сборка, из которой сделан выпуск (эталон): если он задан, распакованная
# программа сверяется с ним (список файлов и содержимое, кроме исполняемого файла и данных подписи).
# Запускается на Маке (zipinfo, ditto, codesign, lipo). Каждая проверка печатает «OK   имя» или
# «FAIL имя: причина»; в конце итог. Этапы зависимы: после провала следующие не выполняются и
# печатаются как «SKIP имя: не выполнялась из-за провала <имя>». Неожиданный ненулевой код функции
# этапа — тоже провал. Сбой любой команды-источника данных внутри этапа (find, zipinfo, lipo, shasum, ls, xattr,
# openssl и т. д.) — провал этапа с текстом «не удалось выполнить …»: пустой вывод при ненулевом коде не
# означает «нарушений нет». Для grep код 1 — «нет совпадений», 2 и выше — ошибка; данные сначала получаются
# с проверкой кода, потом обрабатываются (не в конвейере, где последний участник всегда успешен).
# Код: 0 — всё прошло, 1 — есть провалы, 2 — неверные аргументы.
# Спецификация: docs/12-release-protocol.md («Архив», «Как делается выпуск», п. 4). Только bash 3.2.
# Этапы по порядку: files (состав файлов); manifest_signature (подпись описания); archive_contract
#   (контракт архива по zip, без распаковки); archive_extracted (распаковка: атрибуты, ACL, ссылки,
#   архитектура, подпись программы, сверка с эталоном); binary (проверка запуском готового файла и
#   путей сборочной машины); install_as_user (пробная установка настоящим установщиком в тестовый каталог).
set -u
export LC_ALL=C
umask 077

BUNDLE_ID="io.github.iszver2.raskladka"
HEADER="Raskladka release manifest v1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)" || { echo "Ошибка: не удалось определить корень дерева" >&2; exit 2; }

if [ $# -ne 2 ] && [ $# -ne 3 ]; then
    echo "Использование: scripts/check-release.sh <каталог с файлами выпуска> <версия> [<build/Raskladka.app>]" >&2
    exit 2
fi
RE_NUM='(0|[1-9][0-9]{0,3})'
if ! [[ "$2" =~ ^${RE_NUM}\.${RE_NUM}\.${RE_NUM}$ ]]; then
    echo "Ошибка: версия должна быть вида X.Y.Z: $2" >&2
    exit 2
fi
if [ ! -d "$1" ]; then
    echo "Ошибка: нет каталога $1" >&2
    exit 2
fi
DIR="$(cd "$1" && pwd -P)" || { echo "Ошибка: не удалось определить настоящий путь каталога $1" >&2; exit 2; }
VER="$2"
REF=""
if [ $# -eq 3 ]; then
    if [ ! -d "$3" ] || [ -L "$3" ]; then
        echo "Ошибка: нет каталога эталонной сборки $3" >&2
        exit 2
    fi
    REF="$(cd "$3" && pwd -P)" || { echo "Ошибка: не удалось определить настоящий путь эталонной сборки $3" >&2; exit 2; }
    if [ -z "$REF" ]; then
        echo "Ошибка: путь эталонной сборки $3 получился пустым" >&2
        exit 2
    fi
fi
if [ "$(uname -s)" != "Darwin" ]; then
    echo "Проверка рассчитана на macOS" >&2
    exit 2
fi

ZIP="$DIR/Raskladka-${VER}.zip"
MANI="$DIR/Raskladka-${VER}.manifest"
SIG="$DIR/Raskladka-${VER}.manifest.sig"
INST="$DIR/install.sh"

T=""
NTOT=0
NFAIL=0
NSKIP=0
FAILMSG=""
BROKEN=""

cleanup() {
    local rc=$?
    if [ -n "$T" ] && [ -d "$T" ]; then
        rm -rf "$T"
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

T="$(mktemp -d "${TMPDIR:-/tmp}/raskladka-check.XXXXXX")" || { echo "не создался временный каталог" >&2; exit 2; }
chmod 700 "$T"

bad() {
    if [ -n "$FAILMSG" ]; then
        FAILMSG="${FAILMSG}; $1"
    else
        FAILMSG="$1"
    fi
}

first_line() {  # first_line <файл>: первая строка файла (для сообщений)
    head -n 1 "$1" 2>/dev/null || true
}

# grep_file <файл вывода> <файл ошибок> <аргументы grep…>: grep с выводом в файлы. Файлы открываются отдельно
# (сбой открытия не должен выглядеть как «нет совпадений»). Код: 0 — совпадения есть, 1 — нет, 2 — сбой
# открытия файлов или ошибка grep.
grep_file() {
    local out="$1" err="$2" rc=0
    shift 2
    { exec 8> "$out"; } 2>/dev/null || return 2
    { exec 9> "$err"; } 2>/dev/null || { exec 8>&-; return 2; }
    LC_ALL=C grep "$@" >&8 2>&9 || rc=$?
    exec 8>&- 9>&-
    case "$rc" in
        0|1) return "$rc" ;;
        *) return 2 ;;
    esac
}

check() {  # check <имя> <функция> [аргументы…]
    local name="$1"
    shift
    local rc=0
    FAILMSG=""
    NTOT=$((NTOT + 1))
    if [ -n "$BROKEN" ]; then
        echo "SKIP ${name}: не выполнялась из-за провала ${BROKEN}"
        NSKIP=$((NSKIP + 1))
        return 0
    fi
    "$@" || rc=$?
    if [ "$rc" -ne 0 ]; then
        bad "функция проверки завершилась с кодом ${rc}"
    fi
    if [ -n "$FAILMSG" ]; then
        echo "FAIL ${name}: ${FAILMSG}"
        NFAIL=$((NFAIL + 1))
        BROKEN="$name"
    else
        echo "OK   ${name}"
    fi
}

# Значение CERT_PEM из блока параметров установщика (текстом, без исполнения).
extract_cert() {
    awk '
        /^# >>> ПАРАМЕТРЫ$/ { b = 1; next }
        /^# <<< ПАРАМЕТРЫ$/ { b = 0 }
        b && /^CERT_PEM=/ {
            n++
            if (n > 1) exit
            line = $0
            sub(/^CERT_PEM=\047/, "", line)
            f = 1
            if (line ~ /\047$/) { sub(/\047$/, "", line); print line; f = 0; closed = 1; next }
            print line
            next
        }
        f {
            if ($0 ~ /\047$/) { line = $0; sub(/\047$/, "", line); print line; f = 0; closed = 1 }
            else print
        }
        END { if (n != 1 || !closed) exit 3 }
    ' "$1"
}

CERT=""        # PEM из install.sh выпуска
CERT_SHA1=""
REQ=""

# --- 1. файлы ---------------------------------------------------------------------------------

c_files() {
    local f sha_out
    for f in "$ZIP" "$MANI" "$SIG" "$INST"; do
        if [ ! -f "$f" ] || [ -L "$f" ]; then
            bad "нет обычного файла $(basename "$f")"
        fi
    done
    [ -z "$FAILMSG" ] || return 0
    if ! cmp -s "$INST" "$ROOT/scripts/install.sh"; then
        bad "install.sh выпуска отличается от scripts/install.sh рабочего дерева"
    fi
    if ! CERT="$(extract_cert "$INST")" || [ -z "$CERT" ]; then
        CERT=""
        bad "CERT_PEM в install.sh пуст или не разбирается"
        return 0
    fi
    if ! printf '%s\n' "$CERT" > "$T/cert.pem"; then
        CERT=""
        bad "не удалось записать сертификат из install.sh во временный файл"
        return 0
    fi
    if ! openssl x509 -in "$T/cert.pem" -noout >/dev/null 2>&1; then
        CERT=""
        bad "CERT_PEM в install.sh не сертификат"
        return 0
    fi
    if ! openssl x509 -in "$T/cert.pem" -outform DER -out "$T/cert.der" 2>"$T/cert.err"; then
        CERT=""
        bad "не удалось выполнить openssl x509 -outform DER: $(first_line "$T/cert.err")"
        return 0
    fi
    if ! sha_out="$(shasum -a 1 "$T/cert.der" 2>"$T/cert.err")"; then
        CERT=""
        bad "не удалось выполнить shasum -a 1: $(first_line "$T/cert.err")"
        return 0
    fi
    CERT_SHA1="${sha_out%% *}"
    if ! [[ "$CERT_SHA1" =~ ^[0-9a-f]{40}$ ]]; then
        CERT=""
        CERT_SHA1=""
        bad "shasum -a 1 вернул непонятный ответ: «${sha_out}»"
        return 0
    fi
    REQ="identifier \"${BUNDLE_ID}\" and certificate leaf = H\"${CERT_SHA1}\""
    return 0
}

# --- 2. подпись описания и вид описания ----------------------------------------------------------

c_signature() {
    local sz lines last first line want_size want_sha have_size have_sha
    if [ -z "$CERT" ]; then
        bad "нет сертификата из install.sh"
        return 0
    fi
    if ! sz="$(stat -f %z "$SIG" 2>"$T/stat.err")"; then
        bad "не удалось выполнить stat для подписи: $(first_line "$T/stat.err")"
        return 0
    fi
    [ "$sz" = "384" ] || bad "подпись ${sz} байт, нужно 384"
    openssl x509 -in "$T/cert.pem" -pubkey -noout > "$T/pub.pem" 2>/dev/null || bad "нет открытого ключа в сертификате"
    if ! openssl dgst -sha256 -verify "$T/pub.pem" -signature "$SIG" "$MANI" >/dev/null 2>&1; then
        bad "подпись описания не сошлась с открытым ключом из CERT_PEM"
    fi
    if ! sz="$(stat -f %z "$MANI" 2>"$T/stat.err")"; then
        bad "не удалось выполнить stat для описания: $(first_line "$T/stat.err")"
        return 0
    fi
    if [ "$sz" -lt 1 ] || [ "$sz" -gt 1024 ]; then
        bad "размер описания ${sz} вне 1..1024"
    fi
    if ! lines="$(awk 'END { print NR }' "$MANI")"; then
        bad "не удалось выполнить awk для описания"
        return 0
    fi
    [ "$lines" = "10" ] || bad "в описании ${lines} строк, нужно 10"
    if ! tail -c 1 "$MANI" > "$T/last.byte" 2>"$T/tail.err"; then
        bad "не удалось выполнить tail для описания: $(first_line "$T/tail.err")"
        return 0
    fi
    if ! last="$(od -An -tx1 "$T/last.byte" 2>"$T/od.err")"; then
        bad "не удалось выполнить od: $(first_line "$T/od.err")"
        return 0
    fi
    last="${last//[[:space:]]/}"
    [ "$last" = "0a" ] || bad "описание не кончается LF"
    if ! first="$(head -n 1 "$MANI" 2>"$T/head.err")"; then
        bad "не удалось выполнить head для описания: $(first_line "$T/head.err")"
        return 0
    fi
    [ "$first" = "$HEADER" ] || bad "первая строка описания не «${HEADER}»"

    # Размер и SHA-256 архива — по подписанному описанию, до распаковки и запуска чего-либо из архива.
    [ -z "$FAILMSG" ] || return 0
    if ! line="$(sed -n 6p "$MANI")"; then
        bad "не удалось прочитать шестую строку описания"
        return 0
    fi
    want_size="${line#size=}"
    if [ "$want_size" = "$line" ] || ! [[ "$want_size" =~ ^[1-9][0-9]{0,7}$ ]]; then
        bad "шестая строка описания не size=<число>: «${line}»"
        return 0
    fi
    if ! line="$(sed -n 7p "$MANI")"; then
        bad "не удалось прочитать седьмую строку описания"
        return 0
    fi
    want_sha="${line#sha256=}"
    if [ "$want_sha" = "$line" ] || ! [[ "$want_sha" =~ ^[0-9a-f]{64}$ ]]; then
        bad "седьмая строка описания не sha256=<64 знака>: «${line}»"
        return 0
    fi
    if ! have_size="$(stat -f %z "$ZIP" 2>"$T/stat.err")"; then
        bad "не удалось выполнить stat для архива: $(first_line "$T/stat.err")"
        return 0
    fi
    [ "$have_size" = "$want_size" ] || bad "размер архива ${have_size} не совпал с описанием (${want_size})"
    if ! have_sha="$(shasum -a 256 "$ZIP" 2>"$T/shasum.err")"; then
        bad "не удалось выполнить shasum -a 256 для архива: $(first_line "$T/shasum.err")"
        return 0
    fi
    have_sha="${have_sha%% *}"
    [ "$have_sha" = "$want_sha" ] || bad "SHA-256 архива не совпал с описанием"
    return 0
}

# --- 3. контракт архива по zip ---------------------------------------------------------------------

c_archive_contract() {
    local listing names_count entries_count="" res line rc
    listing="$T/zipinfo.txt"
    rc=0
    zipinfo -l "$ZIP" > "$listing" 2>"$T/zipinfo.err" || rc=$?
    if [ "$rc" -ne 0 ]; then
        bad "не удалось выполнить zipinfo -l (код ${rc}): $(first_line "$T/zipinfo.err")"
        return 0
    fi
    rc=0
    zipinfo -1 "$ZIP" > "$T/zipnames.txt" 2>"$T/zipinfo.err" || rc=$?
    if [ "$rc" -ne 0 ]; then
        bad "не удалось выполнить zipinfo -1 (код ${rc}): $(first_line "$T/zipinfo.err")"
        return 0
    fi
    names_count="$(awk 'END { print NR }' "$T/zipnames.txt")" || { bad "не удалось выполнить awk для списка имён архива"; return 0; }
    res="$(awk -v maxn=200 -v maxsz=52428800 '
        function fail(m) { print "!" m }
        length($1) == 10 && $1 ~ /^[-dlcbpsDw?][-rwxsStTlL]+$/ {
            n++
            type = substr($1, 1, 1)
            size = $4 + 0
            total += size
            name = $0
            for (i = 1; i <= 9; i++) sub(/^[ \t]*[^ \t]+[ \t]+/, "", name)
            if (type != "-" && type != "d") { fail("запись не обычный файл и не каталог (тип " type "): " name); next }
            if (name == "") { fail("пустое имя записи"); next }
            if (name in seen) fail("повтор имени: " name)
            seen[name] = 1
            if (substr(name, 1, 1) == "/") fail("абсолютный путь: " name)
            if (name ~ /\\/) fail("обратная косая черта в имени: " name)
            if (name ~ /[^ -~]/) fail("в имени не печатные ASCII-знаки: " name)
            isdir = (substr(name, length(name), 1) == "/")
            if (isdir && type != "d") fail("имя с / на конце, но не каталог: " name)
            if (!isdir && type == "d") fail("каталог без / на конце: " name)
            np = split(name, p, "/")
            if (isdir) np--
            for (i = 1; i <= np; i++) {
                if (p[i] == "" || p[i] == "." || p[i] == "..") fail("пустой компонент или . / .. в пути: " name)
                if (p[i] == "__MACOSX") fail("запись __MACOSX: " name)
                if (substr(p[i], 1, 2) == "._") fail("файл ._*: " name)
                if (p[i] == ".DS_Store") fail("файл .DS_Store: " name)
            }
            if (p[1] != "Raskladka.app") { fail("запись вне корня Raskladka.app: " name); next }
            if (np == 1) { if (!isdir) fail("Raskladka.app не каталог"); next }
            if (p[2] != "Contents") { fail("запись вне Raskladka.app/Contents: " name); next }
            if (np == 2) { if (!isdir) fail("Contents не каталог"); next }
            c = p[3]
            if (np == 3) {
                if (c == "Info.plist") { if (isdir) fail("Info.plist каталог"); else has_plist = 1 }
                else if (c == "MacOS" || c == "Resources" || c == "_CodeSignature") { if (!isdir) fail(c " не каталог") }
                else fail("неожиданный элемент в Contents: " name)
                next
            }
            if (c == "MacOS") {
                if (np == 4 && p[4] == "raskladka" && !isdir) has_exe = 1
                else fail("в MacOS допустим только файл raskladka: " name)
            } else if (c == "Resources") {
                if (np == 4 && p[4] == "install.sh" && !isdir) has_inst = 1
            } else if (c == "_CodeSignature") {
                if (np == 4 && p[4] == "CodeResources" && !isdir) has_cr = 1
                else fail("в _CodeSignature, кроме CodeResources: " name)
            } else fail("неожиданный элемент в Contents: " name)
            next
        }
        END {
            if (n == 0) fail("в архиве нет записей")
            if (n > maxn) fail("записей " n ", допустимо не больше " maxn)
            if (total > maxsz) fail("распакованный размер " total " больше " maxsz)
            if (!has_plist) fail("нет Contents/Info.plist")
            if (!has_exe) fail("нет Contents/MacOS/raskladka")
            if (!has_inst) fail("нет Contents/Resources/install.sh")
            if (!has_cr) fail("нет Contents/_CodeSignature/CodeResources")
            print "=" n " " total
        }
    ' "$listing")" || { bad "разбор списка архива не удался"; return 0; }
    while IFS= read -r line; do
        case "$line" in
            '!'*) bad "${line#!}" ;;
            '='*) entries_count="${line#=}"; entries_count="${entries_count%% *}" ;;
        esac
    done <<EOF
${res}
EOF
    if [ -z "$entries_count" ]; then
        bad "в разборе списка архива нет итоговой строки с числом записей"
    elif [ "$entries_count" != "$names_count" ]; then
        bad "разобрано записей ${entries_count}, а в архиве ${names_count}: часть строк списка не распознана"
    fi
    return 0
}

# --- 4. распаковка ----------------------------------------------------------------------------------------------

# Список объектов программы без данных подписи: тип и относительный путь, по порядку.
# Каждая команда find выполняется отдельно, с проверкой кода; ненулевой код функции — сбой.
# Промежуточные данные — в файлах с проверкой кода каждого шага, не в конвейерах.
app_listing() {  # app_listing <каталог программы>
    local kind list pref out=""
    for kind in f d l; do
        case "$kind" in
            f) list="$(cd "$1" && find . -type f ! -path './Contents/_CodeSignature/*' -print)" || return 1 ;;
            d) list="$(cd "$1" && find . -type d ! -path './Contents/_CodeSignature' ! -path './Contents/_CodeSignature/*' -print)" || return 1 ;;
            l) list="$(cd "$1" && find . -type l -print)" || return 1 ;;
        esac
        if [ -n "$list" ]; then
            printf '%s\n' "$list" > "$T/al.list" || return 1
            sed "s/^/${kind} /" "$T/al.list" > "$T/al.pref" || return 1
            pref="$(cat "$T/al.pref")" || return 1
            out="${out}${pref}
"
        fi
    done
    printf '%s' "$out" > "$T/al.out" || return 1
    LC_ALL=C sort "$T/al.out"
}

# Распакованная программа совпадает с эталонной сборкой: те же объекты и те же байты;
# исключения — данные подписи и исполняемый файл (подпись его меняет).
compare_reference() {
    local a="$X/Raskladka.app" la lr diff_out rel line n=0 rc
    la="$(app_listing "$a")" || { bad "не удалось выполнить find для распакованной программы"; return 0; }
    lr="$(app_listing "$REF")" || { bad "не удалось выполнить find для эталонной сборки"; return 0; }
    if [ "$la" != "$lr" ]; then
        if ! printf '%s\n' "$lr" > "$T/ref.list" || ! printf '%s\n' "$la" > "$T/rel.list"; then
            bad "не удалось записать списки файлов для сравнения с эталонной сборкой"
            return 0
        fi
        rc=0
        diff "$T/ref.list" "$T/rel.list" > "$T/ref.diff" 2>"$T/diff.err" || rc=$?
        if [ "$rc" -ne 1 ]; then
            bad "не удалось выполнить diff списков файлов (код ${rc}): $(first_line "$T/diff.err")"
            return 0
        fi
        diff_out="$(awk '/^[<>]/ && n < 5 { printf "%s ", $0; n++ }' "$T/ref.diff")" || diff_out="(не удалось разобрать различия)"
        bad "список файлов не совпал с эталонной сборкой (< эталон, > выпуск): ${diff_out}"
        return 0
    fi
    while IFS= read -r line; do
        case "$line" in
            "f "*) ;;
            *) continue ;;
        esac
        rel="${line#f }"
        [ "$rel" = "./Contents/MacOS/raskladka" ] && continue
        rc=0
        cmp -s "$a/$rel" "$REF/$rel" || rc=$?
        case "$rc" in
            0) ;;
            1)
                n=$((n + 1))
                if [ "$n" -le 5 ]; then
                    bad "файл отличается от эталонной сборки: ${rel#./}"
                fi
                ;;
            *)
                n=$((n + 1))
                if [ "$n" -le 5 ]; then
                    bad "не удалось выполнить cmp для ${rel#./} (код ${rc})"
                fi
                ;;
        esac
    done <<LISTING
${la}
LISTING
    if [ "$n" -gt 5 ]; then
        bad "всего отличающихся файлов: ${n}"
    fi
    return 0
}

X=""
c_extracted() {
    local out archs rc
    X="$T/x"
    mkdir "$X" || { bad "не удалось создать ${X}"; X=""; return 0; }
    if ! ditto -x -k "$ZIP" "$X" >/dev/null 2>"$T/ditto.err" </dev/null; then
        bad "не удалось выполнить ditto -x -k: $(first_line "$T/ditto.err")"
        X=""
        return 0
    fi
    if ! out="$(ls -A "$X" 2>"$T/ls.err")"; then
        bad "не удалось выполнить ls -A: $(first_line "$T/ls.err")"
        return 0
    fi
    [ "$out" = "Raskladka.app" ] || bad "в корне распакованного не один Raskladka.app: $(printf '%s' "$out" | tr '\n' ' ')"

    # Расширенные атрибуты: вывод xattr — это найденные атрибуты, ошибки идут отдельно.
    rc=0
    xattr -lr "$X" > "$T/xattr.out" 2> "$T/xattr.err" </dev/null || rc=$?
    if [ "$rc" -ne 0 ] || [ -s "$T/xattr.err" ]; then
        bad "не удалось выполнить xattr -lr (код ${rc}): $(first_line "$T/xattr.err")"
    elif [ -s "$T/xattr.out" ]; then
        bad "есть расширенные атрибуты: $(head -n 3 "$T/xattr.out" | tr '\n' ' ')"
    fi

    # ACL: строки вида « 0: user:…» в ls -le.
    rc=0
    ls -leR "$X" > "$T/acl.out" 2> "$T/acl.err" || rc=$?
    if [ "$rc" -ne 0 ] || [ -s "$T/acl.err" ]; then
        bad "не удалось выполнить ls -leR (код ${rc}): $(first_line "$T/acl.err")"
    else
        rc=0
        grep_file "$T/acl.hits" "$T/grep.err" -E '^ [0-9]+: ' "$T/acl.out" || rc=$?
        case "$rc" in
            0) bad "есть ACL: $(head -n 3 "$T/acl.hits" | tr '\n' ' ')" ;;
            1) ;;
            *) bad "не удалось выполнить grep по списку ACL или открыть файлы вывода: $(first_line "$T/grep.err")" ;;
        esac
    fi

    rc=0
    find "$X" -type f -links +1 > "$T/links.out" 2> "$T/find.err" || rc=$?
    if [ "$rc" -ne 0 ] || [ -s "$T/find.err" ]; then
        bad "не удалось выполнить find (жёсткие ссылки, код ${rc}): $(first_line "$T/find.err")"
    elif [ -s "$T/links.out" ]; then
        bad "жёсткие ссылки: $(head -n 3 "$T/links.out" | tr '\n' ' ')"
    fi

    rc=0
    find "$X" ! -type f ! -type d > "$T/special.out" 2> "$T/find.err" || rc=$?
    if [ "$rc" -ne 0 ] || [ -s "$T/find.err" ]; then
        bad "не удалось выполнить find (ссылки и особые файлы, код ${rc}): $(first_line "$T/find.err")"
    elif [ -s "$T/special.out" ]; then
        bad "ссылки или особые файлы: $(head -n 3 "$T/special.out" | tr '\n' ' ')"
    fi

    if ! archs="$(lipo -archs "$X/Raskladka.app/Contents/MacOS/raskladka" 2>"$T/lipo.err")"; then
        bad "не удалось выполнить lipo -archs: $(first_line "$T/lipo.err")"
    else
        [ "$archs" = "arm64" ] || bad "архитектура исполняемого файла «${archs}», нужна arm64"
    fi
    if [ -z "$REQ" ]; then
        bad "нет требования к подписи (нет сертификата)"
    elif ! codesign --verify --strict "-R=${REQ}" "$X/Raskladka.app" >/dev/null 2>"$T/cs.err" </dev/null; then
        bad "codesign --verify --strict с требованием по отпечатку: $(first_line "$T/cs.err")"
    fi
    if [ -n "$REF" ]; then
        compare_reference
    fi
    return 0
}

# --- 5. бинарник -------------------------------------------------------------------------------------------------

# grep_has <файл> <образец>: 0 — есть, 1 — нет, 2 — ошибка (код grep ≥ 2 сводится к 2).
grep_has() {
    local rc=0
    LC_ALL=C grep -a -F -q -- "$2" "$1" 2>/dev/null || rc=$?
    case "$rc" in
        0|1) return "$rc" ;;
        *) return 2 ;;
    esac
}

c_binary() {
    local bin marker found code hlp forbidden rc
    bin="$X/Raskladka.app/Contents/MacOS/raskladka"
    if [ -z "$X" ] || [ ! -f "$bin" ]; then
        bad "нет распакованного исполняемого файла"
        return 0
    fi
    # Идентификатор должен быть в исполняемом файле (как в проверке при сборке).
    rc=0
    grep_has "$bin" "$BUNDLE_ID" || rc=$?
    case "$rc" in
        0) ;;
        1) bad "в исполняемом файле нет строки идентификатора ${BUNDLE_ID}" ;;
        *) bad "не удалось выполнить grep по исполняемому файлу (идентификатор)" ;;
    esac
    for marker in "нажатия выводятся на экран" "ProbeEventsState"; do
        rc=0
        grep_has "$bin" "$marker" || rc=$?
        case "$rc" in
            0) bad "остался код probe events («${marker}»)" ;;
            1) ;;
            *) bad "не удалось выполнить grep по исполняемому файлу («${marker}»)" ;;
        esac
    done

    # Пути с именем пользователя сборочной машины: шаги раздельно, у grep код 1 — «нет совпадений».
    rc=0
    grep_file "$T/users.raw" "$T/grep.err" -a -o '/Users/[A-Za-z0-9._-]*' "$bin" || rc=$?
    case "$rc" in
        0|1) ;;
        *) bad "не удалось выполнить grep по путям /Users или открыть файлы вывода: $(first_line "$T/grep.err")"; rc=99 ;;
    esac
    if [ "$rc" -ne 99 ]; then
        if ! LC_ALL=C sort -u "$T/users.raw" > "$T/users.sorted" 2>"$T/sort.err"; then
            bad "не удалось выполнить sort: $(first_line "$T/sort.err")"
        else
            rc=0
            grep_file "$T/users.found" "$T/grep.err" -v -x '/Users/Shared' "$T/users.sorted" || rc=$?
            case "$rc" in
                0)
                    found="$(head -n 5 "$T/users.found" | tr '\n' ' ')"
                    bad "в бинарнике пути сборочной машины: ${found}"
                    ;;
                1) ;;
                *) bad "не удалось выполнить grep -v по путям /Users или открыть файлы вывода: $(first_line "$T/grep.err")" ;;
            esac
        fi
    fi

    # Запускается распакованный подписанный исполняемый файл: команды разработчика недоступны.
    code=0
    "$bin" probe events 1 >/dev/null 2>&1 </dev/null || code=$?
    [ "$code" -eq 2 ] || bad "probe events 1 завершился с кодом ${code}, ожидался 2"
    code=0
    "$bin" probe type x >/dev/null 2>&1 </dev/null || code=$?
    [ "$code" -eq 2 ] || bad "probe type x завершился с кодом ${code}, ожидался 2"
    code=0
    "$bin" probe copy >/dev/null 2>&1 </dev/null || code=$?
    [ "$code" -eq 2 ] || bad "probe copy завершился с кодом ${code}, ожидался 2"
    code=0
    hlp="$("$bin" help 2>&1 </dev/null)" || code=$?
    if [ "$code" -ne 0 ]; then
        bad "help завершился с кодом ${code}, ожидался 0"
    fi
    for forbidden in "probe events" "probe type" "probe copy"; do
        if [[ "$hlp" == *"$forbidden"* ]]; then
            bad "в справке есть «${forbidden}»"
        fi
    done
    if [[ "$hlp" != *"probe keys"* ]]; then
        bad "в справке нет «probe keys»"
    fi
    return 0
}

# --- 6. пробная установка настоящим установщиком --------------------------------------------------------------

c_install() {
    local srv apps state inst tag rc n
    if [ -z "$CERT" ]; then
        bad "нет сертификата из install.sh"
        return 0
    fi
    srv="$T/srv"
    apps="$T/box/Applications"
    state="$T/box/State"
    inst="$T/install-test.sh"
    tag="v${VER}"
    mkdir -p "$srv/download/$tag" "$apps" "$state" || { bad "не удалось выполнить mkdir -p для каталога пробной установки"; return 0; }
    cp "$ZIP" "$srv/download/$tag/" && cp "$MANI" "$srv/download/$tag/" && cp "$SIG" "$srv/download/$tag/" \
        || { bad "не удалось подготовить каталог загрузки"; return 0; }
    printf '{"tag_name":"%s"}' "$tag" > "$srv/latest.json" || { bad "не удалось записать latest.json"; return 0; }
    # Меняются только шесть строк блока параметров; CERT_PEM остаётся настоящий.
    awk -v api="file://${srv}/latest.json" -v base="file://${srv}/download" -v apps="$apps" -v state="$state" '
        /^# >>> ПАРАМЕТРЫ$/ { b = 1 }
        /^# <<< ПАРАМЕТРЫ$/ { b = 0 }
        b && /^API_LATEST=/ { print "API_LATEST=\"" api "\""; next }
        b && /^DOWNLOAD_BASE=/ { print "DOWNLOAD_BASE=\"" base "\""; next }
        b && /^CURL_PROTO=/ { print "CURL_PROTO=\"=file\""; next }
        b && /^APPS_DIR=/ { print "APPS_DIR=\"" apps "\""; next }
        b && /^STATE_DIR=/ { print "STATE_DIR=\"" state "\""; next }
        b && /^LAUNCH=/ { print "LAUNCH=0"; next }
        { print }
    ' "$INST" > "$inst" || { bad "не удалось выполнить awk при подготовке пробного установщика"; return 0; }
    rc=0
    diff "$INST" "$inst" > "$T/inst.diff" 2>"$T/diff.err" || rc=$?
    if [ "$rc" -ne 1 ]; then
        bad "не удалось выполнить diff установщиков (код ${rc}): $(first_line "$T/diff.err")"
        return 0
    fi
    rc=0
    n="$(grep -c '^<' "$T/inst.diff")" || rc=$?
    if [ "$rc" -gt 1 ]; then
        bad "не удалось выполнить grep по различиям установщиков (код ${rc})"
        return 0
    fi
    if [ "$n" != "6" ]; then
        bad "пробный установщик отличается от настоящего в ${n} строках вместо 6"
        return 0
    fi
    rc=0
    bash "$inst" > "$T/inst1.out" 2> "$T/inst1.err" < /dev/null || rc=$?
    if [ "$rc" -ne 0 ]; then
        bad "первая установка: код ${rc}: $(head -n 1 "$T/inst1.err")"
        return 0
    fi
    if ! codesign --verify --strict "-R=${REQ}" "$apps/Raskladka.app" >/dev/null 2>&1 </dev/null; then
        bad "установленная программа не проходит codesign с требованием по отпечатку"
    fi
    rc=0
    bash "$inst" > "$T/inst2.out" 2> "$T/inst2.err" < /dev/null || rc=$?
    if [ "$rc" -ne 0 ]; then
        bad "повторный запуск: код ${rc}: $(head -n 1 "$T/inst2.err")"
    else
        rc=0
        grep -q 'Уже стоит' "$T/inst2.out" || rc=$?
        case "$rc" in
            0) ;;
            1) bad "повторный запуск не сообщил «Уже стоит»" ;;
            *) bad "не удалось выполнить grep по выводу повторного запуска (код ${rc})" ;;
        esac
    fi
    return 0
}

check files c_files
check manifest_signature c_signature
check archive_contract c_archive_contract
check archive_extracted c_extracted
check binary c_binary
check install_as_user c_install

echo "Итог: проверок ${NTOT}, провалов ${NFAIL}, пропущено ${NSKIP}"
if [ "$NFAIL" -ne 0 ]; then
    exit 1
fi
exit 0
