import { loadFont } from '@remotion/fonts';
import { staticFile } from 'remotion';

// uform's own faces (assets/css/app.css): Host Grotesk for text, Newsreader 500
// only for the "uform." wordmark.
export const sans = '"Host Grotesk", ui-sans-serif, system-ui, sans-serif';
export const brand = '"Newsreader", ui-serif, Georgia, serif';

export const fontsReady = Promise.all([
  loadFont({ family: 'Host Grotesk', url: staticFile('fonts/host-grotesk-latin-wght.woff2'), weight: '100 900' }),
  loadFont({ family: 'Newsreader', url: staticFile('fonts/newsreader-latin-500.woff2'), weight: '500' }),
]);
