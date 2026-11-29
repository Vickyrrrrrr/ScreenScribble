import assert from 'node:assert/strict';
import test from 'node:test';
import { History } from '../history.mjs';

const initial = { strokes: [], past: [], future: [], pending: null };

function record(state, before) {
  state.past.push(before);
  state.future = [];
}

function finish(state) {
  if (state.pending && state.pending.length !== state.strokes.length) record(state, state.pending);
  state.pending = null;
}

function reference(state, action, mask) {
  const next = structuredClone(state);
  if (action === 'erase') {
    if (next.pending) next.strokes = next.strokes.filter((id) => !(id & mask));
    return next;
  }

  finish(next);
  if (action === 'beginErase') next.pending = [...next.strokes];
  if (action === 'add') {
    record(next, [...next.strokes]);
    next.strokes.push(mask);
  }
  if (action === 'clear' && next.strokes.length) {
    record(next, next.strokes);
    next.strokes = [];
  }
  if (action === 'undo' && next.past.length) {
    next.future.push(next.strokes);
    next.strokes = next.past.pop();
  }
  if (action === 'redo' && next.future.length) {
    next.past.push(next.strokes);
    next.strokes = next.future.pop();
  }
  return next;
}

function apply(history, action, mask) {
  if (action === 'add') history.add(mask);
  else if (action === 'erase') history.erase((id) => Boolean(id & mask));
  else history[action]();
}

function check(history, state, trace) {
  const message = JSON.stringify(trace);
  assert.deepEqual(history.strokes, state.strokes, message);
  assert.equal(history.canUndo, state.past.length > 0, message);
  assert.equal(history.canRedo, state.future.length > 0, message);
  assert.equal(history.erasing, state.pending !== null, message);
}

test('history matches snapshots through bounded exploration with eight actions and three strokes', () => {
  let pending = [{ state: initial, trace: [] }];
  const seen = new Set([JSON.stringify(initial)]);
  let transitions = 0;
  for (let depth = 0; depth < 8; depth++) {
    const layer = [];
    for (const { state, trace } of pending) {
      const actions = [['beginErase'], ['finishErase'], ['clear'], ['undo'], ['redo']];
      if (state.pending) actions.push(...[1, 2, 4, 7].map((mask) => ['erase', mask]));
      const available = [1, 2, 4].filter((id) => !state.strokes.includes(id));
      actions.push(...available.map((id) => ['add', id]));
      for (const action of actions) {
        const next = reference(state, ...action);
        const nextTrace = [...trace, action];
        const implementation = new History();
        for (const step of nextTrace) apply(implementation, ...step);
        check(implementation, next, nextTrace);
        transitions++;
        const key = JSON.stringify(next);
        if (seen.has(key)) continue;
        seen.add(key);
        layer.push({ state: next, trace: nextTrace });
      }
    }
    pending = layer;
  }
  console.log(`Explored ${seen.size} reference states and ${transitions} implementation transitions`);
});

test('undo restores stacking after a gesture erases two strokes at the same index', () => {
  const history = new History();
  for (const id of [1, 2, 4]) history.add(id);
  history.beginErase();
  history.erase((id) => id === 1);
  history.erase((id) => id === 2);
  history.undo();
  assert.deepEqual(history.strokes, [1, 2, 4]);
  history.redo();
  assert.deepEqual(history.strokes, [4]);
});
