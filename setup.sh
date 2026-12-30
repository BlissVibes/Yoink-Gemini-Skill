#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_SKILL="$REPO_ROOT/skills/yoink"

for DEST in "$HOME/.gemini/config/skills/yoink" "$HOME/.gemini/antigravity/skills/yoink" "$HOME/.gemini/skills/yoink"; do
    mkdir -p "$DEST"
    cp -r "$SRC_SKILL/"* "$DEST/"
    echo "[OK] Installed Yoink skill to $DEST"
done
