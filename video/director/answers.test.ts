import { expect, test } from 'vitest';
import { PREPARED, assignAnswers, topicOf } from './answers';

test('matches each Ecto question to its answer, whatever the order', () => {
  const qs = [
    'Your page lists posts with their comments and is slow because it issues one query per post. Why?',
    'A user submits a signup form with a bad email and a missing name. Walk through how you would validate and insert this with Ecto.',
    'You need a function that lists published posts, optionally filtered by author and sorted by date. How would you build it?',
  ];
  const [a, b, c] = assignAnswers(qs, PREPARED.Ecto!);
  expect(a).toMatch(/N\+1/);
  expect(b).toMatch(/changeset/);
  expect(c).toMatch(/query functions/);
});

test('matches OTP questions too', () => {
  const qs = [
    "Your GenServer's mailbox keeps growing and callers start timing out. What might be causing this?",
    'You need a process that holds a shopping cart\'s state. When would you use call versus cast?',
    'A worker process crashes occasionally due to a bad external response. How would you use a supervisor?',
  ];
  const [a, b, c] = assignAnswers(qs, PREPARED.OTP!);
  expect(a).toMatch(/slow handle_call/);
  expect(b).toMatch(/cart/);
  expect(c).toMatch(/Supervisor/);
});

test('topicOf names the quiz topic, or null for one with no prepared answers', () => {
  expect(topicOf('Three questions about Ecto. Answer in your own words')).toBe('Ecto');
  expect(topicOf('Three questions about OTP. Answer in your own words')).toBe('OTP');
  expect(topicOf('Three questions about Phoenix LiveView. Answer in your own words')).toBeNull();
});
