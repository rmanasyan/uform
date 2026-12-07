import { expect, test } from 'vitest';
import { captionChunks, cueSpans } from './split';
import type { Alignment } from './tts';
import type { Beat } from '../script/cues';

// "Hello there." at 0–1.2 s, a pause on the space to 1.8 s, "Next one." to 2.7 s.
function alignment(): Alignment {
  const text = 'Hello there. Next one.';
  const start: number[] = [];
  const end: number[] = [];
  for (let i = 0; i < text.length; i++) {
    if (i < 12) [start[i], end[i]] = [i * 0.1, i * 0.1 + 0.1];
    else if (i === 12) [start[i], end[i]] = [1.2, 1.8];
    else [start[i], end[i]] = [1.8 + (i - 13) * 0.1, 1.9 + (i - 13) * 0.1];
  }
  return { characters: [...text], character_start_times_seconds: start, character_end_times_seconds: end };
}

const beat: Beat = {
  id: 'c1',
  label: 'C1',
  zooms: [],
  cues: [
    { id: 'c1.a', anchor: 'a', say: 'Hello there.', caption: 'Hello there.' },
    { id: 'c1.b', anchor: 'b', say: 'Next one.', caption: 'Next one.' },
  ],
};

test('cueSpans cuts between cues at the middle of the pause', () => {
  expect(cueSpans(beat, alignment())).toEqual([
    { cueId: 'c1.a', startS: 0, endS: 1.5 },
    { cueId: 'c1.b', startS: 1.5, endS: 2.85 },
  ]);
});

test('captionChunks keeps at most 7 words a line, timed by length', () => {
  expect(captionChunks('one two three four five six seven eight nine ten', 0, 10)).toEqual([
    { text: 'one two three four five six seven', startS: 0, endS: 7.02 },
    { text: 'eight nine ten', startS: 7.02, endS: 10 },
  ]);
});

test('captionChunks ends a line at a sentence, and at a comma once it has a few words', () => {
  expect(captionChunks('This is uform: you plus form. Give it your skills and a goal, and it plans a path.', 0, 10).map((c) => c.text)).toEqual([
    'This is uform: you plus form.',
    'Give it your skills and a goal,',
    'and it plans a path.',
  ]);
});

test('captionChunks never leaves one word on its own line', () => {
  expect(captionChunks('one two three four five six seven eight', 0, 8).map((c) => c.text)).toEqual([
    'one two three four five six seven eight',
  ]);
});
