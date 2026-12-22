#!/bin/bash
# Ставит или обновляет Raskladka на этом Маке из опубликованных выпусков.
#   bash install.sh             # последний выпуск
#   bash install.sh 0.4.1       # конкретный выпуск (можно vX.Y.Z)
#   bash install.sh --force     # переустановить тот же выпуск
# Обновление: сначала выйдите из программы через её меню. Установщик ничего не останавливает,
# не снимает чужой замок и не разбирает остатки прошлых запусков: в любом неясном положении он
# отказывается работать и печатает, что сделать руками. Единственное, что он возвращает сам, —
# прежнюю копию, если не удалось второе переименование при замене.
# Что и в каком порядке проверяется — docs/12-release-protocol.md.
# Копия этого файла лежит внутри программы: Raskladka.app/Contents/Resources/install.sh
# >>> ПАРАМЕТРЫ
BUNDLE_ID="io.github.iszver2.raskladka"
API_LATEST="https://api.github.com/repos/iszver2/raskladka/releases/latest"
DOWNLOAD_BASE="https://github.com/iszver2/raskladka/releases/download"
CURL_PROTO="=https"
APPS_DIR="$HOME/Applications"
STATE_DIR="$HOME/Library/Application Support/Raskladka"
LAUNCH=1
CERT_PEM='-----BEGIN CERTIFICATE-----
MIID/jCCAmagAwIBAgIUFDegySMwpgz+cA9XsyTga/ktwa8wDQYJKoZIhvcNAQEL
BQAwHDEaMBgGA1UEAwwRUmFza2xhZGthIFJlbGVhc2UwHhcNMjYxMjIyMTU0NjQ3
WhcNMzYxMjE5MTU0NjQ3WjAcMRowGAYDVQQDDBFSYXNrbGFka2EgUmVsZWFzZTCC
AaIwDQYJKoZIhvcNAQEBBQADggGPADCCAYoCggGBAJ0e2eRzOXXEeXrreHPmf2Ce
EfFGbfQE0sFDpUMnJc7wjvIk/49MVV1T/wGGMd1cWuecm4ebbgIDqBHakXSfZpDB
mUkNLdIDQYzTdoeSP5Td+v17e6sjlz3D443hNu/TyQdN4Dmnnx8lv72A9Z5PS66r
wCupL7ucXtnXHC16S8MoMIFvtpeixVjaZ5p6scUw59HtXnG0CW4T7zCzuwB5aAzl
PvDzD0YrdJ/JR/H4LVsomjV07s4/TBvHqyQ7BkuUENyeqSowPLquyAXoD3A9hiNg
MmKbDHnxN+XV9Qs04oiiyR07o5PSwv6iOA61oSQfTC5hpvuXosQhWe6HpsJsRUSM
fjMQCgQ/2Zn9wVgEC1c5ZXr49yt5F875/+pH0ubblemgShdimCBumRdC6O5bWc0T
E1Jwsm1+l8KZwzDUIdpBl4XwPKcBoi9twZS5trXUHHaL7fN3z9btXUN6dB/GZE/Y
XHCtUP8L+CnuOLBCp9XRDZA91RxCqgcmijilOMaDFQIDAQABozgwNjAMBgNVHRMB
Af8EAjAAMA4GA1UdDwEB/wQEAwIHgDAWBgNVHSUBAf8EDDAKBggrBgEFBQcDAzAN
BgkqhkiG9w0BAQsFAAOCAYEAWeDK9ahtBIc3SBI6/7YKyVjW/Ftl3xUIUGziHIr6
NP6u9Kw0+wFwHYb+aU+3kWYklIrqMa8K0u60sI3pneRoczWJKP7z9mHcIHRFTkJk
8hqu57ncEWIUmklMV62t65o1iAixeqQEOnKvKOF4l5dj1BB16h539FgCQFzKlcUF
L7DlaDIjcCHgG0GEa3STZRvIEW0vJFL7ElSMjnTKoyJdQgkCR2Ukk4Y6pDGJnoPf
1dj/sPxMnfQ41EZ6VGTOPjOmvDFhPSV8OeabLa2mffBw+I2OOh8g87nYwi8IbIEK
fGdmVFKuztfFaZ3+2CKegGNcyBqCV8yjDrNx7Z34KPpUUcUYLLIctWqV9IbEHnlB
aC/BbFQyHTIDFKcE6MvxF+uPhHmsAJ0PzN5ShtRxVJ+cDnOG288u7LS7Lqn1qtnl
JBoUI7xLIj3vkj6f7vPUuSJzQNUz9jKZ8+P/1Isd2S0/MnacVmx4UOLD+so9D6Cp
9JSzRUZ5VHV07b6Dri4TwZBi
-----END CERTIFICATE-----'
# <<< ПАРАМЕТРЫ

set -euo pipefail
export LC_ALL=C
umask 077

APP_NAME="Raskladka.app"
EXE_NAME="raskladka"
MANIFEST_HEADER="Raskladka release manifest v1"

