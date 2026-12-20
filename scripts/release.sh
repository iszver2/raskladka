#!/usr/bin/env bash
# Выпуск на GitHub. Порядок и смысл шагов — docs/12-release-protocol.md, раздел «Как делается выпуск».
#
#   scripts/release.sh prepare      # проверки и сборка без подписи из чистого снимка коммита
#   (подпись — отдельно, на сборочном Маке: команду напечатает prepare)
#   scripts/release.sh publish      # проверка готового, метка, выпуск на GitHub; можно повторять после сбоя
#   RASKLADKA_DRY_RUN=1 scripts/release.sh publish   # всё, кроме метки и отправки на GitHub
#
# Запускается на Linux (нужны bash 4+, git, gh, sha256sum) из чистого дерева на основной ветке.
# Версия берётся из VERSION, номер выпуска — из RELEASE, оба читаются из коммита (HEAD): файлы должны быть
# уже закоммичены. Номер выпуска строго больше наибольшего RELEASE среди всех меток v*; пропуски допустимы.
# Сборочный Мак: ssh-имя в RASKLADKA_MAC (по умолчанию mac-mini). Сборка идёт в
# /Users/Shared/raskladka-release/<коммит>, чтобы в программу не попали пути с именем пользователя.
#
# publish каждый раз читает фактическое состояние (локальные файлы, метка здесь и на удалённом
# репозитории, выпуск на GitHub) и доводит его до конца. Ничего опубликованного он не удаляет и не
# заменяет, метки не двигает: файл с тем же именем, но другим содержимым — отказ.
#
# Закрытый ключ выпуска этому скрипту не нужен и через него не проходит.
#
# Общее правило: код команды и её вывод проверяются раздельно; пустой вывод при ненулевом коде — ошибка
# измерения, а не «ничего нет». Данные сначала получаются в переменную или файл с проверкой кода, потом
# обрабатываются. Снимок коммита (git archive) один: из него же проверяются слои на этой машине и
# собирается программа на Маке; установщик для сравнения извлекается побайтово (git show в файл, cmp).
set -euo pipefail

die() { echo "Ошибка: $*" >&2; exit 1; }

(( BASH_VERSINFO[0] >= 4 )) || die "нужен bash 4 или новее: выпуск делается с управляющей машины на Linux"
for tool in sha256sum gh git; do
    command -v "$tool" >/dev/null 2>&1 || die "нужна команда ${tool}: выпуск делается с управляющей машины на Linux"
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

STEP="${1:-}"
case "$STEP" in
    prepare | publish) ;;
    *) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac

BUILDER="${RASKLADKA_MAC:-mac-mini}"
BRANCH="${RASKLADKA_RELEASE_BRANCH:-main}"
REMOTE_NAME="${RASKLADKA_GIT_REMOTE:-origin}"
GH_REPO="${RASKLADKA_GH_REPO:-iszver2/raskladka}"
BASE="/Users/Shared/raskladka-release"

on_mac() { ssh -o ConnectTimeout=10 "$BUILDER" /bin/bash -s -- "$@"; }

FETCH="$(mktemp -d)" || die "не удалось создать временный каталог"
BACK=""
trap 'rm -rf "$FETCH" "$BACK"' EXIT

[[ "$(git rev-parse --abbrev-ref HEAD)" == "$BRANCH" ]] || die "выпуск делается с ветки ${BRANCH}"
# Код git status — отдельно от пустоты вывода: сбой с пустым выводом не означает чистое дерево.
STATUS_OUT="$(git status --porcelain)" || die "не удалось выполнить git status"
[[ -z "$STATUS_OUT" ]] || die "в рабочем дереве есть незакоммиченное"
SHA="$(git rev-parse HEAD)"
# Версия и номер выпуска — из коммита, а не из рабочего каталога.
VERSION="$(git show "$SHA:VERSION")" || die "в коммите ${SHA} нет файла VERSION"
RELEASE="$(git show "$SHA:RELEASE")" || die "в коммите ${SHA} нет файла RELEASE"
[[ "$VERSION" =~ ^(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})$ ]] || die "VERSION не похож на X.Y.Z"
[[ "$RELEASE" =~ ^[1-9][0-9]{0,5}$ ]] || die "RELEASE должен быть целым от 1 до 999999 без ведущих нулей"
TAG="v$VERSION"
DIR="$BASE/$SHA"
OUT="dist/$TAG"

