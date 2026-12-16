#!/usr/bin/env bats

setup() {
  unset ATELIER_AUTONOMY ATELIER_HOST ATELIER_HOST_DONE_TOOL ATELIER_HOST_NEEDS_YOU_TOOL ATELIER_HOST_FINISH
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  export PLUGIN_ROOT="$BATS_TEST_TMPDIR/plugin with spaces"
  ln -s "$ROOT" "$PLUGIN_ROOT"
  workspace="$BATS_TEST_TMPDIR/work tree"
  pipeline="$workspace/.atelier/pipelines/p1"
  mkdir -p "$pipeline" "$workspace/src"
  echo '{"id":"p1","sourceSessionId":"thread-a","phase":"execute","status":"running","awaiting":null,"done":["frame"],"plan":["frame","execute","handoff"]}' > "$pipeline/state.json"
}

invoke() {
  local cmd
  cmd="$(jq -er --arg event "$1" '.hooks[$event][0].hooks[0].command' "$ROOT/codex/hooks.json")"
  jq -nc --arg sid "$2" --arg cwd "$workspace/src" --arg event "$1" \
    '{session_id:$sid,cwd:$cwd,hook_event_name:$event,source:"resume",tool_name:"request_user_input"}' | bash -c "$cmd"
}

@test "Codex marketplace exposes the orchestration skill and shared driver" {
  jq -e '.plugins[0].source.path == "./" and .plugins[0].name == "atelier"' "$ROOT/.agents/plugins/marketplace.json"
  jq -e '.skills == "./codex/skills/" and .hooks == "./codex/hooks.json"' "$ROOT/.codex-plugin/plugin.json"
  grep -q '^name: atelier$' "$ROOT/codex/skills/atelier/SKILL.md"
  test -f "$ROOT/codex/skills/atelier/../../../commands/atelier.md"
}

@test "Codex re-grounds only the owner and blocks only its premature stop" {
  invoke SessionStart thread-a | jq -e '.hookSpecificOutput.additionalContext | contains("commands/atelier.md")'
  invoke Stop thread-a | jq -e '.decision == "block"'
  run invoke Stop thread-b
  [ "$status" = 0 ] && [ -z "$output" ]
  invoke SessionStart thread-b | jq -e '.hookSpecificOutput.additionalContext | contains("not owned")'
}

@test "Codex heartbeat and question guard reuse the ledger" {
  invoke PostToolUse thread-a
  [ "$(cat "$pipeline/.heartbeat")" = 1 ]
  invoke PreToolUse thread-a | jq -e '.hookSpecificOutput.permissionDecision == "deny"'
  jq '.awaiting="user"' "$pipeline/state.json" > "$pipeline/new"
  mv "$pipeline/new" "$pipeline/state.json"
  run invoke PreToolUse thread-a
  [ "$status" = 0 ] && [ -z "$output" ]
}

@test "workspace discovery stops at a linked worktree before its first ledger" {
  source "$ROOT/lib/common.sh"
  mkdir -p "$workspace/linked/src"
  echo 'gitdir: ../.git/worktrees/linked' > "$workspace/linked/.git"
  [ "$(find_workspace_root "$workspace/linked/src")" = "$workspace/linked" ]
}
