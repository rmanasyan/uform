import { describe, expect, test } from 'vitest';
import { fpsP10 } from './capture';
import { concatList } from './tocfr';

describe('concatList', () => {
  test('gives each frame the time until the next and repeats the last file', () => {
    const list = concatList([
      { file: 'frames/000000.jpg', t: 0 },
      { file: 'frames/000001.jpg', t: 0.5 },
      { file: 'frames/000001.jpg', t: 2 },
    ]);
    expect(list).toBe(
      "file 'frames/000000.jpg'\nduration 0.500000\n" +
        "file 'frames/000001.jpg'\nduration 1.500000\n" +
        "file 'frames/000001.jpg'\nfile 'frames/000001.jpg'\n",
    );
  });
});

describe('fpsP10', () => {
  test('ignores still gaps over 0.25 s', () => {
    const moving = Array.from({ length: 20 }, (_, i) => ({ file: 'f', t: i / 60 }));
    const frames = [...moving, { file: 'f', t: 5 }];
    expect(fpsP10(frames)).toBe(60);
  });

  test('is 0 for a page that never moved', () => {
    expect(fpsP10([{ file: 'f', t: 0 }, { file: 'f', t: 3 }])).toBe(0);
  });
});