git fetch --quiet --tags "$REMOTE_NAME" || die "не удалось получить метки из ${REMOTE_NAME}"

# Коммит, на который указывает метка здесь; пусто, если метки нет. Код и вывод git различаются:
# «метки нет» — только код 1 от show-ref; любая другая ошибка или неожиданный вывод — отказ.
local_tag_commit() {
    local rc=0 out
    git show-ref --verify --quiet "refs/tags/$1" || rc=$?
    case "$rc" in
        0) ;;
        1) return 0 ;;
        *) die "не удалось проверить локальную метку ${1} (git show-ref, код ${rc})" ;;
    esac
    out="$(git rev-parse --verify "refs/tags/$1^{commit}")" || die "метка ${1} есть, но не удалось определить её коммит (git rev-parse)"
    [[ "$out" =~ ^[0-9a-f]{40}$ ]] || die "git rev-parse для метки ${1} вернул неожиданный ответ: «${out}»"
    printf '%s' "$out"
}

# Коммит, на который указывает метка на удалённом репозитории; пусто, если метки нет.
remote_tag_commit() {
    local out sha ref peeled="" plain=""
    out="$(git ls-remote --tags "$REMOTE_NAME" "refs/tags/$1" "refs/tags/$1^{}")" \
        || die "не удалось прочитать метки удалённого репозитория ${REMOTE_NAME}"
    while IFS=$'\t' read -r sha ref; do
        case "$ref" in
            "refs/tags/$1^{}") peeled="$sha" ;;
            "refs/tags/$1") plain="$sha" ;;
        esac
    done <<< "$out"
    printf '%s' "${peeled:-$plain}"
}

# Наибольший RELEASE среди всех меток v*, кроме $1. Метка без файла RELEASE пропускается; любая ошибка Git
# (перечисление меток, чтение дерева, чтение файла) — отказ, а не заниженный максимум.
max_release() {
    local refs ref name listing r max=0
    refs="$(git for-each-ref --format='%(refname)' 'refs/tags/v*')" || die "не удалось перечислить метки v*"
    while IFS= read -r ref; do
        [[ -n "$ref" ]] || continue
        name="${ref#refs/tags/}"
        [[ "$name" != "$1" ]] || continue
        listing="$(git ls-tree "$ref" -- RELEASE)" || die "не удалось прочитать дерево метки ${name}"
        [[ -n "$listing" ]] || continue   # в метке нет файла RELEASE
        [[ "$listing" == *" blob "* ]] || die "в метке ${name} RELEASE не обычный файл: ${listing}"
        r="$(git show "$ref:RELEASE")" || die "не удалось прочитать RELEASE в метке ${name}"
        [[ "$r" =~ ^[1-9][0-9]{0,5}$ ]] || die "в метке ${name} файл RELEASE не похож на номер выпуска: «${r}»"
        if (( r > max )); then
            max=$r
        fi
    done <<< "$refs"
    printf '%s' "$max"
}

MAX_REL="$(max_release "$TAG")"
(( RELEASE > MAX_REL )) || die "RELEASE=${RELEASE}, а среди меток v* наибольший номер выпуска ${MAX_REL}: нужно больше (пропуски допустимы)"

# Список изменений — от ближайшей предыдущей метки до выпускаемого коммита.
# «Предыдущей метки нет» — только код 128 и сообщение git об отсутствии меток (вывод без перевода);
# любая другая ошибка — отказ, а не текст «Первый публичный выпуск».
DESC_RC=0
PREV_TAG="$(LC_ALL=C git describe --tags --abbrev=0 --match 'v[0-9]*' --exclude "$TAG" "$SHA" 2>"$FETCH/describe.err")" || DESC_RC=$?
if (( DESC_RC == 0 )); then
    [[ -n "$PREV_TAG" ]] || die "git describe завершился успешно, но ничего не напечатал"
