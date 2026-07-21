#!/usr/bin/env bash
set -euo pipefail
umask 077

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PLUGIN_DIR="${SWIFTBAR_PLUGIN_DIR:-$HOME/Library/Application Support/SwiftBar/Plugins}"
CONFIG_DIR="$HOME/Library/Application Support/usagebar-mac"
CONFIG_FILE="$CONFIG_DIR/config.json"
CONFIG_CANDIDATE=''
CONFIG_BACKUP=''
CONFIG_ORIGINAL_MODE=''
CONFIG_ORIGINAL_EXISTS=0
CONFIG_DIR_CREATED=0
CURRENT_ORIGINAL_EXISTS=0
CURRENT_ORIGINAL_IS_LINK=0
PLUGIN_DIR_CREATED=0
SUPPORT_DIR_CREATED=0
RELEASES_DIR_CREATED=0
CREATED_LAUNCHER_CLAUDE=0
CREATED_LAUNCHER_OPENAI=0
MIGRATED_LAUNCHER_CLAUDE=0
MIGRATED_LAUNCHER_OPENAI=0
RESTORED_LAUNCHER_CLAUDE=0
RESTORED_LAUNCHER_OPENAI=0
RELEASE_CREATED=0
CONFIG_PUBLISHED=0
CURRENT_CHANGED=0
CURRENT_ORIGINAL_LINK=''
PROMOTION_TARGET=''
RETENTION_BACKUP=''
RETENTION_MOVED=()
MODE_REPAIRED_PATHS=()
MODE_REPAIRED_MODES=()
LEGACY_BACKUP=''
LEGACY_MOVED=0
LEGACY_ORIGINAL_MODE=''
RUNTIME_BACKUP=''
RUNTIME_MOVED=0
TRANSACTION_COMMITTED=0
[[ -e "$CONFIG_FILE" ]] && CONFIG_ORIGINAL_EXISTS=1
[[ -L "$PLUGIN_DIR/usagebar-mac/current" || -e "$PLUGIN_DIR/usagebar-mac/current" ]] && CURRENT_ORIGINAL_EXISTS=1

read_answer() {
  local answer_var="$1"
  # shellcheck disable=SC2229
  if ! IFS= read -r "$answer_var"; then
    echo 'Entrada encerrada; instalação cancelada.' >&2
    return 2
  fi
}

confirm_yes() {
  local answer
  read_answer answer || return $?
  [[ "$answer" == s || "$answer" == S ]]
}

ask_provider() {
  local provider_name="$1" answer
  while true; do
    printf 'Habilitar %s? [s/n]: ' "$provider_name" >&2
    read_answer answer || return $?
    case "$answer" in
      s|S) printf 'true'; return 0 ;;
      n|N) printf 'false'; return 0 ;;
      *) echo 'Resposta inválida; use s ou n.' >&2 ;;
    esac
  done
}

validate_config_file() {
  jq -e '
    .providers as $p |
    (($p | keys | sort) == ["antigravity", "claude", "openai-codex"]) and
    ([$p[] | .enabled] | all(type == "boolean")) and
    ([$p[] | .order] | all(type == "number" and floor == . and . >= 1 and . <= 3)) and
    ([$p[] | .order] | unique | length == 3) and
    ($p.claude.order == 1 and $p["openai-codex"].order == 2 and $p.antigravity.order == 3) and
    ($p.antigravity.enabled == false)' \
    "$1" >/dev/null 2>&1
}

write_config_candidate() {
  local claude_enabled="$1" openai_enabled="$2" antigravity_enabled="$3"
  local temporary
  if [[ ! -d "$CONFIG_DIR" ]]; then
    mkdir -p "$CONFIG_DIR"
    CONFIG_DIR_CREATED=1
  fi
  temporary="$(mktemp "$CONFIG_DIR/.config.json.XXXXXX")"
  if ! printf '%s\n' "{\"providers\":{\"claude\":{\"enabled\":$claude_enabled,\"order\":1},\"openai-codex\":{\"enabled\":$openai_enabled,\"order\":2},\"antigravity\":{\"enabled\":$antigravity_enabled,\"order\":3}}}" >"$temporary" ||
    ! validate_config_file "$temporary"; then
    rm -f "$temporary"
    echo 'Falha ao validar a nova configuração; configuração anterior preservada.' >&2
    return 1
  fi
  chmod 600 "$temporary"
  CONFIG_CANDIDATE="$temporary"
}

