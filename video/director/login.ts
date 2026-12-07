// Signs in through the real magic-link flow: the log-in form, then the link
// from Swoosh's dev mailbox.
import type { BrowserContext } from 'playwright';

type Mail = { id?: string; to?: unknown; text_body?: string; html_body?: string };

export async function login(ctx: BrowserContext, base: string, email: string): Promise<void> {
  const page = ctx.pages()[0] ?? (await ctx.newPage());
  const seen = new Set((await mailbox(ctx, base)).map((m) => m.id ?? JSON.stringify(m)));

  await page.goto(`${base}/users/log-in`);
  await page.locator('[data-phx-main].phx-connected').waitFor();
  const form = page.locator('#login_form_magic');
  await form.locator('input[type=email], input[name$="[email]"]').first().fill(email);
  await form.locator('button').first().click();

  let link: string | undefined;
  for (let i = 0; i < 50 && !link; i++) {
    for (const m of await mailbox(ctx, base)) {
      const key = m.id ?? JSON.stringify(m);
      if (seen.has(key) || !JSON.stringify(m.to ?? m).includes(email)) continue;
      link = `${m.text_body ?? ''} ${m.html_body ?? ''}`.match(/https?:\/\/[^\s"'<>]+\/users\/log-in\/[A-Za-z0-9_-]+/)?.[0];
    }
    if (!link) await page.waitForTimeout(200);
  }
  if (!link) throw new Error(`no magic link for ${email} in ${base}/dev/mailbox`);

  await page.goto(link);
  await page.locator('[data-phx-main].phx-connected').waitFor();
  await page.locator('#log-in-token-remember, #confirm-remember').first().click();
  await page.waitForURL((u) => !u.pathname.startsWith('/users/log-in'), { timeout: 15_000 });
}

async function mailbox(ctx: BrowserContext, base: string): Promise<Mail[]> {
  const res = await ctx.request.get(`${base}/dev/mailbox/json`);
  const body = (await res.json()) as { data?: Mail[] };
  return body.data ?? [];
}