elif (( DESC_RC == 128 )) && [[ -z "$PREV_TAG" ]] \
    && [[ "$(sed -n 1p "$FETCH/describe.err")" =~ ^fatal:\ No\ (names\ found|tags\ can\ describe) ]]; then
    PREV_TAG=""
else
    die "не удалось определить предыдущую метку (git describe, код ${DESC_RC}): $(sed -n 1p "$FETCH/describe.err")"
fi

# install.sh коммита — в файл побайтово (подстановка команды отрезала бы завершающие переводы строк).
git show "$SHA:scripts/install.sh" > "$FETCH/install.sh.commit" || die "в коммите ${SHA} нет scripts/install.sh"
CERT_RC=0
grep -q "^CERT_PEM='-----BEGIN CERTIFICATE-----" "$FETCH/install.sh.commit" || CERT_RC=$?
case "$CERT_RC" in
    0) ;;
    1) die "в scripts/install.sh не вшит сертификат выпуска (CERT_PEM пуст)" ;;
    *) die "не удалось выполнить grep по scripts/install.sh (код ${CERT_RC})" ;;
esac

if [[ "$STEP" == "prepare" ]]; then
    HERE="$(local_tag_commit "$TAG")"
    [[ -z "$HERE" ]] || die "метка ${TAG} уже есть здесь: опубликованные выпуски не заменяются"
    THERE="$(remote_tag_commit "$TAG")"
    [[ -z "$THERE" ]] || die "метка ${TAG} уже есть на удалённом репозитории ${REMOTE_NAME}: опубликованные выпуски не заменяются"
    # Один снимок: из него проверяются слои здесь, и он же уходит на Мак для сборки.
    SNAP_TAR="$FETCH/snapshot.tar"
    SNAP_DIR="$FETCH/snapshot"
    git archive --format=tar -o "$SNAP_TAR" "$SHA" || die "не удалось выполнить git archive для ${SHA}"
    mkdir "$SNAP_DIR" || die "не удалось создать каталог снимка"
    tar -x -C "$SNAP_DIR" -f "$SNAP_TAR" || die "не удалось распаковать снимок коммита"
    echo "== проверка слоёв по снимку ${SHA} в ${SNAP_DIR}"
    "$SNAP_DIR/scripts/check-arch.sh" || die "проверка слоёв по снимку коммита не прошла"
    echo "Снимок коммита ${SHA} → ${BUILDER}:${DIR}"
    on_mac "$DIR" <<'EOF' || die "каталог сборки уже есть: выпуск из этого коммита уже готовили. Уберите его на Маке, если нужно начать заново."
set -euo pipefail
[[ ! -e "$1" ]] || exit 1
mkdir -p "$1"
EOF
    ssh -o ConnectTimeout=10 "$BUILDER" "tar -x -C '$DIR'" < "$SNAP_TAR" || die "не удалось передать снимок на ${BUILDER}"
    on_mac "$DIR" "$SHA" <<'EOF' || die "сборка на ${BUILDER} не удалась"
set -euo pipefail
cd "$1"
echo "== тесты";            scripts/test.sh 2>&1 | tail -1
echo "== командная строка"; scripts/smoke-cli.sh 2>&1 | tail -1
echo "== установщик";       scripts/test-install.sh --strict 2>&1 | tail -3
echo "== сборка";           scripts/build-app.sh --no-sign 2>&1 | tail -2
printf '%s\n' "$2" > build/COMMIT
echo "== инструменты"
# Сведения об инструментах сохраняются рядом со сборкой: в текст выпуска они попадают оттуда.
# Каждое значение сначала получается с проверкой кода, потом печатается; не удалось — ошибка.
swift_out="$(swift --version 2>&1)" || { echo "не удалось выполнить swift --version" >&2; exit 1; }
swift_line="$(printf '%s\n' "$swift_out" | sed -n 1p)"
macos_ver="$(sw_vers -productVersion)" || { echo "не удалось выполнить sw_vers -productVersion" >&2; exit 1; }
sdk_ver="$(xcrun --show-sdk-version)" || { echo "не удалось выполнить xcrun --show-sdk-version" >&2; exit 1; }
if [[ -z "$swift_line" || -z "$macos_ver" || -z "$sdk_ver" ]]; then
    echo "не удалось получить сведения об инструментах: пустое значение swift, macos или sdk" >&2
    exit 1
