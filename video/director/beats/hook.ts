// 0:00 Hook: the live landing page, scrolled once past its two promises.
import type { Act } from '../act';

export default async function hook(a: Act): Promise<void> {
  a.beat('hook');
  await a.goto('https://uform.mnsn.pro');
  await a.mark('hook.landing');
  await a.hold(2.5, 1);
  await a.reveal(a.page.getByText('Skip what you know').first());
  await a.hold(1.5, 0.6);
  await a.reveal(a.page.getByText('Fits your week').first());
  await a.mark('hook.week');
  await a.hold(2, 0.6);
}
