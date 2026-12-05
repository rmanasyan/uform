---
description: Export sanitized Claude Code session logs into agent-logs/ for the submission
---

Export the agent session logs for the submission:

1. Run `elixir scripts/export_agent_logs.exs` (added in M6). It copies this project's Claude Code transcripts, including subagent transcripts, into `agent-logs/claude-code/` and redacts:
   - home paths (replaced with `~`);
   - email addresses;
   - the owner's real name;
   - account and organization IDs;
   - `sk-ant-` keys;
   - every embedded image.
2. Run `scripts/check_logs_clean.sh`. It must report no leaks.
3. Skim the diff for anything personal that the patterns missed. Commit only the sanitized output, never the raw logs.