fi
printf 'swift=%s\nmacos=%s\nsdk=%s\n' "$swift_line" "$macos_ver" "$sdk_ver" > build/TOOLS
cat build/TOOLS
EOF
    cat <<EOF

Сборка готова и не подписана. Подпись — на Маке ${BUILDER}, ключом выпуска:

    cd ${DIR} && scripts/sign-release.sh --out ${OUT}

Затем здесь: scripts/release.sh publish
EOF
    exit 0
fi

# --- publish ---------------------------------------------------------------------------------------
FILES=("Raskladka-$VERSION.zip" "Raskladka-$VERSION.manifest" "Raskladka-$VERSION.manifest.sig" "install.sh")

# Версия gh — в журнал: поведение gh с черновиками зависит от версии.
GH_VERSION_TEXT="$(gh --version)" || die "не удалось выполнить gh --version"
echo "gh: ${GH_VERSION_TEXT%%$'\n'*}"

echo "== проверка готового на ${BUILDER}"
on_mac "$DIR" "$OUT" "$VERSION" <<'EOF' || die "проверка готовых файлов не прошла"
set -euo pipefail
cd "$1"
scripts/check-release.sh "$2" "$3" build/Raskladka.app
EOF

# Локальные файлы: есть — сверяются с файлами на Маке, нет — копируются.
echo "== файлы выпуска здесь"
mkdir -p "$OUT"
for f in "${FILES[@]}"; do
    scp -q "$BUILDER:$DIR/$OUT/$f" "$FETCH/$f" || die "не удалось скопировать ${f} с ${BUILDER}"
    if [[ -e "$OUT/$f" || -L "$OUT/$f" ]]; then
        [[ -f "$OUT/$f" && ! -L "$OUT/$f" ]] && cmp -s "$FETCH/$f" "$OUT/$f" \
            || die "${OUT}/${f} расходится с файлом на ${BUILDER}; ничего не изменено. Разберитесь, какой из них верный"
    else
        cp "$FETCH/$f" "$OUT/$f" || die "не удалось сохранить ${OUT}/${f}"
    fi
done
# Файлы здесь должны совпасть с подписанным описанием и с деревом коммита.
WANT_SHA="$(sed -n 's/^sha256=//p' "$OUT/Raskladka-$VERSION.manifest")"
HAVE_SHA="$(sha256sum "$OUT/Raskladka-$VERSION.zip" | cut -d' ' -f1)"
[[ -n "$WANT_SHA" && "$WANT_SHA" == "$HAVE_SHA" ]] || die "архив после копирования не совпал с описанием выпуска"
grep -qx "commit=$SHA" "$OUT/Raskladka-$VERSION.manifest" || die "в описании выпуска другой коммит"
grep -qx "release=$RELEASE" "$OUT/Raskladka-$VERSION.manifest" || die "в описании выпуска другой номер выпуска"
CMP_RC=0
cmp -s "$OUT/install.sh" "$FETCH/install.sh.commit" || CMP_RC=$?
case "$CMP_RC" in
    0) ;;
    1) die "install.sh выпуска отличается от scripts/install.sh этого коммита" ;;
    *) die "не удалось выполнить cmp для install.sh (код ${CMP_RC})" ;;
esac

# Сведения об инструментах — из build/TOOLS, сохранённого при prepare.
TOOLS="$(on_mac "$DIR" <<'EOF'
set -euo pipefail
cat "$1/build/TOOLS"
EOF
)" || die "не удалось прочитать build/TOOLS на ${BUILDER}: выпуск готовился другой версией скрипта?"
[[ "$(printf '%s\n' "$TOOLS" | awk 'END { print NR }')" == "3" ]] || die "в build/TOOLS должно быть три строки ключ=значение"
T_SWIFT="$(sed -n 's/^swift=//p' <<< "$TOOLS")"
T_MACOS="$(sed -n 's/^macos=//p' <<< "$TOOLS")"
T_SDK="$(sed -n 's/^sdk=//p' <<< "$TOOLS")"
[[ -n "$T_SWIFT" && -n "$T_MACOS" && -n "$T_SDK" ]] || die "в build/TOOLS не хватает swift, macos или sdk"

