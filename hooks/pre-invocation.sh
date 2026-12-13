#!/usr/bin/env bash
# Atelier PreInvocation heartbeat (Antigravity) — reads the `.heartbeat` counter
# bumped by PostToolUse and injects a systemMessage once per HEARTBEAT_EVERY bucket.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/lib/common.sh"
require_jq

input="$(cat)"
sid="$(hook_session_id "$input")"
[ -n "$sid" ] || exit 0
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
[ -n "$cwd" ] && cd "$cwd" 2>/dev/null || true
wsp="$(find_workspace_root "${cwd:-$PWD}")"

sp="$(find_owned_running_pipeline "$wsp" "$sid")"
[ -n "$sp" ] || exit 0

status="$(jq -r '.status // empty' "$sp" 2>/dev/null || true)"
awaiting="$(jq -r '.awaiting // empty' "$sp" 2>/dev/null || true)"
[ "$status" = "running" ] || exit 0
[ "$awaiting" = "user" ] && exit 0

pdir="$(dirname "$sp")"
cfile="$pdir/.heartbeat"
sfile="$pdir/.heartbeat-sent"
count=0
[ -f "$cfile" ] && count="$(cat "$cfile" 2>/dev/null || printf 0)"
[[ "$count" =~ ^[0-9]+$ ]] || count=0
last_bucket=0
[ -f "$sfile" ] && last_bucket="$(cat "$sfile" 2>/dev/null || printf 0)"
[[ "$last_bucket" =~ ^[0-9]+$ ]] || last_bucket=0

bucket=$((count / HEARTBEAT_EVERY))
if [ "$bucket" -gt 0 ] && [ "$bucket" -gt "$last_bucket" ]; then
  printf '%s\n' "$bucket" > "$sfile" 2>/dev/null || true
  emit_ag_system_message "$(heartbeat_message "$sp")"
fi
exit 0
