---
description: Export sanitized Claude Code session logs into agent-logs/ for the submission
---

Export the agent session logs for the submission:

1. Run `elixir scripts/export_agent_logs.exs`. It rebuilds `agent-logs/claude-code/` from this project's Claude Code transcripts (every `~/.claude/projects/` dir named after this checkout, worktrees included), subagent transcripts included, and writes the index `agent-logs/README.md`. It prints one summary line and nothing from the logs. It keeps only the user, assistant and system messages, replaces images, drops thinking signatures and internal records, and redacts by pattern and by the identity it reads at run time:
   - `sk-ant-` keys, credentials in URLs, `…KEY=`-style secrets, secret JSON fields, deploy webhook paths and long tokens;
   - email addresses, except `noreply@anthropic.com` and the example domains;
   - account and organization IDs, and the owner's GitHub id;
   - home paths (replaced with `~`), and the owner's name and username.

   Flags, all optional:
   - `--source DIR` (repeatable): read these project dirs instead;
   - `--out DIR`: write here instead of `agent-logs/claude-code` (rebuilt from scratch; the index goes in its parent);
   - `--name NAME`, `--email EMAIL`, `--home DIR`: the identity to redact, instead of `git config user.name`, `git config user.email` and `$HOME`.
2. Run `scripts/check_logs_clean.sh`. It must report no leaks. With no arguments it checks `agent-logs/` with every rule and the tracked files with the identity rules; pass paths to check only those, with every rule. It prints `path:line: pattern-name` for each hit, never the match.
3. Skim the diff for anything personal that the patterns missed. Commit only the sanitized output, never the raw logs.
