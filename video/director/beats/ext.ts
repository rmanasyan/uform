// 2:40 Extensions: calendar export, a skill map for any field, the live deploy.
import type { Act } from '../act';

export default async function ext(a: Act): Promise<void> {
  a.beat('ext');
  await a.nav('Path');
  await a.reveal('#export');
  await a.mark('ext.export', '#export');
  await a.hold(1, 0.4);
  // The .ics downloads; there's nothing to show beyond the click.
  const download = a.page.waitForEvent('download', { timeout: 10_000 }).catch(() => null);
  await a.click('#export-ics');
  await (await download)?.delete().catch(() => {});
  await a.hold(1, 0.4);

  await a.nav('Profile');
  await a.click('#step-goal');
  await a.settle();
  await a.click('#plan-another-field', { navigates: true });
  await a.settle();
  const topic = a.page.locator('#topic-form input[type=text], #topic-form textarea').first();
  await a.type(topic, 'Underwater photography');
  await a.click('#draft-pack');
  await a.cut('ai: skill map draft', async () => {
    await a.page.locator('#pack-title').waitFor({ state: 'visible', timeout: 90_000 });
    await a.expectNoFallback();
  });
  await a.mark('ext.map', '#pack-title');
  await a.hold(2, 0.6);
  await a.reveal('#pack-preview');
  await a.hold(2, 0.6);

  await a.goto('https://uform.mnsn.pro');
  await a.mark('ext.end');
  await a.hold(3, 1.5);
}
