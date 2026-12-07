// Copies the app's self-hosted fonts into public/, so Remotion can load them
// with staticFile(). Run once after install: `npm run fonts`.
import { copyFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const from = join(root, '..', 'priv', 'static', 'fonts');
const to = join(root, 'public', 'fonts');

mkdirSync(to, { recursive: true });
for (const file of ['host-grotesk-latin-wght.woff2', 'newsreader-latin-500.woff2']) {
  copyFileSync(join(from, file), join(to, file));
}
console.log(`fonts copied to ${to}`);
