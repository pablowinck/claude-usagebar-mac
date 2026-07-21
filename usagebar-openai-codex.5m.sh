#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"
exec "$SCRIPT_DIR/usagebar-core.sh" --provider openai-codex "$@"
