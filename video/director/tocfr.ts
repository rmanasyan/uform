// Variable-rate screencast frames → constant 30 fps footage at the capture's
// full size, which Remotion then scales into the 1600×900 inset.
//   npx tsx director/tocfr.ts takes/<n>
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { Frame } from './capture';

export function concatList(frames: Frame[]): string {
  const lines: string[] = [];
  for (let i = 0; i < frames.length; i++) {
    const f = frames[i]!;
    const next = frames[i + 1];
    lines.push(`file '${f.file}'`);
    if (next) lines.push(`duration ${Math.max(0.001, next.t - f.t).toFixed(6)}`);
  }
  // The concat demuxer ignores the last file's duration unless it's repeated.
  const last = frames.at(-1);
  if (last) lines.push(`file '${last.file}'`);
  return lines.join('\n') + '\n';
}

export function toCfr(takeDir: string): string {
  const frames: Frame[] = JSON.parse(readFileSync(join(takeDir, 'frames.json'), 'utf8'));
  writeFileSync(join(takeDir, 'frames.txt'), concatList(frames));
  const out = join(takeDir, 'footage.mp4');
  execFileSync(
    'ffmpeg',
    ['-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', 'frames.txt',
      '-vf', 'format=yuv420p', '-fps_mode', 'cfr', '-r', '30',
      '-c:v', 'libx264', '-crf', '14', '-g', '15', '-movflags', '+faststart', 'footage.mp4'],
    { cwd: takeDir, stdio: 'inherit' },
  );
  return out;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const dir = process.argv[2];
  if (!dir) {
    console.error('usage: npx tsx director/tocfr.ts takes/<n>');
    process.exit(2);
  }
  console.log(toCfr(resolve(dir)));
}
