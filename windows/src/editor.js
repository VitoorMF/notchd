const C = NotchdCore;
const api = window.notchd;
const $preview = document.getElementById('preview');
const $tray = document.getElementById('tray');
const $panel = document.getElementById('panel');
const MAX_WIDGETS = 4;
const SAVE_DEBOUNCE_MS = 300;
const TINTS = { aqua: '#7fe3d6', coral: '#ff8a7a', sol: '#ffd166' };
// Cor de cada tipo de widget (ícones da biblioteca e cabeçalho do painel).
const KIND_COLOR = {
  today: '#ffd166', habits: '#7fe3d6', agenda: '#7fe3d6', week: '#7fe3d6', clock: '#c9ccd1', pomodoro: '#ff8a7a',
  claude: '#e8916b', spotify: '#1db954', note: '#ffd166', countdown: '#b9a4ff', water: '#58b7ff',
};
const MULTI = new Set(['note', 'countdown']); // tipos que podem repetir

let data = null;
let selected = null;
let tab = 'widget';
let saveTimer = null;

const uuid = () => crypto.randomUUID();
const widgets = () => data.widgets || (data.widgets = []);

// Escala da prévia: a ilha tem 1000 px de largura de verdade e encolhe para caber na janela.
const ISLAND_WIDTH = 1000;
const STAGE_GUTTER = 48;
let scale = 1;
function fitPreview() {
  const avail = document.getElementById('screen').clientWidth - STAGE_GUTTER;
  scale = Math.min(1, avail / ISLAND_WIDTH);
  document.body.style.setProperty('--s', scale.toFixed(4));
}
new ResizeObserver(fitPreview).observe(document.getElementById('screen'));
fitPreview();

function renderCount() {
  const n = widgets().length;
  document.getElementById('count').innerHTML =
    `<span class="slots">${Array.from({ length: MAX_WIDGETS }, (_, i) => `<i class="${i < n ? 'on' : ''}"></i>`).join('')}</span>${n}/${MAX_WIDGETS} na ilha`;
}

function save(rerenderPanel = false) {
  renderPreview();
  renderCount();
  if (rerenderPanel) renderPanel();
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => api.save(data), SAVE_DEBOUNCE_MS);
}

// ---------- Prévia e bandeja ----------
const previewCtx = () => ({ data, now: new Date(), pomodoro: null, claude: { usage: {
  claude: { session: { percent: 42 }, week: { percent: 18 } },
  codex: { session: { percent: 12, label: '5 h' }, week: { percent: 30, label: 'Semana' }, plan: 'plus' },
  gemini: { models: [{ name: 'Gemini 3 Pro', percent: 25 }, { name: 'Gemini 3 Flash', percent: 8 }] },
} }, media: { running: true, playing: true, title: 'Música', artist: 'Artista', pos: 51, dur: 213 }, volume: { v: 0.6, m: false } });

// Desenha a ilha. `view` (opcional) é a lista temporária durante o arraste:
// itens { ph: true } são a vaga aberta, `swapId` destaca o cartão que vai ser trocado.
function renderPreview(view = null, swapId = null) {
  const list = view || widgets();
  const before = snapshotRects();
  $preview.style.gridTemplateColumns = `repeat(${Math.max(1, list.length)}, 1fr)`;
  $preview.innerHTML = list.length
    ? list.map((w) => (w.ph ? '<div class="w ph" data-wid="__ph"></div>' : C.renderWidget(w, previewCtx()))).join('')
    : '<div class="w empty">Arraste widgets para cá</div>';
  $preview.querySelectorAll('.w[data-wid]').forEach((el) => {
    if (el.dataset.wid === selected && !view) el.classList.add('sel');
    if (el.dataset.wid === swapId) el.classList.add('swap-target');
  });
  flip(before);
}

// FLIP: cada cartão desliza da posição antiga para a nova em vez de pular.
function snapshotRects() {
  const map = new Map();
  $preview.querySelectorAll('.w[data-wid]').forEach((el) => map.set(el.dataset.wid, el.getBoundingClientRect()));
  return map;
}
function flip(before) {
  $preview.querySelectorAll('.w[data-wid]').forEach((el) => {
    const old = before.get(el.dataset.wid);
    if (!old) {
      el.animate([{ opacity: 0, transform: 'scale(.92)' }, { opacity: 1, transform: 'none' }], { duration: 220, easing: 'cubic-bezier(.2,.9,.3,1.2)' });
      return;
    }
    const now = el.getBoundingClientRect();
    // As medidas vêm em pixels de tela; o cartão vive dentro da prévia reduzida, então divide pela escala.
    const dx = (old.left - now.left) / scale, sx = old.width / now.width;
    if (Math.abs(dx) < 1 && Math.abs(sx - 1) < 0.01) return;
    el.animate([{ transformOrigin: 'left center', transform: `translateX(${dx}px) scaleX(${sx})` }, { transformOrigin: 'left center', transform: 'none' }],
      { duration: 260, easing: 'cubic-bezier(.2,.9,.3,1.1)' });
  });
}