configure_providers() {
  local claude_enabled openai_enabled antigravity_enabled
  claude_enabled="$(ask_provider 'Claude')"
  openai_enabled="$(ask_provider 'OpenAI/Codex')"
  antigravity_enabled="$(ask_antigravity)"
  write_config_candidate "$claude_enabled" "$openai_enabled" "$antigravity_enabled"
}

ask_antigravity() {
  local answer
  while true; do
    printf 'Antigravity está indisponível e permanecerá desabilitado. Confirmar? [s/n]: ' >&2
    read_answer answer || return $?
    case "$answer" in
      s|S|n|N) printf 'false'; return 0 ;;
      *) echo 'Resposta inválida; use s ou n.' >&2 ;;
    esac
  done
}

collect_config() {
  if [[ ! -e "$CONFIG_FILE" ]]; then
    echo '==> Configuração de providers'
    configure_providers
    return
  fi
  validate_config_file "$CONFIG_FILE" || echo 'Aviso: configuração existente inválida; ela será preservada sem confirmação.'
  printf 'Configuração existente em %s. Atualizar? [s/n]: ' "$CONFIG_FILE"
  if confirm_yes; then
    configure_providers
  else
    echo 'Configuração existente preservada.'
  fi
}

commit_config_candidate() {
  [[ -n "$CONFIG_CANDIDATE" ]] || return 0
  if [[ "$CONFIG_ORIGINAL_EXISTS" -eq 1 ]]; then
    CONFIG_ORIGINAL_MODE="$(stat -f '%Lp' "$CONFIG_FILE")"
    CONFIG_BACKUP="$(mktemp "$CONFIG_DIR/.config.json.backup.XXXXXX")"
    cp "$CONFIG_FILE" "$CONFIG_BACKUP"
    chmod 600 "$CONFIG_BACKUP"
  fi
  mv -f "$CONFIG_CANDIDATE" "$CONFIG_FILE"
  CONFIG_CANDIDATE=''
  CONFIG_PUBLISHED=1
}

restore_config_backup() {
  local temporary
  [[ -n "$CONFIG_BACKUP" && -f "$CONFIG_BACKUP" ]] || return 0
  temporary="$(mktemp "$CONFIG_DIR/.config.json.restore.XXXXXX")" || return 1
  if ! cp "$CONFIG_BACKUP" "$temporary"; then
    rm -f "$temporary"
    return 1
  fi
  chmod "$CONFIG_ORIGINAL_MODE" "$temporary" || { rm -f "$temporary"; return 1; }
  if ! mv -f "$temporary" "$CONFIG_FILE"; then
    rm -f "$temporary"
    return 1
  fi
}

restore_legacy_backup() {
  local legacy="$PLUGIN_DIR/claude-usage.5m.sh"
  [[ "$LEGACY_MOVED" -eq 1 ]] || return 0
  chmod "$LEGACY_ORIGINAL_MODE" "$LEGACY_BACKUP" || return 1
  mv -f "$LEGACY_BACKUP" "$legacy" || return 1
  LEGACY_BACKUP=''
  LEGACY_MOVED=0
}

restore_launcher_backups() {
  local provider backup launcher mode
  for provider in claude openai-codex; do
    backup="$PLUGIN_DIR/.usagebar-$provider.legacy-backup.$$"
    if [[ "$provider" == claude && "$MIGRATED_LAUNCHER_CLAUDE" -eq 0 ]] ||
      [[ "$provider" == openai-codex && "$MIGRATED_LAUNCHER_OPENAI" -eq 0 ]]; then
      continue
    fi
    [[ -e "$backup" ]] || continue
    launcher="$PLUGIN_DIR/usagebar-$provider.5m.sh"
    mode="$(stat -f '%Lp' "$backup")"
    chmod "$mode" "$backup" || return 1
    mv -f "$backup" "$launcher" || return 1
    if [[ "$provider" == claude ]]; then
      RESTORED_LAUNCHER_CLAUDE=1
    else
      RESTORED_LAUNCHER_OPENAI=1
    fi
  done
}

