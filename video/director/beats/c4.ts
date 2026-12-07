// 1:30 C4 Progress check: done, missed, a new goal in plain words, the diff.
import type { Act } from '../act';

const GOAL = 'I want to build realtime dashboards with Phoenix LiveView';

export default async function c4(a: Act): Promise<void> {
  a.beat('c4');
  await a.nav('Today');
  await a.cut('ai: session card', () => a.expectNoFallback('#session-card'));
  await a.mark('c4.today');
  await a.hold(1.5, 0.6);
  await a.click('#mark-done');
  await a.expectText('#notice-text', /Marked .+ done/);
  await a.mark('c4.done', '#notice');
  await a.hold(2.5, 0.8);
  await a.click('#missed-yesterday');
  await a.expectText('#notice-text', /starts again from today/i);
  await a.mark('c4.missed', '#notice');
  await a.hold(2, 0.6);

  await a.nav('Profile');
  await a.click('#step-goal');
  await a.settle();
  await a.page.locator('#goal-text').fill('');
  await a.mark('c4.describe', '#goal-text');
  await a.type('#goal-text', GOAL);
  await a.click('#interpret-goal');
  await a.cut('ai: interpret goal', async () => {
    await a.page.locator('#goal-proposal').waitFor({ state: 'visible', timeout: 90_000 });
    await a.expectNoFallback('#goal-proposal');
  });
  await a.mark('c4.proposal', '#goal-proposal');
  await a.hold(2.5, 0.8);
  await a.click('#save-goal');
  await a.expectText('#save-row-goal', 'No unsaved changes.');

  await a.nav('Progress');
  await a.cut('ai: replan summary', () => a.expectNoFallback());
  await a.mark('c4.diff', '#versions');
  await a.hold(3, 1);
}
