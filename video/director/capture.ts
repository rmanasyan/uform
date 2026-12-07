// Captures the page over CDP's screencast: one JPEG per painted frame, with
// Chrome's own timestamp. Frames only arrive when something changes, so the
// index is variable-rate; tocfr.ts turns it into constant-rate footage.
import type { Page } from 'playwright';
import { mkdirSync, writeFileSync } from 'node:fs';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { VIEWPORT } from './timeline';

export type Frame = { file: string; t: number };
export type Capture = {
  /** ms since the epoch of the first frame (NaN until it arrives) */
  epoch0(): number;
  stop(): Promise<{ frames: number; fpsP10: number }>;
};

type ScreencastFrame = { data: string; sessionId: number; metadata: { timestamp?: number } };

export async function startCapture(page: Page, dir: string, dsf: number): Promise<Capture> {
  mkdirSync(join(dir, 'frames'), { recursive: true });
  const cdp = await page.context().newCDPSession(page);
  const index: Frame[] = [];
  const writes: Promise<void>[] = [];
  let epoch0 = Number.NaN;
  let firstFrame!: () => void;
  const first = new Promise<void>((resolve) => (firstFrame = resolve));

  cdp.on('Page.screencastFrame', (f: ScreencastFrame) => {
    // Ack first: Chrome sends the next frame only after the ack.
    cdp.send('Page.screencastFrameAck', { sessionId: f.sessionId }).catch(() => {});
    const ms = (f.metadata.timestamp ?? Date.now() / 1000) * 1000;
    if (Number.isNaN(epoch0)) {
      epoch0 = ms;
      firstFrame();
    }
    const file = `frames/${String(index.length).padStart(6, '0')}.jpg`;
    index.push({ file, t: (ms - epoch0) / 1000 });
    writes.push(writeFile(join(dir, file), Buffer.from(f.data, 'base64')));
  });

  await cdp.send('Page.startScreencast', {
    format: 'jpeg',
    quality: 80,
    maxWidth: Math.round(VIEWPORT.width * dsf),
    maxHeight: Math.round(VIEWPORT.height * dsf),
    everyNthFrame: 1,
  });
  // A static page paints nothing new; nudge one frame so the clock starts now.
  await page.evaluate(() => document.body.style.setProperty('--capture-nudge', String(Math.random())));
  await Promise.race([first, page.waitForTimeout(3000)]);

  return {
    epoch0: () => epoch0,
    async stop() {
      const stopMs = Date.now();
      await cdp.send('Page.stopScreencast').catch(() => {});
      await Promise.all(writes);
      const last = index.at(-1);
      // Hold the last frame until the moment capture stopped.
      if (last) index.push({ file: last.file, t: Math.max(last.t, (stopMs - epoch0) / 1000) });
      writeFileSync(join(dir, 'frames.json'), JSON.stringify(index));
      return { frames: index.length, fpsP10: fpsP10(index) };
    },
  };
}

/** 10th-percentile frame rate over the moments the page was moving (gaps over 0.25 s are a still page). */
export function fpsP10(frames: Frame[]): number {
  const rates: number[] = [];
  for (let i = 1; i < frames.length; i++) {
    const dt = frames[i]!.t - frames[i - 1]!.t;
    if (dt > 0 && dt <= 0.25) rates.push(1 / dt);
  }
  if (rates.length === 0) return 0;
  rates.sort((a, b) => a - b);
  return Math.round(rates[Math.floor(rates.length * 0.1)]! * 10) / 10;
}
