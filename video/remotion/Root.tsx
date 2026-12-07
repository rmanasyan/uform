import { Composition, continueRender, delayRender, staticFile, type CalculateMetadataFunction } from 'remotion';
import type { Edl } from '../edit/edl';
import { fontsReady } from './fonts';
import { Smoke } from './Smoke';
import { canvas } from './tokens';
import { UformDemo } from './Video';

const handle = delayRender('fonts');
fontsReady.then(() => continueRender(handle));

const empty: Edl = { footage: 'footage.mp4', total: 1, segments: [], audio: [], captions: [], labels: [], zooms: [], cursor: [], anchors: {} };

// Rendering passes the edit list as props; Studio falls back to public/edl.json.
const fromEdl: CalculateMetadataFunction<Edl> = async ({ props }) => {
  const edl: Edl = props.segments.length > 0 ? props : await fetch(staticFile('edl.json')).then((r) => r.json());
  // Round, as the segments do, so the last frame always has footage under it.
  return { durationInFrames: Math.max(1, Math.round(edl.total * canvas.fps)), props: edl };
};

export const Root: React.FC = () => (
  <>
    <Composition id="UformDemo" component={UformDemo} defaultProps={empty} calculateMetadata={fromEdl} fps={canvas.fps} width={canvas.w} height={canvas.h} durationInFrames={30} />
    <Composition id="Smoke" component={Smoke} durationInFrames={60} fps={canvas.fps} width={canvas.w} height={canvas.h} />
  </>
);
