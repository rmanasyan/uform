---
description: Export sanitized Claude Code session logs into agent-logs/ for the submission
---

Export the agent session logs for the submission:

1. Run `elixir scripts/export_agent_logs.exs`. It rebuilds `agent-logs/claude-code/` from this project's Claude Code transcripts (the `~/.claude/projects/` dir named after this checkout, plus its `.claude/worktrees/` dirs), subagent transcripts included, and writes the index `agent-logs/README.md`. It prints one summary line and nothing from the logs. It keeps only the user, assistant and system messages, replaces images and documents, drops thinking signatures, redacted thinking and internal records, and redacts by pattern and by the identity it reads at run time:
   - `sk-ant-` keys, credentials in URLs, `KEY=value` and `token=value` secrets (quoted or not), `Name: value` secret headers and YAML keys, secret fields in JSON, maps, dicts and header tuples (`authorization` included), deploy webhook paths, and long tokens and base64 secrets;
   - email addresses, except `noreply@anthropic.com` and the example domains;
   - account and organization IDs, and the owner's GitHub id;
   - home paths (replaced with `~`, URL-encoded ones too), the machine's hostname, and the owner's name and username.

   Placeholders such as `$VAR`, `${…}` and `<…>` stay. It refuses, changing nothing, unless the out dir is missing, empty or an earlier export (it carries an `.export-agent-logs` marker), and unless the index's `README.md` is missing or an earlier index.

   Flags, all optional:
   - `--source DIR` (repeatable): read these project dirs instead;
   - `--out DIR`: write here instead of `agent-logs/claude-code` (rebuilt from scratch; the index goes in its parent);
   - `--name NAME`, `--email EMAIL`, `--home DIR`, `--hostname NAME`: the identity to redact, instead of `git config user.name`, `git config user.email`, `$HOME` and `scutil --get LocalHostName` (else `hostname`).
2. Run `scripts/check_logs_clean.sh`. It must report no leaks. With no arguments it checks `agent-logs/` with every rule and the tracked files with the identity rules; `--tracked` checks only the tracked files; paths check only those, with every rule. It prints `path:line: pattern-name` for each hit, never the match, and exits 1. It fails closed: a file it can't scan, or a scan that errors, gives exit 2.
3. Skim the diff for anything personal that the patterns missed. Commit only the sanitized output, never the raw logs.