# Шаблоны (ERE); версия — три числа без ведущих нулей, каждое от 0 до 9999.
RE_NUM='(0|[1-9][0-9]{0,3})'
RE_VER="${RE_NUM}\\.${RE_NUM}\\.${RE_NUM}"
RE_VER_FULL="^${RE_VER}\$"
RE_ARG_VER="^v?(${RE_VER})\$"
RE_TAG="^v(${RE_VER})\$"
RE_REL='^[1-9][0-9]{0,5}$'
RE_SIZE='^[1-9][0-9]{0,7}$'
RE_SHA256='^[0-9a-f]{64}$'
RE_COMMIT='^[0-9a-f]{40}$'
RE_MINMAC="^${RE_NUM}\\.${RE_NUM}\$"
RE_PIDS='^[0-9]+$'
RE_IDENT='^[0-9]+:[0-9]+$'
RE_OSVER='^[0-9]+(\.[0-9]+){0,2}$'

# Состояние запуска.
LOCK_DIR=""
LOCK_HELD=0
WORK=""
FORCE=0
WANT_VERSION=""
CERT_SHA1=""
REQUIREMENT=""
APP=""
PREV=""

usage_text() {
    cat <<'EOF'
Установка и обновление Raskladka.

  bash install.sh             последний выпуск
  bash install.sh X.Y.Z       конкретный выпуск (можно vX.Y.Z)
  bash install.sh --force     переустановить тот же выпуск
  bash install.sh -h          эта справка

Обновление: сначала выйдите из программы через её меню.
Установщик проверяет подпись выпуска, не ставит выпуск с меньшим номером,
не трогает установленную программу, пока новая не проверена полностью.
Он ничего не останавливает и не чинит сам: в неясном положении отказывается
и печатает, что сделать руками.
Код возврата: 0 — готово или «уже стоит», 1 — отказ или ошибка, 2 — неверные аргументы.
EOF
}

die() {
    echo "Ошибка: $*" >&2
    exit 1
}

warn() {
    echo "Внимание: $*" >&2
}

info() {
    echo "$*"
}

cleanup() {
    if [ -n "$WORK" ]; then
        case "$WORK" in
            "$APPS_DIR"/.raskladka-install.*)
                rm -rf "$WORK" || warn "не удалось убрать рабочий каталог ${WORK}; удалите его: rm -rf \"${WORK}\""
                ;;
        esac
    fi
    # Замок наш, только если mkdir замка удался в этом запуске.
    if [ "$LOCK_HELD" -eq 1 ] && [ -n "$LOCK_DIR" ]; then
        rm -rf "$LOCK_DIR" || warn "не удалось убрать замок ${LOCK_DIR}; удалите его: rm -rf \"${LOCK_DIR}\""
    fi
}

# --- аргументы ---------------------------------------------------------------

parse_args() {
    local arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help)
                usage_text
                exit 0
                ;;
            --force)
                if [ "$FORCE" -eq 1 ]; then
                    bad_args "ключ --force указан дважды"
                fi
                FORCE=1
                ;;
            *)
                if [[ "$arg" =~ $RE_ARG_VER ]]; then
                    if [ -n "$WANT_VERSION" ]; then
                        bad_args "номер версии указан дважды"
                    fi
                    WANT_VERSION="${BASH_REMATCH[1]}"
                else
                    bad_args "не понимаю аргумент"
                fi
                ;;
        esac
    done
}

bad_args() {
    {
        echo "Ошибка: $1."
        usage_text
    } >&2
    exit 2
}

# --- сертификат выпуска --------------------------------------------------------

check_cert() {
    if [ -z "$CERT_PEM" ]; then
        die "в установщик не вшит сертификат выпуска. Возьмите установщик из опубликованного выпуска."
    fi
    if ! printf '%s\n' "$CERT_PEM" | openssl x509 -noout >/dev/null 2>&1; then
        die "в установщик не вшит сертификат выпуска: вшитый текст не разбирается. Возьмите установщик из опубликованного выпуска."
    fi
    CERT_SHA1="$(printf '%s\n' "$CERT_PEM" | openssl x509 -outform DER | shasum -a 1 | awk '{print $1}')" \
        || die "не удалось вычислить отпечаток вшитого сертификата"
    if ! [[ "$CERT_SHA1" =~ ^[0-9a-f]{40}$ ]]; then
        die "отпечаток вшитого сертификата имеет неожиданный вид"
    fi
    REQUIREMENT="identifier \"${BUNDLE_ID}\" and certificate leaf = H\"${CERT_SHA1}\""
}

# --- блокировка (шаг 1) ----------------------------------------------------------