function renderTray() {
  const used = new Set(widgets().map((w) => w.kind));
  const free = Object.entries(C.KINDS).filter(([k]) => MULTI.has(k) || !used.has(k));
  document.getElementById('lib-count').textContent = free.length;
  $tray.innerHTML = free.length
    ? free.map(([k, v]) => `<div class="chip" data-kind="${k}" style="--k:${KIND_COLOR[k]}">
        <span class="tile">${C.icon(v.icon)}</span><span class="txt"><b>${C.esc(v.label)}</b><small>${C.esc(v.summary)}</small></span>
        <span class="add">${C.icon('plus')}</span></div>`).join('')
    : '<div class="tray-empty">Todos os widgets já estão na ilha.</div>';
  $tray.querySelectorAll('.chip').forEach((el, i) =>
    el.animate([{ opacity: 0, transform: 'translateY(6px)' }, { opacity: 1, transform: 'none' }], { duration: 180, delay: i * 15, fill: 'backwards' }));
}

function newWidget(kind) {
  const w = { id: uuid(), kind };
  if (kind === 'countdown') { const d = new Date(); d.setDate(d.getDate() + 14); w.date = C.dayKey(d); w.title = 'Contagem'; }
  if (kind === 'note') { w.title = 'Nota'; w.tint = 'aqua'; }
  return w;
}

// ---------- Arrastar (ponteiro) ----------
// Da bandeja: soltar entre cartões insere; em cima de um cartão troca por ele.
// Da ilha: soltar entre cartões reordena; em cima de outro troca os dois; fora da ilha remove.
const DRAG_START_PX = 5;
const SWAP_ZONE = 0.3; // fração central do cartão que conta como "em cima" (troca)
let drag = null;

document.addEventListener('pointerdown', (e) => {
  if (e.button !== 0) return;
  const chip = e.target.closest('.chip');
  const card = e.target.closest('.preview .w[data-wid]:not(.ph)');
  if (!chip && !card) return;
  drag = chip
    ? { from: 'tray', kind: chip.dataset.kind, el: chip, x: e.clientX, y: e.clientY, active: false }
    : { from: 'island', id: card.dataset.wid, el: card, x: e.clientX, y: e.clientY, active: false };
});

function startDrag(e) {
  drag.active = true;
  const item = drag.from === 'tray' ? newWidget(drag.kind) : widgets().find((w) => w.id === drag.id);
  drag.item = item;
  drag.base = widgets().filter((w) => w.id !== drag.id); // a ilha sem o cartão arrastado
  const ref = $preview.querySelector('.w[data-wid]:not(.ph)');
  const width = drag.from === 'island' ? drag.el.getBoundingClientRect().width : (ref ? ref.getBoundingClientRect().width : 220);
  const ghost = document.createElement('div');
  ghost.className = 'ghost';
  // O fantasma é desenhado no tamanho real do cartão e reduzido pela mesma escala da prévia.
  ghost.style.width = `${width / scale}px`;
  ghost.style.height = '212px';
  ghost.style.transformOrigin = '0 0';
  ghost.innerHTML = C.renderWidget(item, previewCtx());
  document.body.appendChild(ghost);
  drag.ghost = ghost;
  drag.offX = drag.from === 'island' ? e.clientX - drag.el.getBoundingClientRect().left : width / 2;
  drag.offY = drag.from === 'island' ? e.clientY - drag.el.getBoundingClientRect().top : 40;
  document.body.classList.add('dragging-any');
  if (drag.from === 'tray') drag.el.classList.add('picked');
  drag.state = '';
  update(e);
}