NOTES="$OUT/notes.md"
{
    echo "Установка и обновление — в README. Обновление уже стоящей программы:"
    echo
    echo '```'
    echo 'bash ~/Applications/Raskladka.app/Contents/Resources/install.sh'
    echo '```'
    echo
    echo "| | |"
    echo "|---|---|"
    echo "| Номер выпуска | $RELEASE |"
    echo "| Коммит | \`$SHA\` |"
    echo "| SHA-256 архива | \`$HAVE_SHA\` |"
    echo "| Swift | $T_SWIFT |"
    echo "| macOS сборки | $T_MACOS |"
    echo "| SDK | $T_SDK |"
    echo
    echo "Что изменилось:"
    echo
    if [[ -n "$PREV_TAG" ]]; then
        git log --pretty='- %s' "$PREV_TAG..$SHA"
    else
        echo "- Первый публичный выпуск."
    fi
} > "$NOTES"

if [[ "${RASKLADKA_DRY_RUN:-0}" == "1" ]]; then
    echo "Пробный прогон: файлы проверены и лежат в ${OUT}; метка не ставилась, на GitHub ничего не отправлено."
    exit 0
fi

# --- метка: здесь и на удалённом репозитории -----------------------------------------------------------
echo "== метка ${TAG}"
HERE="$(local_tag_commit "$TAG")"
if [[ -z "$HERE" ]]; then
    git tag "$TAG" "$SHA"
    echo "метка поставлена здесь на ${SHA}"
elif [[ "$HERE" != "$SHA" ]]; then
    die "метка ${TAG} здесь указывает на ${HERE}, а выпускается ${SHA}; метки не двигаются"
else
    echo "метка здесь уже на ${SHA}"
fi
THERE="$(remote_tag_commit "$TAG")"
if [[ -z "$THERE" ]]; then
    git push -q "$REMOTE_NAME" "$BRANCH"
    git push -q "$REMOTE_NAME" "refs/tags/$TAG"
    echo "метка отправлена в ${REMOTE_NAME}"
elif [[ "$THERE" != "$SHA" ]]; then
    die "метка ${TAG} в ${REMOTE_NAME} указывает на ${THERE}, а выпускается ${SHA}; метки не двигаются"
else
    echo "метка в ${REMOTE_NAME} уже на ${SHA}"
fi

# --- выпуск на GitHub ---------------------------------------------------------------------------------------
GH_EXISTS=0
GH_DRAFT=""
GH_PRE=""
GH_STATES=""   # по строке на файл: «имя<TAB>состояние»

# «Выпуска нет» принимается только если совпали два независимых признака: текст «release not found» от
# gh release view и ответ HTTP 404 на запрос метки через gh api. Иначе — отказ с обеими ошибками.
gh_confirm_absent() {
    local err_view api_out api_rc=0
    err_view="$(cat "$FETCH/gh.err")"
    api_out="$(gh api "repos/$GH_REPO/releases/tags/$TAG" 2>&1)" || api_rc=$?
    if [[ "$err_view" == *"release not found"* ]] && (( api_rc != 0 )) && [[ "$api_out" == *"HTTP 404"* ]]; then
        return 0
    fi
    die "не удалось определить, есть ли выпуск ${TAG} на GitHub. gh release view: «$(printf '%s\n' "$err_view" | sed -n 1p)»; gh api releases/tags/${TAG} (код ${api_rc}): «$(printf '%s\n' "$api_out" | sed -n 1p)». Выпуск не создаю."
}

# Третья проверка перед созданием черновика: «выпуска нет» по двум признакам не исключает черновик, которого
# gh release view и releases/tags/<метка> не видят. Перечисление выпусков (с черновиками) ищет точное совпадение
# tag_name. Нашли — отказ без создания; ошибка перечисления — тоже отказ.
gh_refuse_hidden_release() {
    local out line id draft name
    out="$(gh api --paginate "repos/$GH_REPO/releases?per_page=100" \
        --jq '.[] | "\(.id) \(.draft) \(.tag_name)"' 2>"$FETCH/gh.err")" \
        || die "не удалось получить список выпусков ${GH_REPO}: «$(sed -n 1p "$FETCH/gh.err")». Выпуск не создаю."
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        id=""
        draft=""
        name=""
        read -r id draft name <<< "$line"
        [[ "$id" =~ ^[0-9]+$ && ( "$draft" == "true" || "$draft" == "false" ) && -n "$name" ]] \
            || die "неожиданная запись в списке выпусков: «${line}». Выпуск не создаю."
        if [[ "$name" == "$TAG" ]]; then
            die "на GitHub уже есть выпуск с меткой ${TAG} (id ${id}, черновик: ${draft}), но gh release view его не видит; новый не создаю. Доведите публикацию вручную на странице выпусков"
        fi
    done <<< "$out"
}

