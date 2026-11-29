export const title = 'Undoing an eraser gesture';
export const state = ({ phase }) => ({
  idle: 'Canvas ready',
  erasing: 'Erasing',
  erased: 'Erasure in history',
  restored: 'Undo applied',
})[phase];

export const step = (action) => ({
  Begin: 'press the eraser',
  Erase: 'erase a stroke',
  Commit: 'finish or interrupt',
  Finish: 'finish or interrupt',
  Interrupt: 'finish or interrupt',
  Undo: 'undo',
  Redo: 'redo',
})[action] ?? null;