restore_runtime_backup() {
  local item
  [[ "$RUNTIME_MOVED" -eq 1 ]] || return 0
  for item in usagebar-core.sh lib assets; do
    [[ -e "$RUNTIME_BACKUP/$item" ]] || continue
    mv -f "$RUNTIME_BACKUP/$item" "$PLUGIN_DIR/$item" || return 1
  done
  rm -rf "$RUNTIME_BACKUP"
  RUNTIME_BACKUP=''
  RUNTIME_MOVED=0
}

restore_manifest_modes() {
  local index manifest
  for index in "${!MODE_REPAIRED_PATHS[@]}"; do
    manifest="${MODE_REPAIRED_PATHS[$index]}"
    chmod "${MODE_REPAIRED_MODES[$index]}" "$manifest" || return 1
  done
  MODE_REPAIRED_PATHS=()
  MODE_REPAIRED_MODES=()
}

cleanup_on_exit() {
  local status=$?
  if [[ "$TRANSACTION_COMMITTED" -eq 1 ]]; then
    [[ -n "$CONFIG_CANDIDATE" ]] && rm -f "$CONFIG_CANDIDATE"
    [[ -n "$CONFIG_BACKUP" ]] && rm -f "$CONFIG_BACKUP"
    [[ -n "$RUNTIME_BACKUP" ]] && rm -rf "$RUNTIME_BACKUP"
    rm -f "$PLUGIN_DIR"/.usagebar-*.legacy-backup.$$ "$PLUGIN_DIR"/.usagebar-*.launcher.*
    rm -f "$PLUGIN_DIR/usagebar-mac/current.new.$$" "$PLUGIN_DIR/usagebar-mac/current.rollback.$$"
    return "$status"
  fi
  if [[ "$status" -ne 0 ]]; then
    restore_retention || echo 'Falha ao restaurar releases retidas.' >&2
    if [[ "$CONFIG_PUBLISHED" -eq 1 && -n "$CONFIG_BACKUP" ]]; then
      restore_config_backup || echo 'Falha ao restaurar configuração original.' >&2
    fi
    [[ -n "$CONFIG_CANDIDATE" ]] && rm -f "$CONFIG_CANDIDATE"
    if [[ "$CONFIG_PUBLISHED" -eq 1 && "$CONFIG_ORIGINAL_EXISTS" -eq 0 ]]; then
      rm -f "$CONFIG_FILE"
    fi
    if [[ "$CURRENT_CHANGED" -eq 1 ]]; then
      restore_current_original || echo 'Falha ao restaurar current original.' >&2
    fi
    if [[ "$RELEASE_CREATED" -eq 1 && -n "$PROMOTION_TARGET" ]]; then
      rm -rf "$PROMOTION_TARGET"
    fi
    restore_legacy_backup || echo 'Falha ao restaurar plugin legado original.' >&2
    restore_launcher_backups || echo 'Falha ao restaurar launchers antigos.' >&2
    restore_runtime_backup || echo 'Falha ao restaurar runtime legado.' >&2
    restore_manifest_modes || echo 'Falha ao restaurar modos dos manifestos.' >&2
    [[ "$CREATED_LAUNCHER_CLAUDE" -eq 1 && "$RESTORED_LAUNCHER_CLAUDE" -eq 0 ]] && rm -f "$PLUGIN_DIR/usagebar-claude.5m.sh"
    [[ "$CREATED_LAUNCHER_OPENAI" -eq 1 && "$RESTORED_LAUNCHER_OPENAI" -eq 0 ]] && rm -f "$PLUGIN_DIR/usagebar-openai-codex.5m.sh"
    [[ -n "$CONFIG_BACKUP" ]] && rm -f "$CONFIG_BACKUP"
  elif [[ "$TRANSACTION_COMMITTED" -eq 1 && -n "$CONFIG_BACKUP" ]]; then
    rm -f "$CONFIG_BACKUP"
    finalize_retention
  elif [[ -n "$RETENTION_BACKUP" ]]; then
    finalize_retention
  fi
  if [[ "$status" -ne 0 ]]; then
    if [[ "$CONFIG_DIR_CREATED" -eq 1 && ! -e "$CONFIG_FILE" ]]; then
      rmdir "$CONFIG_DIR" 2>/dev/null || true
    fi
    [[ "$RELEASES_DIR_CREATED" -eq 1 ]] && rmdir "$PLUGIN_DIR/usagebar-mac/releases" 2>/dev/null || true
    [[ "$SUPPORT_DIR_CREATED" -eq 1 ]] && rmdir "$PLUGIN_DIR/usagebar-mac" 2>/dev/null || true
    [[ "$PLUGIN_DIR_CREATED" -eq 1 ]] && rmdir "$PLUGIN_DIR" 2>/dev/null || true
  fi
  return "$status"
}

