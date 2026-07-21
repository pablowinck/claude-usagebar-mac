#!/usr/bin/env bash

DEFAULT_CONFIG='{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}'
KNOWN_PROVIDER_IDS='["claude","openai-codex","antigravity"]'

config_path() {
  printf '%s\n' "${USAGEBAR_CONFIG:-$HOME/Library/Application Support/usagebar-mac/config.json}"
}

load_config_json() {
  local config_file config_json config_status normalized_config unknown_provider
  config_file="$(config_path)"
  if [[ ! -r "$config_file" ]]; then
    printf '%s\n' "$DEFAULT_CONFIG"
    return 0
  fi

  config_json="$(jq -c --slurp --argjson defaults "$DEFAULT_CONFIG" \
    --argjson known "$KNOWN_PROVIDER_IDS" '
      def valid_provider:
        type == "object" and has("enabled") and
        (.enabled | type == "boolean") and has("order") and
        (.order | type == "number" and . > 0 and . == floor);
      def normalized_providers($input):
        reduce $known[] as $id ($defaults.providers;
          if ($input.providers | has($id))
          then .[$id] = (.[$id] * $input.providers[$id])
          else .
          end);
      . as $documents |
      if ($documents | length) != 1 then
        error("expected exactly one JSON document")
      else
        $documents[0] as $input |
        if ($input | type) != "object" or
          (($input.providers | type) != "object") then
          error("invalid configuration")
        elif (all($known[]; . as $id |
          (($input.providers | has($id)) | not) or
          ($input.providers[$id] | valid_provider)) | not) then
          error("invalid provider")
        else
          normalized_providers($input) as $providers |
          if ([ $providers[] | .order ] | length != (unique | length)) or
            ($providers.claude.order != 1 or
              $providers["openai-codex"].order != 2 or
              $providers.antigravity.order != 3) then
            error("provider order must be deterministic")
          else
            {config: {providers: ($providers | .antigravity.enabled = false)}, unknown:
              (any($input.providers | keys[];
                . as $id | ($known | index($id) | not)))}
          end
        end
      end
    ' -- "$config_file" 2>/dev/null)"
  config_status=$?
  if [[ $config_status -ne 0 ]] || [[ -z "$config_json" ]]; then
    printf '%s\n' "$DEFAULT_CONFIG"
    return 0
  fi
  normalized_config="$(printf '%s\n' "$config_json" | jq -c '.config' 2>/dev/null)"
  unknown_provider="$(printf '%s\n' "$config_json" | jq -r '.unknown' 2>/dev/null)"
  if [[ -z "$normalized_config" ]] ||
    [[ "$unknown_provider" != true && "$unknown_provider" != false ]]; then
    printf '%s\n' "$DEFAULT_CONFIG"
    return 0
  fi
  if [[ "$unknown_provider" == true ]]; then
    printf '%s\n' 'Aviso: provider desconhecido ignorado.' >&2
  fi
  printf '%s\n' "$normalized_config"
}

enabled_provider_ids() {
  if [[ $# -gt 0 ]]; then
    printf '%s\n' "$1" | jq -r '.providers | to_entries | map(select(.value.enabled == true and .key != "antigravity")) | sort_by(.value.order) | .[].key'
    return
  fi
  jq -r '.providers | to_entries | map(select(.value.enabled == true and .key != "antigravity")) | sort_by(.value.order) | .[].key'
}
