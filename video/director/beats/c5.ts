// 2:00 C5 AI coach, and when it fails: the session card, transfer notes, an
// injected 529 that falls back visibly, then a live quiz, graded.
import { execFileSync } from 'node:child_process';
import { TakeError, type Act } from '../act';
import { PREPARED, assignAnswers, topicOf } from '../answers';

// The page doesn't show the right choice before a pick, and today's card moves
// on between takes, so look the answer up by the card's question in the dev
// database (the coach card is stored on its path step).
const PSQL = process.env.PSQL ?? '/Applications/Postgres.app/Contents/Versions/latest/bin/psql';
const ANSWER_SQL =
  "select c->'check'->>'answer' from path_steps s, jsonb_each(s.coach->'cards') t(k, v), " +
  "jsonb_array_elements(v->'cards') c " +
  "where btrim(regexp_replace(replace(c->'check'->>'question', '`', ''), '\\s+', ' ', 'g')) = :'q' limit 1;";

function rightChoice(question: string): number | null {
  const out = execFileSync(
    PSQL,
    ['-h', 'localhost', '-p', process.env.PGPORT ?? '5434', '-U', 'postgres', '-d', 'uform_dev', '-At', '-v', `q=${question}`],
    { input: ANSWER_SQL },
  )
    .toString()
    .trim();
  return out === '' ? null : Number(out);
}

async function pickChoice(a: Act): Promise<void> {
  const question = ((await a.page.locator('#session-card-question').textContent()) ?? '').replace(/\s+/g, ' ').trim();
  const n = rightChoice(question);
  if (n === null) throw new TakeError(`c5: no stored answer for the card question "${question.slice(0, 80)}"`);
  const choice = a.page.locator(`#session-card-choice-${n}`);
  if (await choice.isDisabled()) throw new TakeError('c5: the session card was already answered');
  await a.click(choice);
  await a.expectText('#session-card-result', /Right/);
}

export default async function c5(a: Act): Promise<void> {
  a.beat('c5');
  await a.nav('Today');
  await a.cut('ai: session card', () => a.expectNoFallback('#session-card'));
  await a.mark('c5.card', '#session-card');
  await a.hold(2, 0.6);
  await pickChoice(a);
  await a.mark('c5.picked', '#session-card');
  await a.hold(1.5, 0.6);

  await a.nav('Path');
  const row = a.page.locator('#steps > li').filter({ has: a.page.getByText('Phoenix LiveView', { exact: true }) }).first();
  await a.click(row.locator('[id^="notes-toggle-"]'));
  await a.cut('ai: coach notes', () => a.expectNoFallback('#steps'));
  await a.mark('c5.notes', row);
  await a.hold(2.5, 0.8);
  await a.click(row.locator('[id$="-more-toggle"]'));
  await a.mark('c5.more', row);
  await a.hold(2, 0.6);

  // The fault first: a check graded earlier would reopen its result instead.
  await a.nav('Today');
  await a.click('#chaos-toggle');
  await a.hold(0.5, 0.5);
  await a.click('label[for="chaos-overloaded"]');
  await a.mark('c5.chaos', '#chaos-panel');
  await a.hold(1, 0.4);
  await a.click('#chaos-toggle');
  await a.cut('ai: session card under fault', () => a.expectNoFallback('#session-card', [/overloaded/i]));
  await a.click('#check-me');
  await a.cut('ai: the injected fault', () => a.expectText('#readiness-sheet', /overloaded/i, 30_000));
  await a.expectNoFallback('#readiness-sheet', [/overloaded/i]);
  await a.mark('c5.fallback', '#readiness-sheet-container');
  await a.hold(3, 1);

  // Back online: the sheet is modal, so close it before reaching the chaos panel.
  await a.key('Escape');
  await a.click('#chaos-toggle');
  await a.hold(0.4, 0.4);
  await a.click('label[for="chaos-none"]');
  await a.click('#chaos-toggle');
  await a.mark('c5.online');
  await a.click('#check-me');
  // Check me asks again by itself once the fault is off; Ask again shows only
  // if the sheet reopened on the kept fallback.
  const form = a.page.locator('#readiness-form');
  const retry = a.page.locator('#readiness-retry');
  await a.cut('ai: readiness questions', () =>
    form.or(retry).first().waitFor({ state: 'visible', timeout: 90_000 }),
  );
  if (!(await form.isVisible()) && (await retry.isVisible())) {
    await a.click(retry);
    await a.cut('ai: readiness questions', () => form.waitFor({ state: 'visible', timeout: 90_000 }));
  }
  await a.expectNoFallback('#readiness-sheet');
  await a.mark('c5.quiz', '#readiness-form');
  await a.hold(1.5, 0.6);
  const sheet = (await a.page.locator('#readiness-sheet').textContent()) ?? '';
  const topic = topicOf(sheet);
  if (!topic) throw new TakeError(`c5: no prepared answers for this quiz (${sheet.match(/questions about [^.]+/)?.[0] ?? 'unknown topic'}); add them to answers.ts`);
  const prompts = await a.page.locator('[id^="question-"][id$="-prompt"]').allTextContents();
  const answers = assignAnswers(prompts, PREPARED[topic]!);
  // Quick typing: three paragraphs at a reading pace would stall the beat.
  for (const [i, text] of answers.entries()) await a.type(`#answer-${i + 1}`, text, { delayMs: 8 });
  await a.click('#submit-answers');
  await a.cut('ai: grading', async () => {
    await a.page.locator('#readiness-feedback').waitFor({ state: 'visible', timeout: 90_000 });
    await a.expectNoFallback('#readiness-sheet');
  });
  await a.mark('c5.graded', '#readiness-feedback');
  await a.hold(3, 1);
  await a.key('Escape');
}
