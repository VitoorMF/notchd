// Regras de data, ícones e o desenho de cada widget (usados pela ilha e pela prévia do editor).
const NotchdCore = (() => {
  const pad = (n) => String(n).padStart(2, '0');
  const dayKey = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  const parseDay = (s) => { const [y, m, d] = (s || '').split('-').map(Number); return new Date(y, (m || 1) - 1, d || 1); };
  const startOfDay = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
  const daysUntil = (s, now = new Date()) => Math.round((parseDay(s) - startOfDay(now)) / 86400000);
  const isWeekend = (d) => d.getDay() === 0 || d.getDay() === 6;
  const minutesOf = (t) => { const [h, m] = (t || '0:0').split(':').map(Number); return h * 60 + m; };
  const fmtMin = (m) => `${pad(Math.floor(m / 60) % 24)}:${pad(m % 60)}`;
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const TINT = { aqua: 'var(--aqua)', coral: 'var(--coral)', sol: 'var(--sol)' };

  const ICON = {
    check: '<path d="M20 6 9 17l-5-5"/>',
    flag: '<path d="M4 22V4a1 1 0 0 1 1-1h12l-2 4 2 4H5"/>',
    list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
    cal: '<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>',
    chart: '<path d="M3 3v18h18"/><path d="M7 16v-4M12 16V8M17 16v-7"/>',
    clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    timer: '<circle cx="12" cy="13" r="8"/><path d="M12 9v4l2 2M9 2h6"/>',
    spark: '<path d="M12 3v4M12 17v4M3 12h4M17 12h4M6 6l2.5 2.5M15.5 15.5 18 18M6 18l2.5-2.5M15.5 8.5 18 6"/>',
    music: '<path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>',
    note: '<path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z"/><path d="M14 3v6h6"/>',
    hourglass: '<path d="M5 22h14M5 2h14M17 22v-4.2a2 2 0 0 0-.6-1.4L12 12l-4.4 4.4a2 2 0 0 0-.6 1.4V22M7 2v4.2a2 2 0 0 0 .6 1.4L12 12l4.4-4.4a2 2 0 0 0 .6-1.4V2"/>',
    drop: '<path d="M12 2.7 6.3 8.4a8 8 0 1 0 11.4 0z"/>',
    play: '<path d="m6 3 14 9-14 9z"/>',
    pause: '<path d="M6 4h4v16H6zM14 4h4v16h-4z"/>',
    next: '<path d="m5 4 10 8-10 8zM19 5v14"/>',
    prev: '<path d="m19 20-10-8 10-8zM5 19V5"/>',
    reset: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    rew: '<path d="M11 19 2 12l9-7zM22 19l-9-7 9-7z"/>',
    ff: '<path d="m13 19 9-7-9-7zM2 19l9-7-9-7z"/>',
    vol1: '<path d="M11 5 6 9H2v6h4l5 4z"/><path d="M15.5 8.5a5 5 0 0 1 0 7"/>',
    vol2: '<path d="M11 5 6 9H2v6h4l5 4z"/><path d="M15.5 8.5a5 5 0 0 1 0 7M19 5a10 10 0 0 1 0 14"/>',
    volx: '<path d="M11 5 6 9H2v6h4l5 4z"/><path d="m22 9-6 6M16 9l6 6"/>',
    sliders: '<path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6"/>',
    zap: '<path d="M13 2 3 14h9l-1 8 10-12h-9z"/>',
    moon: '<path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9"/>',
    book: '<path d="M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2zM22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z"/>',
    msg: '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>',
    minus: '<path d="M5 12h14"/>',
  };
  const HABIT_ICON = { run: 'zap', book: 'book', 'book-open': 'book', drop: 'drop', moon: 'moon', msg: 'msg' };
  const icon = (name, style = '') => `<svg class="ic" viewBox="0 0 24 24" style="${style}">${ICON[name] || ''}</svg>`;

  const KINDS = {
    today: { label: 'Rumo a…', icon: 'flag', summary: 'Dias até um evento e um período' },
    habits: { label: 'Hábitos', icon: 'list', summary: 'Lista de hoje, para marcar' },
    agenda: { label: 'Agenda', icon: 'cal', summary: 'Bloco de agora e o próximo' },
    week: { label: 'Semana', icon: 'chart', summary: 'Hábitos feitos nos últimos 7 dias' },
    clock: { label: 'Relógio', icon: 'clock', summary: 'Hora e quanto do dia já passou' },
    pomodoro: { label: 'Pomodoro', icon: 'timer', summary: 'Timer de foco e pausas' },
    claude: { label: 'IAs', icon: 'spark', summary: 'Limites do Claude, Codex e Gemini' },
    spotify: { label: 'Tocando agora', icon: 'music', summary: 'Música do Spotify, com controles' },
    note: { label: 'Nota', icon: 'note', summary: 'Um texto seu, com título e cor' },
    countdown: { label: 'Contagem', icon: 'hourglass', summary: 'Dias até uma data que você escolhe' },
    water: { label: 'Água', icon: 'drop', summary: 'Copos do dia, com lembrete para beber' },
  };

  function habitsFor(data, now = new Date()) {
    const list = isWeekend(now) ? data.weekendHabits : data.weekdayHabits;
    const afterExam = daysUntil(data.examDate, now) < 0;
    return (list || []).map((h) => ({ ...h, name: afterExam && h.nameAfterExam ? h.nameAfterExam : h.name }));
  }

  function scheduleFor(data, now = new Date()) {
    const list = [...((isWeekend(now) ? data.weekendSchedule : data.weekdaySchedule) || [])];
    list.sort((a, b) => minutesOf(a.time) - minutesOf(b.time));
    return list.map((b, i) => {
      const start = minutesOf(b.time);
      const end = b.duration ? Math.min(1440, start + Math.max(5, b.duration)) : (list[i + 1] ? minutesOf(list[i + 1].time) : 1440);
      return { ...b, start, end };
    });
  }

  function agendaNow(data, now = new Date()) {
    const m = now.getHours() * 60 + now.getMinutes();
    const blocks = scheduleFor(data, now);
    const current = blocks.find((b) => m >= b.start && m < b.end) || null;
    const next = blocks.find((b) => b.start > m) || null;
    return { current, next, minute: m };
  }

  const head = (kind, title, color) => `<h3>${icon(KINDS[kind].icon, color ? `color:${color}` : '')}${esc(title || KINDS[kind].label)}</h3>`;

  // ctx: { data, now, pomodoro, claude, media }
  const RENDER = {
    today(w, { data, now }) {
      const days = daysUntil(data.examDate, now);
      const total = Math.max(1, daysUntil(data.vacationEnd, parseDay(data.vacationStart)));
      const passed = Math.min(total, Math.max(0, daysUntil(dayKey(now), parseDay(data.vacationStart))));
      const pct = Math.round((passed / total) * 100);
      const date = now.toLocaleDateString('pt-BR', { weekday: 'long', day: 'numeric', month: 'long' });
      const label = days > 0 ? `dias até ${esc(data.examLabel)}` : days === 0 ? `${esc(data.examLabel)} é hoje` : `${esc(data.examLabel)} passou`;
      return `${head('today')}<div class="dim">${esc(date)}</div>
        <div class="grow" style="display:flex;align-items:baseline;gap:8px;margin-top:8px">
          <span class="big">${days > 0 ? days : ''}</span><span class="dim">${label}</span></div>
        <div class="dim">${esc(data.periodLabel || 'Férias')}: ${pct}%</div><div class="bar"><i style="width:${pct}%"></i></div>`;
    },
    habits(w, { data, now }) {
      const list = habitsFor(data, now);
      const done = new Set((data.completions?.[dayKey(now)] || []).filter((id) => list.some((h) => h.id === id)));
      if (!list.length) return `${head('habits')}<div class="empty grow">Sem hábitos hoje</div>`;
      const pct = Math.round((done.size / list.length) * 100);
      return `<h3>Hábitos<span class="end">${done.size}/${list.length}</span></h3><div class="grow" style="overflow:hidden">${list.map((h) =>
        `<div class="habit ${done.has(h.id) ? 'done' : ''}" data-habit="${esc(h.id)}"><span class="box">${done.has(h.id) ? icon('check', 'color:#06211d;width:11px;height:11px;stroke-width:3.5') : ''}</span><span class="name">${esc(h.name)}</span><span class="hi">${icon(HABIT_ICON[h.icon] || 'check')}</span></div>`).join('')}</div>
        <div class="bar"><i style="width:${pct}%"></i></div>`;
    },
    week(w, { data, now }) {
      const letters = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];
      const cols = [];
      for (let i = 6; i >= 0; i--) {
        const d = new Date(now); d.setDate(d.getDate() - i);
        const total = habitsFor(data, d).length || 1;
        const done = (data.completions?.[dayKey(d)] || []).length;
        cols.push(`<div class="col ${i === 0 ? 'today' : ''}"><i style="height:${Math.round(Math.min(1, done / total) * 100)}%"></i><b>${letters[d.getDay()]}</b></div>`);
      }
      return `${head('week')}<div class="week">${cols.join('')}</div>`;
    },
    agenda(w, { data, now }) {
      const { current, next, minute } = agendaNow(data, now);
      const pct = current ? Math.round(((minute - current.start) / (current.end - current.start)) * 100) : 0;
      const blocks = scheduleFor(data, now);
      const wait = next ? next.start - minute : 0;
      const waitTxt = next ? `em ${wait >= 60 ? `${Math.floor(wait / 60)}h${pad(wait % 60)}` : `${wait} min`}` : '';
      const segs = blocks.map((b) => `<i class="${b === current || (current && b.key === current.key) ? 'cur' : b.end <= minute ? 'on' : ''}"></i>`).join('');
      return `<h3>Agenda</h3>
        <div class="lbl on">Agora</div>
        <div class="slot">${current ? `<span class="dim" style="font-size:15px">${fmtMin(current.start)}</span><b>${esc(current.title)}</b>` : '<b style="margin:0">Livre</b>'}</div>
        <div class="bar" style="margin-top:8px"><i style="width:${pct}%"></i></div>
        <div class="lbl" style="margin-top:16px">Depois${waitTxt ? `<em>${waitTxt}</em>` : ''}</div>
        <div class="slot">${next ? `<span class="dim" style="font-size:15px">${fmtMin(next.start)}</span><b>${esc(next.title)}</b>` : '<span class="dim">Nada mais hoje</span>'}</div>
        <div class="segs" style="margin-top:auto;padding-top:10px">${segs}</div>`;
    },
    clock(w, { now }) {
      const m = now.getHours() * 60 + now.getMinutes();
      const pct = Math.round((m / 1440) * 100);
      return `${head('clock')}<div class="grow" style="display:flex;align-items:center"><span class="big">${pad(now.getHours())}:${pad(now.getMinutes())}</span></div>
        <div class="dim">${pct}% do dia</div><div class="bar"><i style="width:${pct}%"></i></div>`;
    },
    pomodoro(w, { pomodoro }) {
      const p = pomodoro?.get(w) || { phase: 'focus', remaining: 25 * 60, running: false, cycles: 0 };
      const names = { focus: 'Foco', short: 'Pausa', long: 'Pausa longa' };
      const color = p.phase === 'focus' ? 'var(--coral)' : 'var(--aqua)';
      const total = (p.phase === 'focus' ? w.focusMinutes || 25 : p.phase === 'short' ? w.breakMinutes || 5 : w.longBreakMinutes || 15) * 60;
      const prog = Math.round((1 - p.remaining / total) * 100);
      const dots = [0, 1, 2, 3].map((i) => `<i class="${i < p.cycles % 4 ? 'on' : ''}"></i>`).join('');
      const state = p.running ? 'rodando' : p.remaining === total ? 'pronto' : 'pausado';
      const fill = 'fill:currentColor;width:13px;height:13px';
      return `<h3>Pomodoro<span class="dots">${dots}</span></h3>
        <div class="pomo-time" style="color:${color}">${pad(Math.floor(p.remaining / 60))}:${pad(p.remaining % 60)}</div>
        <div style="font-size:13px;margin-top:6px;color:#c9ccd1">${names[p.phase]} · ${state}</div>
        <div class="btns" style="align-items:center;margin-top:auto"><button class="pbtn" style="background:${color}" data-pomo="toggle" data-id="${esc(w.id)}">${icon(p.running ? 'pause' : 'play', fill)}</button>
        <button class="cbtn" data-pomo="skip" data-id="${esc(w.id)}" title="Pular">${icon('next', fill)}</button>
        <button class="cbtn" data-pomo="reset" data-id="${esc(w.id)}" title="Recomeçar">${icon('reset')}</button></div>
        <div class="bar" style="margin-top:10px;height:3px"><i style="width:${prog}%;background:${color}"></i></div>`;
    },
    claude(w, { claude }) {
      const all = claude?.usage;
      if (!all) return `<h3>${icon('spark', 'color:#e8916b')}IAs</h3><div class="empty grow">Carregando…</div>`;
      const pctOf = (l) => (l ? Math.max(0, Math.min(100, Math.round(l.percent))) : 0);
      const until = (iso) => {
        if (!iso) return '';
        const min = Math.max(0, Math.round((new Date(iso) - Date.now()) / 60000));
        if (min < 60) return `em ${min} min`;
        if (min < 24 * 60) return `em ${Math.floor(min / 60)}h ${pad(min % 60)}`;
        const d = Math.round(min / 1440);
        return `em ${d} ${d === 1 ? 'dia' : 'dias'}`;
      };
      // Ícone de cada IA (formas simples, na cor da marca).
      const GLYPH = {
        claude: '<path d="M12 2v6M12 16v6M2 12h6M16 12h6M4.9 4.9l4.2 4.2M14.9 14.9l4.2 4.2M4.9 19.1l4.2-4.2M14.9 9.1l4.2-4.2"/>',
        codex: '<path d="M12 2 20.7 7v10L12 22 3.3 17V7z"/><path d="m9 10-2 2 2 2M15 10l2 2-2 2"/>',
        gemini: '<path d="M12 2c.6 5.4 4.6 9.4 10 10-5.4.6-9.4 4.6-10 10-.6-5.4-4.6-9.4-10-10 5.4-.6 9.4-4.6 10-10z"/>',
      };
      const tone = (p, base) => (p >= 90 ? '#ff5d5d' : p >= 70 ? 'var(--sol)' : base);
      // Uma linha por IA: o limite mais apertado manda na % e na barra; o detalhe vai embaixo do nome.
      const row = (key, name, color, u, limits) => {
        const ok = u && !u.error && limits.length;
        const top = ok ? limits.reduce((a, b) => (pctOf(b.l) > pctOf(a.l) ? b : a)) : null;
        const p = top ? pctOf(top.l) : 0;
        const c = tone(p, color);
        const sub = !u ? 'carregando…'
          : u.error ? u.error
          : limits.length > 1 ? limits.map((x) => `${x.label} ${pctOf(x.l)}%`).join(' · ')
          : `${limits[0].label}${limits[0].l.resetsAt ? ' · renova ' + until(limits[0].l.resetsAt) : ''}`;
        const title = ok ? limits.map((x) => `${x.label}: ${pctOf(x.l)}%${x.l.resetsAt ? ' (renova ' + until(x.l.resetsAt) + ')' : ''}`).join(' · ') : '';
        return `<div class="ai-r ${ok ? '' : 'off'}" title="${esc(title)}">
          <span class="ai-ic" style="--c:${color}"><svg viewBox="0 0 24 24">${GLYPH[key]}</svg></span>
          <div class="ai-t"><b>${name}</b><span>${esc(sub)}</span></div>
          <div class="ai-pc" style="color:${ok ? c : 'var(--dim)'}">${ok ? `${p}<small>%</small>` : '–'}</div>
          <div class="ai-bar"><i style="width:${p}%;background:${c}"></i></div>
        </div>`;
      };
      const lim = (label, l) => (l ? [{ label, l }] : []);
      const shortModel = (n) => n.replace(/\s*\(.*?\)\s*/g, ' ').replace(/^Gemini\s*/i, '').trim().slice(0, 10) || 'Modelo';
      // Formato antigo (só o Claude) continua funcionando.
      const d = all.claude || all.codex || all.gemini ? all : { claude: all };
      const cl = d.claude || {}, cx = d.codex || {}, gm = d.gemini || {};
      return `<h3>${icon('spark', 'color:#e8916b')}IAs</h3><div class="ai">
        ${row('claude', 'Claude', '#e8916b', d.claude, [...lim('5 h', cl.session), ...lim('Semana', cl.week)])}
        ${row('codex', 'Codex', '#d9dde3', d.codex, [...lim(cx.session?.label || '5 h', cx.session), ...lim(cx.week?.label || 'Semana', cx.week)])}
        ${row('gemini', 'Gemini', '#6ea8ff', d.gemini, (gm.models || []).map((m) => ({ label: shortModel(m.name), l: m })))}
      </div>`;
    },
    spotify(w, { media, volume, volFlash }) {
      const m = media || {};
      const playing = !!(m.running && m.playing);
      const title = m.running ? m.title || 'Spotify' : 'Spotify fechado';
      const artist = m.running ? m.artist || '' : 'Abra o app para tocar';
      // Sem capa, gradiente com cor derivada do nome.
      let h = 0; for (const ch of title) h = (h * 31 + ch.charCodeAt(0)) % 360;
      const cover = m.art && /^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(m.art)
        ? `background:center/cover url('${m.art}')`
        : `background:linear-gradient(135deg,hsl(${h} 90% 62%),hsl(${(h + 50) % 360} 85% 55%))`;
      // Cor de destaque tirada da capa (calculada na ilha); sem ela, o verde do Spotify.
      const accent = /^rgb\(\d{1,3},\d{1,3},\d{1,3}\)$/.test(m.accent || '') ? m.accent : 'rgb(29,185,84)';
      const glow = accent.replace('rgb(', 'rgba(').replace(')', ',.28)');
      const dur = m.dur || 0;
      const pos = Math.min(dur, (m.pos || 0) + (playing && m.at ? (Date.now() - m.at) / 1000 : 0));
      const mmss = (s) => `${Math.floor(s / 60)}:${pad(Math.floor(s % 60))}`;
      const vol = volume || { v: 0, m: false };
      const vpct = vol.m ? 0 : Math.round(vol.v * 100);
      const vicon = vol.m || vpct === 0 ? 'volx' : vpct < 50 ? 'vol1' : 'vol2';
      // Logo depois de mexer no volume, a linha do tempo vira o medidor de volume.
      const showVol = volFlash && Date.now() - volFlash < 1400;
      const timeline = showVol
        ? `<div class="sp-vol">${icon(vicon)}<span>${vol.m ? 'Mudo' : `Volume ${vpct}%`}</span></div>`
        : dur > 0 ? `<div class="bar" style="height:4px;margin-top:14px"><i style="width:${(pos / dur) * 100}%;background:${accent}"></i></div>
        <div style="display:flex;justify-content:space-between;font-size:11px;color:var(--dim);margin-top:4px"><span>${mmss(pos)}</span><span>-${mmss(dur - pos)}</span></div>` : '';
      // Anel de 270° em volta do play: o arco aceso é o volume.
      const ARC = 122.5, CIRC = 163.4;
      return `<div class="sp" style="--accent:${accent};--glow:${glow}">
        <div class="sp-bg" style="${cover}"></div>
        <h3>${icon('music', `color:${accent}`)}Tocando agora<span class="eq ${playing ? '' : 'paused'}"><i></i><i></i><i></i><i></i></span></h3>
        <div class="track"><div class="cover" style="${cover}"></div>
        <div style="min-width:0"><div class="t">${esc(title)}</div><div class="a">${esc(artist)}</div></div></div>${timeline}
        <div class="ctrls"><button data-media="prev" title="Anterior">${icon('rew')}</button>
        <div class="knob ${vol.m ? 'muted' : ''}" data-knob title="Gire para o volume (${vpct}%). Botão direito: mudo.">
          <svg class="ring" viewBox="0 0 60 60"><circle cx="30" cy="30" r="26" class="k-bg" stroke-dasharray="${ARC} ${CIRC}"/>
          <circle cx="30" cy="30" r="26" class="k-fg" stroke-dasharray="${(ARC * vpct) / 100} ${CIRC}"/></svg>
          <button class="play" data-media="playpause">${icon(playing ? 'pause' : 'play')}</button></div>
        <button data-media="next" title="Próxima">${icon('ff')}</button></div></div>`;
    },
    note(w) {
      return `${head('note', w.title || 'Nota', TINT[w.tint] || TINT.aqua)}<div class="note grow">${esc(w.text || 'Escreva algo no editor.')}</div>`;
    },
    countdown(w, { now }) {
      const days = w.date ? daysUntil(w.date, now) : null;
      return `${head('countdown', w.title || 'Contagem', TINT[w.tint] || TINT.aqua)}
        <div class="grow" style="display:flex;align-items:baseline;gap:8px;margin-top:8px"><span class="big" style="color:${TINT[w.tint] || TINT.aqua}">${days === null ? '–' : Math.abs(days)}</span>
        <span class="dim">${days === null ? 'escolha a data no editor' : days >= 0 ? 'dias' : 'dias atrás'}</span></div>
        <div class="dim">${w.date ? parseDay(w.date).toLocaleDateString('pt-BR', { day: 'numeric', month: 'long', year: 'numeric' }) : ''}</div>`;
    },
    water(w, { data, now }) {
      const goal = w.waterGoal || 8, ml = w.glassML || 250;
      const n = data.water?.[dayKey(now)] || 0;
      const liters = (v) => String(Math.round(v / 10) / 100).replace('.', ',');
      const fill = Math.min(1, n / goal);
      const done = n >= goal;
      const left = Math.max(0, goal - n);
      const glasses = Array.from({ length: goal }, (_, i) => `<i class="${i < n ? 'on' : ''}"></i>`).join('');
      // Onda: dois caminhos que deslizam em velocidades diferentes por cima da água.
      const wave = 'M0 6 Q 25 0 50 6 T 100 6 T 150 6 T 200 6 V 20 H 0 Z';
      return `<div class="wt" style="--fill:${fill}">
        <div class="wt-water"><svg class="wt-wave a" viewBox="0 0 200 20" preserveAspectRatio="none"><path d="${wave}"/></svg>
          <svg class="wt-wave b" viewBox="0 0 200 20" preserveAspectRatio="none"><path d="${wave}"/></svg></div>
        <h3>${icon('drop', 'color:#58b7ff')}Água${done ? `<span class="end" style="color:#58b7ff">${icon('check')}</span>` : ''}</h3>
        <div class="wt-num">${n}<small>/${goal}</small></div>
        <div class="wt-sub">${done ? 'Meta batida hoje' : `${liters(n * ml)} de ${liters(goal * ml)} L · faltam ${left}`}</div>
        <div class="wt-glasses">${glasses}</div>
        <div class="wt-btns"><button class="wt-minus" data-water="-1" title="Tirar um copo">${icon('minus')}</button>
          <button class="wt-add" data-water="1">${icon('plus')}${ml} ml</button></div>
      </div>`;
    },
  };

  function renderWidget(w, ctx) {
    const fn = RENDER[w.kind] || RENDER.note;
    return `<div class="w" data-wid="${esc(w.id)}">${fn(w, ctx)}</div>`;
  }

  return { pad, dayKey, parseDay, daysUntil, minutesOf, fmtMin, esc, icon, KINDS, habitsFor, scheduleFor, agendaNow, renderWidget };
})();