restore_current_original() {
  local support="$PLUGIN_DIR/usagebar-mac" temporary
  [[ "$CURRENT_ORIGINAL_EXISTS" -eq 1 ]] || { rm -f "$support/current"; return 0; }
  if [[ "$CURRENT_ORIGINAL_IS_LINK" -eq 1 ]]; then
    temporary="$support/current.rollback.$$"
    rm -f "$temporary"
    ln -s "$CURRENT_ORIGINAL_LINK" "$temporary" || return 1
    mv -hf "$temporary" "$support/current" || { rm -f "$temporary"; return 1; }
    return 0
  fi
  return 1
}

install_dependencies() {
  echo '==> Rust / cargo'
  if ! command -v cargo >/dev/null 2>&1; then
    echo '    cargo não encontrado; instalando via rustup...'
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
  fi
  echo '==> ai-usagebar (motor)'
  if ! command -v ai-usagebar >/dev/null 2>&1; then
    cargo install --git https://github.com/akitaonrails/ai-usagebar --rev ad0dd54eaf16f8dceb780aa643505febafea635e
  fi
  echo '==> Homebrew'
  command -v brew >/dev/null 2>&1 || { echo 'Homebrew necessário: https://brew.sh'; exit 1; }
  echo '==> jq e SwiftBar'
  command -v jq >/dev/null 2>&1 || brew install jq
  brew list --cask swiftbar >/dev/null 2>&1 || brew install --cask swiftbar
}

copy_staged_file() {
  cp "$1" "$2"
}

set_staged_modes() {
  find "$1/lib" -type f -exec chmod 644 {} +
  find "$1/assets" -type f -exec chmod 644 {} +
  chmod 755 "$1/usagebar-core.sh" "$1/usagebar-claude.5m.sh" \
    "$1/usagebar-openai-codex.5m.sh"
}

write_stage_manifest() {
  local stage="$1" manifest="$1/MANIFEST"
  (
    cd "$stage" || return 1
    find . -type f ! -name MANIFEST -print | sort | while IFS= read -r relative_path; do
      relative_path="${relative_path#./}"
      printf '%s %s %s\n' "$(stat -f '%Lp' "$relative_path")" "$relative_path" \
        "$(shasum -a 256 "$relative_path" | cut -d' ' -f1)" || return 1
    done
  ) >"$manifest" || return 1
  chmod 644 "$manifest"
}

calculate_runtime_manifest() {
  local release="$1" relative_path
  (
    cd "$release" || exit 1
    find . -type f ! -name MANIFEST -print | sort | while IFS= read -r relative_path; do
      relative_path="${relative_path#./}"
      printf '%s %s %s\n' "$(stat -f '%Lp' "$relative_path")" "$relative_path" \
        "$(shasum -a 256 "$relative_path" | cut -d' ' -f1)" || return 1
    done
  )
}

