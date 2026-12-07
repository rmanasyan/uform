import { expect, test } from 'vitest';
import { captionChunks } from './split';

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
