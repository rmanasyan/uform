// 0:15 C1 Skill profile: skills, goal and week; 25-minute sessions, saved.
import type { Act } from '../act';

export default async function c1(a: Act): Promise<void> {
  a.beat('c1');
  await a.goto('http://localhost:4000/profile');
  await a.mark('c1.profile');
  await a.hold(2.5, 0.8);
  await a.click('#step-goal');
  await a.settle();
  await a.mark('c1.goal', '#current-goal');
  await a.hold(2, 0.6);
  await a.click('#step-availability');
  await a.settle();
  await a.mark('c1.week', '#availability-form');
  await a.select('#session-minutes', '25');
  await a.click('#save-availability');
  await a.expectText('#save-row-availability', 'No unsaved changes.');
  await a.mark('c1.saved', '#save-row-availability');
  await a.hold(2, 0.6);
}