validate_runtime_manifest() {
  local release="$1" temporary result
  [[ -f "$release/MANIFEST" ]] || return 1
  [[ "$(stat -f '%Lp' "$release/MANIFEST")" == 644 ]] || return 1
  temporary="$(mktemp "${TMPDIR:-/tmp}/usagebar-manifest.XXXXXX")" || return 1
  if ! calculate_runtime_manifest "$release" >"$temporary"; then
    rm -f "$temporary"
    return 1
  fi
  cmp -s "$temporary" "$release/MANIFEST"
  result=$?
  rm -f "$temporary"
  return "$result"
}

validate_legacy_manifest_entries() {
  local manifest="$1" expected="$2"
  awk 'NF != 3 || ($1 != 644 && $1 != 755) || $2 !~ /^(usagebar-core\.sh|usagebar-(claude|openai-codex)\.5m\.sh|lib\/|assets\/)/ || $2 ~ /(^|\/)\.\.($|\/)/ || $3 !~ /^[0-9a-f]{64}$/ { exit 1 } { print $2 " " $3 }' \
    "$manifest" | LC_ALL=C sort >"$expected" || return 1
  [[ -s "$expected" ]] || return 1
  [[ "$(uniq -d "$expected")" == '' ]]
}

reconcile_legacy_release_modes() {
  local release="$1" manifest="$1/MANIFEST" expected actual path original expected_mode
  expected="$(mktemp "${TMPDIR:-/tmp}/usagebar-manifest-expected.XXXXXX")" || return 1
  actual="$(mktemp "${TMPDIR:-/tmp}/usagebar-manifest-actual.XXXXXX")" || { rm -f "$expected"; return 1; }
  validate_legacy_manifest_entries "$manifest" "$expected" || { rm -f "$expected" "$actual"; return 1; }
  calculate_runtime_manifest "$release" | awk '{ print $2 " " $3 }' | LC_ALL=C sort >"$actual" || { rm -f "$expected" "$actual"; return 1; }
  if ! cmp -s "$expected" "$actual"; then
    rm -f "$expected" "$actual"
    return 1
  fi
  # shellcheck disable=SC2094
  while read -r path _; do
    original="$(stat -f '%Lp' "$release/$path")"
    expected_mode="$(awk -v wanted="$path" '$2 == wanted { print $1; exit }' "$manifest")"
    if [[ "$original" != "$expected_mode" ]]; then
      MODE_REPAIRED_PATHS+=("$release/$path")
      MODE_REPAIRED_MODES+=("$original")
      chmod "$expected_mode" "$release/$path" || { rm -f "$expected" "$actual"; return 1; }
    fi
  done <"$expected"
  rm -f "$expected" "$actual"
}

repair_legacy_manifest_modes() {
  local support="$1" release manifest mode
  for release in "$support"/releases/release-*; do
    [[ -d "$release" ]] || continue
    manifest="$release/MANIFEST"
    [[ -f "$manifest" ]] || continue
    mode="$(stat -f '%Lp' "$manifest")"
    [[ "$mode" == 755 ]] || continue
    reconcile_legacy_release_modes "$release" || return 1
    MODE_REPAIRED_PATHS+=("$manifest")
    MODE_REPAIRED_MODES+=("$mode")
    chmod 644 "$manifest" || return 1
  done
}

prepare_plugin_stage() {
  local stage="$1"
  mkdir -p "$stage/assets/icons"
  copy_staged_file "$PROJECT_DIR/usagebar-core.sh" "$stage/usagebar-core.sh" || return 1
  cp -R "$PROJECT_DIR/lib" "$stage/" || return 1
  cp "$PROJECT_DIR/assets/icons/"*.png "$stage/assets/icons/" || return 1
  copy_staged_file "$PROJECT_DIR/usagebar-claude.5m.sh" "$stage/usagebar-claude.5m.sh" || return 1
  copy_staged_file "$PROJECT_DIR/usagebar-openai-codex.5m.sh" "$stage/usagebar-openai-codex.5m.sh" || return 1
  set_staged_modes "$stage" || return 1
  write_stage_manifest "$stage" || return 1
}