acquire_lock() {
    mkdir -p "$STATE_DIR" || die "не удалось создать каталог ${STATE_DIR}"
    LOCK_DIR="$STATE_DIR/install.lock"

    if mkdir "$LOCK_DIR" 2>/dev/null; then
        LOCK_HELD=1
        # Файл pid — только справка для человека; установщик его не читает.
        printf '%s\n' "$$" > "$LOCK_DIR/pid" || die "не удалось записать pid в замок ${LOCK_DIR}"
        return 0
    fi
    if [ -e "$LOCK_DIR" ] || [ -L "$LOCK_DIR" ]; then
        die "установщик уже работает либо прошлый запуск прервали. Если сейчас установщик не работает, уберите замок: rm -rf \"${LOCK_DIR}\" — и повторите."
    fi
    die "не удалось создать замок ${LOCK_DIR}: проверьте права на каталог ${STATE_DIR}"
}

# --- чтение и проверка программы --------------------------------------------------

plist_get() {  # plist_get <Info.plist> <ключ>
    [ -f "$1" ] || return 1
    /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null
}

sig_ok() {  # sig_ok <каталог программы>: подпись выпуска верна
    codesign --verify --strict "-R=${REQUIREMENT}" "$1" >/dev/null 2>&1
}

absent() {  # absent <путь>: нет ни файла, ни каталога, ни ссылки
    [ ! -e "$1" ] && [ ! -L "$1" ]
}

# Перечень имён в каталоге установки. Невозможность прочитать каталог — остановка, а не «пусто».
APPS_LIST=""
list_apps_dir() {
    APPS_LIST=""
    [ -d "$APPS_DIR" ] || die "${APPS_DIR} — не каталог или недоступен; установка остановлена, ничего не изменено"
    APPS_LIST="$(ls -A1 "$APPS_DIR")" \
        || die "не удалось прочитать каталог ${APPS_DIR}: проверьте права на него. Установка остановлена, ничего не изменено."
}

# Перебор перечня — подстановками оболочки, без каналов и временных файлов: ему нечем отказать молча.
has_name() {  # has_name <имя>: есть ли в перечне точно такое имя
    local rest="$APPS_LIST" line
    while [ -n "$rest" ]; do
        line="${rest%%
*}"
        [ "$line" = "$1" ] && return 0
        case "$rest" in
            *"
"*) rest="${rest#*
}" ;;
            *) rest="" ;;
        esac
    done
    return 1
}

# Есть ли объект с таким именем в каталоге установки. Имя в перечне и сам путь проверяются оба:
# том может не различать регистр букв, и «Raskladka.app» найдётся по пути, даже если в перечне он
# записан иначе. Расхождение двух способов — неясное состояние: остановка.
name_state() {  # name_state <имя>: печатает «есть» или «нет»
    local in_list=0 on_disk=0
    has_name "$1" && in_list=1
    if [ -e "$APPS_DIR/$1" ] || [ -L "$APPS_DIR/$1" ]; then
        on_disk=1
    fi
    if [ "$in_list" -ne "$on_disk" ]; then
        die "в каталоге ${APPS_DIR} есть объект, имя которого отличается от «${1}» только регистром букв, либо состояние каталога неясно. Ничего не изменено. Посмотрите: ls -la \"${APPS_DIR}\" — и переименуйте или уберите его."
    fi
    if [ "$in_list" -eq 1 ]; then
        printf 'есть'
    else
        printf 'нет'
    fi
}

# --- остаток прерванной замены (шаг 2) -------------------------------------------------

# Установщик ничего не переставляет и не удаляет: какая из копий исправна, решает человек.
refuse_leftovers() {
    local rest line f found="" cmds="" own="" app_st prev_st plain=0
    [ -z "$WORK" ] || own="${WORK##*/}"
    list_apps_dir
    app_st="$(name_state "$APP_NAME")" || exit 1
    prev_st="$(name_state "$APP_NAME.previous")" || exit 1
    # Удалять остатки советуем, только если на месте программы обычный каталог.
    if [ "$app_st" = "есть" ] && [ -d "$APP" ] && [ ! -L "$APP" ]; then
        plain=1
    fi
    rest="$APPS_LIST"
    while [ -n "$rest" ]; do
        line="${rest%%
*}"
        case "$rest" in
            *"
"*) rest="${rest#*
}" ;;
            *) rest="" ;;
        esac
        f="$APPS_DIR/$line"
        case "$line" in
            "$APP_NAME.previous")
                found="${found}  ${f}
"
                if [ "$app_st" = "нет" ]; then
                    cmds="${cmds}  Программы на месте установки нет — верните прежнюю копию: mv \"${f}\" \"${APP}\"
"
                elif [ "$plain" -eq 1 ]; then
                    cmds="${cmds}  Убедитесь, что программа запускается именно из ${APP}; если прежняя копия не нужна и в ней нет ваших файлов, удалите её: rm -rf \"${f}\"
"
                fi
                ;;
            "$APP_NAME.broken."*)
                found="${found}  ${f}
"
                if [ "$plain" -eq 1 ]; then
                    cmds="${cmds}  Убедитесь, что программа запускается именно из ${APP}; если эта копия не нужна, удалите её: rm -rf \"${f}\"
"
                fi
                ;;
            .raskladka-install.*)
                if [ "$line" != "$own" ]; then
                    found="${found}  ${f}
