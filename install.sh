#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_SRC="$PROJECT_DIR/claude-usage.5m.sh"

echo "==> Rust / cargo"
if ! command -v cargo >/dev/null 2>&1; then
  echo "    cargo não encontrado; instalando via rustup..."
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  # shellcheck disable=SC1091
  source "$HOME/.cargo/env"
fi

echo "==> ai-usagebar (motor)"
cargo install --git https://github.com/akitaonrails/ai-usagebar

echo "==> Homebrew"
command -v brew >/dev/null 2>&1 || { echo "Homebrew necessário: https://brew.sh"; exit 1; }

echo "==> jq e SwiftBar"
command -v jq >/dev/null 2>&1 || brew install jq
brew list --cask swiftbar >/dev/null 2>&1 || brew install --cask swiftbar

echo "==> Linkando o plugin no SwiftBar"
PLUGIN_DIR="${SWIFTBAR_PLUGIN_DIR:-$HOME/Library/Application Support/SwiftBar/Plugins}"
mkdir -p "$PLUGIN_DIR"
cp "$PLUGIN_SRC" "$PLUGIN_DIR/claude-usage.5m.sh"
chmod +x "$PLUGIN_DIR/claude-usage.5m.sh"

echo
echo "Pronto."
echo "  Plugin instalado em: $PLUGIN_DIR/claude-usage.5m.sh"
echo "  Abra o SwiftBar e aponte a Plugin Folder para: $PLUGIN_DIR"
echo "  Primeiro uso: faça login no Claude Code antes (rode: claude)."
echo "  Após editar o plugin no projeto, rode este install.sh de novo para atualizar a cópia."
