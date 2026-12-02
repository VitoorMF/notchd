// Claude Code no Windows: limite de uso (API OAuth) e atividade das sessões (~/.claude/projects).
// O token é lido de ~/.claude/.credentials.json, só vai para api.anthropic.com e nunca é logado.
const fs = require('fs');
const os = require('os');
const path = require('path');

const CLAUDE_DIR = path.join(os.homedir(), '.claude');
const CREDENTIALS = path.join(CLAUDE_DIR, '.credentials.json');
const PROJECTS = path.join(CLAUDE_DIR, 'projects');
const USAGE_URL = 'https://api.anthropic.com/api/oauth/usage';
const SCAN_MS = 3000;
const TAIL_BYTES = 256 * 1024;
const RECENT_MS = 6 * 3600 * 1000;
const STALE_MS = 10 * 60 * 1000;
const ASKING_TOOLS = new Set(['AskUserQuestion', 'ExitPlanMode']);

// Os mesmos valores que o Claude Code usa para renovar o próprio login.
const TOKEN_URL = 'https://platform.claude.com/v1/oauth/token';
const CLIENT_ID = '9d1c250a-e61b-44d9-88ed-5944d1962f5e';
const RENEW_MARGIN_MS = 5 * 60 * 1000;

function readCredentials() {
  try {
    const root = JSON.parse(fs.readFileSync(CREDENTIALS, 'utf8'));
    return root?.claudeAiOauth?.accessToken ? root : null;
  } catch {
    return null;
  }
}

// Grava por cima de forma atômica, preservando o resto do arquivo (e uma cópia do original na primeira vez).
function writeCredentials(root) {
  const backup = CREDENTIALS + '.notchd-backup';
  if (!fs.existsSync(backup)) fs.copyFileSync(CREDENTIALS, backup);
  const tmp = CREDENTIALS + '.notchd-tmp';
  fs.writeFileSync(tmp, JSON.stringify(root), { mode: 0o600 });
  fs.renameSync(tmp, CREDENTIALS);
}

async function renew(root) {
  const oauth = root.claudeAiOauth;
  if (!oauth.refreshToken) return { error: 'login vencido e sem como renovar' };
  const body = { grant_type: 'refresh_token', client_id: CLIENT_ID, refresh_token: oauth.refreshToken };
  if (Array.isArray(oauth.scopes) && oauth.scopes.length) body.scope = oauth.scopes.join(' ');
  let res;
  try {
    res = await fetch(TOKEN_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(20000),
    });
  } catch {
    return { error: 'sem conexão para renovar o login' };
  }
  const json = res.ok ? await res.json().catch(() => null) : null;
  if (!json?.access_token) return { error: `renovação recusada (${res.status}): rode claude e entre de novo` };
  // Relê antes de gravar: o Claude Code pode ter renovado nesse meio-tempo.
  const fresh = readCredentials() || root;
  fresh.claudeAiOauth = {
    ...fresh.claudeAiOauth,
    accessToken: json.access_token,
    // O código de renovação antigo deixa de valer: o novo precisa ser guardado.
    refreshToken: json.refresh_token || oauth.refreshToken,
    expiresAt: Date.now() + (json.expires_in || 3600) * 1000,
    ...(json.scope ? { scopes: json.scope.split(' ') } : {}),
  };
  try {
    writeCredentials(fresh);
  } catch {
    return { token: json.access_token, warning: 'login renovado mas não salvo' };
  }
  return { token: json.access_token };
}

async function readToken() {
  const root = readCredentials();
  if (!root) return { error: 'Claude Code não encontrado' };
  const oauth = root.claudeAiOauth;
  if (oauth.expiresAt && oauth.expiresAt - Date.now() > RENEW_MARGIN_MS) return { token: oauth.accessToken };
  return renew(root);
}

function limit(obj) {
  if (!obj) return null;
  const percent = obj.utilization ?? obj.used_percentage;
  if (typeof percent !== 'number') return null;
  return { percent, resetsAt: obj.resets_at ?? null };
}

async function usage() {
  const { token, error } = await readToken();
  if (error) return { error };
  try {
    const res = await fetch(USAGE_URL, {
      headers: {
        Authorization: `Bearer ${token}`,
        'anthropic-beta': 'oauth-2025-04-20',
        Accept: 'application/json',
        'User-Agent': 'notchd-win/0.1',
      },
      signal: AbortSignal.timeout(15000),
    });
    if (res.status === 401 || res.status === 403) return { error: `recusado (${res.status})` };
    if (!res.ok) return { error: `erro ${res.status}` };
    const body = await res.json();
    const session = limit(body.five_hour), week = limit(body.seven_day);
    if (!session && !week) return { error: 'formato novo' };
    return { session, week };
  } catch {
    return { error: 'sem conexão' };
  }
}