"
                    if [ "$plain" -eq 1 ]; then
                        cmds="${cmds}  Похоже на рабочий каталог прерванного запуска установщика. Если вы сами ничего туда не клали и программа запускается из ${APP}, удалите: rm -rf \"${f}\"
"
                    fi
                fi
                ;;
        esac
    done
    if [ -n "$found" ] && [ "$plain" -ne 1 ] && [ "$app_st" = "есть" ]; then
        cmds="${cmds}  На месте программы не обычный каталог. Ничего не удаляйте, пока не выясните, какая копия настоящая: ls -la \"${APPS_DIR}\"
"
    elif [ -n "$found" ] && [ "$app_st" = "нет" ] && [ "$prev_st" = "нет" ]; then
        cmds="${cmds}  Программы на месте установки нет. Ничего не удаляйте, пока не убедитесь, что в перечисленном нет нужной копии: ls -la \"${APPS_DIR}\"
"
    fi
    [ -z "$found" ] || die "прошлую установку прервали, рядом с программой остались:
${found}Что из этого нужно, должен решить человек; установщик ничего не переставляет и не удаляет.
${cmds}После этого повторите установку."
}

# --- состояние установленной программы (шаг 3) -------------------------------------

INST_STATE="нет"
INST_VER=""
INST_REL=""
INST_IDENT=""

# Определяет состояние установленной программы: «нет», «наша» или «иное». Не завершает работу.
# «Иное» — и когда проверить программу не удалось: техническую причину от повреждения не отличить.
inspect_installed() {
    local plist id ver rel ident
    INST_VER=""
    INST_REL=""
    INST_IDENT=""
    local present
    list_apps_dir
    present="$(name_state "$APP_NAME")" || exit 1
    if [ "$present" = "нет" ]; then
        INST_STATE="нет"
        return 0
    fi
    INST_STATE="иное"
    if [ -d "$APP" ] && [ ! -L "$APP" ] && sig_ok "$APP"; then
        plist="$APP/Contents/Info.plist"
        id="$(plist_get "$plist" CFBundleIdentifier)" || id=""
        rel="$(plist_get "$plist" CFBundleVersion)" || rel=""
        ver="$(plist_get "$plist" CFBundleShortVersionString)" || ver=""
        ident="$(stat -f '%d:%i' "$APP")" || ident=""
        if [ "$id" = "$BUNDLE_ID" ] && [[ "$rel" =~ $RE_REL ]] && [[ "$ver" =~ $RE_VER_FULL ]] \
            && [[ "$ident" =~ $RE_IDENT ]]; then
            INST_STATE="наша"
            INST_VER="$ver"
            INST_REL="$rel"
            INST_IDENT="$ident"
        fi
    fi
}

# Шаг 3: «иное» — отказ.
require_known_installed() {
    inspect_installed
    if [ "$INST_STATE" = "иное" ]; then
        die "на месте установки стоит не выпуск Raskladka, либо проверить его подпись не удалось: ${APP}. Закройте программу и уберите этот каталог вручную (например, перенесите на рабочий стол) — настройки программы сохранятся, — затем повторите установку."
    fi
}

# Шаг 12, перед первым переименованием: то же определение, что на шаге 3, и сравнение с запомненным.
recheck_installed() {
    local state="$INST_STATE" ver="$INST_VER" rel="$INST_REL" ident="$INST_IDENT"
    inspect_installed
    if [ "$INST_STATE" != "$state" ] || [ "$INST_VER" != "$ver" ] || [ "$INST_REL" != "$rel" ] \
        || [ "$INST_IDENT" != "$ident" ]; then
        die "программа на месте установки изменилась, пока шла проверка выпуска; повторите"
    fi
    refuse_leftovers
}

# --- загрузка ---------------------------------------------------------------------

download() {  # download <адрес> <файл> <секунд> <байт>
    curl -q --fail --silent --show-error --location \
        --proto "$CURL_PROTO" --proto-redir "$CURL_PROTO" \
        --max-redirs 5 --connect-timeout 15 --max-time "$3" --max-filesize "$4" \
        -o "$2" "$1"
}

file_size() {
    stat -f %z "$1"
}

# --- метка (шаг 4) -----------------------------------------------------------------

TAG=""

resolve_tag() {
    local raw sz
    if [ -n "$WANT_VERSION" ]; then
        TAG="v${WANT_VERSION}"
        return 0
    fi
    download "$API_LATEST" "$WORK/latest.json" 30 1048576 \
        || die "не удалось скачать сведения о последнем выпуске: проверьте сеть и повторите (сервер мог ограничить число запросов)"
    # --max-filesize в старых версиях curl срабатывает не всегда: размер проверяем сами.
    sz="$(file_size "$WORK/latest.json")" || die "не удалось определить размер ответа о последнем выпуске"
    [[ "$sz" =~ ^[0-9]+$ ]] || die "не удалось определить размер ответа о последнем выпуске"
    if [ "$sz" -lt 1 ] || [ "$sz" -gt 1048576 ]; then
        die "ответ сервера о последнем выпуске неверного размера; установка остановлена"
    fi
    raw="$(plutil -extract tag_name raw -o - "$WORK/latest.json" 2>/dev/null)" \
        || die "в ответе сервера нет имени выпуска (tag_name)"
    if ! [[ "$raw" =~ $RE_TAG ]]; then
        die "имя выпуска в ответе сервера имеет неожиданный вид; установка остановлена"
    fi
    TAG="$raw"
}

