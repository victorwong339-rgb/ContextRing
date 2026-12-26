#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="$HOME/Applications/ContextRing.app"
if pgrep -x ContextRing >/dev/null; then
  echo "请先右键退出上下文环 / Quit ContextRing first." >&2
  exit 1
fi
if [[ -e "$dest" ]]; then
  echo "Move the existing $dest to Trash before reinstalling." >&2
  exit 1
fi
bash build.sh
mkdir -p "$HOME/Applications"
ditto build/ContextRing.app "$dest"
open "$dest"
