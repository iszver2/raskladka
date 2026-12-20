#!/usr/bin/env bash
# Запуск команды на сборочном Маке из Linux: копирует рабочее дерево и выполняет команду там.
#   scripts/remote.sh swift build
#   scripts/remote.sh scripts/test.sh
#   scripts/remote.sh scripts/test.sh --filter TypingBuffer
# Каталог на Маке зависит от пути рабочего дерева, поэтому разные worktree не мешают друг другу.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${RASKLADKA_MAC:-mac-mini}"
KEY="$(printf '%s' "$ROOT" | sha1sum | cut -c1-8)"
REMOTE="build/raskladka-$KEY"
ssh -o ConnectTimeout=10 "$HOST" "mkdir -p $REMOTE"
rsync -a --delete --exclude .git --exclude .build --exclude build --exclude 'tools/agent/runs' \
    --exclude 'docs/reference/sdk-headers' "$ROOT/" "$HOST:$REMOTE/"
if [[ $# -eq 0 ]]; then set -- swift build; fi
CMD="$(printf '%q ' "$@")"
exec ssh -o ConnectTimeout=10 "$HOST" "cd $REMOTE && $CMD"