# --- описание и подпись (шаги 5–6) ---------------------------------------------------

fetch_and_verify_manifest() {
    local base ver_plain sz
    ver_plain="${TAG#v}"
    base="$DOWNLOAD_BASE/$TAG/Raskladka-${ver_plain}"

    download "${base}.manifest" "$WORK/manifest" 30 1024 \
        || die "не удалось скачать описание выпуска ${TAG}: проверьте сеть и повторите"
    download "${base}.manifest.sig" "$WORK/manifest.sig" 30 384 \
        || die "не удалось скачать подпись выпуска ${TAG}: проверьте сеть и повторите"

    sz="$(file_size "$WORK/manifest.sig")" || die "не удалось определить размер подписи"
    [[ "$sz" =~ ^[0-9]+$ ]] || die "не удалось определить размер подписи"
    [ "$sz" -eq 384 ] || die "подпись описания выпуска неверной длины; выпуск не принят"
    sz="$(file_size "$WORK/manifest")" || die "не удалось определить размер описания"
    [[ "$sz" =~ ^[0-9]+$ ]] || die "не удалось определить размер описания"
    if [ "$sz" -lt 1 ] || [ "$sz" -gt 1024 ]; then
        die "описание выпуска неверного размера; выпуск не принят"
    fi

    printf '%s\n' "$CERT_PEM" | openssl x509 -pubkey -noout > "$WORK/pub.pem" 2>/dev/null \
        || die "не удалось получить открытый ключ из вшитого сертификата"
    if ! openssl dgst -sha256 -verify "$WORK/pub.pem" -signature "$WORK/manifest.sig" "$WORK/manifest" >/dev/null 2>&1; then
        die "подпись описания выпуска не сошлась; выпуск не принят"
    fi
}

M_VER=""
M_REL=""
M_ARCHIVE=""
M_SIZE=""
M_SHA=""
M_MINMAC=""
M_COMMIT=""

bad_manifest() {  # bad_manifest <номер строки> <что не так>
    die "описание выпуска не по формату (строка ${1}: ${2}); выпуск не принят"
}

M_LINES=()

# field_value <номер строки> <имя поля>: значение после «имя=» в глобальную FVAL
FVAL=""
field_value() {
    case "${M_LINES[$1]}" in
        "$2="*) FVAL="${M_LINES[$1]#"$2="}" ;;
        *) bad_manifest "$1" "$2" ;;
    esac
}

parse_manifest() {
    local line n=0 i
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        if [ "$n" -le 10 ]; then
            M_LINES[$n]="$line"
        fi
    done < "$WORK/manifest"
    [ "$n" -eq 10 ] || die "описание выпуска не по формату (строк ${n} вместо 10); выпуск не принят"

    [ "${M_LINES[1]}" = "$MANIFEST_HEADER" ] || bad_manifest 1 "заголовок"
    [ "${M_LINES[2]}" = "bundle_id=${BUNDLE_ID}" ] || bad_manifest 2 "bundle_id"

    field_value 3 version
    [[ "$FVAL" =~ $RE_VER_FULL ]] || bad_manifest 3 "version"
    M_VER="$FVAL"
    field_value 4 release
    [[ "$FVAL" =~ $RE_REL ]] || bad_manifest 4 "release"
    M_REL="$FVAL"
    [ "${M_LINES[5]}" = "archive=Raskladka-${M_VER}.zip" ] || bad_manifest 5 "archive"
    field_value 6 size
    [[ "$FVAL" =~ $RE_SIZE ]] || bad_manifest 6 "size"
    [ "$FVAL" -le 52428800 ] || bad_manifest 6 "size"
    M_SIZE="$FVAL"
    field_value 7 sha256
    [[ "$FVAL" =~ $RE_SHA256 ]] || bad_manifest 7 "sha256"
    M_SHA="$FVAL"
    [ "${M_LINES[8]}" = "arch=arm64" ] || bad_manifest 8 "arch"
    field_value 9 min_macos
    [[ "$FVAL" =~ $RE_MINMAC ]] || bad_manifest 9 "min_macos"
    M_MINMAC="$FVAL"
    field_value 10 commit
    [[ "$FVAL" =~ $RE_COMMIT ]] || bad_manifest 10 "commit"
    M_COMMIT="$FVAL"
    M_ARCHIVE="Raskladka-${M_VER}.zip"

    # Эталон из разобранных значений; расхождение с файлом — CR, нет LF в конце, лишние байты, NUL.
    printf '%s\n' \
        "$MANIFEST_HEADER" \
        "bundle_id=${BUNDLE_ID}" \
        "version=${M_VER}" \
        "release=${M_REL}" \
        "archive=${M_ARCHIVE}" \
        "size=${M_SIZE}" \
        "sha256=${M_SHA}" \
        "arch=arm64" \
        "min_macos=${M_MINMAC}" \
        "commit=${M_COMMIT}" > "$WORK/manifest.ref" \
        || die "не удалось собрать эталон описания"
    cmp -s "$WORK/manifest" "$WORK/manifest.ref" \
        || die "описание выпуска содержит лишние или недопустимые байты; выпуск не принят"

    [ "v${M_VER}" = "$TAG" ] || die "версия в описании (${M_VER}) не совпадает с меткой выпуска (${TAG}); выпуск не принят"

    i="$(uname -m)" || die "не удалось определить архитектуру"
    [ "$i" = "arm64" ] || die "выпуск собран для arm64, а этот Мак — ${i}"

    check_macos
}

