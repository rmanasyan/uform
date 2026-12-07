// How loud a clip is at its very start and end: speech there is a cut through
// a word, or another line bleeding in.
export const HEAD_S = 0.03;
export const TAIL_S = 0.06;
/** Quieter than this, an edge counts as silence. */
export const EDGE_DB = -45;

const db = (xs: Float32Array) => {
  let sum = 0;
  for (const x of xs) sum += x * x;
  return 10 * Math.log10(sum / Math.max(1, xs.length) + 1e-12);
};

export function edgeLevels(samples: Float32Array, rate: number): { headDb: number; tailDb: number } {
  const head = Math.round(HEAD_S * rate);
  const tail = Math.round(TAIL_S * rate);
  return { headDb: db(samples.subarray(0, head)), tailDb: db(samples.subarray(Math.max(0, samples.length - tail))) };
}
