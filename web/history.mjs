export class History {
  strokes = [];
  #past = [];
  #future = [];
  #erased = null;

  get canUndo() { return this.#past.length > 0; }
  get canRedo() { return this.#future.length > 0; }
  get erasing() { return this.#erased !== null; }

  add(stroke) {
    this.finishErase();
    this.strokes.push(stroke);
    this.#record({ kind: 'add', stroke });
  }

  beginErase() {
    this.finishErase();
    this.#erased = [];
  }

  erase(matches) {
    if (!this.erasing) return false;
    let write = 0;
    const start = this.#erased.length;
    for (let read = 0; read < this.strokes.length; read++) {
      const stroke = this.strokes[read];
      if (matches(stroke)) {
        this.#erased.push({ stroke, index: write });
      } else {
        this.strokes[write++] = stroke;
      }
    }
    this.strokes.length = write;
    return this.#erased.length !== start;
  }

  finishErase() {
    if (this.#erased?.length) this.#record({ kind: 'erase', items: this.#erased });
    this.#erased = null;
  }

  clear() {
    this.finishErase();
    if (this.strokes.length === 0) return;
    this.#record({ kind: 'clear', strokes: this.strokes });
    this.strokes = [];
  }

  undo() {
    this.finishErase();
    const change = this.#past.pop();
    if (!change) return;
    if (change.kind === 'add') this.strokes.pop();
    if (change.kind === 'clear') this.strokes = change.strokes;
    if (change.kind === 'erase') {
      for (const { stroke, index } of change.items.toReversed()) {
        this.strokes.splice(index, 0, stroke);
      }
    }
    this.#future.push(change);
  }

  redo() {
    this.finishErase();
    const change = this.#future.pop();
    if (!change) return;
    if (change.kind === 'add') this.strokes.push(change.stroke);
    if (change.kind === 'clear') this.strokes = [];
    if (change.kind === 'erase') {
      const removed = new Set(change.items.map(({ stroke }) => stroke));
      this.strokes = this.strokes.filter((stroke) => !removed.has(stroke));
    }
    this.#past.push(change);
  }

  #record(change) {
    this.#past.push(change);
    this.#future.length = 0;
  }
}
