---
name: atelier
description: Run the Atelier development flow when requested by the user or required by project instructions. Handles Atelier tasks, pipeline status, explicit resume and abort, including requests named atelier-cc, /atelier or atelier:atelier.
---

# Atelier for Codex

Resolve the directory containing this SKILL.md, then go up three directories
to the plugin root (`$P`). Use absolute paths based on that root. Keep the
shell in the user's project. Plugin hook environment variables may be absent
from shell commands.

Read [the shared driver](../../../commands/atelier.md) and
[the precepts](../../../docs/precepts.md). Follow the driver's route with the
text following the invocation as `$ARGUMENTS`. For example, `$atelier:atelier status`
only lists pipelines. Do not start a pipeline for status or a question about
the plugin. Read the corresponding guide under `$P/skills/` at each phase.

Apply these Codex conventions throughout the driver and guides:

- Use the current Codex thread ID (`printenv CODEX_THREAD_ID` in the shell)
  for `sourceSessionId` in Frame and explicit resume. This is the hook
  payload's `session_id`. If unavailable, keep status read-only and report
  the missing identifier before creating or adopting a run. Never infer
  ownership from the number of running pipelines.
- Use shell commands for Bash, file reads for Read and apply_patch for edits.
  Use the available user-input tool or ask in chat at interactive gates.
  Set `awaiting` before waiting. Honour permissions and explicit user limits.
- Use only available, authorised delegation tools. Map model labels to roles
  (lead, implementer, independent reviewer). If delegation is unavailable,
  work serially, record the limitation and distinguish self-review from
  independent review. Never invent a workflow, a reviewer or a tool result.
- Treat `$atelier:atelier resume <id>` as the Codex spelling of `/atelier resume <id>`.
  After a restart or compaction, re-read this skill, the driver, ledger, brief
  and progress before continuing an owned run. Check completion yourself even
  if hooks are disabled or awaiting trust. Report any missing validation.
