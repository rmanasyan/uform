import { expect, test } from 'vitest';
import { edgeLevels } from './edges';

const rate = 1000;
const tone = (n: number, amp: number) => Float32Array.from({ length: n }, (_, i) => amp * Math.sin(i / 3));

test('a clip that starts and ends in silence has quiet edges', () => {
  const clip = new Float32Array([...new Float32Array(50), ...tone(500, 0.5), ...new Float32Array(100)]);
  const { headDb, tailDb } = edgeLevels(clip, rate);
  expect(headDb).toBeLessThan(-60);
  expect(tailDb).toBeLessThan(-60);
});

test('speech running into the last 60 ms shows as a loud tail', () => {
  const clip = new Float32Array([...new Float32Array(50), ...tone(500, 0.5)]);
  expect(edgeLevels(clip, rate).tailDb).toBeGreaterThan(-20);
});
