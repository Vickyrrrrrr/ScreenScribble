import { History } from './history.mjs';

const get = (id) => document.getElementById(id);
const surface = get('surface');
const focus = get('focus');
const options = get('options');
const history = new History();
const canvases = ['ink', 'fade', 'gesture'].map(get);
const [ink, fade, gesture] = canvases.map((canvas) => canvas.getContext('2d'));
const colors = {
  pen: { Crimson: '#ff3b47', Amber: '#ffb80f', Azure: '#248fff', Emerald: '#29cc70', Violet: '#b05cff', White: '#fafafc', Ink: '#1c1c21' },
  sharpie: { Crimson: '#ff3b47', Cyan: '#22dbf6', Lime: '#a8fa2b', Amber: '#ffc021' },
};
const widths = { Fine: 3, Medium: 5.5, Bold: 9.5 };
const boards = { white: 'Whiteboard', black: 'Blackboard', screen: 'Transparent' };
const toolButtons = Array.from(document.querySelectorAll('[data-tool]'));

let tool = 'pen';
let drawer = '';
let palette = { pen: 'Crimson', sharpie: 'Crimson' };
let width = 'Medium';
let radius = 135;
let persistent = true;
let pointer = null;
let bounds;
let scale = 1;
let frame = 0;
let fading = [];

function syncButtons() {
  get('undo').disabled = !history.canUndo;
  get('redo').disabled = !history.canRedo;
  get('clear').disabled = !history.strokes.length && !fading.length;
  get('hint').hidden = history.strokes.length > 0 || pointer !== null || fading.length > 0 || tool === 'focus' || tool === 'eraser';
  get('tool-options').disabled = tool === 'eraser';
  get('tool-options').setAttribute('aria-expanded', String(drawer === 'tool'));
  get('boards').setAttribute('aria-expanded', String(drawer === 'board'));
  options.hidden = !drawer;
  for (const button of toolButtons) button.setAttribute('aria-pressed', String(button.dataset.tool === tool));
}

function choice(text, selected, callback) {
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = text;
  button.setAttribute('aria-pressed', String(selected));
  button.addEventListener('click', callback);
  return button;
}

function renderOptions() {
  options.replaceChildren();
  if (drawer === 'board') {
    for (const [key, title] of Object.entries(boards)) {
      options.append(choice(title, surface.dataset.board === key, () => {
        finishPointer();
        surface.dataset.board = key;
        if (key === 'white' && palette.pen === 'White') palette.pen = 'Ink';
        if (key === 'black' && palette.pen === 'Ink') palette.pen = 'White';
        get('status').value = title;
        drawer = '';
        renderOptions();
        get('boards').focus();
      }));
    }
  } else if (drawer === 'tool' && tool === 'focus') {
    const label = document.createElement('label');
    label.innerHTML = '<span>Radius</span><input type="range" min="40" max="500" step="5"><output></output>';
    const input = label.querySelector('input');
    const output = label.querySelector('output');
    input.value = radius;
    output.value = radius + ' pt';
    input.addEventListener('input', () => {
      radius = Number(input.value);
      output.value = radius + ' pt';
      focus.style.setProperty('--radius', output.value);
    });
    options.append(label);
  } else if (drawer === 'tool' && colors[tool]) {
    const selectedTool = tool;
    const group = document.createElement('div');
    group.setAttribute('role', 'group');
    group.setAttribute('aria-label', 'Ink color');
    for (const [name, color] of Object.entries(colors[tool])) {
      const button = choice('', palette[tool] === name, () => {
        palette[selectedTool] = name;
        for (const item of group.children) item.setAttribute('aria-pressed', String(item === button));
      });
      button.className = 'swatch';
      button.title = name;
      button.setAttribute('aria-label', name);
      const swatch = document.createElement('span');
      swatch.style.background = color;
      button.append(swatch);
      group.append(button);
    }
    options.append(group);
    if (tool === 'pen') {
      const sizes = document.createElement('div');
      sizes.setAttribute('role', 'group');
      sizes.setAttribute('aria-label', 'Stroke width');
      for (const name of Object.keys(widths)) {
        const button = choice(name, width === name, () => {
          width = name;
          for (const item of sizes.children) item.setAttribute('aria-pressed', String(item === button));
        });
        sizes.append(button);
      }
      options.append(sizes);
    } else {
      const button = choice(persistent ? 'Persistent' : 'Auto-Fade', persistent, () => {
        persistent = !persistent;
        button.textContent = persistent ? 'Persistent' : 'Auto-Fade';
        button.setAttribute('aria-pressed', String(persistent));
      });
      options.append(button);
    }
  }
  syncButtons();
}

function selectTool(next) {
  finishPointer();
  if (next !== tool && drawer === 'tool') drawer = '';
  tool = next;
  focus.hidden = true;
  surface.style.cursor = tool === 'focus' ? 'none' : 'crosshair';
  renderOptions();
}

function showDrawer(next) {
  finishPointer();
  drawer = drawer === next ? '' : next;
  renderOptions();
}

