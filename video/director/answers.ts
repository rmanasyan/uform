// The coach writes new readiness questions every take, in any order, and the
// topic depends on the path C4's AI goal proposal builds (Ecto or OTP so far).
// Each prepared answer says what it's about; each question gets the answer
// whose words it shares most, one answer per question.
export type Prepared = { about: RegExp; text: string };

export const PREPARED: Record<string, Prepared[]> = {
  Ecto: [
    { about: /quer(y|ies)|compos|reus|filter|sort|order|author|publish/gi, text: 'Write small query functions that each take and return a queryable, like published/1, by_author/2 and newest_first/1, then pipe them together and call Repo.all once at the end.' },
    { about: /changeset|validat|insert|sign ?up|form|email|missing|error/gi, text: 'Cast the params in a changeset with validate_required and validate_format, plus unique_constraint for the email. Repo.insert returns {:error, changeset} with the errors to show, or {:ok, user}.' },
    { about: /N\+1|preload|slow|comment|associat|one query per|join/gi, text: 'That is the N+1 problem: associations are not loaded lazily, so each post costs its own query. Preload the comments, with Repo.preload or preload in the query, so it is one or two queries.' },
  ],
  OTP: [
    { about: /\bcall\b|\bcast\b|state|cart|total|GenServer|client/gi, text: 'Keep the cart in a GenServer\'s state behind a client API. Use call when the caller needs the reply, like reading the total, and cast for fire-and-forget updates like adding an item.' },
    { about: /crash|supervis|restart|strateg|fail|let it/gi, text: 'Start the worker under a Supervisor so it restarts when it crashes, and let it crash instead of rescuing everything. one_for_one fits when the workers are independent.' },
    { about: /mailbox|timeout|grow|slow|queue|callers|block/gi, text: 'A slow handle_call blocks every caller, so messages pile up and calls time out. Check message_queue_len with Process.info, move slow work to a Task, and handle stray messages in handle_info.' },
  ],
};

/** The topic the readiness sheet names ("Three questions about Ecto"), if it has prepared answers. */
export function topicOf(sheetText: string): string | null {
  return Object.keys(PREPARED).find((k) => sheetText.includes(`questions about ${k}.`)) ?? null;
}

const score = (question: string, p: Prepared) => (question.match(p.about) ?? []).length;

/** One prepared answer per question, maximising the total keyword overlap. */
export function assignAnswers(questions: string[], prepared: Prepared[]): string[] {
  const idx = prepared.map((_, i) => i);
  let best: number[] = idx;
  let bestScore = -1;
  for (const perm of permutations(idx)) {
    const s = questions.reduce((sum, q, i) => sum + (perm[i] === undefined ? 0 : score(q, prepared[perm[i]!]!)), 0);
    if (s > bestScore) [best, bestScore] = [perm, s];
  }
  return questions.map((_, i) => prepared[best[i] ?? i]?.text ?? prepared[0]!.text);
}

function* permutations(xs: number[]): Generator<number[]> {
  if (xs.length <= 1) return yield xs;
  for (const [i, x] of xs.entries()) {
    for (const rest of permutations([...xs.slice(0, i), ...xs.slice(i + 1)])) yield [x, ...rest];
  }
}
