import { expect, test } from 'vitest';
import { toSrt } from './srt';

test('numbers the cues and writes SRT times', () => {
  expect(
    toSrt([
      { text: 'Hello there.', outFrom: 1.25, outTo: 3 },
      { text: 'Next one.', outFrom: 61.5, outTo: 62.004 },
    ]),
  ).toBe('1\n00:00:01,250 --> 00:00:03,000\nHello there.\n\n2\n00:01:01,500 --> 00:01:02,004\nNext one.\n');
});