function wipe(ctx) {
  ctx.clearRect(0, 0, ctx.canvas.width / scale, ctx.canvas.height / scale);
}

function paint(ctx, stroke, from, to) {
  ctx.strokeStyle = stroke.color;
  ctx.fillStyle = stroke.color;
  ctx.lineWidth = stroke.width;
  ctx.lineCap = 'round';
  if (stroke.sharpie) {
    ctx.shadowColor = stroke.color;
    ctx.shadowBlur = 8 * scale;
  }
  if (from) {
    ctx.beginPath();
    if (from.x === to.x && from.y === to.y) {
      ctx.arc(to.x, to.y, stroke.width / 2, 0, 2 * Math.PI);
      ctx.fill();
    } else {
      ctx.moveTo(from.x, from.y);
      ctx.lineTo(to.x, to.y);
      ctx.stroke();
    }
  } else if (stroke.points.length === 1) {
    const point = stroke.points[0];
    ctx.beginPath();
    ctx.arc(point.x, point.y, stroke.width / 2, 0, 2 * Math.PI);
    ctx.fill();
  } else {
    ctx.lineJoin = 'round';
    ctx.stroke(stroke.path);
  }
  ctx.shadowBlur = 0;
}

function repaintInk() {
  wipe(ink);
  for (const stroke of history.strokes) paint(ink, stroke);
}

function paintFades(now) {
  frame = 0;
  wipe(fade);
  const count = fading.length;
  fading = fading.filter((stroke) => now < stroke.until);
  for (const stroke of fading) {
    fade.globalAlpha = Math.min(1, (stroke.until - now) / 250);
    paint(fade, stroke);
  }
  fade.globalAlpha = 1;
  if (fading.length) frame = requestAnimationFrame(paintFades);
  if (fading.length !== count) syncButtons();
}

function resetCanvases() {
  finishPointer();
  scale = Math.min(window.devicePixelRatio || 1, 2);
  for (const canvas of canvases) {
    canvas.width = Math.round(surface.clientWidth * scale);
    canvas.height = Math.round(surface.clientHeight * scale);
    canvas.getContext('2d').setTransform(scale, 0, 0, scale, 0, 0);
  }
  repaintInk();
}

function point(event, rect) {
  return { x: event.clientX - rect.left - surface.clientLeft, y: event.clientY - rect.top - surface.clientTop };
}

function extendStroke(stroke, to) {
  const from = stroke.points.at(-1);
  if (from.x === to.x && from.y === to.y) return;
  stroke.points.push(to);
  stroke.path.lineTo(to.x, to.y);
  stroke.left = Math.min(stroke.left, to.x);
  stroke.right = Math.max(stroke.right, to.x);
  stroke.top = Math.min(stroke.top, to.y);
  stroke.bottom = Math.max(stroke.bottom, to.y);
  paint(gesture, stroke, from, to);
}

function distanceToSegment(p, a, b) {
  const dx = b.x - a.x;
  const dy = b.y - a.y;
  const length = dx * dx + dy * dy;
  const t = length ? Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0;
  return (p.x - a.x - t * dx) ** 2 + (p.y - a.y - t * dy) ** 2;
}

function opposite(a, b) {
  return (a < 0 && b > 0) || (a > 0 && b < 0);
}

function orientation(a, b, p) {
  return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
}

function hits(stroke, from, to) {
  const r = 14 + stroke.width / 2;
  const left = Math.min(from.x, to.x) - r;
  const right = Math.max(from.x, to.x) + r;
  const top = Math.min(from.y, to.y) - r;
  const bottom = Math.max(from.y, to.y) + r;
  if (stroke.right < left || stroke.left > right || stroke.bottom < top || stroke.top > bottom) return false;
  const threshold = r * r;
  if (stroke.points.length === 1) return distanceToSegment(stroke.points[0], from, to) <= threshold;
  for (let index = 1; index < stroke.points.length; index++) {
    const a = stroke.points[index - 1];
    const b = stroke.points[index];
    if (Math.max(a.x, b.x) < left || Math.min(a.x, b.x) > right ||
        Math.max(a.y, b.y) < top || Math.min(a.y, b.y) > bottom) continue;
    if ((opposite(orientation(from, to, a), orientation(from, to, b)) &&
         opposite(orientation(a, b, from), orientation(a, b, to))) ||
        distanceToSegment(a, from, to) <= threshold || distanceToSegment(b, from, to) <= threshold ||
        distanceToSegment(from, a, b) <= threshold || distanceToSegment(to, a, b) <= threshold) return true;
  }
  return false;
}

function erase(from, to) {
  if (history.erase((stroke) => hits(stroke, from, to))) repaintInk();
  if (fading.length) fading = fading.filter((stroke) => !hits(stroke, from, to));
}

