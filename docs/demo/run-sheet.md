# Demo run-sheet

How to set up, record and recover the demo in [`script.md`](script.md). The main take runs locally; the deploy variant is at the end.

## Before recording

1. **Check the AI budget.** The daily token cap (`UFORM_LLM_DAILY_TOKENS`, 200 000) is shared by every dev server and resets at 00:00 UTC. A rehearsal plus a take uses roughly 60–80k tokens. Count today's tokens the way the app does:

   ```bash
   mix run -e 'IO.puts(Uform.LLM.Usage.tokens_on(Date.utc_today()))'
   ```

   Above about 120 000, wait for the reset or expect fallback badges on camera.
2. **Start the server with chaos on** (restart one that's already running, so it picks up the latest code):

   ```bash
   UFORM_CHAOS=1 mix phx.server
   ```

3. **Reset the learner:**

   ```bash
   mix uform.demo.reset
   ```

   It reseeds `alex@example.com` as Alex as of today (version 2 of the path, two steps done, yesterday missed) and keeps any coach answers already written for the same steps. `--fresh` drops them. "Today" here is the UTC date, while the pages use the browser's, so reset in the daytime: just after local midnight the two can differ by a day.
4. **Sign in** at `http://localhost:4000/users/log-in` with `alex@example.com`, then open the link from `http://localhost:4000/dev/mailbox`.
5. **Rehearse once,** following the script end to end. This warms the coach answers for Today and Path. Progress's summary and the readiness questions are live calls in every take (cut the wait). Then run `mix uform.demo.reset` again: it keeps the stored answers, so the take opens warm. The reset doesn't clear the per-learner AI limit (30 calls per 10 minutes, chaos calls included) or the chaos setting, so wait 10 minutes or restart the server (with `UFORM_CHAOS=1` again) before the take, and before any retake.
6. **Set the chaos panel to Off** (the header's **Chaos** button), if it isn't already after a restart. The reset doesn't touch it.
7. **Browser:**
   - one window, with one tab on the landing page at `https://uform.mnsn.pro` and one on `http://localhost:4000/profile`;
   - window 1440×900, zoom 100 %, bookmarks bar hidden, notifications off (Focus on).
8. **Reload the local tab** after every reset: pages open before a reset still show the old state.

## The take

Follow the beats in [`script.md`](script.md):

| Beat | Click path |
|---|---|
| Hook | Landing page |
| C1 | Profile → Your week → Save |
| C2 | Gaps → Remove Phoenix → Keep it → Remove GitHub Actions → Graph |
| C3 | Path → Gentle → Steady |
| C4 | Today → Mark done → I missed yesterday → Profile → Goal → Find the skills → Save → Progress |
| C5 | Today card → Path → Coach notes → More from the coach → Today → Chaos → Overloaded (529) → Check me → Chaos → Off → Ask again → answers → Check my answers |
| Extensions | Path → Download calendar → Profile → Goal → Draft a skill map → landing page |

The C1 to C4 edits each make a new path version, so Progress shows a short history by the time C4 gets there. That's intended.

Small timing notes from the rehearsal:
- After **Remove GitHub Actions**, wait for the toast to fade before clicking **Graph**; it covers the toggle for a few seconds.
- Give the chaos panel half a second to open before picking a fault; an early click can miss.
- Pause a beat after each click that opens a dialog, so the frame shows it open.

## Recovery

| Problem | Fix |
|---|---|
| A step was marked done or a skill removed by mistake | `mix uform.demo.reset`, then reload, then start the beat again. |
| An AI block is slow | Keep going and cut the wait in editing; every block shows a status badge. |
| A badge says "Daily AI budget used" | The budget is spent. It's a real fallback, so it can stay in the take, or wait for 00:00 UTC. |
| The skill-map draft takes long | It's allowed up to 60 s. Cut the wait. |
| A badge says "Too many AI requests for now" | The per-learner limit (30 calls per 10 minutes) is used up, chaos calls included. Wait 10 minutes or restart the server, which also clears the chaos setting. |
| A page looks stale after a reset | Reload it. |

## Agent-made cut

The submitted video is recorded by a Playwright script and edited in Remotion: the code is in [`video/`](../../video), the plan in [`docs/plans/2026-12-07-video.md`](../plans/2026-12-07-video.md). It follows this script's beats, but a script clicks them, so none of the timing notes above apply. From `video/`, after `npm install` and `npm run fonts`:

1. **Restart the server** with chaos on and a raised local budget: the `uform-video` launch config (`UFORM_CHAOS=1 UFORM_LLM_DAILY_TOKENS=500000 mix phx.server`). A restart clears the per-learner AI limit, which a take nearly fills.
2. **Warm up** (first time, or after `--fresh`): `npm run take -- --warmup` runs every beat without recording, so the coach answers are stored. Restart the server again.
3. **Take:** `npm run take` resets Alex, signs in through the dev mailbox, records every beat to `takes/<stamp>/` and fails loudly, naming the beat, on anything off: a fallback badge outside C5, a reload, a missing status line. Rerun it until it passes.
4. **Footage:** `npm run cfr -- takes/<stamp>`.
5. **Voice:** `npm run voice` reads `script/cues.ts` in the cloned voice (the ElevenLabs key comes from the macOS Keychain, service `elevenlabs-api-key`; the voice ID from `video/.voice-id`). It stops if the voiceover runs over 155 s. `npm run voice -- --placeholder` uses macOS `say` instead.
6. **Edit:** `npm run edl -- takes/<stamp>` fits the footage to the voice and writes `out/uform-demo.srt`.
7. **Render:** `npm run render` writes `out/uform-demo.mp4` (1920×1080, H.264). `npm run studio` previews it.

## Deploy variant

At `https://uform.mnsn.pro`, click **Try the demo**. It opens a fresh guest as Alex with no coach answers yet, so the first AI blocks load live. The chaos panel shows only if `UFORM_CHAOS=1` is set on the deploy. Guests are limited to 10 per IP an hour, and AI calls to 30 per learner every 10 minutes. That AI limit applies locally too, and the in-memory count survives a reset.

## After recording

1. Upload the video (YouTube unlisted or Loom).
2. Put the link in `README.md` (the "Video" line) and in `docs/submission.md`.
3. Run `/export-logs` again, so the logs include today's sessions; `scripts/check_logs_clean.sh` must be clean. Commit the refreshed `agent-logs/` with a `Decision: D2` trailer, then run `scripts/decisions.sh --write` and commit it as "Sync worklog commit refs".
4. Follow the pre-submit checklist in `docs/submission.md`, then press Submit.
