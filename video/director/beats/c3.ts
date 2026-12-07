// 1:05 C3 Learning path: prerequisites first, estimates, paces against the deadline.
import type { Act } from '../act';

export default async function c3(a: Act): Promise<void> {
  a.beat('c3');
  await a.nav('Path');
  await a.mark('c3.steps');
  await a.hold(2.5, 0.8);
  await a.reveal(
    a.page.locator('#steps > li').filter({ has: a.page.getByText('Phoenix LiveView', { exact: true }) }).first(),
  );
  await a.hold(1.5, 0.6);
  await a.click('#pace-gentle');
  await a.expectText('#plan-fit', /over by|runs past/i);
  await a.mark('c3.over', '#plan-fit');
  await a.hold(3, 1);
  await a.click('#pace-steady');
  await a.expectText('#plan-fit', /fits/i);
  await a.mark('c3.fits', '#plan-fit');
  await a.hold(2, 0.6);
}
