// The voiceover, from docs/demo/script.md, cut into cues that each start at
// one of the director's anchors. `say` is what the voice reads (spelled for
// the TTS), `caption` what the captions show. Zooms land on an anchor's box.
import type { BeatId, Box } from '../director/timeline';

/** `label`, when set, replaces the beat's label from this cue's anchor on. */
export type Cue = { id: string; anchor: string; say: string; caption: string; label?: string };
/** The box comes from the anchor event, unless the zoom gives its own (CSS px in the 1600×900 viewport). */
export type Zoom = { anchor: string; scale: number; holdS: number; box?: Box };
export type Beat = { id: BeatId; label: string; cues: Cue[]; zooms: Zoom[] };

/** One cue whose spoken text is its caption, with uform's names respelled for the voice. */
const cue = (anchor: string, caption: string, label?: string): Cue => ({
  id: anchor,
  anchor,
  caption,
  ...(label ? { label } : {}),
  say: caption
    .replace(/uform\.mnsn\.pro/g, 'you-form dot M N S N dot pro')
    .replace(/\buform\b/g, 'you-form')
    .replace(/LiveView/g, 'Live View')
    .replace(/(\d+)%/g, '$1 percent'),
});

export const beats: Beat[] = [
  {
    id: 'hook',
    label: 'uform.mnsn.pro',
    // A slow push towards the hero while the opening line plays.
    zooms: [{ anchor: 'hook.landing', scale: 1.12, holdS: 6, box: { x: 330, y: 380, w: 300, h: 120 } }],
    cues: [
      cue('hook.landing', 'This is uform: you plus form. Give it your skills and a goal, and it plans a learning path in short sessions that fit your week.'),
      cue('hook.week', 'Meet Alex, a frontend developer heading for Elixir backend work.'),
    ],
  },
  {
    id: 'c1',
    label: 'C1 · Skill profile',
    zooms: [
      { anchor: 'c1.week', scale: 1.2, holdS: 6 },
      { anchor: 'c1.saved', scale: 1.4, holdS: 2.5 },
    ],
    cues: [
      cue('c1.profile', "Alex's profile holds each skill, with a level and years of use,"),
      cue('c1.goal', 'plus experience, a goal,'),
      cue('c1.week', "and a real week: hours, days, pace and a deadline. I'll make sessions twenty-five minutes."),
      cue('c1.saved', "It's saved, and the plan follows."),
    ],
  },
  {
    id: 'c2',
    label: 'C2 · Gap analysis',
    zooms: [{ anchor: 'c2.warn', scale: 1.3, holdS: 3 }],
    cues: [
      cue('c2.top', 'Gaps lists what the goal needs, with the reason for each.'),
      cue('c2.transfer', 'What Alex knows carries over: React makes LiveView 35% shorter,'),
      cue('c2.covered', 'and functional programming is skipped outright.'),
      cue('c2.warn', 'If I remove Phoenix, uform warns me that LiveView builds on it.'),
      cue('c2.removed', 'GitHub Actions can go, and the list updates live.'),
      cue('c2.graph', 'The graph shows the same skills with their prerequisites.'),
    ],
  },
  {
    id: 'c3',
    label: 'C3 · Learning path',
    zooms: [{ anchor: 'c3.over', scale: 1.4, holdS: 3.5 }],
    cues: [
      cue('c3.steps', 'The path puts prerequisites first, and every step shows its estimate and the saving.'),
      cue('c3.over', "Each pace has its own finish date. Gentle misses Alex's deadline, so uform says so and suggests a fix."),
      cue('c3.fits', 'Steady fits, with weeks to spare.'),
    ],
  },
  {
    id: 'c4',
    label: 'C4 · Progress check',
    zooms: [
      { anchor: 'c4.done', scale: 1.4, holdS: 3 },
      { anchor: 'c4.diff', scale: 1.25, holdS: 3.5 },
    ],
    cues: [
      cue('c4.today', 'Today is one session at a time.'),
      cue('c4.done', 'Marking a step done shows the next one and a new finish date.'),
      cue('c4.missed', 'Missed a day? The plan starts again from today, without guilt.'),
      cue('c4.describe', 'Now Alex changes course in plain words.'),
      cue('c4.proposal', "The agent maps the goal onto skills in uform's catalog,"),
      cue('c4.diff', 'and Progress shows a new version: done steps stay done, and the diff shows what changed, in hours and finish date.'),
    ],
  },
  {
    id: 'c5',
    label: 'C5 · AI coach, and when it fails',
    zooms: [
      { anchor: 'c5.card', scale: 1.25, holdS: 3 },
      { anchor: 'c5.fallback', scale: 1.4, holdS: 3.5 },
      { anchor: 'c5.graded', scale: 1.25, holdS: 3.5 },
    ],
    cues: [
      cue('c5.card', "The LLM does what plain code can't. It writes each session's card,"),
      cue('c5.notes', 'the transfer notes for every step,'),
      cue('c5.more', 'and quizzes Alex to tell when a step is really done. Every call is capped and checked against the catalog.'),
      cue('c5.chaos', "And when a call fails? I'll make the API report it's overloaded."),
      cue('c5.fallback', 'The badge says so, a self-check stands in, and the app keeps working.'),
      cue('c5.online', 'Back online, I ask again,'),
      cue('c5.quiz', 'and the coach writes the quiz'),
      cue('c5.graded', 'and grades my answers.'),
    ],
  },
  {
    id: 'ext',
    label: 'Extensions · uform.mnsn.pro',
    zooms: [{ anchor: 'ext.end', scale: 1.12, holdS: 5, box: { x: 330, y: 380, w: 300, h: 120 } }],
    cues: [
      cue('ext.export', "There's more: a calendar and a checklist export,"),
      cue('ext.map', 'skill maps for fields beyond software, which the AI drafts and I review,'),
      // Back on the landing page, the extensions are over: the label closes like it opened.
      cue('ext.end', "and it's live at uform.mnsn.pro. uform: learn your next stack without starting over.", 'uform.mnsn.pro'),
    ],
  },
];
