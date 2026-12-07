import { Composition, delayRender, continueRender } from 'remotion';
import { fontsReady } from './fonts';
import { Smoke } from './Smoke';
import { canvas } from './tokens';

const handle = delayRender('fonts');
fontsReady.then(() => continueRender(handle));

export const Root: React.FC = () => (
  <>
    <Composition id="Smoke" component={Smoke} durationInFrames={60} fps={canvas.fps} width={canvas.w} height={canvas.h} />
  </>
);
