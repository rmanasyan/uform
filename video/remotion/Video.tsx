import { AbsoluteFill, Audio, Freeze, OffthreadVideo, Sequence, staticFile, useVideoConfig } from 'remotion';
import type { Edl } from '../edit/edl';
import { Captions } from './Captions';
import { ChapterLabel } from './ChapterLabel';
import { Cursor } from './Cursor';
import { Frame } from './Frame';
import { Zoom } from './Zoom';

const fill = { width: '100%', height: '100%' } as const;

/** The demo: the edit list's footage segments in the inset frame, with zooms, cursor, labels, captions and voice. */
export const UformDemo: React.FC<Edl> = (edl) => {
  const { fps } = useVideoConfig();
  const f = (s: number) => Math.round(s * fps);
  const src = staticFile(edl.footage);
  return (
    <AbsoluteFill>
      <Frame>
        <Zoom zooms={edl.zooms}>
          {edl.segments.map((s, i) => {
            const from = f(s.outFrom);
            const end = f(s.outFrom + (s.kind === 'clip' ? s.srcTo - s.srcFrom : s.dur));
            const durationInFrames = Math.max(1, end - from);
            return s.kind === 'clip' ? (
              <Sequence key={i} name={`clip ${i}`} from={from} durationInFrames={durationInFrames}>
                <OffthreadVideo src={src} trimBefore={f(s.srcFrom)} muted style={fill} />
              </Sequence>
            ) : (
              <Sequence key={i} name={`freeze ${i}`} from={from} durationInFrames={durationInFrames}>
                <Freeze frame={0}>
                  <OffthreadVideo src={src} trimBefore={f(s.srcAt)} muted style={fill} />
                </Freeze>
              </Sequence>
            );
          })}
          <Cursor keys={edl.cursor} />
        </Zoom>
      </Frame>
      <ChapterLabel labels={edl.labels} />
      <Captions captions={edl.captions} />
      {edl.audio.map((a) => (
        <Sequence key={a.cueId} name={`voice ${a.cueId}`} from={f(a.outFrom)} durationInFrames={Math.ceil(a.dur * fps) + 1}>
          <Audio src={staticFile(a.file)} />
        </Sequence>
      ))}
    </AbsoluteFill>
  );
};