function target(e) {
  const r = $preview.getBoundingClientRect();
  const over = e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top - 20 && e.clientY <= r.bottom + 20;
  if (!over) return drag.from === 'island' ? { mode: 'remove' } : { mode: 'none' };
  const cards = [...$preview.querySelectorAll('.w[data-wid]:not(.ph)')].filter((c) => c.dataset.wid !== drag.id);
  for (const c of cards) {
    const cr = c.getBoundingClientRect();
    const mid = cr.left + cr.width / 2;
    if (e.clientX > cr.left && e.clientX < cr.right && Math.abs(e.clientX - mid) < (cr.width * SWAP_ZONE) / 2 + cr.width * 0.15) {
      return { mode: 'swap', id: c.dataset.wid };
    }
  }
  const full = drag.from === 'tray' && drag.base.length >= MAX_WIDGETS;
  if (full) {
    // Ilha cheia: o cartão mais próximo vira o alvo da troca.
    let best = null, dist = Infinity;
    for (const c of cards) { const cr = c.getBoundingClientRect(); const d = Math.abs(e.clientX - (cr.left + cr.width / 2)); if (d < dist) { dist = d; best = c; } }
    return best ? { mode: 'swap', id: best.dataset.wid } : { mode: 'none' };
  }
  const centers = cards.map((c) => { const cr = c.getBoundingClientRect(); return cr.left + cr.width / 2; });
  let index = centers.findIndex((cx) => e.clientX < cx);
  if (index < 0) index = centers.length;
  return { mode: 'insert', index };
}

function update(e) {
  drag.ghost.style.transform = `translate(${e.clientX - drag.offX}px, ${e.clientY - drag.offY}px) rotate(${Math.max(-4, Math.min(4, (e.clientX - drag.x) / 60))}deg) scale(${scale})`;
  const t = target(e);
  const key = `${t.mode}:${t.index ?? ''}:${t.id ?? ''}`;
  if (key === drag.state) return;
  drag.state = key;
  drag.t = t;
  drag.ghost.classList.toggle('removing', t.mode === 'remove');
  drag.ghost.classList.toggle('swapping', t.mode === 'swap');
  $tray.classList.toggle('drop-remove', t.mode === 'remove');
  const ph = { ph: true };
  if (t.mode === 'insert') renderPreview([...drag.base.slice(0, t.index), ph, ...drag.base.slice(t.index)]);
  else if (t.mode === 'swap') renderPreview(drag.from === 'island' ? widgets().map((w) => (w.id === drag.id ? ph : w)) : widgets(), t.id);
  else if (t.mode === 'remove') renderPreview(drag.base);
  else renderPreview(drag.from === 'island' ? widgets().map((w) => (w.id === drag.id ? ph : w)) : null);
}

document.addEventListener('pointermove', (e) => {
  if (!drag) return;
  if (!drag.active) {
    if (Math.hypot(e.clientX - drag.x, e.clientY - drag.y) < DRAG_START_PX) return;
    startDrag(e);
  }
  update(e);
});

document.addEventListener('pointerup', () => {
  if (!drag) return;
  const d = drag;
  drag = null;
  if (!d.active) { if (d.from === 'island') select(d.id); else quickAdd(d.kind); return; }
  document.body.classList.remove('dragging-any');
  $tray.classList.remove('drop-remove');
  d.el.classList?.remove('picked');
  const list = widgets();
  const t = d.t || { mode: 'none' };
  if (t.mode === 'insert') {
    data.widgets = [...d.base.slice(0, t.index), d.item, ...d.base.slice(t.index)];
  } else if (t.mode === 'swap') {
    const ti = list.findIndex((w) => w.id === t.id);
    if (d.from === 'tray') {
      if (selected === t.id) selected = d.item.id;
      list.splice(ti, 1, d.item);
    } else {
      const fi = list.findIndex((w) => w.id === d.id);
      [list[fi], list[ti]] = [list[ti], list[fi]];
    }
  } else if (t.mode === 'remove') {
    data.widgets = d.base;
    if (selected === d.id) selected = null;
  }
  const changed = t.mode !== 'none';
  if (changed && d.from === 'tray') selected = d.item.id;
  renderPreview();
  landGhost(d, t);
  renderTray();
  if (changed) { save(true); syncTabs(); }
});

// O fantasma voa até o lugar onde ficou (ou some para a bandeja, se removido).
function landGhost(d, t) {
  const ghost = d.ghost;
  const dest = t.mode === 'remove' || t.mode === 'none' ? null : $preview.querySelector(`.w[data-wid="${CSS.escape(d.item.id)}"]`);
  const from = ghost.getBoundingClientRect();
  if (dest) {
    const to = dest.getBoundingClientRect();
    dest.style.opacity = '0';
    ghost.animate([{ transform: ghost.style.transform }, { transform: `translate(${to.left}px, ${to.top}px) rotate(0deg) scale(${scale})`, width: `${to.width / scale}px` }],
      { duration: 200, easing: 'cubic-bezier(.2,.9,.3,1)' }).finished.then(() => { dest.style.opacity = ''; ghost.remove(); });
  } else {
    const tr = $tray.getBoundingClientRect();
    ghost.animate([{ transform: ghost.style.transform, opacity: 1 }, { transform: `translate(${from.left}px, ${tr.top}px) scale(.4)`, opacity: 0 }],
      { duration: 220, easing: 'ease-in' }).finished.then(() => ghost.remove());
  }
}

