// 0:40 C2 Gap analysis: transfer discounts, a guarded remove, a live update, the graph.
import type { Act } from '../act';

export default async function c2(a: Act): Promise<void> {
  a.beat('c2');
  await a.nav('Gaps');
  await a.mark('c2.top');
  await a.hold(2, 0.6);
  await a.mark('c2.transfer', a.page.getByText('Phoenix LiveView', { exact: true }).first());
  await a.hold(2.5, 0.8);
  await a.mark('c2.covered', a.page.getByText('Functional Programming', { exact: true }).first());
  await a.hold(1.5, 0.6);
  await a.click('#remove-phoenix');
  await a.page.locator('#confirm-remove-container').waitFor({ state: 'visible' });
  await a.mark('c2.warn', '#confirm-remove-container');
  await a.hold(2.5, 1);
  await a.click('#cancel-remove');
  await a.page.locator('#confirm-remove-container').waitFor({ state: 'hidden' });
  await a.click('#remove-github-actions', { anchor: 'c2.removed' });
  await a.hold(2, 0.8);
  // The toast stays until dismissed, and it covers the List/Graph toggle.
  if (await a.page.locator('#flash-info').isVisible()) {
    await a.click('#flash-info');
    await a.page.locator('#flash-info').waitFor({ state: 'hidden', timeout: 5_000 }).catch(() => {});
  }
  await a.click('#gaps-view-graph');
  await a.settle();
  await a.mark('c2.graph');
  await a.hold(2.5, 0.8);
}
