#!/bin/bash
# Подписывает собранную без подписи программу ключом выпуска и готовит четыре файла выпуска.
#   scripts/build-app.sh --no-sign
#   scripts/sign-release.sh [--key-dir <каталог>] [--out <каталог>]
# По умолчанию: --key-dir $HOME/.raskladka-release, --out dist. Запускать на Маке из корня дерева.
# Нужны: build/Raskladka.app без подписи, build/COMMIT (40 знаков 0-9a-f), файлы VERSION и RELEASE.
# Результат в <out>: Raskladka-<версия>.zip, .manifest, .manifest.sig, install.sh.
# Каталог <out> не должен существовать: комплект готовится в соседнем каталоге
# <родитель out>/.<имя out>.partial.XXXXXX (mktemp -d) и становится <out> одним переименованием, так что
# полузаписанного выпуска не бывает. Чужие каталоги с похожими именами скрипт не трогает: убирает только тот,
# который создал сам.
# build/Raskladka.app остаётся неподписанной: подписывается и архивируется её копия во временном
# каталоге, поэтому после сбоя на любом шаге подпись можно повторить без пересборки.
# Одновременно работает один запуск: в <key-dir> берётся замок sign.lock (каталог с файлом pid). Живой
# владелец — отказ; замок умершего владельца снимается.
#
# Пароль ключа: с терминала без эха либо одна строка из стандартного ввода. Он лежит только в
# переменной оболочки (не экспортируется) и уходит в openssl через стандартный ввод по конвейеру
# из встроенной printf: ни в аргументах процессов, ни в файлах, ни в окружении дочерних процессов.
# Расшифрованный ключ на диск не пишется: он попадает только в .p12 со случайным одноразовым
# паролем во временной связке. Связка и каталоги удаляются при обычном выходе, при ошибке и при
# сигналах INT, TERM, HUP; список связок пользователя возвращается и в конце сверяется с исходным
# (так же связка по умолчанию). У каждого ресурса (замок, список связок, временная связка, рабочий каталог,
# каталог комплекта) свой признак владения: он выставляется после успешного создания и сбрасывается после
# успешного освобождения. Список связок обработчик выхода трогает, только если исходный список прочитан
# полностью, не пуст и записан в <key-dir>/keychain-list.saved (рядом — keychain-list.saved.count с числом
# записей), и только если этот запуск его менял. Связка по умолчанию читается с проверкой кода: отказ
# команды — ошибка, не пустая строка. Обработчик выхода на время уборки игнорирует повторные INT, TERM, HUP.
# Принудительное завершение (KILL) и выключение питания уборку не дают: следующий запуск восстановит список
# из keychain-list.saved, прочитает его обратно и сверит; временная связка и рабочий каталог прерванного
# запуска при этом могут остаться на диске, скрипт их не ищет и не удаляет — их убирают вручную.
# После успешного переименования в <out> работа считается выполненной: сбой последующей уборки — только
# предупреждение в stderr, код возврата 0.
# Спецификация: docs/12-release-protocol.md. Только bash 3.2.
set -euo pipefail
umask 077
export LC_ALL=C

