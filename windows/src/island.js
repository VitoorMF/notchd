const C = NotchdCore;
const api = window.notchd;
const $island = document.getElementById('island');
const $widgets = document.getElementById('widgets');
const $left = document.getElementById('pill-left');
const $right = document.getElementById('pill-right');
const $buddy = document.getElementById('buddy');

const CLOSE_DELAY_MS = 350;
const CLAUDE_POLL_MS = 5 * 60 * 1000;
const MEDIA_POLL_MS = 1000;
const MAX_WIDGETS = 4;

let data = null;
let open = false;
let closeTimer = null;
const claude = { usage: null, activity: 'idle' };
let media = null;

// ---------- Pomodoro (um estado por widget) ----------
const pomodoro = (() => {
  const states = new Map();
  const mins = (w) => ({ focus: w.focusMinutes || 25, short: w.breakMinutes || 5, long: w.longBreakMinutes || 15 });
  function get(w) {
    if (!states.has(w.id)) states.set(w.id, { phase: 'focus', remaining: mins(w).focus * 60, running: false, cycles: 0, endAt: 0 });
    const s = states.get(w.id);
    if (s.running) s.remaining = Math.max(0, Math.round((s.endAt - Date.now()) / 1000));
    return s;
  }
  function advance(w, s, notify) {
    if (s.phase === 'focus') { s.cycles += 1; s.phase = s.cycles % 4 === 0 ? 'long' : 'short'; }
    else s.phase = 'focus';
    s.remaining = mins(w)[s.phase] * 60;
    s.running = false;
    if (notify) api.notify('Pomodoro', s.phase === 'focus' ? 'Pausa acabou. Hora de focar.' : 'Foco concluído. Faça uma pausa.');
  }
  function action(w, act) {
    const s = get(w);
    if (act === 'toggle') { s.running = !s.running; if (s.running) s.endAt = Date.now() + s.remaining * 1000; }
    if (act === 'reset') { s.running = false; s.remaining = mins(w)[s.phase] * 60; }
    if (act === 'skip') advance(w, s, false);
  }
  function tick(widgets) {
    for (const w of widgets) {
      if (w.kind !== 'pomodoro') continue;
      const s = get(w);
      if (s.running && s.remaining <= 0) advance(w, s, true);
    }
  }
  function active(widgets) {
    for (const w of widgets) if (w.kind === 'pomodoro') { const s = get(w); if (s.running) return s; }
    return null;
  }
  return { get, action, tick, active };
})();

// ---------- Desenho ----------
const layout = () => (data?.widgets || []).slice(0, MAX_WIDGETS);
const ctx = () => ({ data, now: new Date(), pomodoro, claude, media, volume, volFlash });

// ---------- Volume do Windows: anel em volta do play ----------
const VOLUME_POLL_MS = 1500;
const WHEEL_STEP = 0.02;
const DRAG_THRESHOLD_PX = 4;   // abaixo disso é clique no play, não giro
const ARC_HALF_DEG = 135;      // o anel vai de -135° a +135° (0° = topo)
let volume = { v: 0, m: false };
let volFlash = 0;              // quando o volume mudou (mostra a % por um instante)
let volDrag = null;            // { cx, cy, x, y, moved } enquanto gira
let swallowClick = false;

async function pollVolume() {
  if (volDrag) return;
  volume = await api.volumeGet();
  if (open) render();
}
let volSendTimer = null;
function setVolume(v) {
  volume = { v: Math.max(0, Math.min(1, v)), m: false };
  volFlash = Date.now();
  clearTimeout(volSendTimer);
  volSendTimer = setTimeout(() => api.volumeSet(volume.v), 30); // agrupa os movimentos rápidos
  render();
}
function volumeAtAngle(e) {
  const deg = (Math.atan2(e.clientX - volDrag.cx, volDrag.cy - e.clientY) * 180) / Math.PI;
  if (Math.abs(deg) > ARC_HALF_DEG) return null; // fenda embaixo do anel: mantém o valor
  return (deg + ARC_HALF_DEG) / (2 * ARC_HALF_DEG);
}
document.addEventListener('pointerdown', (e) => {
  swallowClick = false;
  const knob = e.target.closest('[data-knob]');
  if (!knob || e.button !== 0) return;
  const r = knob.getBoundingClientRect();
  volDrag = { cx: r.left + r.width / 2, cy: r.top + r.height / 2, x: e.clientX, y: e.clientY, moved: false };
});
document.addEventListener('pointermove', (e) => {
  if (!volDrag) return;
  if (!volDrag.moved && Math.hypot(e.clientX - volDrag.x, e.clientY - volDrag.y) < DRAG_THRESHOLD_PX) return;
  volDrag.moved = true;
  const v = volumeAtAngle(e);
  if (v !== null) setVolume(v);
});
document.addEventListener('pointerup', () => {
  if (!volDrag) return;
  swallowClick = volDrag.moved; // girou: o clique que vem a seguir não é play/pause
  volDrag = null;
});
document.addEventListener('contextmenu', (e) => {
  if (!e.target.closest('[data-knob]')) return;
  e.preventDefault();
  api.volumeMute().then((v) => { volume = v; volFlash = Date.now(); render(); });
});
// Rolar em qualquer lugar do cartão do Spotify muda o volume.
document.addEventListener('wheel', (e) => {
  if (!e.target.closest('.sp')) return;
  e.preventDefault();
  setVolume((volume.m ? 0 : volume.v) + (e.deltaY < 0 ? WHEEL_STEP : -WHEEL_STEP));
}, { passive: false });

