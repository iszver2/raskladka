#!/usr/bin/env bash
# Проверки командной строки К-1…К-8 на Маке (docs/07-test-plan.md, раздел К).
# Запуск: scripts/remote.sh scripts/smoke-cli.sh
set -uo pipefail
cd "$(dirname "$0")/.."

FAILED=0
pass() { echo "OK   $1"; }
fail() { echo "FAIL $1: $2"; FAILED=1; }
skip() { echo "SKIP $1: $2"; }

if ! swift build; then
    echo "FAIL сборка: swift build завершился с ошибкой"
    exit 1
fi

BIN="$(swift build --show-bin-path)/raskladka"
if [[ ! -x "$BIN" ]]; then
    echo "FAIL сборка: бинарь не найден: $BIN"
    exit 1
fi

layouts_output="$("$BIN" layouts 2>&1)"
layouts_code=$?

if [[ "$layouts_output" == *"com.apple.keylayout.ABC"* \
    && "$layouts_output" == *"com.apple.keylayout.RussianWin"* ]]; then
    has_abc_and_russian=1
else
    has_abc_and_russian=0
fi

if ((has_abc_and_russian)); then
    output="$("$BIN" convert ghbdtn 2>/dev/null)"
    code=$?
    if [[ $code -eq 0 && "$output" == "привет" ]]; then
        pass "К-1 convert ghbdtn"
    else
        fail "К-1 convert ghbdtn" "код $code, вывод: $output"
    fi
else
    skip "К-1 convert ghbdtn" "в layouts нет одновременно ABC и Русской – ПК"
fi

if ((has_abc_and_russian)); then
    output="$("$BIN" convert руддщ 2>/dev/null)"
    code=$?
    if [[ $code -eq 0 && "$output" == "hello" ]]; then
        pass "К-2 convert руддщ"
    else
        fail "К-2 convert руддщ" "код $code, вывод: $output"
    fi
else
    skip "К-2 convert руддщ" "в layouts нет одновременно ABC и Русской – ПК"
fi

output="$("$BIN" convert --from com.apple.keylayout.ABC \
    --to com.apple.keylayout.RussianWin 'k.,jdm' 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "любовь" ]]; then
    pass "К-3 convert --from --to"
else
    fail "К-3 convert --from --to" "код $code, вывод: $output"
fi

if [[ $layouts_code -eq 0 \
    && "$layouts_output" == *"Включённые раскладки"* \
    && "$layouts_output" == *"Пара:"* ]]; then
    pass "К-4 layouts"
else
    fail "К-4 layouts" "код $layouts_code, вывод: $layouts_output"
fi

doctor_output="$("$BIN" doctor 2>&1)"
doctor_code=$?
if [[ $doctor_code -eq 0 \
    && "$doctor_output" == *"Разрешения:"* \
    && "$doctor_output" == *"Защищённый ввод:"* \
    && "$doctor_output" == *"Caps Lock:"* ]]; then
    pass "К-5 doctor"
else
    fail "К-5 doctor" "код $doctor_code, вывод: $doctor_output"
fi

"$BIN" restore-capslock >/dev/null 2>&1
code=$?
if [[ $code -eq 0 ]]; then
    pass "К-6 restore-capslock"
else
    fail "К-6 restore-capslock" "код $code"
fi

unknown_stderr="$("$BIN" definitely-not-a-command 2>&1 >/dev/null)"
unknown_code=$?
if [[ $unknown_code -eq 2 && "$unknown_stderr" == *"Использование:"* ]]; then
    pass "К-7 неизвестная команда"
else
    fail "К-7 неизвестная команда" "код $unknown_code, stderr: $unknown_stderr"
fi

output="$(printf 'ghbdtn\n' | "$BIN" convert 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "привет" ]]; then
    pass "К-8 convert со стандартного ввода"
else
    fail "К-8 convert со стандартного ввода" "код $code, вывод: $output"
fi

output="$("$BIN" spell привет 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == *"Слово: да"* ]]; then
    pass "spell привет"
else
    fail "spell привет" "код $code, вывод: $output"
fi

output="$("$BIN" spell ghbdtn --lang en 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == *"Слово: нет"* ]]; then
    pass "spell ghbdtn --lang en"
else
    fail "spell ghbdtn --lang en" "код $code, вывод: $output"
fi

output="$("$BIN" yo еще 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "ещё" ]]; then
    pass "yo еще"
else
    fail "yo еще" "код $code, вывод: $output"
fi

output="$("$BIN" yo все 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "без изменений" ]]; then
    pass "yo все"
else
    fail "yo все" "код $code, вывод: $output"
fi

output="$("$BIN" auto еще 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Ёфикация: еще → ещё" ]]; then
    pass "auto еще"
else
    fail "auto еще" "код $code, вывод: $output"
fi

output="$("$BIN" auto ghbdtn 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Автопереключение: ghbdtn → привет" ]]; then
    pass "auto ghbdtn"
else
    fail "auto ghbdtn" "код $code, вывод: $output"
fi

output="$("$BIN" auto попросл 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Опечатка: попросл → попросил" ]]; then
    pass "auto попросл"
else
    fail "auto попросл" "код $code, вывод: $output"
fi

output="$("$BIN" auto kubectl 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Нет исправления" ]]; then
    pass "auto kubectl"
else
    fail "auto kubectl" "код $code, вывод: $output"
fi

output="$("$BIN" auto xnj 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == *"что"* ]]; then
    pass "auto xnj"
else
    fail "auto xnj" "код $code, вывод: $output"
fi

output="$("$BIN" auto tls 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Нет исправления" ]]; then
    pass "auto tls"
else
    fail "auto tls" "код $code, вывод: $output"
fi

output="$("$BIN" auto привет 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Нет исправления" ]]; then
    pass "auto привет"
else
    fail "auto привет" "код $code, вывод: $output"
fi

output="$("$BIN" auto «еще», 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Ёфикация: «еще», → «ещё»," ]]; then
    pass "auto «еще»,"
else
    fail "auto «еще»," "код $code, вывод: $output"
fi

output="$("$BIN" auto еще123 2>/dev/null)"
code=$?
if [[ $code -eq 0 && "$output" == "Нет исправления" ]]; then
    pass "auto еще123"
else
    fail "auto еще123" "код $code, вывод: $output"
fi

probe_output="$("$BIN" probe context 0 2>&1)"
probe_code=$?
if [[ $probe_code -eq 1 && "$probe_output" == *"Универсальный доступ"* ]]; then
    pass "probe context без разрешения"
elif [[ $probe_code -eq 0 ]]; then
    skip "probe context без разрешения" "разрешение выдано"
else
    fail "probe context без разрешения" "код $probe_code, вывод: $probe_output"
fi

keys_output="$("$BIN" probe keys 0 2>&1)"
keys_code=$?
if [[ $keys_code -eq 1 && "$keys_output" == *"Универсальный доступ"* ]]; then
    pass "probe keys без разрешения"
elif [[ $keys_code -eq 0 ]] && grep -q '^Итого: ' <<< "$keys_output"; then
    pass "probe keys"
else
    fail "probe keys" "код $keys_code, вывод: $keys_output"
fi

help_output="$("$BIN" help 2>&1)"
if [[ "$help_output" == *"probe keys"* ]]; then
    pass "help probe keys"
else
    fail "help probe keys" "в справке нет probe keys"
fi

if ((FAILED)); then
    echo "Есть неудачные проверки."
    exit 1
fi
echo "Все проверки пройдены."
exit 0
