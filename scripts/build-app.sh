#!/usr/bin/env bash
# Собирает build/Raskladka.app на Маке: сборка release, упаковка, подпись.
#   scripts/build-app.sh            # с подписью постоянным сертификатом (scripts/make-signing-cert.sh)
#   scripts/build-app.sh --adhoc    # подпись ad-hoc: разрешения придётся выдавать после каждой сборки
#   scripts/build-app.sh --devtools # сборка разработчика с probe events/type/copy, версия с -dev
#   scripts/build-app.sh --no-sign  # без подписи вовсе: для подписи ключом выпуска (scripts/sign-release.sh)
# Номер выпуска (CFBundleVersion) — из файла RELEASE.
set -euo pipefail
cd "$(dirname "$0")/.."
BUNDLE_ID="io.github.iszver2.raskladka"
ADHOC=0
DEVTOOLS=0
NOSIGN=0
for arg in "$@"; do
    case "$arg" in
        --adhoc) ADHOC=1 ;;
        --devtools) DEVTOOLS=1 ;;
        --no-sign) NOSIGN=1 ;;
        *)
            echo "Ошибка: неизвестный ключ: $arg" >&2
            exit 1
            ;;
    esac
done
if (( NOSIGN && ADHOC )); then
    echo "Ошибка: --no-sign нельзя сочетать с --adhoc" >&2
    exit 1
fi
if (( NOSIGN && DEVTOOLS )); then
    echo "Ошибка: --no-sign нельзя сочетать с --devtools" >&2
    exit 1
fi
VERSION="$(cat VERSION 2>/dev/null || echo 0.1.0)"
if (( DEVTOOLS )); then
    VERSION="${VERSION}-dev"
fi
if [[ ! -f RELEASE ]]; then
    echo "Ошибка: нет файла RELEASE (номер выпуска)" >&2
    exit 1
fi
BUILD="$(cat RELEASE)"
if [[ ! "$BUILD" =~ ^(0|[1-9][0-9]{0,5})$ ]]; then
    echo "Ошибка: в файле RELEASE должно быть одно целое число без ведущих нулей, от 0 до 999999" >&2
    exit 1
fi

BUILD_ARGS=(-c release --product raskladka)
if (( DEVTOOLS )); then
    BUILD_ARGS+=(-Xswiftc -DRASKLADKA_DEVTOOLS)
fi
swift build "${BUILD_ARGS[@]}"
BIN="$(swift build -c release --show-bin-path)/raskladka"

if ! LC_ALL=C grep -a -F -q "$BUNDLE_ID" "$BIN"; then
    echo "Ошибка: в бинарнике нет идентификатора ${BUNDLE_ID}" >&2
    exit 1
fi

if (( ! DEVTOOLS )); then
    check_release_code() {
        local expected="$1"
        local code=0
        shift
        "$@" >/dev/null 2>&1 || code=$?
        if [[ $code -ne $expected ]]; then
            echo "Ошибка: $* завершился с кодом $code, ожидался $expected" >&2
            exit 1
        fi
    }
    check_release_code 2 "$BIN" probe events 1
    check_release_code 2 "$BIN" probe type x
    check_release_code 2 "$BIN" probe copy

    help_output="$("$BIN" help 2>&1)"
    for forbidden in "probe events" "probe type" "probe copy"; do
        if [[ "$help_output" == *"$forbidden"* ]]; then
            echo "Ошибка: в справке выпускной сборки есть «${forbidden}»" >&2
            exit 1
        fi
    done
    if [[ "$help_output" != *"probe keys"* ]]; then
        echo "Ошибка: в справке выпускной сборки нет «probe keys»" >&2
        exit 1
    fi
    # Ищем байты прямо в файле: strings кириллицу не показывает.
    # Вторая метка — имя типа: оно остаётся в бинарнике, даже если текст сообщения поменяют.
    for marker in "нажатия выводятся на экран" "ProbeEventsState"; do
        if LC_ALL=C grep -a -F -q "$marker" "$BIN"; then
            echo "Ошибка: в выпускной сборке остался код probe events («${marker}»)" >&2
            exit 1
        fi
    done
fi

# Если сборка идёт под /Users/Shared, в бинарнике не должно быть чужих путей /Users/<имя>.
case "$(pwd -P)/" in
    /Users/Shared/*)
        foreign_paths="$(LC_ALL=C grep -a -o '/Users/[A-Za-z0-9._-]*' "$BIN" | LC_ALL=C sort -u | LC_ALL=C grep -v -x '/Users/Shared' || true)"
        if [[ -n "$foreign_paths" ]]; then
            echo "Ошибка: в бинарнике есть пути вне /Users/Shared:" >&2
            printf '%s\n' "$foreign_paths" | sed -n '1,10p' >&2
            exit 1
        fi
        ;;
    *)
        echo "сборка вне /Users/Shared: пути в бинарнике не проверяются"
        ;;
esac

APP="build/Raskladka.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/raskladka"
if ! compgen -G "Resources/Sounds/*.wav" >/dev/null; then
    echo "Ошибка: нет файлов звуков в Resources/Sounds (создайте их: scripts/make-sounds.py)" >&2
    exit 1
fi
cp LICENSE NOTICE.md "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Sounds"
cp Resources/Sounds/*.wav "$APP/Contents/Resources/Sounds/"
if [[ ! -f Resources/Yo/safe.txt ]]; then
    echo "Ошибка: нет файла словаря ёфикации Resources/Yo/safe.txt" >&2
    exit 1
fi
mkdir -p "$APP/Contents/Resources/Yo"
cp Resources/Yo/safe.txt Resources/Yo/LICENSE-eyo-kernel.txt Resources/Yo/skip-before-dot.txt "$APP/Contents/Resources/Yo/"
if [[ ! -f Resources/Auto/short-words.txt ]]; then
    echo "Ошибка: нет файла списка коротких слов Resources/Auto/short-words.txt" >&2
    exit 1
fi
mkdir -p "$APP/Contents/Resources/Auto"
cp Resources/Auto/short-words.txt "$APP/Contents/Resources/Auto/"
# Установщик кладём внутрь: обновление запускается из самого приложения.
cp scripts/install.sh "$APP/Contents/Resources/install.sh"
chmod 755 "$APP/Contents/Resources/install.sh"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleName</key><string>Raskladka</string>
    <key>CFBundleDisplayName</key><string>Raskladka</string>
    <key>CFBundleExecutable</key><string>raskladka</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD}</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Mannur Kuangaliev. Лицензия MIT. Программа не использует сеть.</string>
</dict>
</plist>
PLIST

if (( NOSIGN )); then
    # Компоновщик ставит на исполняемый файл ad-hoc подпись (linker-signed); из-за неё codesign
    # считает программу подписанной. Снимаем её: подписывать будет scripts/sign-release.sh.
    codesign --remove-signature "$APP/Contents/MacOS/raskladka"
    unsigned_out="$(codesign -dv "$APP" 2>&1 || true)"
    if [[ "$unsigned_out" != *"not signed at all"* ]]; then
        echo "Ошибка: после снятия подписи программа всё ещё считается подписанной" >&2
        exit 1
    fi
    echo "Без подписи: $APP"
elif (( ADHOC )); then
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
else
    scripts/sign.sh "$APP"
fi
echo "Готово: $APP (версия ${VERSION}, выпуск ${BUILD})"
