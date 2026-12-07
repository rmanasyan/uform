// The director's hands: every move, click and type goes through here, moves
// the real mouse along an eased path, and lands in the take's timeline.
import type { Locator, Page } from 'playwright';
import { moveDurationMs, pathPoints, type Point } from './path';
import type { BeatId, Box, Ev } from './timeline';

export class TakeError extends Error {}

type Target = string | Locator;
type Section = 'Today' | 'Path' | 'Gaps' | 'Progress' | 'Profile';

export class Act {
  private log: Ev[] = [];
  private pos: Point = { x: 800, y: 450 };
  private current: BeatId | 'setup' = 'setup';
  private navigating = 0;
  private failure: TakeError | null = null;

  constructor(
    readonly page: Page,
    private epoch0: () => number,
  ) {
    // A full page load nobody asked for is live reload or a crash: the take is spoiled.
    page.on('load', () => {
      if (this.navigating === 0) this.failure ??= new TakeError(`unexpected page load in ${this.current}: ${page.url()}`);
    });
  }

  /** Seconds since the first frame, or NaN before the capture starts (nothing is logged then). */
  private now(): number {
    return (Date.now() - this.epoch0()) / 1000;
  }

  private push(ev: Ev): void {
    const t = 't' in ev ? ev.t : ev.t0;
    if (!Number.isNaN(t)) this.log.push(ev);
  }

  private check(): void {
    if (this.failure) throw this.failure;
  }

  events(): Ev[] {
    return this.log;
  }

  beat(id: BeatId): void {
    this.current = id;
    this.push({ kind: 'beat', t: this.now(), beat: id });
  }

  private loc(target: Target): Locator {
    return typeof target === 'string' ? this.page.locator(target).first() : target;
  }

  private async expectNavigation<T>(fn: () => Promise<T>): Promise<T> {
    this.navigating++;
    try {
      return await fn();
    } finally {
      this.navigating--;
    }
  }

  /**
   * Waits for a LiveView page to connect and for its loading skeleton to go,
   * and cuts that wait from the footage. Non-LiveView pages: just load.
   */
  async settle(timeoutMs = 30_000): Promise<void> {
    await this.cut('page load', () => this.settleWait(timeoutMs));
    await this.guardSocket();
  }

  /**
   * Connected, and no loading skeleton for two looks in a row: a page's async
   * load starts after it connects, so one look can come too early.
   */
  private async settleWait(timeoutMs: number): Promise<void> {
    if ((await this.page.locator('[data-phx-main]').count()) === 0) return;
    await this.page.locator('[data-phx-main].phx-connected').waitFor({ timeout: timeoutMs });
    const end = Date.now() + timeoutMs;
    let calm = 0;
    while (calm < 2) {
      if (Date.now() > end) throw new TakeError(`page still loading in ${this.current}`);
      await this.page.waitForTimeout(150);
      const busy = await this.page.evaluate(() =>
        [...document.querySelectorAll('[id$="-loading"], [id$="-skeleton"]')].some((e) => (e as HTMLElement).offsetParent !== null),
      );
      calm = busy ? 0 : calm + 1;
    }
  }

  private async guardSocket(): Promise<void> {
    const broken = '[data-phx-main].phx-error, [data-phx-main].phx-disconnected';
    if ((await this.page.locator(broken).count()) === 0) return;
    await this.page.waitForTimeout(1000);
    if ((await this.page.locator(broken).count()) > 0) {
      throw new TakeError(`LiveView socket down in ${this.current}`);
    }
  }

  async goto(pathOrUrl: string): Promise<void> {
    this.check();
    await this.expectNavigation(async () => {
      await this.cut('page load', async () => {
        await this.page.goto(pathOrUrl);
        await this.settleWait(30_000);
      });
    });
    await this.guardSocket();
  }

  /** Clicks a section tab in the visible header nav, like a person would. */
  async nav(section: Section): Promise<void> {
    const link = this.page
      .getByRole('navigation', { name: 'Sections' })
      .filter({ visible: true })
      .getByRole('link', { name: section, exact: true });
    await this.click(link, { navigates: true });
    await this.settle();
  }

  private async moveTo(to: Point): Promise<void> {
    for (const p of pathPoints(this.pos, to, moveDurationMs(this.pos, to))) {
      await this.page.mouse.move(p.x, p.y);
      this.push({ kind: 'move', t: this.now(), x: p.x, y: p.y });
      await this.page.waitForTimeout(16);
    }
    this.pos = to;
  }

