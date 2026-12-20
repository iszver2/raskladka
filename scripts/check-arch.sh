#!/usr/bin/env bash
# Проверки границ слоёв и запретов (docs/07-test-plan.md, «Проверки вне тестов»). Работает без Swift.
# Невозможность выполнить проверку не должна выглядеть как её успех: нет обязательного каталога или файла,
# либо grep завершился с кодом 2 и выше (у grep код 1 — «нет совпадений», это не ошибка) — код возврата 2
# с сообщением, а не «нарушений нет». Коды: 0 — нарушений нет, 1 — есть нарушения, 2 — проверка не выполнена.
set -uo pipefail
# Без этого проверка на Маке (bash 3.2, BSD grep) молча ничего бы не находила и выглядела успешной.
if (( BASH_VERSINFO[0] < 4 )) || ! printf 'a\n' | grep -qP 'a' 2>/dev/null; then
    echo "проверка слоёв рассчитана на Linux (bash 4+, GNU grep)" >&2
    exit 2
fi
FAIL=0
bad() { echo "НАРУШЕНИЕ: $1"; shift; printf '  %s\n' "$@"; FAIL=1; }
cannot() { echo "check-arch: $*" >&2; exit 2; }

# Корень дерева — относительно самого скрипта. Не удалось перейти — код 2: иначе проверялось бы то дерево,
# в котором скрипт случайно запущен.
SELF_DIR="$(dirname "$0")" || cannot "не удалось определить каталог скрипта"
cd "$SELF_DIR/.." || cannot "не удалось перейти в корень дерева (${SELF_DIR}/..)"
FILTER_TMP="$(mktemp)" || cannot "не удалось создать временный файл"
trap 'rm -f "$FILTER_TMP"' EXIT

# Обязательные каталоги и файл: без них проверять нечего.
INNER=(Sources/RaskladkaDomain Sources/RaskladkaApplication)
REQUIRED_DIRS=(Sources/RaskladkaDomain Sources/RaskladkaApplication Sources/RaskladkaInfrastructure Sources/RaskladkaApp)
for d in "${REQUIRED_DIRS[@]}"; do
    [[ -d "$d" ]] || cannot "нет каталога ${d}: проверка слоёв не может быть выполнена"
done
[[ -f Package.swift ]] || cannot "нет файла Package.swift: проверка зависимостей не может быть выполнена"

# find_hits <аргументы grep…>: найденные строки — в массиве HITS (пусто — совпадений нет).
# Код grep 2 и выше завершает весь скрипт с кодом 2.
TEXT=""
HITS=()
find_hits() {
    local rc=0
    TEXT="$(grep "$@")" || rc=$?
    case "$rc" in
        0 | 1) ;;
        *) cannot "grep завершился с кодом ${rc} (grep $*): проверка не выполнена" ;;
    esac
}

# drop_lines <ERE>: убирает из TEXT строки, подходящие под выражение (у grep -v код 1 — «ничего не осталось»).
# Данные сначала записываются в файл с проверкой кода, и только потом фильтруются: код 1 от источника не должен
# смешиваться с кодом 1 от grep -v.
drop_lines() {
    local rc=0 res
    [[ -n "$TEXT" ]] || return 0
    printf '%s\n' "$TEXT" > "$FILTER_TMP" || cannot "не удалось записать данные для фильтра (шаблон ${1})"
    res="$(grep -vE -- "$1" "$FILTER_TMP")" || rc=$?
    case "$rc" in
        0 | 1) ;;
        *) cannot "grep -v завершился с кодом ${rc} (шаблон ${1}): проверка не выполнена" ;;
    esac
    TEXT="$res"
}

# text_to_hits: строки TEXT — в массив HITS.
text_to_hits() {
    HITS=()
    if [[ -n "$TEXT" ]]; then
        mapfile -t HITS <<< "$TEXT" || cannot "mapfile не заполнил массив найденных строк: проверка не выполнена"
        ((${#HITS[@]})) || cannot "mapfile вернул пустой массив при непустых данных: проверка не выполнена"
    fi
}

for d in "${INNER[@]}"; do
    find_hits -rnE '^\s*(@testable\s+|@preconcurrency\s+)?import\s+' "$d" --include='*.swift'
    drop_lines 'import\s+Foundation\s*$'
    if [[ $d == *Application ]]; then
        drop_lines 'import\s+RaskladkaDomain\s*$'
    fi
    text_to_hits
    ((${#HITS[@]})) && bad "$d: разрешён только Foundation (и RaskladkaDomain для Application)" "${HITS[@]}"
    find_hits -rnE '\bprint\(|\bNSLog\(|\btry!|\bfatalError\(|\bdebugPrint\(' "$d" --include='*.swift'
    text_to_hits
    ((${#HITS[@]})) && bad "$d: запрещены print, NSLog, try!, fatalError" "${HITS[@]}"
done

find_hits -rnE 'import\s+Network\b|URLSession|NWConnection|\bsocket\(|CFSocket|NSURLConnection' Sources --include='*.swift'
text_to_hits
((${#HITS[@]})) && bad "сетевой код запрещён" "${HITS[@]}"
# Эвристика: зашитые таблицы «буква → буква»
LC_ALL=C.UTF-8 find_hits -rnP '"[a-z]"\s*:\s*"[\x{0430}-\x{044f}\x{0451}]"|"[\x{0430}-\x{044f}\x{0451}]"\s*:\s*"[a-z]"|"qwertyuiop|"\x{0439}\x{0446}\x{0443}\x{043a}\x{0435}\x{043d}' Sources --include='*.swift'
text_to_hits
((${#HITS[@]})) && bad "зашитая таблица соответствия букв" "${HITS[@]}"

find_hits -nE '\.package\(' Package.swift
text_to_hits
((${#HITS[@]})) && bad "внешние зависимости запрещены" "${HITS[@]}"

((FAIL)) && exit 1
echo "check-arch: нарушений нет"
