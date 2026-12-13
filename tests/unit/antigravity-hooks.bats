#!/usr/bin/env bats
# Antigravity runtime support across all Atelier hooks and plugin manifests.

setup() {
  unset ATELIER_AUTONOMY ATELIER_HOST ATELIER_HOST_DONE_TOOL ATELIER_HOST_NEEDS_YOU_TOOL ATELIER_HOST_FINISH
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  TMP="$(mktemp -d)"
  mkdir -p "$TMP/.atelier/pipelines/p1"
  SP="$TMP/.atelier/pipelines/p1/state.json"
}
teardown() { rm -rf "$TMP"; }

mkstate() { # <sourceSessionId> <status> <awaiting-json> [done-json]
  printf '{"id":"p1","rung":2,"task":"Port studio to Rust","sourceSessionId":"%s","status":"%s","awaiting":%s,"phase":"execute","plan":["frame","brainstorm","spec","review","execute","validate","handoff"],"done":%s}\n' \
    "$1" "$2" "$3" "${4:-[]}" > "$SP"
}

@test "AG hooks.json and plugin.json exist and follow Antigravity schema" {
  jq -e '.name == "atelier"' "$ROOT/plugin.json" >/dev/null
  jq -e '.atelier.SessionStart | type == "array"' "$ROOT/hooks.json" >/dev/null
  jq -e '.atelier.PreInvocation | type == "array"' "$ROOT/hooks.json" >/dev/null
  jq -e '.atelier.Stop | type == "array"' "$ROOT/hooks.json" >/dev/null
  jq -e '.atelier.PreToolUse[0].matcher == "ask_question"' "$ROOT/hooks.json" >/dev/null
  jq -e '.atelier.PostToolUse[0].matcher == ""' "$ROOT/hooks.json" >/dev/null
}

@test "AG Stop: running + awaiting:null emits decision:continue (not block)" {
  mkstate conv-1 running null '["frame","brainstorm","spec","review"]'
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\",\"terminationReason\":\"NO_TOOL_CALL\"}" "$ROOT/hooks/stop.sh"
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r '.decision')" = "continue" ]
  [[ "$output" == *"commands/atelier.md"* ]]
}

@test "AG Stop: imported plugin layout resolves driver_doc_path to SKILL.md" {
  fake="$TMP/plugin"
  mkdir -p "$fake/hooks" "$fake/lib" "$fake/skills/atelier-cmd-atelier"
  cp "$ROOT/hooks/stop.sh" "$fake/hooks/stop.sh"
  cp "$ROOT/lib/common.sh" "$fake/lib/common.sh"
  : > "$fake/skills/atelier-cmd-atelier/SKILL.md"
  mkstate conv-1 running null '["frame"]'
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\",\"terminationReason\":\"NO_TOOL_CALL\"}" "$fake/hooks/stop.sh"
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r '.decision')" = "continue" ]
  [[ "$output" == *"skills/atelier-cmd-atelier/SKILL.md"* ]]
}

@test "AG Stop: allows USER_CANCELED, ERROR, MAX_FORCED_INVOCATIONS, MAX_TOKEN_BUDGET_EXCEEDED" {
  mkstate conv-1 running null '["frame"]'
  for tr in USER_CANCELED ERROR MAX_FORCED_INVOCATIONS MAX_TOKEN_BUDGET_EXCEEDED; do
    run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\",\"terminationReason\":\"$tr\"}" "$ROOT/hooks/stop.sh"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
}

@test "AG Stop: complete with handoff cleans .heartbeat, .heartbeat-sent, .await-since" {
  mkstate conv-1 complete null '["frame","brainstorm","spec","review","execute","validate","handoff"]'
  : > "$TMP/.atelier/pipelines/p1/.heartbeat"
  : > "$TMP/.atelier/pipelines/p1/.heartbeat-sent"
  : > "$TMP/.atelier/pipelines/p1/.await-since"
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/stop.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$TMP/.atelier/pipelines/p1/.heartbeat" ]
  [ ! -e "$TMP/.atelier/pipelines/p1/.heartbeat-sent" ]
  [ ! -e "$TMP/.atelier/pipelines/p1/.await-since" ]
}

@test "AG SessionStart: owned running emits injectSteps systemMessage" {
  mkstate conv-1 running null '["frame","brainstorm","spec","review"]'
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/session-start.sh"
  [ "$status" -eq 0 ]
  msg="$(printf '%s' "$output" | jq -r '.injectSteps[0].systemMessage.systemMessage')"
  [[ "$msg" == *"still RUNNING"* ]]
  [[ "$msg" == *"Port studio to Rust"* ]]
  [[ "$msg" == *"remaining=[execute,validate,handoff]"* ]]
}

@test "AG SessionStart: foreign running emits injectSteps resume nudge" {
  mkstate conv-OTHER running null
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/session-start.sh"
  [ "$status" -eq 0 ]
  msg="$(printf '%s' "$output" | jq -r '.injectSteps[0].systemMessage.systemMessage')"
  [[ "$msg" == *"/atelier resume p1"* ]]
}

@test "AG PostToolUse bumps counter and emits {}, PreInvocation fires once per bucket" {
  mkstate conv-1 running null '["frame","brainstorm","spec","review"]'
  export HEARTBEAT_EVERY=2
  # Call 1: PostToolUse bumps count=1, emits {}, PreInvocation silent
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/post-tool-use.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/pre-invocation.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]

  # Call 2: PostToolUse bumps count=2 (bucket 1), PreInvocation fires once and debounces
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/post-tool-use.sh"
  [ "$output" = "{}" ]
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/pre-invocation.sh"
  [ "$status" -eq 0 ]
  msg="$(printf '%s' "$output" | jq -r '.injectSteps[0].systemMessage.systemMessage')"
  [[ "$msg" == *"Atelier heartbeat"* ]]
  [[ "$msg" == *"Port studio to Rust"* ]]

  # Second PreInvocation in same bucket 1 -> silent
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/pre-invocation.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]

  # Calls 3 & 4 -> bucket 2 -> fires again
  bash "$ROOT/hooks/post-tool-use.sh" <<< "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" >/dev/null
  bash "$ROOT/hooks/post-tool-use.sh" <<< "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" >/dev/null
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\"}" "$ROOT/hooks/pre-invocation.sh"
  [ "$status" -eq 0 ]
  [[ "$(printf '%s' "$output" | jq -r '.injectSteps[0].systemMessage.systemMessage')" == *"Atelier heartbeat"* ]]
}

@test "AG AskGuard: emits top-level decision:deny when mid-autonomous or autonomous host" {
  mkstate conv-1 running null
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\",\"toolCall\":{\"name\":\"ask_question\"}}" "$ROOT/hooks/ask-guard.sh"
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r '.decision')" = "deny" ]
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput // empty')" = "" ]

  # Allowed during Brainstorm (awaiting:user) unless autonomous host
  mkstate conv-1 running '"user"'
  run bash -c 'printf "%s" "$1" | bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\",\"toolCall\":{\"name\":\"ask_question\"}}" "$ROOT/hooks/ask-guard.sh"
  [ -z "$output" ]

  run bash -c 'printf "%s" "$1" | ATELIER_AUTONOMY=autonomous bash "$2"' _ "{\"conversationId\":\"conv-1\",\"cwd\":\"$TMP\",\"toolCall\":{\"name\":\"ask_question\"}}" "$ROOT/hooks/ask-guard.sh"
  [ "$(printf '%s' "$output" | jq -r '.decision')" = "deny" ]
}