// Cor de destaque da capa: média dos pixels mais saturados.
let accentFor = '';
let accent = null;
function computeAccent(src) {
  accentFor = src;
  const img = new Image();
  img.onload = () => {
    const size = 24;
    const cv = document.createElement('canvas');
    cv.width = cv.height = size;
    const g = cv.getContext('2d');
    g.drawImage(img, 0, 0, size, size);
    const px = g.getImageData(0, 0, size, size).data;
    let r = 0, gr = 0, b = 0, n = 0;
    for (let i = 0; i < px.length; i += 4) {
      const max = Math.max(px[i], px[i + 1], px[i + 2]), min = Math.min(px[i], px[i + 1], px[i + 2]);
      if (max < 60 || max - min < 40) continue; // pula preto, branco e cinza
      r += px[i]; gr += px[i + 1]; b += px[i + 2]; n++;
    }
    if (!n) { accent = null; return; }
    // Clareia um pouco para destacar no fundo escuro.
    const lift = (c) => Math.min(255, Math.round((c / n) * 1.15 + 25));
    accent = `rgb(${lift(r)},${lift(gr)},${lift(b)})`;
    if (open) render();
  };
  img.src = src;
}

function renderPill() {
  const now = new Date();
  const habits = C.habitsFor(data, now);
  const done = (data.completions?.[C.dayKey(now)] || []).filter((id) => habits.some((h) => h.id === id)).length;
  $left.innerHTML = habits.length ? `${C.icon('check', 'color:var(--aqua)')}${done}/${habits.length}` : '';
  const pomo = pomodoro.active(layout());
  if (pomo) {
    $right.innerHTML = `${C.icon('timer', 'color:var(--coral)')}${C.pad(Math.floor(pomo.remaining / 60))}:${C.pad(pomo.remaining % 60)}`;
  } else {
    const days = C.daysUntil(data.examDate, now);
    $right.innerHTML = days >= 0 ? `${C.icon('flag', 'color:var(--sol)')}${days}d` : '';
  }
}

function render() {
  if (!data) return;
  renderPill();
  if (!open) return;
  const list = layout();
  $widgets.style.gridTemplateColumns = `repeat(${Math.max(1, list.length)}, 1fr)`;
  $widgets.innerHTML = list.length
    ? list.map((w) => C.renderWidget(w, ctx())).join('')
    : `<div class="w empty">Nenhum widget. <button class="btn accent" data-editor style="margin-top:8px">Abrir editor</button></div>`;
}

// ---------- Abrir / fechar no hover ----------
function setOpen(value) {
  if (open === value) return;
  open = value;
  $island.className = open ? 'open' : 'closed';
  if (open) {
    if (layout().some((w) => w.kind === 'spotify')) pollMedia();
    render();
  }
}

// A janela deixa os cliques passarem; o mousemove continua chegando (forward) para detectar a ilha.
document.addEventListener('mousemove', (e) => {
  const inside = !!document.elementFromPoint(e.clientX, e.clientY)?.closest('#island, #buddy');
  api.setMouseInside(inside);
  if (inside || volDrag) { clearTimeout(closeTimer); setOpen(true); }
  else if (open) { clearTimeout(closeTimer); closeTimer = setTimeout(() => setOpen(false), CLOSE_DELAY_MS); }
});
document.addEventListener('mouseleave', () => {
  api.setMouseInside(false);
  clearTimeout(closeTimer);
  closeTimer = setTimeout(() => setOpen(false), CLOSE_DELAY_MS);
});