promote_mv() {
  PROMOTION_MV_COUNT=$((PROMOTION_MV_COUNT + 1))
  if [[ "${INSTALL_MV_FAIL_AT:-}" == "$PROMOTION_MV_COUNT" ]]; then
    echo "Falha injetada na promoção mv $PROMOTION_MV_COUNT." >&2
    return 77
  fi
  if [[ "${3:-}" == symlink ]]; then
    mv -hf "$1" "$2"
    return $?
  fi
  mv "$1" "$2"
}

promote_plugin_stage() {
  local stage="$1" support="$PLUGIN_DIR/usagebar-mac" current_new release_hash current_link
  PROMOTION_MV_COUNT=0
  release_hash="$(shasum -a 256 "$stage/MANIFEST" | cut -d' ' -f1)"
  PROMOTION_TARGET="$support/releases/release-$release_hash"
  validate_stage_before_promotion "$stage" || return 1
  if [[ -e "$PROMOTION_TARGET" ]]; then
    validate_published_runtime "$PROMOTION_TARGET" || return 1
    if ! diff -qr "$stage" "$PROMOTION_TARGET" >/dev/null; then
      echo 'Release existente com manifesto divergente.' >&2
      return 1
    fi
    rm -rf "$stage"
  else
    if ! promote_mv "$stage" "$PROMOTION_TARGET"; then
      return 1
    fi
    RELEASE_CREATED=1
  fi
  if ! validate_published_runtime "$PROMOTION_TARGET"; then
    [[ "$RELEASE_CREATED" -eq 1 ]] && rm -rf "$PROMOTION_TARGET"
    return 1
  fi
  current_link=""
  CURRENT_ORIGINAL_EXISTS=0
  CURRENT_ORIGINAL_IS_LINK=0
  if [[ -L "$support/current" ]]; then
    CURRENT_ORIGINAL_EXISTS=1
    CURRENT_ORIGINAL_IS_LINK=1
    CURRENT_ORIGINAL_LINK="$(readlink "$support/current")"
    current_link="$CURRENT_ORIGINAL_LINK"
  elif [[ -e "$support/current" ]]; then
    CURRENT_ORIGINAL_EXISTS=1
  fi
  if [[ "$current_link" == "releases/$(basename "$PROMOTION_TARGET")" ]]; then
    return 0
  fi
  current_new="$support/current.new.$$"
  rm -f "$current_new"
  current_new="releases/$(basename "$PROMOTION_TARGET")"
  ln -s "$current_new" "$support/current.new.$$"
  PROMOTION_CURRENT_NEW="$support/current.new.$$"
  if ! promote_mv "$PROMOTION_CURRENT_NEW" "$support/current" symlink; then
    rm -f "$PROMOTION_CURRENT_NEW"
    [[ "$RELEASE_CREATED" -eq 1 ]] && rm -rf "$PROMOTION_TARGET"
    return 1
  fi
  CURRENT_CHANGED=1
  validate_current_link "$support" || return 1
}

cleanup_old_releases() {
  local support="$1" current_release="$2" release retained=0
  while IFS= read -r release; do
    [[ -d "$release" ]] || continue
    if [[ "$release" == "$current_release" ]]; then
      continue
    fi
    retained=$((retained + 1))
    if [[ "$retained" -gt 2 ]]; then
      if [[ -z "$RETENTION_BACKUP" ]]; then
        RETENTION_BACKUP="$support/.retention-backup.$$"
        mkdir "$RETENTION_BACKUP"
      fi
      if ! mv "$release" "$RETENTION_BACKUP/"; then
        restore_retention
        return 1
      fi
      RETENTION_MOVED+=("$release")
    fi
  done < <(LC_ALL=C ls -dt "$support/releases"/release-* 2>/dev/null)
}