  /** Smoothly scrolls the target into the middle of the view if it's near an edge. */
  async reveal(target: Target): Promise<Box> {
    const l = this.loc(target);
    await l.waitFor({ state: 'visible', timeout: 15_000 });
    let box = await l.boundingBox();
    if (!box) throw new TakeError(`no box for ${String(target)} in ${this.current}`);
    if (box.y < 90 || box.y + box.height > 860) {
      await l.evaluate((e) => e.scrollIntoView({ behavior: 'smooth', block: 'center' }));
      await this.page.waitForTimeout(700);
      box = (await l.boundingBox()) ?? box;
    }
    return { x: box.x, y: box.y, w: box.width, h: box.height };
  }

  async click(target: Target, o: { anchor?: string; navigates?: boolean } = {}): Promise<void> {
    this.check();
    const box = await this.reveal(target);
    const at = { x: box.x + box.w / 2, y: box.y + box.h / 2 };
    await this.moveTo(at);
    const doClick = () => this.page.mouse.click(at.x, at.y);
    if (o.navigates) await this.expectNavigation(doClick);
    else await doClick();
    this.push({ kind: 'click', t: this.now(), x: at.x, y: at.y, target: String(target), box });
    if (o.anchor) this.push({ kind: 'anchor', t: this.now(), id: o.anchor, box });
    await this.hold(0.25, 0.15);
    await this.guardSocket();
    this.check();
  }

  async type(target: Target, text: string, o: { delayMs?: number } = {}): Promise<void> {
    await this.click(target);
    const l = this.loc(target);
    const box = await this.reveal(l);
    const t0 = this.now();
    await l.pressSequentially(text, { delay: o.delayMs ?? 40 });
    this.push({ kind: 'type', t0, t1: this.now(), target: String(target), box });
  }

  /** A native select: headless draws no menu, so the drawn click shows intent and selectOption sets it. */
  async select(target: string, value: string): Promise<void> {
    await this.click(target);
    await this.loc(target).selectOption(value);
    await this.hold(0.4, 0.2);
  }

  async key(key: string): Promise<void> {
    this.check();
    await this.page.keyboard.press(key);
    this.push({ kind: 'key', t: this.now(), key });
    await this.hold(0.3, 0.15);
  }

  async mark(id: string, target?: Target): Promise<void> {
    const box = target ? await this.reveal(target) : undefined;
    this.push({ kind: 'anchor', t: this.now(), id, ...(box ? { box } : {}) });
  }

  /** A pause the edit may trim down to `minS` when the voice doesn't need it. */
  async hold(s: number, minS = 0.4): Promise<void> {
    const t0 = this.now();
    await this.page.waitForTimeout(s * 1000);
    this.push({ kind: 'hold', t0, t1: this.now(), minS: Math.min(minS, s) });
  }

  /** A wait the edit removes entirely, such as an AI call. */
  async cut<T>(why: string, fn: () => Promise<T>): Promise<T> {
    const t0 = this.now();
    const r = await fn();
    this.push({ kind: 'cut', t0, t1: this.now(), why });
    return r;
  }

  async expectText(target: Target, text: string | RegExp, timeoutMs = 15_000): Promise<void> {
    const l = this.loc(target);
    const ok = (s: string) => (typeof text === 'string' ? s.includes(text) : text.test(s));
    const end = Date.now() + timeoutMs;
    let seen = '';
    while (Date.now() < end) {
      seen = ((await l.textContent().catch(() => '')) ?? '').replace(/\s+/g, ' ').trim();
      if (ok(seen)) return;
      await this.page.waitForTimeout(150);
    }
    throw new TakeError(`in ${this.current}, expected ${String(target)} to show ${String(text)}; saw "${seen.slice(0, 160)}"`);
  }

  /**
   * Waits for every AI badge in `scope` to settle, then fails the take on a
   * fallback (or a saved answer shown because of a failure) unless its reason
   * matches `allow`.
   */
  async expectNoFallback(scope?: string, allow: RegExp[] = [], timeoutMs = 90_000): Promise<void> {
    const root = scope ? this.page.locator(scope).first() : this.page.locator('body');
    // Loading is a spinning badge, or a card's skeleton before its badge appears.
    const loading = root.locator('[role=status][data-status=loading], [id$="-skeleton"]').filter({ visible: true });
    const end = Date.now() + timeoutMs;
    while ((await loading.count()) > 0) {
      if (Date.now() > end) throw new TakeError(`AI still loading in ${this.current} (${scope ?? 'page'})`);
      await this.page.waitForTimeout(250);
    }
    const bad = root
      .locator('[role=status][data-status=fallback], [role=status][data-status=cached][title]')
      .filter({ visible: true });
    for (const b of await bad.all()) {
      const reason = (await b.getAttribute('title')) ?? (await b.textContent()) ?? '';
      if (!allow.some((r) => r.test(reason))) {
        throw new TakeError(`fallback badge in ${this.current} (${scope ?? 'page'}): ${reason.trim()}`);
      }
    }
  }
}