function select(id) {
  selected = id; tab = 'widget';
  syncTabs(); renderPreview(); renderPanel();
}

// Clique num chip: entra no fim da ilha (ou balança, se a ilha estiver cheia).
function quickAdd(kind) {
  if (widgets().length >= MAX_WIDGETS) {
    $preview.animate([{ transform: 'translateX(0)' }, { transform: 'translateX(-6px)' }, { transform: 'translateX(6px)' }, { transform: 'translateX(0)' }], { duration: 260 });
    return;
  }
  const w = newWidget(kind);
  widgets().push(w);
  selected = w.id; tab = 'widget';
  renderTray(); save(true); syncTabs();
}

// ---------- Painéis ----------
document.getElementById('tabs').addEventListener('click', (e) => {
  const b = e.target.closest('button[data-tab]');
  if (!b) return;
  tab = b.dataset.tab; syncTabs(); renderPanel();
});
function syncTabs() { document.querySelectorAll('#tabs button').forEach((b) => b.classList.toggle('on', b.dataset.tab === tab)); }

const field = (label, html) => `<label>${C.esc(label)}</label><div>${html}</div>`;
const input = (key, value, type = 'text', extra = '') => `<input data-k="${key}" type="${type}" value="${C.esc(value ?? '')}" ${extra}>`;

function widgetPanel() {
  const w = widgets().find((x) => x.id === selected);
  if (!w) return `<div class="empty-panel">${C.icon('sliders')}<span>Clique num widget da ilha para configurar.</span></div>`;
  const k = C.KINDS[w.kind];
  let rows = '';
  if (w.kind === 'note' || w.kind === 'countdown') {
    rows += field('Título', input('w.title', w.title));
    rows += field('Cor', `<div class="tints">${Object.entries(TINTS).map(([n, c]) => `<button data-tint="${n}" class="${(w.tint || 'aqua') === n ? 'on' : ''}" style="background:${c}"></button>`).join('')}</div>`);
  }
  if (w.kind === 'note') rows += field('Texto', `<textarea data-k="w.text">${C.esc(w.text || '')}</textarea>`);
  if (w.kind === 'countdown') rows += field('Data', input('w.date', w.date, 'date'));
  if (w.kind === 'pomodoro') {
    rows += field('Foco (min)', input('w.focusMinutes', w.focusMinutes || 25, 'number', 'min="1" max="180"'));
    rows += field('Pausa (min)', input('w.breakMinutes', w.breakMinutes || 5, 'number', 'min="1" max="60"'));
    rows += field('Pausa longa (min)', input('w.longBreakMinutes', w.longBreakMinutes || 15, 'number', 'min="1" max="90"'));
  }
  if (w.kind === 'water') {
    rows += field('Meta (copos)', input('w.waterGoal', w.waterGoal || 8, 'number', 'min="1" max="30"'));
    rows += field('Copo (ml)', input('w.glassML', w.glassML || 250, 'number', 'min="50" max="2000"'));
    rows += field('Lembrete (min, 0 desliga)', input('w.remindMinutes', w.remindMinutes ?? 60, 'number', 'min="0" max="600"'));
  }
  const INFO = {
    today: 'O evento e o período ficam na aba Geral.',
    habits: 'A lista de hábitos fica na aba Hábitos.',
    week: 'Usa os hábitos da aba Hábitos.',
    agenda: 'A rotina de cada dia fica na aba Agenda.',
    clock: 'Sem ajustes: mostra a hora e quanto do dia passou.',
    claude: 'Claude e Codex usam os logins já salvos neste PC e renovam sozinhos. O Gemini é lido do Antigravity, enquanto ele estiver aberto.',
    spotify: 'Lê a música, a capa e o tempo pela central de mídia do Windows. Role no cartão ou gire o anel do play para mudar o volume.',
  };
  const info = INFO[w.kind] ? `<div class="note-info">${C.icon('spark')}<span>${C.esc(INFO[w.kind])}</span></div>` : '';
  return `<div class="ph-head" style="--k:${KIND_COLOR[w.kind] || 'var(--aqua)'}"><span class="tile">${C.icon(k.icon)}</span>
      <div><h2>${C.esc(k.label)}</h2><p>${C.esc(k.summary)}</p></div>
      <button class="btn danger" data-remove>Remover</button></div>
    ${rows ? `<div class="form">${rows}</div>` : info}${rows && info ? `<div style="margin-top:14px">${info}</div>` : ''}`;
}