# Читает фактическое состояние выпуска в GH_EXISTS, GH_DRAFT, GH_PRE, GH_STATES.
gh_state() {
    local out rc=0 line seen_draft=0 seen_pre=0 seen_tag=0 rest name state size
    out="$(gh release view "$TAG" --repo "$GH_REPO" --json isDraft,isPrerelease,tagName,assets \
        --jq '"draft=\(.isDraft)", "prerelease=\(.isPrerelease)", "tag=\(.tagName)", (.assets[] | "asset=\(.name)\t\(.state)\t\(.size)")' \
        2>"$FETCH/gh.err")" || rc=$?
    GH_EXISTS=0
    GH_DRAFT=""
    GH_PRE=""
    GH_STATES=""
    if (( rc != 0 )); then
        gh_confirm_absent
        return 0
    fi
    while IFS= read -r line; do
        case "$line" in
            draft=true | draft=false) GH_DRAFT="${line#draft=}"; seen_draft=1 ;;
            prerelease=true | prerelease=false) GH_PRE="${line#prerelease=}"; seen_pre=1 ;;
            tag=*)
                [[ "${line#tag=}" == "$TAG" ]] || die "выпуск на GitHub относится к метке ${line#tag=}, а не ${TAG}"
                seen_tag=1
                ;;
            asset=*)
                rest="${line#asset=}"
                IFS=$'\t' read -r name state size <<< "$rest"
                [[ -n "$name" && -n "$state" && "$size" =~ ^[0-9]+$ ]] || die "неожиданная запись о файле в ответе gh release view: ${line}"
                GH_STATES="${GH_STATES}${name}"$'\t'"${state}"$'\n'
                ;;
            "") ;;
            *) die "неожиданный ответ gh release view: ${line}" ;;
        esac
    done <<< "$out"
    (( seen_draft && seen_pre && seen_tag )) || die "в ответе gh release view нет isDraft, isPrerelease или tagName"
    GH_EXISTS=1
}

has_asset() {  # has_asset <имя>
    local name state
    while IFS=$'\t' read -r name state; do
        [[ "$name" == "$1" ]] && return 0
    done <<< "$GH_STATES"
    return 1
}

# Состав и состояние выпуска: не предварительный; файлы — только из четырёх ожидаемых, каждый один раз, все
# в состоянии uploaded. Сам скрипт ничего не удаляет и не заменяет: повреждённый или лишний файл убирают вручную.
check_release_sane() {
    local name state f known seen="|"
    [[ "$GH_PRE" == "false" ]] \
        || die "выпуск ${TAG} помечен предварительным: установщик его не увидит (releases/latest такие выпуски не возвращает). Снимите пометку на странице выпуска и повторите."
    while IFS=$'\t' read -r name state; do
        [[ -n "$name" ]] || continue
        known=0
        for f in "${FILES[@]}"; do
            [[ "$f" == "$name" ]] && known=1
        done
        if (( known == 0 )); then
            if [[ "$GH_DRAFT" == "true" ]]; then
                die "в черновике выпуска ${TAG} лишний файл ${name}: в выпуске должно быть ровно четыре файла (${FILES[*]}). Удалите лишний файл из ЧЕРНОВИКА вручную на странице выпуска и повторите; скрипт ничего не удаляет."
            fi
            die "в опубликованном выпуске ${TAG} лишний файл ${name}: должно быть ровно четыре файла (${FILES[*]}). Скрипт ничего не удаляет и не заменяет; разберитесь вручную."
        fi
        [[ "$seen" != *"|${name}|"* ]] || die "в выпуске ${TAG} файл ${name} встречается больше одного раза; разберитесь вручную"
        seen="${seen}${name}|"
        if [[ "$state" != "uploaded" ]]; then
            if [[ "$GH_DRAFT" == "true" ]]; then
                die "файл ${name} в выпуске ${TAG} в состоянии «${state}», а не «uploaded»: загрузка не завершена. Удалите повреждённый файл из ЧЕРНОВИКА вручную на странице выпуска и повторите publish; скрипт ничего не удаляет."
            fi
            die "файл ${name} в опубликованном выпуске ${TAG} в состоянии «${state}», а не «uploaded». Скрипт ничего не удаляет и не заменяет; разберитесь вручную."
        fi
    done <<< "$GH_STATES"
}