check_macos() {
    local cur cmaj cmin mmaj mmin rest
    cur="$(sw_vers -productVersion)" || die "не удалось определить версию macOS"
    if ! [[ "$cur" =~ $RE_OSVER ]]; then
        die "не удалось разобрать версию macOS (${cur})"
    fi
    cmaj="${cur%%.*}"
    cmin=0
    case "$cur" in
        *.*)
            rest="${cur#*.}"
            cmin="${rest%%.*}"
            ;;
    esac
    if ! [[ "$M_MINMAC" =~ $RE_MINMAC ]]; then
        die "минимальная версия macOS в описании не разобрана"
    fi
    mmaj="${BASH_REMATCH[1]}"
    mmin="${BASH_REMATCH[2]}"
    if [ "$cmaj" -gt "$mmaj" ] || { [ "$cmaj" -eq "$mmaj" ] && [ "$cmin" -ge "$mmin" ]; }; then
        return 0
    fi
    die "для этого выпуска нужна macOS ${M_MINMAC} или новее, а здесь ${cur}"
}

# --- сравнение номеров (шаг 7) -------------------------------------------------------

# Печатает в глобальную ACTION: install | update | same | reinstall.
ACTION=""

compare_release() {
    if [ "$INST_STATE" = "нет" ]; then
        ACTION="install"
        return 0
    fi
    if [ "$M_REL" -gt "$INST_REL" ]; then
        ACTION="update"
    elif [ "$M_REL" -eq "$INST_REL" ]; then
        if [ "$M_VER" = "$INST_VER" ]; then
            if [ "$FORCE" -eq 1 ]; then
                ACTION="reinstall"
            else
                ACTION="same"
            fi
        else
            die "у выпуска номер ${M_REL} в описании версия ${M_VER}, а у установленного — ${INST_VER}: данные несогласованы; установка остановлена"
        fi
    else
        die "выпуск ${M_REL} (версия ${M_VER}) старше установленного ${INST_REL} (версия ${INST_VER}); откат не поддерживается. Чтобы вернуться на старый выпуск: скачайте install.sh со страницы нужного выпуска, перенесите установленную программу в другое место (не удаляйте её, пока новая не заработает) и запустите скачанный установщик с номером версии."
    fi
}

# --- архив (шаги 8–9) -----------------------------------------------------------------

fetch_archive() {
    local sz have
    download "$DOWNLOAD_BASE/$TAG/$M_ARCHIVE" "$WORK/archive.zip" 300 "$M_SIZE" \
        || die "не удалось скачать архив выпуска ${TAG}: проверьте сеть и повторите"
    sz="$(file_size "$WORK/archive.zip")" || die "не удалось определить размер архива"
    [[ "$sz" =~ ^[0-9]+$ ]] || die "не удалось определить размер архива"
    [ "$sz" -eq "$M_SIZE" ] || die "размер архива не совпал с описанием выпуска; выпуск не принят"
    have="$(shasum -a 256 "$WORK/archive.zip" | awk '{print $1}')" || die "не удалось посчитать SHA-256 архива"
    [ "$have" = "$M_SHA" ] || die "SHA-256 архива не совпал с описанием выпуска; выпуск не принят"
}

NEW_APP=""

unpack_archive() {
    local unp count out
    unp="$WORK/unpacked"
    mkdir "$unp" || die "не удалось создать каталог распаковки"
    ditto -x -k "$WORK/archive.zip" "$unp" || die "не удалось распаковать архив; выпуск не принят"

    count="$(find "$unp" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" || die "не удалось осмотреть распакованное"
    [ "$count" = "1" ] || die "в архиве должен быть ровно один объект — ${APP_NAME}; выпуск не принят"
    if [ ! -d "$unp/$APP_NAME" ] || [ -L "$unp/$APP_NAME" ]; then
        die "в архиве нет каталога ${APP_NAME}; выпуск не принят"
    fi
    out="$(find "$unp" -type l)" || die "не удалось осмотреть распакованное"
    [ -z "$out" ] || die "в архиве есть символические ссылки; выпуск не принят"
    out="$(find "$unp" ! -type f ! -type d)" || die "не удалось осмотреть распакованное"
    [ -z "$out" ] || die "в архиве есть объекты, которые не файлы и не каталоги; выпуск не принят"
    NEW_APP="$unp/$APP_NAME"
}

