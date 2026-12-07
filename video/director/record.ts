// One take: reset Alex, sign in, chaos off, run every beat under capture.
//   npm run take -- --warmup   same run without capture, to warm the coach answers
//   npm run take               the take; writes takes/<stamp>/{frames/,frames.json,timeline.json}
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium, type Page } from 'playwright';
import { Act, TakeError } from './act';
import { startCapture, type Capture } from './capture';
import { login } from './login';
import { VIEWPORT, type Timeline } from './timeline';
import hook from './beats/hook';
import c1 from './beats/c1';
import c2 from './beats/c2';
import c3 from './beats/c3';
import c4 from './beats/c4';
import c5 from './beats/c5';
import ext from './beats/ext';

const BASE = 'http://localhost:4000';
const EMAIL = 'alex@example.com';
const video = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const repo = resolve(video, '..');
const warmup = process.argv.includes('--warmup');

function reset(): void {
  const path = '$HOME/.elixir-install/installs/otp/29.1.3/bin:$HOME/.elixir-install/installs/elixir/1.20.5-otp-29/bin:$PATH';
  // The task logs every query at debug level; print only its summary line.
  const out = execFileSync('bash', ['-c', `export PATH=${path} && mix uform.demo.reset 2>&1`], { cwd: repo }).toString();
  console.log(out.split('\n').find((l) => l.startsWith('Reset ')) ?? out.slice(-400));
}

async function chaosOff(page: Page): Promise<void> {
  const toggle = page.locator('#chaos-toggle');
  if ((await toggle.count()) === 0) return;
  if ((await page.locator('#chaos-none').isChecked().catch(() => true)) === true) return;
  if ((await toggle.getAttribute('aria-expanded')) !== 'true') await toggle.click();
  await page.locator('label[for="chaos-none"]').click();
  await page.waitForTimeout(300);
  if ((await toggle.getAttribute('aria-expanded')) === 'true') await toggle.click();
}

reset();
const browser = await chromium.launch({ channel: 'chromium' });
const ctx = await browser.newContext({
  viewport: VIEWPORT,
  deviceScaleFactor: 1,
  timezoneId: 'UTC',
  locale: 'en-US',
  colorScheme: 'light',
  acceptDownloads: true,
});
await ctx.newPage();
await login(ctx, BASE, EMAIL);
const page = ctx.pages()[0]!;
await page.goto(`${BASE}/today`);
await page.locator('[data-phx-main].phx-connected').waitFor();
await chaosOff(page);

const stamp = new Date().toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
const dir = join(video, 'takes', warmup ? `warmup-${stamp}` : stamp);
mkdirSync(dir, { recursive: true });
let cap: Capture | null = null;
if (!warmup) cap = await startCapture(page, dir, 1);
const a = new Act(page, cap ? cap.epoch0 : () => Number.NaN);

let failed: unknown = null;
const started = Date.now();
try {
  await hook(a);
  await c1(a);
  await c2(a);
  await c3(a);
  await c4(a);
  await c5(a);
  await ext(a);
} catch (e) {
  failed = e;
  await page.screenshot({ path: join(dir, 'failure.png') }).catch(() => {});
}
// Stop recording before the cleanup trip back to /today, so it never lands in the footage.
if (cap) {
  const endT = (Date.now() - cap.epoch0()) / 1000;
  const r = await cap.stop();
  const timeline: Timeline = { take: stamp, epoch0: cap.epoch0(), dsf: 1, endT, events: a.events() };
  writeFileSync(join(dir, 'timeline.json'), JSON.stringify(timeline, null, 1));
  console.log(`frames ${r.frames}, fps p10 ${r.fpsP10}`);
}
await page.goto(`${BASE}/today`).catch(() => {});
await chaosOff(page).catch(() => {});
await browser.close();

const secs = Math.round((Date.now() - started) / 1000);
if (failed) {
  const msg = failed instanceof TakeError || failed instanceof Error ? failed.message : String(failed);
  console.error(`take failed after ${secs}s: ${msg}\n(see ${join(dir, 'failure.png')})`);
  process.exit(1);
}
console.log(`${warmup ? 'warm-up' : 'take'} ok in ${secs}s → ${dir}`);
