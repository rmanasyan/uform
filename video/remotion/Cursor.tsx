import { interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import type { Edl } from '../edit/edl';
import { color } from './tokens';

const RIPPLE = 0.35;

/** The drawn pointer, from the director's logged mouse path, with a ripple on each click. */
export const Cursor: React.FC<{ keys: Edl['cursor'] }> = ({ keys }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;
  if (keys.length === 0 || t < keys[0]!.out) return null;

  let i = 0;
  let lo = 0;
  let hi = keys.length - 1;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if (keys[mid]!.out <= t) [i, lo] = [mid, mid + 1];
    else hi = mid - 1;
  }
  const k = keys[i]!;
  const n = keys[i + 1];
  // Between two samples of one move, glide; across a pause, hold still.
  const glide = n && n.out - k.out < 0.1;
  const x = glide ? interpolate(t, [k.out, n.out], [k.x, n.x]) : k.x;
  const y = glide ? interpolate(t, [k.out, n.out], [k.y, n.y]) : k.y;

  const click = [...keys.slice(Math.max(0, i - 40), i + 1)].reverse().find((c) => c.click && t - c.out < RIPPLE);
  const p = click ? (t - click.out) / RIPPLE : 0;

  return (
    <>
      {click ? (
        <div
          style={{
            position: 'absolute',
            left: click.x - 28 * p,
            top: click.y - 28 * p,
            width: 56 * p,
            height: 56 * p,
            borderRadius: '50%',
            border: `2px solid ${color.primary}`,
            background: `${color.primary}22`,
            opacity: 0.55 * (1 - p),
          }}
        />
      ) : null}
      <svg
        width={24}
        height={24}
        viewBox="0 0 24 24"
        style={{ position: 'absolute', left: x - 3, top: y - 2, filter: 'drop-shadow(0 1px 1.5px rgba(23,19,15,0.35))' }}
      >
        <path d="M4 2.5 L4 19 L8.6 14.9 L11.6 21.4 L14.4 20.1 L11.5 13.8 L17.6 13.6 Z" fill={color.ink} stroke="#fff" strokeWidth={1.5} strokeLinejoin="round" />
      </svg>
    </>
  );
};