function finishPointer(event) {
  if (!pointer || (event && event.pointerId !== pointer.id)) return;
  const { id, stroke } = pointer;
  pointer = null;
  if (surface.hasPointerCapture(id)) surface.releasePointerCapture(id);
  if (stroke) {
    wipe(gesture);
    if (stroke.transient) {
      stroke.until = performance.now() + Number(get('duration').value) * 1000;
      fading.push(stroke);
      if (!frame) frame = requestAnimationFrame(paintFades);
    } else {
      history.add(stroke);
      paint(ink, stroke);
    }
  } else {
    history.finishErase();
  }
  syncButtons();
}

surface.addEventListener('pointerdown', (event) => {
  if (event.target.closest('#dock') || pointer || event.button !== 0 || tool === 'focus') return;
  bounds = surface.getBoundingClientRect();
  const start = point(event, bounds);
  pointer = { id: event.pointerId, last: start };
  surface.setPointerCapture(event.pointerId);
  if (tool === 'eraser') {
    history.beginErase();
    erase(start, start);
  } else {
    const sharpie = tool === 'sharpie';
    const path = new Path2D();
    path.moveTo(start.x, start.y);
    pointer.stroke = {
      points: [start], path, sharpie, transient: sharpie && !persistent,
      color: colors[tool][palette[tool]], width: sharpie ? 7 : widths[width],
      left: start.x, right: start.x, top: start.y, bottom: start.y,
    };
    paint(gesture, pointer.stroke);
  }
  syncButtons();
});

surface.addEventListener('pointermove', (event) => {
  if (tool === 'focus') {
    focus.hidden = Boolean(event.target.closest('#dock'));
    const location = point(event, surface.getBoundingClientRect());
    focus.style.setProperty('--x', location.x + 'px');
    focus.style.setProperty('--y', location.y + 'px');
    return;
  }
  if (event.pointerId !== pointer?.id) return;
  const samples = event.getCoalescedEvents?.();
  if (pointer.stroke) {
    for (const sample of samples?.length ? samples : [event]) extendStroke(pointer.stroke, point(sample, bounds));
  } else {
    const current = point(event, bounds);
    erase(pointer.last, current);
    pointer.last = current;
  }
});

for (const event of ['pointerup', 'pointercancel', 'lostpointercapture']) surface.addEventListener(event, finishPointer);
surface.addEventListener('pointerleave', () => { focus.hidden = true; });

for (const button of toolButtons) button.addEventListener('click', () => selectTool(button.dataset.tool));
get('tool-options').addEventListener('click', () => showDrawer('tool'));
get('boards').addEventListener('click', () => showDrawer('board'));

function edit(action) {
  finishPointer();
  history[action]();
  if (action === 'clear') {
    fading = [];
    if (frame) cancelAnimationFrame(frame);
    frame = 0;
    wipe(fade);
  }
  repaintInk();
  syncButtons();
}

for (const action of ['undo', 'redo', 'clear']) get(action).addEventListener('click', () => edit(action));

get('settings').addEventListener('click', () => { finishPointer(); get('preferences').showModal(); });
for (const slider of ['duration', 'dim']) {
  get(slider).addEventListener('input', ({ target }) => {
    const value = Number(target.value);
    target.nextElementSibling.value = slider === 'dim' ? Math.round(value * 100) + '%' : value.toFixed(1) + ' s';
    if (slider === 'dim') focus.style.setProperty('--dim', value);
  });
}

get('export').addEventListener('click', () => {
  finishPointer();
  const output = document.createElement('canvas');
  output.width = ink.canvas.width;
  output.height = ink.canvas.height;
  const context = output.getContext('2d');
  if (surface.dataset.board !== 'screen') {
    context.fillStyle = surface.dataset.board === 'black' ? '#181a1e' : '#fafafb';
    context.fillRect(0, 0, output.width, output.height);
  }
  context.drawImage(ink.canvas, 0, 0);
  context.drawImage(fade.canvas, 0, 0);
  output.toBlob((blob) => {
    if (!blob) return;
    const link = document.createElement('a');
    link.download = 'screenscribble.png';
    link.href = URL.createObjectURL(blob);
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
  });
});

window.addEventListener('keydown', (event) => {
  if (get('preferences').open || /^(INPUT|TEXTAREA|SELECT)$/.test(event.target.tagName)) return;
  const key = event.key.toLowerCase();
  if ((event.metaKey || event.ctrlKey) && key === 'z') {
    event.preventDefault();
    edit(event.shiftKey ? 'redo' : 'undo');
    return;
  }
  if (event.metaKey || event.ctrlKey || event.altKey) return;
  const shortcuts = { p: 'pen', s: 'sharpie', e: 'eraser', f: 'focus' };
  if (shortcuts[key]) selectTool(shortcuts[key]);
  if (key === 'c') edit('clear');
  if (key === 'escape' && drawer) showDrawer(drawer);
});

focus.style.setProperty('--radius', radius + 'px');
focus.style.setProperty('--dim', get('dim').value);
get('status').value = boards[surface.dataset.board];
new ResizeObserver(resetCanvases).observe(surface);
syncButtons();
