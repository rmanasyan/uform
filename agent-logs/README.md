# Agent session logs

The Claude Code sessions that built uform, one JSONL file per session in `claude-code/`, with the subagents each session dispatched under `claude-code/<session>/subagents/`. Exported by `scripts/export_agent_logs.exs` and checked for leaks by `scripts/check_logs_clean.sh`.

- **Kept:** user, assistant and system messages (text, thinking, tool calls and tool results) with their ids, parents and timestamps, each session's title, and each subagent's type and task.
- **Removed:** images, documents, thinking signatures and redacted thinking, token usage, internal records (API requests, queue and data-flow records, attachments), working directories, branches and raw tool-result metadata.
- **Redacted:** keys, tokens, passwords and other secrets, credentials in URLs, email addresses, account and organization IDs, home paths, the machine's name, and the owner's name and username.

| Started | Session | Title | Messages | Subagents |
|---|---|---|---|---|
| 2026-12-05 | [77aac718](claude-code/77aac718-9c91-4435-a238-10cb64981046.jsonl) | Uform hackathon project planning | 1162 | 37 |
| 2026-12-05 | [67bd47b3](claude-code/67bd47b3-6acd-45a1-b516-cd624c11a8a2.jsonl) | M3: LiveView UI for C1–C4 (uform) | 587 | 20 |
| 2026-12-05 | [b859c3d3](claude-code/b859c3d3-c1ed-48b3-be5c-3e49a03b93c9.jsonl) | Running app visibility and startup | 72 | 0 |
| 2026-12-05 | [f4691ccd](claude-code/f4691ccd-fce9-4405-8555-2321c9d75c67.jsonl) | Design overhaul and UI/UX review | 1653 | 77 |
| 2026-12-06 | [b5216f02](claude-code/b5216f02-dfe0-4226-bee1-b0e09472ee3e.jsonl) | Demo replan seed and Gaps/Path estimate mismatch | 374 | 1 |
| 2026-12-06 | [577dcf81](claude-code/577dcf81-7a7d-47fa-877a-e32fb208c534.jsonl) | M4 leftover bugs | 635 | 5 |
| 2026-12-06 | [37a35678](claude-code/37a35678-647a-43cf-9482-4e0d0f35a057.jsonl) | Design refinements and alignment fixes | 1009 | 4 |
| 2026-12-06 | [727a74cd](claude-code/727a74cd-0a04-4239-bfa2-52000d318842.jsonl) | Polish five UI issues found in the M4 review | 484 | 2 |
| 2026-12-06 | [41e0c9da](claude-code/41e0c9da-4a25-4536-a47f-400d120d2b45.jsonl) | M5 | 1006 | 46 |
| 2026-12-06 | [85433a28](claude-code/85433a28-f02b-4c48-be89-68acbd1e0a26.jsonl) | Path step learning experience | 1017 | 27 |
| 2026-12-06 | [07729445](claude-code/07729445-a536-4295-b566-2a62f09d356d.jsonl) | Make the layout width consistent across pages | 1063 | 2 |
| 2026-12-06 | [1386c983](claude-code/1386c983-1a2a-46a2-81b3-4917f9d6b202.jsonl) | Coordinate three running sessions | 261 | 0 |
| 2026-12-06 | [3ae46460](claude-code/3ae46460-21d7-4fd3-85c5-ae86db978429.jsonl) | M6 work (excluding video) | 818 | 15 |
| 2026-12-07 | [177d9c5e](claude-code/177d9c5e-91d6-4816-a6ed-9382a32049c3.jsonl) | Agent-driven presentation video | 1240 | 4 |
