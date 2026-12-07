import { expect, test } from 'vitest';
import { moveDurationMs, pathPoints } from './path';

test('a move lasts distance/1.6 ms, clamped to 250–700 ms', () => {
  expect(moveDurationMs({ x: 0, y: 0 }, { x: 10, y: 0 })).toBe(250);
  expect(moveDurationMs({ x: 0, y: 0 }, { x: 800, y: 0 })).toBe(500);
  expect(moveDurationMs({ x: 0, y: 0 }, { x: 3000, y: 0 })).toBe(700);
});

test('the path eases from start to end at about 60 points a second', () => {
  const pts = pathPoints({ x: 100, y: 100 }, { x: 900, y: 500 }, 500);
  expect(pts).toHaveLength(30);
  expect(pts.at(-1)).toEqual({ x: 900, y: 500 });
  // ease-in-out: the first step is shorter than the middle one
  const step = (i: number) => Math.hypot(pts[i + 1]!.x - pts[i]!.x, pts[i + 1]!.y - pts[i]!.y);
  expect(step(0)).toBeLessThan(step(14));
});
