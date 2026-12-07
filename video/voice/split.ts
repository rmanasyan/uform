// Pure helper: how a cue's caption splits into timed lines.

export type Chunk = { text: string; startS: number; endS: number };
export type CueAudio = Record<string, { file: string; durS: number; chunks: Chunk[] }>;

const r2 = (n: number) => Math.round(n * 100) / 100;

/**
 * Caption lines of at most `maxWords` words, sharing [startS, endS] by
 * character count. A line ends at a sentence, or at a comma, colon or
 * semicolon once it has 4 words; a last line of one word joins the one before.
 */
export function captionChunks(caption: string, startS: number, endS: number, maxWords = 7): Chunk[] {
  const words = caption.split(/\s+/).filter(Boolean);
  const groups: string[][] = [[]];
  for (const w of words) {
    const line = groups.at(-1)!;
    line.push(w);
    const n = line.length;
    if (n >= maxWords || (/[.?!]$/.test(w) && n >= 2) || (/[,:;]$/.test(w) && n >= 4)) groups.push([]);
  }
  if (groups.at(-1)!.length === 0) groups.pop();
  if (groups.length > 1 && groups.at(-1)!.length === 1) groups.at(-2)!.push(...groups.pop()!);
  const lines = groups.map((g) => g.join(' '));
  const total = lines.reduce((s, l) => s + l.length, 0) || 1;
  let t = startS;
  return lines.map((text, i) => {
    const end = i === lines.length - 1 ? endS : t + ((endS - startS) * text.length) / total;
    const chunk = { text, startS: r2(t), endS: r2(end) };
    t = end;
    return chunk;
  });
}
