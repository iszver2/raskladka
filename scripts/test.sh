#!/usr/bin/env bash
# Запуск тестов на Маке. Без Xcode (только Command Line Tools) Swift Testing лежит вне
# стандартных путей поиска — добавляем их явно.
set -euo pipefail
cd "$(dirname "$0")/.."
DEV="$(xcode-select -p)"
ARGS=()
if [[ "$DEV" == *CommandLineTools* ]]; then
    F="$DEV/Library/Developer/Frameworks"
    L="$DEV/Library/Developer/usr/lib"
    ARGS=(-Xswiftc -F"$F" -Xlinker -F"$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L")
fi
# Пустой массив под set -u в bash 3.2 — ошибка (так бывает при полном Xcode, когда ARGS пуст): раскрываем только непустой.
exec swift test ${ARGS[@]+"${ARGS[@]}"} "$@"