START_DIR="$PWD"
absolute() {
    case "$1" in
        /*) printf '%s' "$1" ;;
        *) printf '%s/%s' "$START_DIR" "$1" ;;
    esac
}

KEY_DIR="$HOME/.raskladka-release"
OUT_DIR="dist"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --key-dir | --out)
            [[ $# -ge 2 && -n "$2" ]] || { echo "Ошибка: у $1 нет значения" >&2; exit 2; }
            if [[ "$1" == "--key-dir" ]]; then KEY_DIR="$2"; else OUT_DIR="$2"; fi
            shift 2
            ;;
        -h | --help)
            echo "Использование: scripts/sign-release.sh [--key-dir <каталог>] [--out <каталог>]"
            exit 0
            ;;
        *)
            echo "Ошибка: неизвестный аргумент: $1" >&2
            exit 2
            ;;
    esac
done
KEY_DIR="$(absolute "$KEY_DIR")"
OUT_DIR="$(absolute "$OUT_DIR")"
cd "$(dirname "$0")/.."

BUNDLE_ID="io.github.iszver2.raskladka"
APP="build/Raskladka.app"
KEY_FILE="$KEY_DIR/release-key.pem"
CERT_FILE="$KEY_DIR/release-cert.pem"
RE_NUM='(0|[1-9][0-9]{0,3})'
RE_VER="^${RE_NUM}\\.${RE_NUM}\\.${RE_NUM}\$"
RE_REL='^[1-9][0-9]{0,5}$'
RE_COMMIT='^[0-9a-f]{40}$'
PLIST="$APP/Contents/Info.plist"

RE_PID='^[1-9][0-9]*$'

PW=""
KC_PW=""
P12_PW=""
TMPD=""            # рабочий каталог: признак владения — непустое значение (после успешного mktemp)
KC=""
KC_MADE=0          # 1 — временная связка создана и ещё не удалена
ORIG_RAW=""
ORIG=()            # исходный список связок; заполняется только после полного чтения и сохранения
DEF_ORIG=""
DEF_READ=0
SAVED_FILE="$KEY_DIR/keychain-list.saved"
COUNT_FILE="$KEY_DIR/keychain-list.saved.count"
SAVED_WRITTEN=0    # 1 — исходный список прочитан, не пуст и записан в SAVED_FILE
LIST_CHANGED=0     # 1 — этот запуск начал менять список связок и ещё не вернул его
SIGN_APP=""
PARTIAL=""         # каталог комплекта: признак владения — непустое значение (после успешного mktemp)
LOCK_DIR="$KEY_DIR/sign.lock"
LOCK_HELD=0
RENAMED=0          # 1 — комплект переименован в <out>: дальше сбои уборки только предупреждают
FINISHED=0         # 1 — итоговая уборка выполнена явно, обработчик выхода ничего не повторяет
PARSED=()

die() {
    echo "Ошибка: $*" >&2
    exit 1
}

# Сообщение о сбое уборки: до выкладки комплекта это ошибка, после — предупреждение.
msg_fail() {
    if [[ $RENAMED -eq 1 ]]; then
        echo "Внимание: $*" >&2
    else
        echo "Ошибка: $*" >&2
    fi
}

# --- уборка ---------------------------------------------------------------------------------------

# parse_list <вывод security list-keychains>: в PARSED — связки по одной (без кавычек и отступов).
parse_list() {
    local line
    PARSED=()
    while IFS= read -r line; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%\"}"
        line="${line#\"}"
        if [[ -n "$line" ]]; then
            PARSED[${#PARSED[@]}]="$line"
        fi
    done <<LIST_TEXT
$1
LIST_TEXT
}

restore_list() {
    [[ $SAVED_WRITTEN -eq 1 && ${#ORIG[@]} -gt 0 ]] || return 1
    security list-keychains -d user -s "${ORIG[@]}" >/dev/null 2>&1 </dev/null || return 1
    return 0
}

# Временная связка, список связок и файл keychain-list.saved. Каждый шаг делается, только пока его признак
# стоит; признак сбрасывается после успешного освобождения. Возвращает 1, если что-то не удалось.
release_keychain_and_list() {
    local st=0 now def list_ok def_ok
    PW=""
    KC_PW=""
    P12_PW=""
    if [[ $SAVED_WRITTEN -eq 1 && $LIST_CHANGED -eq 1 ]]; then
        restore_list || st=1
    fi
    if [[ $KC_MADE -eq 1 ]]; then
        if security delete-keychain "$KC" >/dev/null 2>&1 </dev/null; then
            KC_MADE=0
        else
            msg_fail "не удалось удалить временную связку ${KC}"
            st=1
        fi
        if [[ $SAVED_WRITTEN -eq 1 && $LIST_CHANGED -eq 1 ]]; then
            restore_list || st=1
        fi
    fi
    if [[ $SAVED_WRITTEN -eq 1 ]]; then
        list_ok=1
        def_ok=1
        if ! now="$(security list-keychains -d user </dev/null 2>/dev/null)" || [[ "$now" != "$ORIG_RAW" ]]; then
            msg_fail "список связок ключей не совпал с исходным после работы"
            list_ok=0
            st=1
        fi
        if [[ $DEF_READ -eq 1 ]]; then
            if ! def="$(security default-keychain -d user </dev/null 2>/dev/null)"; then
                msg_fail "не удалось прочитать связку по умолчанию, сверить её с исходной нельзя"
                def_ok=0
                st=1
            elif [[ "$def" != "$DEF_ORIG" ]]; then
                msg_fail "связка по умолчанию изменилась: было «${DEF_ORIG}», стало «${def}»"
                def_ok=0
                st=1
            fi
        fi
        # Файл с исходным списком нужен следующему запуску, пока список не вернулся: удаляем его только
        # если список и связка по умолчанию совпали с исходными (даже если временную связку удалить не вышло).
        if [[ $list_ok -eq 1 && $def_ok -eq 1 ]]; then
            # Сначала файл со списком (по нему следующий запуск решает, что восстанавливать), потом счётчик.
            if rm -f "$SAVED_FILE" && [[ ! -e "$SAVED_FILE" && ! -L "$SAVED_FILE" ]]; then
                SAVED_WRITTEN=0
                LIST_CHANGED=0
                if ! rm -f "$COUNT_FILE" || [[ -e "$COUNT_FILE" || -L "$COUNT_FILE" ]]; then
                    msg_fail "не удалось удалить ${COUNT_FILE}"
                    st=1
                fi
            else
                msg_fail "не удалось удалить ${SAVED_FILE}"
                st=1
            fi
        fi
    fi
    return "$st"
}

remove_tmpd() {
    [[ -n "$TMPD" ]] || return 0
    if [[ $KC_MADE -eq 1 ]]; then
        msg_fail "рабочий каталог ${TMPD} оставлен: в нём лежит временная связка, которую не удалось удалить"
        return 1
    fi
    if rm -rf "$TMPD" && [[ ! -e "$TMPD" && ! -L "$TMPD" ]]; then
        TMPD=""
        return 0
    fi
    msg_fail "не удалось удалить рабочий каталог ${TMPD}"
    return 1
}

remove_partial() {
    [[ -n "$PARTIAL" ]] || return 0
    if rm -rf "$PARTIAL" && [[ ! -e "$PARTIAL" && ! -L "$PARTIAL" ]]; then
        PARTIAL=""
        return 0
    fi
    msg_fail "не удалось удалить каталог комплекта ${PARTIAL}"
    return 1
}

# Замок снимается, только если он наш: pid в нём — этот процесс.
release_lock() {
    local cur
    [[ $LOCK_HELD -eq 1 ]] || return 0
    cur="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
    if [[ "$cur" != "$$" ]]; then
        LOCK_HELD=0
        msg_fail "замок ${LOCK_DIR} уже не наш (в нём pid «${cur}»); не трогаю"
        return 1
    fi
    if rm -rf "$LOCK_DIR" && [[ ! -e "$LOCK_DIR" && ! -L "$LOCK_DIR" ]]; then
        LOCK_HELD=0
        return 0
    fi
    msg_fail "не удалось снять замок ${LOCK_DIR}"
    return 1
}

cleanup() {
    local rc=$?
    # Повторные INT, TERM, HUP на время уборки игнорируются: второй сигнал не должен её прервать.
    trap '' INT TERM HUP
    if [[ $FINISHED -eq 1 ]]; then
        exit "$rc"
    fi
    release_keychain_and_list || { [[ $rc -ne 0 ]] || rc=1; }
    remove_partial || { [[ $rc -ne 0 ]] || rc=1; }
    remove_tmpd || { [[ $rc -ne 0 ]] || rc=1; }
    release_lock || { [[ $rc -ne 0 ]] || rc=1; }
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# --- замок: одновременно работает один запуск ----------------------------------------------------------

# owner_state <pid>: 0 — процесс жив, 1 — его нет или он зомби, 2 — неизвестно.
owner_state() {
    local out rc=0 pid st extra
    out="$(ps -o pid=,stat= -p "$1" 2>/dev/null </dev/null)" || rc=$?
    if [[ $rc -eq 1 && -z "$out" ]]; then
        return 1
    fi
    [[ $rc -eq 0 ]] || return 2
    [[ "$out" != *$'\n'* ]] || return 2
    pid=""
    st=""
    extra=""
    read -r pid st extra <<OWNER_PS || return 2
$out
OWNER_PS
    if [[ "$pid" != "$1" || -z "$st" || -n "$extra" ]]; then
        return 2
    fi
    case "$st" in
        Z*) return 1 ;;
    esac
    return 0
}

write_lock_pid() {
    if ! printf '%s\n' "$$" > "$LOCK_DIR/pid"; then
        rmdir "$LOCK_DIR" 2>/dev/null || rm -rf "$LOCK_DIR" || true
        die "не удалось записать замок в ${LOCK_DIR}"
    fi
    LOCK_HELD=1
}

acquire_lock() {
    local pid tries stale rc
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        write_lock_pid
        return 0
    fi
    # Замок уже есть. Файл pid мог ещё не успеть появиться — подождём до секунды.
    pid=""
    tries=0
    while [[ $tries -lt 5 ]]; do
        pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
        [[ -n "$pid" ]] && break
        tries=$((tries + 1))
        sleep 0.2
    done
    if [[ "$pid" =~ $RE_PID ]]; then
        rc=0
        owner_state "$pid" || rc=$?
        case "$rc" in
            0) die "подпись уже выполняется (процесс ${pid}). Дождитесь её окончания и повторите. Если под этим номером теперь чужой процесс, уберите ${LOCK_DIR} вручную." ;;
            1) ;;
            *) die "не удалось определить, жив ли процесс ${pid}, державший замок ${LOCK_DIR}; замок не тронут" ;;
        esac
    fi
    # Замок умершего владельца: переименованием забираем его себе и удаляем.
    stale="$KEY_DIR/sign.lock.stale.$$"
    if mv "$LOCK_DIR" "$stale" 2>/dev/null; then
        rm -rf "$stale" || die "не удалось убрать замок умершего владельца ${stale}"
    fi
    mkdir "$LOCK_DIR" 2>/dev/null || die "не удалось взять замок ${LOCK_DIR}: его держит другой процесс. Повторите позже."
    write_lock_pid
}

# --- 1. проверка входа -------------------------------------------------------------------------------

[[ "$(uname -s)" == "Darwin" ]] || die "скрипт рассчитан на macOS"
[[ -d "$KEY_DIR" ]] || die "нет каталога ключа ${KEY_DIR}"
acquire_lock

# Прошлый запуск не дошёл до конца (его убили или выключили питание): первым делом возвращаем
# список связок, сохранённый до его первого изменения. Замок уже наш, значит, прошлый владелец мёртв.
if [[ -e "$SAVED_FILE" || -L "$SAVED_FILE" ]]; then
    [[ -f "$SAVED_FILE" && ! -L "$SAVED_FILE" ]] || die "${SAVED_FILE} не обычный файл; список связок не тронут. Проверьте его вручную: security list-keychains -d user"
    # Файл читается целиком с проверкой кода, и только потом разбирается: ошибка чтения посередине не должна
    # дать неполный список. Число записей сверяется с отдельным файлом-счётчиком.
    saved_raw="$(cat "$SAVED_FILE")" || die "не удалось прочитать ${SAVED_FILE}; список связок не тронут"
    [[ -f "$COUNT_FILE" && ! -L "$COUNT_FILE" ]] \
        || die "рядом с ${SAVED_FILE} нет файла-счётчика ${COUNT_FILE}: целостность списка проверить нельзя; список связок не тронут, файлы оставлены. Проверьте вручную: security list-keychains -d user"
    saved_count="$(cat "$COUNT_FILE")" || die "не удалось прочитать ${COUNT_FILE}; список связок не тронут"
    [[ "$saved_count" =~ ^[1-9][0-9]{0,3}$ ]] \
        || die "в ${COUNT_FILE} не число записей: «${saved_count}»; список связок не тронут, файлы оставлены. Проверьте вручную: security list-keychains -d user"
    parse_list "$saved_raw"
    SAVED_LIST=("${PARSED[@]+"${PARSED[@]}"}")
    [[ ${#SAVED_LIST[@]} -eq $saved_count ]] \
        || die "в ${SAVED_FILE} записей ${#SAVED_LIST[@]}, а по ${COUNT_FILE} должно быть ${saved_count}: файл неполный или испорчен; список связок не тронут, файлы оставлены. Проверьте вручную: security list-keychains -d user"
    [[ ${#SAVED_LIST[@]} -gt 0 ]] || die "${SAVED_FILE} пуст; восстановить список связок нечем. Проверьте его вручную: security list-keychains -d user"
    # Список из файла применяется, только если каждая названная в нём связка существует:
    # испорченный файл не должен подменить список поиска несуществующими путями.
    for saved_item in "${SAVED_LIST[@]}"; do
        case "$saved_item" in
            /*) ;;
            *) die "в ${SAVED_FILE} есть запись, не похожая на полный путь; список связок не тронут, файл оставлен. Проверьте вручную: security list-keychains -d user" ;;
        esac
        [[ -f "$saved_item" && ! -L "$saved_item" ]] \
            || die "в ${SAVED_FILE} названа связка, которой нет: ${saved_item}. Список связок не тронут, файл оставлен. Проверьте вручную: security list-keychains -d user"
    done
    security list-keychains -d user -s "${SAVED_LIST[@]}" >/dev/null 2>&1 </dev/null \
        || die "не удалось восстановить список связок из ${SAVED_FILE}; файл оставлен"
    now_raw="$(security list-keychains -d user </dev/null 2>/dev/null)" \
        || die "список связок восстановлен, но прочитать его обратно не удалось; ${SAVED_FILE} оставлен"
    parse_list "$now_raw"
    [[ ${#PARSED[@]} -gt 0 ]] || die "после восстановления список связок пуст; ${SAVED_FILE} оставлен. Проверьте вручную: security list-keychains -d user"
    want_text="$(printf '%s\n' "${SAVED_LIST[@]}")"
    have_text="$(printf '%s\n' "${PARSED[@]}")"
    [[ "$have_text" == "$want_text" ]] \
        || die "после восстановления список связок не совпал с ${SAVED_FILE}; файл оставлен. Проверьте вручную: security list-keychains -d user"
    rm -f "$SAVED_FILE" && [[ ! -e "$SAVED_FILE" ]] || die "список связок восстановлен и сверен, но ${SAVED_FILE} удалить не удалось"
    rm -f "$COUNT_FILE" && [[ ! -e "$COUNT_FILE" ]] || die "список связок восстановлен и сверен, но ${COUNT_FILE} удалить не удалось"
    {
        echo "Прошлый запуск не дошёл до конца: список связок ключей восстановлен из ${SAVED_FILE} и сверён."
        echo "Временная связка и рабочие каталоги прошлого запуска могли остаться; скрипт их не ищет и не удаляет:"
        echo "  - ${TMPDIR:-/tmp}/raskladka-sign.* (внутри — release.keychain-db, временная связка);"
        echo "  - рядом с каталогом выпуска прошлого запуска: .<имя каталога выпуска>.partial.*."
        echo "Проверьте и уберите вручную, если они есть."
    } >&2
    unset SAVED_LIST saved_raw saved_count now_raw want_text have_text
fi
[[ -f VERSION ]] || die "нет файла VERSION"
[[ -f RELEASE ]] || die "нет файла RELEASE"
VERSION="$(cat VERSION)"
RELEASE="$(cat RELEASE)"
[[ "$VERSION" =~ $RE_VER ]] || die "VERSION не похож на X.Y.Z (числа без ведущих нулей, до 9999): «${VERSION}»"
[[ "$RELEASE" =~ $RE_REL ]] || die "RELEASE должен быть целым от 1 до 999999 без ведущих нулей: «${RELEASE}»"

ARCHIVE="Raskladka-${VERSION}.zip"
OUT_FILES=("$ARCHIVE" "Raskladka-${VERSION}.manifest" "Raskladka-${VERSION}.manifest.sig" "install.sh")
if [[ -e "$OUT_DIR" || -L "$OUT_DIR" ]]; then
    die "${OUT_DIR} уже существует; опубликованные файлы не заменяются. Укажите другой --out. Ничего не сделано."
fi

[[ -d "$APP" ]] || die "нет ${APP}: сначала scripts/build-app.sh --no-sign"
[[ -f "$PLIST" ]] || die "в ${APP} нет Info.plist"
[[ -f "$KEY_FILE" ]] || die "нет закрытого ключа ${KEY_FILE}"
[[ -f "$CERT_FILE" ]] || die "нет сертификата ${CERT_FILE}"

sign_out=""
sign_rc=0
sign_out="$(codesign -dv "$APP" 2>&1 </dev/null)" || sign_rc=$?
if [[ $sign_rc -eq 0 ]]; then
    die "${APP} уже подписана: подписывать нужно сборку после scripts/build-app.sh --no-sign"
fi
[[ "$sign_out" == *"not signed at all"* ]] || die "не удалось определить, что ${APP} не подписана: ${sign_out}"

plist_get() {
    /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null </dev/null
}
P_ID="$(plist_get CFBundleIdentifier)" || die "в Info.plist нет CFBundleIdentifier"
P_VER="$(plist_get CFBundleShortVersionString)" || die "в Info.plist нет CFBundleShortVersionString"
P_REL="$(plist_get CFBundleVersion)" || die "в Info.plist нет CFBundleVersion"
P_MIN="$(plist_get LSMinimumSystemVersion)" || die "в Info.plist нет LSMinimumSystemVersion"
[[ "$P_ID" == "$BUNDLE_ID" ]] || die "идентификатор в Info.plist («${P_ID}») не ${BUNDLE_ID}"
[[ "$P_VER" == "$VERSION" ]] || die "версия в Info.plist («${P_VER}») не совпадает с VERSION («${VERSION}»); пересоберите программу"
[[ "$P_REL" == "$RELEASE" ]] || die "номер выпуска в Info.plist («${P_REL}») не совпадает с RELEASE («${RELEASE}»); пересоберите программу"

# min_macos: «14», «14.0» или «14.0.0» -> «14.0»; ненулевая третья часть потерялась бы молча.
if [[ "$P_MIN" =~ ^${RE_NUM}$ ]]; then
    MIN_MACOS="${P_MIN}.0"
elif [[ "$P_MIN" =~ ^${RE_NUM}\.${RE_NUM}$ ]]; then
    MIN_MACOS="$P_MIN"
elif [[ "$P_MIN" =~ ^${RE_NUM}\.${RE_NUM}\.0$ ]]; then
    MIN_MACOS="${P_MIN%.0}"
else
    die "LSMinimumSystemVersion («${P_MIN}») не приводится к виду ЧИСЛО.ЧИСЛО"
fi

[[ -f build/COMMIT ]] || die "нет build/COMMIT: коммит, из которого собрана программа, неизвестен"
COMMIT="$(cat build/COMMIT)"
[[ "$COMMIT" =~ $RE_COMMIT ]] || die "в build/COMMIT должны быть 40 знаков 0-9a-f"

# Блок параметров установщика разбирается текстом, не исполняется.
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
der_sha256() { # <PEM на стандартном вводе>
    openssl x509 -outform DER 2>/dev/null | shasum -a 256 | awk '{print $1}'
}

KEY_CERT_SHA256="$(der_sha256 < "$CERT_FILE")"
[[ "$KEY_CERT_SHA256" =~ ^[0-9a-f]{64}$ ]] || die "сертификат ${CERT_FILE} не разбирается"
for inst in scripts/install.sh "$APP/Contents/Resources/install.sh"; do
    [[ -f "$inst" ]] || die "нет ${inst}"
    pem="$(extract_cert "$inst")" || die "в ${inst} не удалось разобрать CERT_PEM (нужна ровно одна запись в блоке параметров)"
    [[ -n "$pem" ]] || die "в ${inst} CERT_PEM пуст: вшейте сертификат выпуска"
    inst_sha256="$(printf '%s\n' "$pem" | der_sha256)"
    [[ "$inst_sha256" =~ ^[0-9a-f]{64}$ ]] || die "CERT_PEM в ${inst} не разбирается как сертификат"
    [[ "$inst_sha256" == "$KEY_CERT_SHA256" ]] \
        || die "CERT_PEM в ${inst} не совпадает с ${CERT_FILE}: установщик не поверит этому ключу"
done
cmp -s scripts/install.sh "$APP/Contents/Resources/install.sh" \
    || die "установщик внутри программы отличается от scripts/install.sh; пересоберите программу"

CERT_SHA1="$(openssl x509 -in "$CERT_FILE" -outform DER | shasum -a 1 | awk '{print $1}')"
[[ "$CERT_SHA1" =~ ^[0-9a-f]{40}$ ]] || die "не удалось вычислить отпечаток SHA-1"
REQUIREMENT="identifier \"${BUNDLE_ID}\" and certificate leaf = H\"${CERT_SHA1}\""

# --- 2. пароль ---------------------------------------------------------------------------------------------

if [[ -t 0 ]]; then
    printf 'Пароль ключа выпуска: ' >&2
    IFS= read -r -s PW || die "пароль не прочитан"
    printf '\n' >&2
else
    IFS= read -r PW || [[ -n "$PW" ]] || die "в стандартном вводе нет пароля"
fi
[[ -n "$PW" ]] || die "пустой пароль"

# --- 3. временный каталог и связка -----------------------------------------------------------------

# Исходный список читается целиком, проверяется и записывается на диск (права 600) до любого изменения:
# только после этого обработчик выхода получает право его восстанавливать (SAVED_WRITTEN).
orig_raw="$(security list-keychains -d user </dev/null)" || die "не удалось прочитать список связок ключей"
DEF_ORIG="$(security default-keychain -d user </dev/null 2>/dev/null)" || die "не удалось прочитать связку по умолчанию"
[[ -n "$DEF_ORIG" ]] || die "связка по умолчанию пуста: сверять в конце нечего"
DEF_READ=1
parse_list "$orig_raw"
[[ ${#PARSED[@]} -gt 0 ]] || die "список связок ключей пользователя пуст: нечего восстанавливать"
saved_text="$(printf '%s\n' "${PARSED[@]}")"
# Счётчик записей — отдельный файл рядом; он встаёт на место раньше списка, так что у каждого файла списка
# счётчик есть. Оба файла перечитываются с проверкой кода.
printf '%s\n' "$saved_text" > "$SAVED_FILE.new" || { rm -f "$SAVED_FILE.new" "$COUNT_FILE.new"; die "не удалось записать ${SAVED_FILE}"; }
printf '%s\n' "${#PARSED[@]}" > "$COUNT_FILE.new" || { rm -f "$SAVED_FILE.new" "$COUNT_FILE.new"; die "не удалось записать ${COUNT_FILE}"; }
chmod 600 "$SAVED_FILE.new" "$COUNT_FILE.new" || { rm -f "$SAVED_FILE.new" "$COUNT_FILE.new"; die "не удалось выставить права на ${SAVED_FILE}"; }
mv "$COUNT_FILE.new" "$COUNT_FILE" || { rm -f "$SAVED_FILE.new" "$COUNT_FILE.new"; die "не удалось записать ${COUNT_FILE}"; }
mv "$SAVED_FILE.new" "$SAVED_FILE" || { rm -f "$SAVED_FILE.new"; die "не удалось записать ${SAVED_FILE}"; }
written_text="$(cat "$SAVED_FILE")" || die "не удалось перечитать ${SAVED_FILE}"
[[ "$written_text" == "$saved_text" ]] || die "${SAVED_FILE} после записи не совпал с исходным списком"
written_count="$(cat "$COUNT_FILE")" || die "не удалось перечитать ${COUNT_FILE}"
[[ "$written_count" == "${#PARSED[@]}" ]] || die "${COUNT_FILE} после записи не совпал с числом записей"
ORIG_RAW="$orig_raw"
ORIG=("${PARSED[@]}")
SAVED_WRITTEN=1

TMPD="$(mktemp -d "${TMPDIR:-/tmp}/raskladka-sign.XXXXXX")" || die "не удалось создать временный каталог"
chmod 700 "$TMPD" || die "не удалось выставить права на ${TMPD}"
# Подписывается копия: build/Raskladka.app остаётся неподписанной.
mkdir "$TMPD/stage" || die "не удалось создать ${TMPD}/stage"
SIGN_APP="$TMPD/stage/Raskladka.app"
ditto --norsrc --noextattr --noacl "$APP" "$SIGN_APP" </dev/null || die "не удалось скопировать ${APP} для подписи"
KC="$TMPD/release.keychain-db"
KC_PW="$(openssl rand -hex 24)" || die "не удалось получить случайный пароль связки"
P12_PW="$(openssl rand -hex 24)" || die "не удалось получить случайный пароль контейнера"

# create-keychain сам добавляет связку в список поиска: с этого места список считается изменённым.
LIST_CHANGED=1
security create-keychain -p "$KC_PW" "$KC" >/dev/null 2>&1 </dev/null || die "не создалась временная связка"
KC_MADE=1
restore_list || die "не удалось вернуть список связок после создания временной"
security set-keychain-settings "$KC" >/dev/null 2>&1 </dev/null || die "не удалось настроить временную связку"
security unlock-keychain -p "$KC_PW" "$KC" >/dev/null 2>&1 </dev/null || die "временная связка не открылась"

# Ключ расшифровывается паролем из стандартного ввода openssl; .p12 защищён одноразовым паролем.
if ! printf '%s\n' "$PW" | openssl pkcs12 -export -inkey "$KEY_FILE" -in "$CERT_FILE" -name "Raskladka Release" \
    -passin stdin -passout "pass:${P12_PW}" -out "$TMPD/id.p12" >/dev/null 2>&1; then
    die "ключ не расшифровался: неверный пароль, повреждённый файл или ключ не от этого сертификата"
fi
security import "$TMPD/id.p12" -k "$KC" -P "$P12_PW" -T /usr/bin/codesign >/dev/null 2>&1 </dev/null \
    || die "не удалось импортировать ключ во временную связку"
security set-key-partition-list -S apple-tool:,apple: -s -k "$KC_PW" "$KC" >/dev/null 2>&1 </dev/null \
    || die "не удалось выдать codesign доступ к ключу"
rm -f "$TMPD/id.p12"
KC_PW=""
P12_PW=""

# --- 4–5. подпись программы ---------------------------------------------------------------------------------
# codesign находит сертификат только по списку поиска пользователя: временная связка добавляется в него.
security list-keychains -d user -s "${ORIG[@]}" "$KC" >/dev/null 2>&1 </dev/null \
    || die "не удалось добавить временную связку в список поиска"
codesign --force --sign "$CERT_SHA1" --keychain "$KC" --identifier "$BUNDLE_ID" --timestamp=none "$SIGN_APP" \
    >/dev/null 2>&1 </dev/null || die "codesign не подписал копию ${APP}"
codesign --verify --strict "-R=${REQUIREMENT}" "$SIGN_APP" >/dev/null 2>&1 </dev/null \
    || die "подпись программы не прошла проверку с требованием по отпечатку"
restore_list || die "не удалось вернуть список связок после подписи"

# --- 6–7. архив и описание ----------------------------------------------------------------------------------
# Комплект готовится рядом с <out>, на том же томе: итоговое переименование — одна операция. Каталог создаёт
# mktemp, поэтому чужой каталог с похожим именем не может быть принят за свой; признак владения (PARTIAL)
# выставляется после успешного создания и до переименования в <out> не обнуляется.
mkdir -p "$(dirname "$OUT_DIR")" || die "не удалось создать родительский каталог ${OUT_DIR}"
PARTIAL="$(mktemp -d "$(dirname "$OUT_DIR")/.$(basename "$OUT_DIR").partial.XXXXXX")" || die "не удалось создать каталог комплекта рядом с ${OUT_DIR}"
OUT_TMP="$PARTIAL"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$SIGN_APP" "$OUT_TMP/$ARCHIVE" </dev/null \
    || die "ditto не создал архив"
SIZE="$(stat -f %z "$OUT_TMP/$ARCHIVE")" || die "не удалось определить размер архива"
[[ "$SIZE" =~ ^[1-9][0-9]{0,7}$ ]] && (( SIZE <= 52428800 )) || die "размер архива вне пределов спецификации: ${SIZE}"
SHA256="$(shasum -a 256 "$OUT_TMP/$ARCHIVE" | awk '{print $1}')"
[[ "$SHA256" =~ ^[0-9a-f]{64}$ ]] || die "не удалось вычислить SHA-256 архива"

MANIFEST="$OUT_TMP/Raskladka-${VERSION}.manifest"
printf '%s\n' \
    "Raskladka release manifest v1" \
    "bundle_id=${BUNDLE_ID}" \
    "version=${VERSION}" \
    "release=${RELEASE}" \
    "archive=${ARCHIVE}" \
    "size=${SIZE}" \
    "sha256=${SHA256}" \
    "arch=arm64" \
    "min_macos=${MIN_MACOS}" \
    "commit=${COMMIT}" > "$MANIFEST"

# --- 8. подпись описания --------------------------------------------------------------------------------------
SIG="$MANIFEST.sig"
printf '%s\n' "$PW" | openssl dgst -sha256 -sign "$KEY_FILE" -passin stdin -out "$SIG" "$MANIFEST" >/dev/null 2>&1 \
    || die "openssl не подписал описание выпуска"
PW=""
[[ "$(stat -f %z "$SIG")" == "384" ]] || die "подпись описания не 384 байта"
openssl x509 -in "$CERT_FILE" -pubkey -noout > "$TMPD/pub.pem" 2>/dev/null || die "не удалось получить открытый ключ"
openssl dgst -sha256 -verify "$TMPD/pub.pem" -signature "$SIG" "$MANIFEST" >/dev/null 2>&1 \
    || die "подпись описания не проходит проверку открытым ключом сертификата"

# --- 9. установщик ----------------------------------------------------------------------------------------------------
cp scripts/install.sh "$OUT_TMP/install.sh" || die "не удалось скопировать install.sh в комплект"
chmod 755 "$OUT_TMP/install.sh" || die "не удалось выставить права на install.sh в комплекте"

# --- уборка связки, сверка списка, выкладка --------------------------------------------------------------
# Связка и список возвращаются и сверяются до выкладки: не вернулся список — комплект не выкладывается
# (каталог комплекта остаётся под уборкой обработчика выхода до самого переименования).
release_keychain_and_list || die "список связок ключей не совпал с исходным или уборка связки не удалась; файлы выпуска не выложены"
if [[ -e "$OUT_DIR" || -L "$OUT_DIR" ]]; then
    die "пока шла работа, появился ${OUT_DIR}; файлы не выложены"
fi
mv "$PARTIAL" "$OUT_DIR" || die "не удалось выложить ${OUT_DIR}"
RENAMED=1
PARTIAL=""

# Работа выполнена. Дальнейший сбой уборки временного — предупреждение, код возврата 0.
LEFT=""
remove_tmpd || LEFT="${LEFT} рабочий каталог ${TMPD};"
release_lock || LEFT="${LEFT} замок ${LOCK_DIR};"
FINISHED=1
if [[ -n "$LEFT" ]]; then
    echo "Внимание: комплект выложен в ${OUT_DIR}, но не удалось убрать:${LEFT} уберите вручную." >&2
fi

echo "Выпуск ${VERSION} (номер выпуска ${RELEASE}) подписан и выложен в ${OUT_DIR}:"
for f in "${OUT_FILES[@]}"; do
    echo "  ${f}"
done
echo "Архив: ${SIZE} байт, SHA-256 ${SHA256}"
echo "Коммит: ${COMMIT}"
echo "Сертификат: SHA-1 ${CERT_SHA1}"
echo "            SHA-256 ${KEY_CERT_SHA256}"
echo "Дальше: scripts/check-release.sh ${OUT_DIR} ${VERSION} build/Raskladka.app"
exit 0