function generalPanel() {
  return `<div class="form">
    ${field('Evento', input('d.examLabel', data.examLabel))}
    ${field('Data do evento', input('d.examDate', data.examDate, 'date'))}
    ${field('Nome do período', input('d.periodLabel', data.periodLabel))}
    ${field('Início do período', input('d.vacationStart', data.vacationStart, 'date'))}
    ${field('Fim do período', input('d.vacationEnd', data.vacationEnd, 'date'))}
  </div>`;
}

function listPanel(sections, rowFn, addLabel) {
  return `<div class="cols">${sections.map(([key, title]) => `<div><h4>${title}</h4>
    ${(data[key] || []).map((item, i) => `<div class="row">${rowFn(key, item, i)}<button class="x" data-del="${key}" data-i="${i}" title="Remover">${C.icon('minus')}</button></div>`).join('')}
    <button class="btn" data-add="${key}">${C.icon('plus')}${addLabel}</button></div>`).join('')}</div>`;
}

const habitsPanel = () => listPanel([['weekdayHabits', 'Dias de semana'], ['weekendHabits', 'Fim de semana']],
  (key, h, i) => `<input data-list="${key}" data-i="${i}" data-f="name" value="${C.esc(h.name)}" placeholder="Hábito">`, 'Hábito');

const schedulePanel = () => listPanel([['weekdaySchedule', 'Dias de semana'], ['weekendSchedule', 'Fim de semana']],
  (key, b, i) => `<input class="time" type="time" data-list="${key}" data-i="${i}" data-f="time" value="${C.esc(b.time)}">
    <input data-list="${key}" data-i="${i}" data-f="title" value="${C.esc(b.title)}" placeholder="Bloco">
    <input class="dur" type="number" min="5" step="15" data-list="${key}" data-i="${i}" data-f="duration" value="${b.duration ?? ''}" title="Duração (min)" placeholder="min">`, 'Bloco');

function renderPanel() {
  $panel.innerHTML = { widget: widgetPanel, general: generalPanel, habits: habitsPanel, schedule: schedulePanel }[tab]();
}

$panel.addEventListener('input', (e) => {
  const t = e.target;
  if (t.dataset.k) {
    const [scope, key] = t.dataset.k.split('.');
    const target = scope === 'w' ? widgets().find((x) => x.id === selected) : data;
    if (!target) return;
    target[key] = t.type === 'number' ? (t.value === '' ? undefined : Number(t.value)) : t.value;
    save();
  } else if (t.dataset.list) {
    const item = data[t.dataset.list][Number(t.dataset.i)];
    const f = t.dataset.f;
    item[f] = f === 'duration' ? (t.value === '' ? undefined : Number(t.value)) : t.value;
    save();
  }
});

$panel.addEventListener('click', (e) => {
  const t = e.target.closest('button');
  if (!t) return;
  if (t.dataset.tint) {
    const w = widgets().find((x) => x.id === selected);
    if (w) { w.tint = t.dataset.tint; save(true); }
  } else if ('remove' in t.dataset) {
    data.widgets = widgets().filter((x) => x.id !== selected);
    selected = null; renderTray(); save(true);
  } else if (t.dataset.add) {
    const key = t.dataset.add;
    data[key] = data[key] || [];
    if (key.endsWith('Habits')) data[key].push({ id: uuid(), name: 'Novo hábito', icon: 'check' });
    else {
      const last = C.scheduleFor({ weekdaySchedule: data[key], weekendSchedule: data[key] }).at(-1);
      data[key].push({ key: uuid(), time: last ? C.fmtMin(Math.min(1425, last.end)) : '09:00', title: 'Novo bloco', duration: 60 });
    }
    save(true);
  } else if (t.dataset.del) {
    data[t.dataset.del].splice(Number(t.dataset.i), 1);
    save(true);
  }
});

(async () => {
  data = await api.load();
  selected = widgets()[0]?.id || null;
  renderPreview(); renderTray(); renderPanel(); renderCount();
  api.onData((d) => { if (!saveTimer) { data = d; renderPreview(); } });
  setInterval(renderPreview, 30000);
})();