// ---- Atividade das sessões ----
const files = new Map(); // caminho → { offset, turn, endId, announced, modified, cwd, title }
let firstScan = true;

function classify(line, state) {
  const head = line.slice(0, 400);
  if (head.includes('"type":"user"')) { state.turn = 'thinking'; return; }
  if (line.length < 4000 && line.includes('"customTitle"')) {
    try { state.title = JSON.parse(line).customTitle; } catch {}
    return;
  }
  if (!line.includes('"type":"assistant"')) return;
  let obj;
  try { obj = JSON.parse(line); } catch { return; }
  if (obj.type !== 'assistant' || obj.isSidechain || !obj.message?.id) return;
  if (obj.cwd) state.cwd = obj.cwd;
  const content = Array.isArray(obj.message.content) ? obj.message.content : [];
  const asks = content.some((c) => c.type === 'tool_use' && ASKING_TOOLS.has(c.name));
  const stop = obj.message.stop_reason;
  if (stop === 'end_turn' || stop === 'stop_sequence') { state.turn = 'ended'; state.endId = obj.message.id; return; }
  const types = content.map((c) => c.type);
  if (stop === 'tool_use' || types.includes('tool_use')) state.turn = asks ? 'asking' : 'tool';
  else if (types.length && types.every((t) => t === 'thinking' || t === 'redacted_thinking')) state.turn = 'thinking';
  else state.turn = 'talking';
}

function readNew(file, size, state) {
  const fd = fs.openSync(file, 'r');
  try {
    const len = size - state.offset;
    const buf = Buffer.alloc(len);
    fs.readSync(fd, buf, 0, len, state.offset);
    let text = buf.toString('utf8');
    let start = 0;
    if (state.skipPartial) { start = text.indexOf('\n') + 1; state.skipPartial = false; }
    const lastNl = text.lastIndexOf('\n');
    if (lastNl < start) return;
    for (const line of text.slice(start, lastNl).split('\n')) if (line) classify(line, state);
    state.offset += Buffer.byteLength(text.slice(0, lastNl + 1));
  } finally {
    fs.closeSync(fd);
  }
}

function scan() {
  const finished = [];
  let projects = [];
  try { projects = fs.readdirSync(PROJECTS, { withFileTypes: true }).filter((d) => d.isDirectory()); } catch { return finished; }
  const cutoff = Date.now() - RECENT_MS;
  for (const dir of projects) {
    const base = path.join(PROJECTS, dir.name);
    let entries = [];
    try { entries = fs.readdirSync(base).filter((f) => f.endsWith('.jsonl')); } catch { continue; }
    for (const name of entries) {
      const file = path.join(base, name);
      let st;
      try { st = fs.statSync(file); } catch { continue; }
      if (st.mtimeMs < cutoff) continue;
      let state = files.get(file);
      const known = !!state;
      if (!state) state = { offset: Math.max(0, st.size - TAIL_BYTES), skipPartial: st.size > TAIL_BYTES, turn: 'idle' };
      if (st.size < state.offset) Object.assign(state, { offset: 0, skipPartial: false });
      if (st.size > state.offset) { try { readNew(file, st.size, state); } catch {} }
      if (state.turn === 'ended' && state.announced !== state.endId) {
        if (!known && firstScan) state.announced = state.endId;
        else {
          state.announced = state.endId;
          finished.push({ title: state.title, project: state.cwd ? path.basename(state.cwd) : null });
        }
      }
      state.modified = st.mtimeMs;
      files.set(file, state);
    }
  }
  firstScan = false;
  return finished;
}

function activity() {
  const now = Date.now();
  const open = [...files.values()].filter((s) => s.turn !== 'ended' && s.turn !== 'idle' && now - s.modified < STALE_MS);
  const turns = open.map((s) => s.turn);
  if (turns.includes('asking')) return 'waiting';
  if (turns.includes('tool')) return 'working';
  if (turns.includes('talking')) return 'talking';
  if (turns.includes('thinking')) return 'thinking';
  return 'idle';
}

function watch(onActivity, onFinished) {
  let last = null;
  const tick = () => {
    const done = scan();
    const now = activity();
    if (now !== last) { last = now; onActivity(now); }
    done.forEach(onFinished);
  };
  tick();
  setInterval(tick, SCAN_MS);
}

module.exports = { usage, watch };
