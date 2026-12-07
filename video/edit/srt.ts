// SRT captions for the upload (YouTube takes them as a separate track).
const stamp = (s: number) => {
  const ms = Math.round(s * 1000);
  const p = (n: number, w = 2) => String(n).padStart(w, '0');
  return `${p(Math.floor(ms / 3_600_000))}:${p(Math.floor(ms / 60_000) % 60)}:${p(Math.floor(ms / 1000) % 60)},${p(ms % 1000, 3)}`;
};

export function toSrt(captions: { text: string; outFrom: number; outTo: number }[]): string {
  return captions.map((c, i) => `${i + 1}\n${stamp(c.outFrom)} --> ${stamp(c.outTo)}\n${c.text}\n`).join('\n');
}