restore_retention() {
  local index release restored=0 total="${#RETENTION_MOVED[@]}"
  [[ -n "$RETENTION_BACKUP" ]] || return 0
  for ((index=${#RETENTION_MOVED[@]} - 1; index >= 0; index--)); do
    release="${RETENTION_MOVED[$index]}"
    if mv "$RETENTION_BACKUP/$(basename "$release")" "$release"; then
      restored=$((restored + 1))
    fi
  done
  rm -rf "$RETENTION_BACKUP"
  RETENTION_BACKUP=''
  RETENTION_MOVED=()
  [[ "$restored" -eq "$total" ]]
}

finalize_retention() {
  [[ -n "$RETENTION_BACKUP" ]] || return 0
  rm -rf "$RETENTION_BACKUP"
  RETENTION_BACKUP=''
  RETENTION_MOVED=()
}

validate_published_runtime() {
  local release="$1"
  validate_runtime_manifest "$release" || return 1
  [[ -x "$release/usagebar-core.sh" ]] || return 1
  [[ -x "$release/usagebar-claude.5m.sh" ]] || return 1
  [[ -x "$release/usagebar-openai-codex.5m.sh" ]] || return 1
  diff -qr "$release/lib" "$PROJECT_DIR/lib" >/dev/null || return 1
  diff -qr "$release/assets" "$PROJECT_DIR/assets" >/dev/null || return 1
  return 0
}

validate_stage_before_promotion() {
  local stage="$1"
  validate_published_runtime "$stage"
}

validate_current_link() {
  local support="$1" target
  [[ -L "$support/current" ]] || return 1
  target="$support/$(readlink "$support/current")"
  validate_published_runtime "$target"
}

cleanup_orphan_stage() {
  local support="$1" stage
  for stage in "$support/releases"/.staging.*; do
    if [[ -e "$stage" ]]; then
      rm -rf "$stage"
    fi
  done
}

create_launcher_if_absent() {
  local provider launcher temporary
  provider="$1"
  launcher="$PLUGIN_DIR/usagebar-$provider.5m.sh"
  if [[ -f "$launcher" ]] && grep -q '^# usagebar-mac stable-launcher v1$' "$launcher"; then
    return 0
  fi
  if [[ -e "$launcher" ]]; then
    temporary="$PLUGIN_DIR/.usagebar-$provider.legacy-backup.$$"
    mv -f "$launcher" "$temporary" || return 1
    if [[ "$provider" == claude ]]; then
      MIGRATED_LAUNCHER_CLAUDE=1
    else
      MIGRATED_LAUNCHER_OPENAI=1
    fi
  elif [[ "$provider" == claude ]]; then
    CREATED_LAUNCHER_CLAUDE=1
  else
    CREATED_LAUNCHER_OPENAI=1
  fi
  if [[ "${INSTALL_LAUNCHER_FAIL:-}" == "$provider" ]]; then
    echo "Falha injetada ao criar launcher $provider." >&2
    return 77
  fi
  temporary="$(mktemp "$PLUGIN_DIR/.usagebar-$provider.launcher.XXXXXX")" || return 1
  # shellcheck disable=SC2016
  if ! printf '#!/usr/bin/env bash\n# usagebar-mac stable-launcher v1\nset -uo pipefail\nSCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"\nexec "$SCRIPT_DIR/usagebar-mac/current/usagebar-%s.5m.sh" "$@"\n' \
    "$provider" >"$temporary"; then
    rm -f "$temporary"
    return 1
  fi
  chmod 755 "$temporary" || { rm -f "$temporary"; return 1; }
  if ! mv "$temporary" "$launcher"; then
    rm -f "$temporary"
    return 1
  fi
  if [[ "$provider" == claude ]]; then
    CREATED_LAUNCHER_CLAUDE=1
  else
    CREATED_LAUNCHER_OPENAI=1
  fi
}

ensure_launchers() {
  if ! create_launcher_if_absent claude; then
    return 77
  fi
  if ! create_launcher_if_absent openai-codex; then
    return 77
  fi
}

backup_legacy_runtime() {
  local item
  [[ -f "$PLUGIN_DIR/usagebar-core.sh" ]] || return 0
  [[ -d "$PLUGIN_DIR/lib" && -d "$PLUGIN_DIR/assets" ]] || return 0
  RUNTIME_BACKUP="$(mktemp -d "$PLUGIN_DIR/.usagebar-runtime-backup.XXXXXX")" || return 1
  RUNTIME_MOVED=1
  for item in usagebar-core.sh lib assets; do
    mv "$PLUGIN_DIR/$item" "$RUNTIME_BACKUP/" || return 1
  done
}

install_plugin_files() {
  local stage
  if [[ ! -d "$PLUGIN_DIR" ]]; then
    mkdir -p "$PLUGIN_DIR"
    PLUGIN_DIR_CREATED=1
  fi
  if [[ ! -d "$PLUGIN_DIR/usagebar-mac" ]]; then
    mkdir "$PLUGIN_DIR/usagebar-mac"
    SUPPORT_DIR_CREATED=1
  fi
  if [[ ! -d "$PLUGIN_DIR/usagebar-mac/releases" ]]; then
    mkdir "$PLUGIN_DIR/usagebar-mac/releases"
    RELEASES_DIR_CREATED=1
  fi
  cleanup_orphan_stage "$PLUGIN_DIR/usagebar-mac"
  stage="$(mktemp -d "$PLUGIN_DIR/usagebar-mac/releases/.staging.XXXXXX")"
  if ! prepare_plugin_stage "$stage"; then
    rm -rf "$stage"
    echo 'Falha ao preparar plugins; instalação anterior preservada.' >&2
    return 1
  fi
  if ! repair_legacy_manifest_modes "$PLUGIN_DIR/usagebar-mac"; then
    rm -rf "$stage"
    echo 'Manifesto legado inválido; instalação anterior preservada.' >&2
    return 1
  fi
  if ! promote_plugin_stage "$stage"; then
    rm -rf "$stage"
    echo 'Falha ao promover release; current e launchers preservados.' >&2
    return 1
  fi
  ensure_launchers || return 1
  backup_legacy_runtime || return 1
}

remove_legacy_if_confirmed() {
  local legacy="$PLUGIN_DIR/claude-usage.5m.sh" temporary
  [[ -e "$legacy" ]] || return 0
  printf 'Remover o plugin legado %s? [s/n]: ' "$legacy"
  if confirm_yes; then
    LEGACY_ORIGINAL_MODE="$(stat -f '%Lp' "$legacy")"
    temporary="$(mktemp "$PLUGIN_DIR/.claude-usage.legacy.XXXXXX")"
    if [[ "${INSTALL_RM_FAIL:-}" == legacy ]]; then
      rm -f "$temporary"
      echo 'Falha injetada ao remover o legado.' >&2
      return 77
    fi
    if ! mv -f "$legacy" "$temporary"; then
      rm -f "$temporary"
      return 1
    fi
    LEGACY_BACKUP="$temporary"
    LEGACY_MOVED=1
    if [[ "${INSTALL_CHMOD_FAIL:-}" == legacy ]]; then
      echo 'Falha injetada ao ajustar modo do legado.' >&2
      return 77
    fi
    chmod 600 "$temporary"
    if [[ "${INSTALL_RM_FAIL_AFTER_MOVE:-}" == legacy ]]; then
      echo 'Falha injetada após mover o legado.' >&2
      return 77
    fi
    echo "Plugin legado removido: $legacy"
  else
    echo "Plugin legado preservado: $legacy"
  fi
}

trap cleanup_on_exit EXIT
collect_config
install_dependencies
install_plugin_files
commit_config_candidate
cleanup_old_releases "$PLUGIN_DIR/usagebar-mac" "$PROMOTION_TARGET"
remove_legacy_if_confirmed
finalize_retention
if [[ "$LEGACY_MOVED" -eq 1 ]]; then
  rm -f "$LEGACY_BACKUP"
  LEGACY_BACKUP=''
  LEGACY_MOVED=0
fi
TRANSACTION_COMMITTED=1
if [[ "${INSTALL_FAIL_AFTER_COMMIT:-}" == 1 ]]; then
  echo 'Falha injetada após commit definitivo.' >&2
  exit 77
fi
echo
echo "Pronto. Plugins instalados em: $PLUGIN_DIR"
echo "Configuração: $CONFIG_FILE"
echo "Abra o SwiftBar e aponte a Plugin Folder para: $PLUGIN_DIR"