verify_new_app() {
    local plist id ver rel
    if ! sig_ok "$NEW_APP"; then
        die "подпись программы из архива не сошлась с сертификатом выпуска; выпуск не принят"
    fi
    plist="$NEW_APP/Contents/Info.plist"
    id="$(plist_get "$plist" CFBundleIdentifier)" || id=""
    ver="$(plist_get "$plist" CFBundleShortVersionString)" || ver=""
    rel="$(plist_get "$plist" CFBundleVersion)" || rel=""
    [ "$id" = "$BUNDLE_ID" ] || die "идентификатор программы из архива не совпал с описанием; выпуск не принят"
    [ "$ver" = "$M_VER" ] || die "версия программы из архива не совпала с описанием; выпуск не принят"
    [ "$rel" = "$M_REL" ] || die "номер выпуска программы из архива не совпал с описанием; выпуск не принят"
}

# --- программа должна быть закрыта (шаг 11) -------------------------------------------------

# Поиск процессов с именем программы у этого пользователя: код и вывод pgrep как есть.
find_procs() {  # find_procs <uid>
    pgrep -U "$1" -x "$EXE_NAME"
}

# Отказ, если программа запущена или определить это не удалось. Откуда запущен процесс, не разбирается.
require_closed() {
    local uid out rc=0 line pids=""
    uid="$(id -u)" || die "не удалось определить, запущена ли программа; установка остановлена"
    [[ "$uid" =~ $RE_PIDS ]] || die "не удалось определить, запущена ли программа; установка остановлена"
    out="$(find_procs "$uid")" || rc=$?
    if [ "$rc" -eq 1 ] && [ -z "$out" ]; then
        return 0
    fi
    if [ "$rc" -ne 0 ] || [ -z "$out" ]; then
        die "не удалось определить, запущена ли программа; установка остановлена"
    fi
    while IFS= read -r line; do
        [[ "$line" =~ $RE_PIDS ]] || die "не удалось определить, запущена ли программа; установка остановлена"
        pids="${pids} ${line}"
    done <<PGREP_OUT
${out}
PGREP_OUT
    die "программа запущена (процессы:${pids}). Выйдите из неё через меню в строке меню и повторите. Установщик сам программу не останавливает."
}

# --- замена (шаг 12) ------------------------------------------------------------------------

dir_ident() {  # dir_ident <каталог>: «устройство:inode» либо пусто при любой неясности
    local v
    v="$(stat -f '%d:%i' "$1" 2>/dev/null)" || v=""
    if [[ "$v" =~ $RE_IDENT ]]; then
        printf '%s' "$v"
    fi
}

# Вид замены выбирается по состоянию, запомненному и подтверждённому на шаге 12, а не по тому,
# что видно сейчас. После каждого переименования проверяется, что на месте оказался именно тот каталог.
replace_app() {
    local new_ident got
    new_ident="$(dir_ident "$NEW_APP")"
    [ -n "$new_ident" ] || die "не удалось опознать распакованную программу; установка остановлена, ничего не изменено"

    local app_st prev_st
    list_apps_dir
    app_st="$(name_state "$APP_NAME")" || exit 1
    prev_st="$(name_state "$APP_NAME.previous")" || exit 1
    if [ "$INST_STATE" = "нет" ]; then
        if [ "$app_st" != "нет" ]; then
            die "на месте установки появилась программа, пока шла проверка выпуска; она не тронута. Повторите установку."
        fi
        if [ "$prev_st" != "нет" ]; then
            die "рядом с местом установки появился ${PREV}; ничего не тронуто. Разберитесь с ним вручную и повторите."
        fi
        STAGE="ставлю"
        mv "$NEW_APP" "$APP" || die "не удалось поставить программу в ${APP}"
        got="$(dir_ident "$APP")"
        [ "$got" = "$new_ident" ] \
            || die "не удалось подтвердить, что на месте установки оказалась именно проверенная программа. Ничего не удалено; проверьте каталог: ls -la \"${APPS_DIR}\""
        STAGE="готово"
        return 0
    fi

    if [ "$app_st" != "есть" ]; then
        die "установленная программа пропала с места установки, пока шла проверка выпуска; ничего не тронуто. Повторите установку."
    fi
    if [ "$prev_st" != "нет" ]; then
        die "рядом с установленной программой появился ${PREV}; ничего не тронуто. Уберите его вручную и повторите."
    fi
    STAGE="заменяю"
    mv "$APP" "$PREV" || die "не удалось отодвинуть установленную программу; проверьте, что она на месте: ls -la \"${APPS_DIR}\""
    got="$(dir_ident "$PREV")"
    [ "$got" = "$INST_IDENT" ] \
        || die "не удалось подтвердить, что установленная программа отодвинута в ${PREV}. Ничего не удалено; проверьте каталог: ls -la \"${APPS_DIR}\""
    if ! mv "$NEW_APP" "$APP"; then
        if mv "$PREV" "$APP"; then
            if [ "$(dir_ident "$APP")" = "$INST_IDENT" ]; then
                die "не удалось поставить новую программу; прежняя возвращена на место"
            fi
            die "не удалось поставить новую программу; прежнюю установщик вернул, но убедиться в этом не смог. Проверьте: ls -la \"${APPS_DIR}\""
        fi
        die "не удалось поставить новую программу и вернуть прежнюю. Посмотрите каталог: ls -la \"${APPS_DIR}\". Если ${APP} нет, а ${PREV} есть — верните прежнюю: mv \"${PREV}\" \"${APP}\""
    fi
    got="$(dir_ident "$APP")"
    [ "$got" = "$new_ident" ] \
        || die "не удалось подтвердить, что новая программа встала на место ${APP}. Прежняя лежит в ${PREV}, ничего не удалено; проверьте каталог: ls -la \"${APPS_DIR}\""
    STAGE="готово"
    if ! rm -rf "$PREV"; then
        warn "новая программа поставлена, но прежнюю копию удалить не удалось. Удалите её: rm -rf \"${PREV}\""
    fi
}

