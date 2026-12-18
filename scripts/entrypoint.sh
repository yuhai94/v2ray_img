#!/bin/sh
# Resolve a v2ray config and start v2ray.
#
# Config precedence:
#   1. V2RAY_CONFIG env var (raw JSON or base64-encoded JSON)
#   2. Existing file at V2RAY_CONFIG_PATH (default /etc/v2ray/config.json),
#      e.g. mounted from an OSS/NAS volume or a Kubernetes ConfigMap/Secret
#   3. Built-in default config (/etc/v2ray/default-config.json)
#
# Debug / direct pass-through:
#   docker run --rm <image> version
#   docker run --rm <image> test -c /etc/v2ray/default-config.json
set -eu

DEFAULT_CONFIG="/etc/v2ray/default-config.json"
CONFIG_PATH="${V2RAY_CONFIG_PATH:-/etc/v2ray/config.json}"

log() {
  printf '[entrypoint] %s\n' "$*" >&2
}

# Allow `docker run <image> version`, `test -c ...`, `v2ray ...` etc.
if [ "$#" -gt 0 ]; then
  case "$1" in
    v2ray) shift; exec v2ray "$@" ;;
    version|help|test|run|convert|uuid|tls|api) exec v2ray "$@" ;;
  esac
fi

decode_config() {
  value="$1"
  first_char="$(printf '%s' "$value" | sed 's/^[[:space:]]*//' | cut -c1)"
  if [ "$first_char" = "{" ]; then
    printf '%s' "$value"
    return 0
  fi
  if decoded="$(printf '%s' "$value" | base64 -d 2>/dev/null)" && [ -n "$decoded" ]; then
    printf '%s' "$decoded"
    return 0
  fi
  log "ERROR: V2RAY_CONFIG is neither JSON nor valid base64"
  return 1
}

if [ -n "${V2RAY_CONFIG:-}" ]; then
  config="$(decode_config "$V2RAY_CONFIG")"
  target="$CONFIG_PATH"
  # Fall back to /tmp if the configured path is not writable
  # (for example /etc/v2ray is a read-only volume mount).
  if ! mkdir -p "$(dirname "$target")" 2>/dev/null || ! ( : >> "$target" ) 2>/dev/null; then
    target="/tmp/v2ray-config.json"
    log "config path $CONFIG_PATH is not writable, writing to $target"
  fi
  printf '%s\n' "$config" > "$target"
  chmod 600 "$target" 2>/dev/null || true
  CONFIG_PATH="$target"
  log "config written from V2RAY_CONFIG to $CONFIG_PATH"
elif [ -f "$CONFIG_PATH" ]; then
  log "using mounted/existing config $CONFIG_PATH"
else
  log "no config file at $CONFIG_PATH, using built-in default $DEFAULT_CONFIG"
  CONFIG_PATH="$DEFAULT_CONFIG"
fi

log "validating config $CONFIG_PATH"
if ! v2ray test -c "$CONFIG_PATH"; then
  log "ERROR: invalid v2ray config, refusing to start"
  exit 1
fi

log "starting v2ray"
exec v2ray run -c "$CONFIG_PATH" "$@"