// ---------- Cliques nos widgets ----------
async function mutate(fn) {
  const next = structuredClone(data);
  fn(next);
  data = await api.save(next);
  render();
}

$island.addEventListener('click', (e) => {
  if (swallowClick) { swallowClick = false; return; }
  const t = e.target.closest('[data-habit],[data-pomo],[data-media],[data-water],[data-editor]');
  if (!t) return;
  const today = C.dayKey(new Date());
  if (t.dataset.habit) {
    const id = t.dataset.habit;
    mutate((d) => {
      const set = new Set(d.completions[today] || []);
      set.has(id) ? set.delete(id) : set.add(id);
      d.completions[today] = [...set];
    });
  } else if (t.dataset.pomo) {
    const w = layout().find((x) => x.id === t.dataset.id);
    if (w) { pomodoro.action(w, t.dataset.pomo); render(); }
  } else if (t.dataset.media) {
    api.mediaKey(t.dataset.media);
    setTimeout(pollMedia, 600);
  } else if (t.dataset.water) {
    const delta = Number(t.dataset.water);
    mutate((d) => { d.water = d.water || {}; d.water[today] = Math.max(0, (d.water[today] || 0) + delta); });
  } else if ('editor' in t.dataset) {
    api.openEditor();
  }
});
$island.addEventListener('dblclick', (e) => { if (!e.target.closest('button,.habit')) api.openEditor(); });

// ---------- Fontes externas ----------
async function pollClaude() {
  claude.usage = await api.claudeUsage();
  render();
}
async function pollMedia() {
  media = await api.nowPlaying();
  if (media.art && media.art !== accentFor) computeAccent(media.art);
  if (!media.art) { accent = null; accentFor = ''; }
  media.accent = accent;
  if (open) render();
}

// Bonequinho em pixel art (8x8) pendurado na ilha enquanto o Claude trabalha.
const BUDDY = [
  '..XXXX..', '.XXXXXX.', 'XX.XX.XX', 'XXXXXXXX', 'XXXXXXXX', '.XXXXXX.', '.X.XX.X.', 'X..XX..X',
];
function buddySvg(color) {
  const rects = BUDDY.flatMap((row, y) => [...row].map((c, x) => (c === 'X' ? `<rect x="${x}" y="${y}" width="1" height="1"/>` : ''))).join('');
  return `<svg class="px" viewBox="0 0 8 8" shape-rendering="crispEdges" fill="${color}">${rects}</svg>`;
}
function renderBuddy() {
  const a = claude.activity;
  $buddy.className = a === 'idle' ? 'hidden' : a;
  $buddy.innerHTML = buddySvg(a === 'waiting' ? '#ffd166' : '#ff8a7a');
  $buddy.title = { working: 'Claude está trabalhando', thinking: 'Claude está pensando', talking: 'Claude está escrevendo', waiting: 'Claude espera você' }[a] || '';
}
api.onClaudeActivity((a) => { claude.activity = a; renderBuddy(); });
api.onClaudeFinished(() => pollClaude());

// ---------- Lembrete de água ----------
let lastWaterReminder = Date.now();
function checkWater() {
  const w = layout().find((x) => x.kind === 'water');
  const every = w ? (w.remindMinutes ?? 60) : 0;
  if (!every) return;
  const n = data.water?.[C.dayKey(new Date())] || 0;
  if (n >= (w.waterGoal || 8)) return;
  if (Date.now() - lastWaterReminder >= every * 60000) {
    lastWaterReminder = Date.now();
    api.notify('Água', `Hora de beber um copo. ${n} de ${w.waterGoal || 8} hoje.`);
  }
}

// ---------- Início ----------
(async () => {
  document.getElementById('settings').innerHTML = C.icon('sliders');
  data = await api.load();
  pollMedia();
  api.onData((d) => { data = d; render(); });
  render();
  pollClaude();
  setInterval(pollClaude, CLAUDE_POLL_MS);
  setInterval(() => { if (layout().some((w) => w.kind === 'spotify')) pollMedia(); }, MEDIA_POLL_MS);
  pollVolume();
  setInterval(() => { if (open && layout().some((w) => w.kind === 'spotify')) pollVolume(); }, VOLUME_POLL_MS);
  setInterval(() => { pomodoro.tick(layout()); render(); }, 1000);
  setInterval(checkWater, 60000);
})();