# Все четыре файла на месте.
check_release_complete() {  # check_release_complete <текст для сообщения>
    local f
    for f in "${FILES[@]}"; do
        has_asset "$f" || die "${1} в выпуске ${TAG} на GitHub нет файла ${f}"
    done
}

echo "== выпуск на GitHub"
gh_state
if (( GH_EXISTS == 0 )); then
    echo "выпуска нет (подтверждено двумя признаками): проверяю список выпусков, включая черновики"
    gh_refuse_hidden_release
    echo "в списке выпусков метки ${TAG} нет: создаю черновик без файлов"
    gh release create "$TAG" --repo "$GH_REPO" --verify-tag --draft \
        --title "Raskladka $VERSION" --notes-file "$NOTES"
    gh_state
    (( GH_EXISTS == 1 )) || die "после создания выпуск ${TAG} на GitHub не виден"
fi
check_release_sane

if [[ "$GH_DRAFT" == "true" ]]; then
    for f in "${FILES[@]}"; do
        if has_asset "$f"; then
            echo "в черновике уже есть ${f} (состояние uploaded): не трогаю (сверка ниже)"
        else
            echo "загружаю ${f}"
            gh release upload "$TAG" --repo "$GH_REPO" "$OUT/$f"
        fi
    done
    gh_state
    (( GH_EXISTS == 1 )) || die "после загрузки выпуск ${TAG} на GitHub не виден"
    check_release_sane
else
    echo "выпуск уже опубликован: файлы только сверяются"
fi
check_release_complete "перед сверкой:"

echo "== сверка загруженного"
BACK="$(mktemp -d)" || die "не удалось создать временный каталог"
gh release download "$TAG" --repo "$GH_REPO" --dir "$BACK"
for f in "${FILES[@]}"; do
    [[ -f "$BACK/$f" ]] || die "файл ${f} не скачался с GitHub"
    cmp -s "$OUT/$f" "$BACK/$f" \
        || die "файл ${f} на GitHub отличается от подписанного (или не удалось сравнить); ничего не удалено и не заменено, выпуск не опубликован этим запуском. Разберитесь вручную"
done

if [[ "$GH_DRAFT" == "true" ]]; then
    echo "== публикация"
    gh release edit "$TAG" --repo "$GH_REPO" --draft=false --latest
    gh_state
    (( GH_EXISTS == 1 )) || die "после публикации выпуск ${TAG} на GitHub не виден"
    [[ "$GH_DRAFT" == "false" ]] || die "выпуск ${TAG} на GitHub остался черновиком"
    check_release_sane
    check_release_complete "после публикации:"
fi

# Опубликованный выпуск должен быть тем, что GitHub отдаёт как последний: именно его увидит установщик.
LATEST_TAG="$(gh api "repos/$GH_REPO/releases/latest" --jq .tag_name 2>"$FETCH/gh.err")" \
    || die "не удалось прочитать releases/latest: $(sed -n 1p "$FETCH/gh.err")"
[[ "$LATEST_TAG" == "$TAG" ]] \
    || die "выпуск ${TAG} опубликован, но GitHub считает последним «${LATEST_TAG}»: установщик без номера версии поставит его, а не ${TAG}. Разберитесь на странице выпусков (порядок, пометка «Latest»)."
echo "Выпуск ${TAG} опубликован и значится последним: номер ${RELEASE}, коммит ${SHA}, SHA-256 архива ${HAVE_SHA}"