# --- запуск (шаг 13) ---------------------------------------------------------------------------

launch_app() {
    if [ "$LAUNCH" -eq 1 ]; then
        if open "$APP"; then
            info "Запрос на запуск программы отправлен."
        else
            warn "не удалось запустить программу; откройте её сами: open \"${APP}\""
        fi
    else
        info "Программа не запущена. Чтобы запустить: open \"${APP}\""
    fi
}

STAGE="проверяю"   # проверяю | ставлю | заменяю | готово

on_signal() {  # on_signal <код>
    case "$STAGE" in
        заменяю)
            echo "Установка прервана во время замены. Если программы на месте нет, прежняя копия лежит рядом: mv \"${PREV}\" \"${APP}\"" >&2
            ;;
        ставлю | готово)
            echo "Установка прервана. Проверьте, что программа на месте: ls -la \"${APPS_DIR}\"" >&2
            ;;
        *)
            echo "Установка прервана до замены: установленная программа не изменена." >&2
            ;;
    esac
    exit "$1"
}

# --- основная часть ----------------------------------------------------------------------------

main() {
    local was_text

    PATH=/usr/bin:/bin:/usr/sbin:/sbin
    export PATH
    # Переменные окружения, которые меняют доверенные сертификаты или настройки openssl.
    unset CURL_CA_BUNDLE SSL_CERT_FILE SSL_CERT_DIR OPENSSL_CONF || true
    # Раскраска вывода ls попала бы в перечень имён.
    unset CLICOLOR CLICOLOR_FORCE LSCOLORS || true

    parse_args "$@"
    check_cert
    local os
    os="$(uname -s)" || die "не удалось определить систему"
    [ "$os" = "Darwin" ] || die "установщик рассчитан на macOS"
    case "${HOME:-}" in
        /?*) ;;
        *) die "переменная HOME пуста или не похожа на полный путь; установка остановлена" ;;
    esac
    case "$APPS_DIR" in /?*) ;; *) die "каталог установки задан неверно; установка остановлена" ;; esac
    case "$STATE_DIR" in /?*) ;; *) die "каталог состояния задан неверно; установка остановлена" ;; esac

    APP="$APPS_DIR/$APP_NAME"
    PREV="$APP.previous"

    trap cleanup EXIT
    trap 'on_signal 130' INT
    trap 'on_signal 143' TERM
    trap 'on_signal 129' HUP

    mkdir -p "$APPS_DIR" || die "не удалось создать каталог ${APPS_DIR}"
    acquire_lock                                 # 1
    refuse_leftovers                             # 2
    require_known_installed                      # 3

    WORK="$(mktemp -d "$APPS_DIR/.raskladka-install.XXXXXX")" || die "не удалось создать рабочий каталог в ${APPS_DIR}"

    resolve_tag                                  # 4
    fetch_and_verify_manifest                    # 5
    parse_manifest                               # 6
    compare_release                              # 7

    if [ "$INST_STATE" = "нет" ]; then
        was_text="нет"
    else
        was_text="${INST_VER} (выпуск ${INST_REL})"
    fi

    if [ "$ACTION" = "same" ]; then
        info "Уже стоит: ${INST_VER} (выпуск ${INST_REL}). Ничего не менял."
        return 0
    fi

    require_closed                               # 11, первая проверка: до загрузки архива
    fetch_archive                                # 8
    unpack_archive                               # 9
    verify_new_app                               # 10
    recheck_installed                            # 12
    require_closed                               # 11, вторая проверка: непосредственно перед заменой
    replace_app                                  # 12
    launch_app                                   # 13

    info "Было: ${was_text}; стало: ${M_VER} (выпуск ${M_REL})."
}

main "$@"; exit $?
