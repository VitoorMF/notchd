// Gemini pelo Antigravity (CLI ou editor): a cota de cada modelo, pela mesma consulta que o Antigravity faz.
// O login fica no Gerenciador de Credenciais do Windows ("gemini:antigravity"). Só lemos o token de acesso:
// quem renova é o próprio Antigravity, então nada é gravado. O token só vai para cloudcode-pa.googleapis.com.
const { execFile } = require('child_process');
const path = require('path');

const CRED_TARGET = 'gemini:antigravity';
const API = 'https://daily-cloudcode-pa.googleapis.com/v1internal:';
const CACHE_MS = 60 * 1000;
let cached = null;
let project = null;

function readCredential() {
  return new Promise((resolve) => {
    execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'wincred.ps1'), CRED_TARGET],
      { windowsHide: true, timeout: 8000 }, (err, out) => {
        if (err) return resolve(null);
        try { resolve(JSON.parse(String(out))); } catch { resolve(null); }
      });
  });
}

async function call(method, token, body) {
  const res = await fetch(API + method, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', 'User-Agent': 'antigravity/1.11.3 windows/amd64' },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(15000),
  });
  return { status: res.status, json: res.ok ? await res.json().catch(() => null) : null };
}

// Junta os modelos em cotas: todos os Gemini dividem uma, os Claude do Antigravity outra.
function pools(models) {
  const groups = new Map();
  for (const [id, m] of Object.entries(models || {})) {
    const q = m?.quotaInfo;
    if (!q || typeof q.remainingFraction !== 'number' || /^tab_/.test(id)) continue;
    const name = /claude/i.test(id) ? 'Claude' : /gemini/i.test(id) ? 'Gemini' : null;
    if (!name) continue;
    const percent = Math.round((1 - q.remainingFraction) * 100);
    const prev = groups.get(name);
    if (!prev || percent > prev.percent) groups.set(name, { name, percent, resetsAt: q.resetTime || null });
  }
  return ['Gemini', 'Claude'].map((n) => groups.get(n)).filter(Boolean);
}

// O cliente OAuth é o do Antigravity CLI instalado: lemos o id e o segredo do próprio agy.exe
// (nada fica no código) e testamos qual par renova. A renovação fica só em memória: nada é gravado.
const os = require('os');
const fs = require('fs');
let client; // { id, secret } | null
async function oauthClient(refreshToken) {
  if (client !== undefined) return client;
  client = null;
  const exe = path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'), 'agy', 'bin', 'agy.exe');
  let bin; try { bin = fs.readFileSync(exe).toString('latin1'); } catch { return null; }
  const ids = [...new Set(bin.match(/d+-[a-z0-9]{32}.apps.googleusercontent.com/g) || [])];
  const secrets = [...new Set(bin.match(/GOCSPX-[A-Za-z0-9_-]{28}/g) || [])];
  for (const id of ids) for (const secret of secrets) {
    const r = await refresh({ id, secret }, refreshToken).catch(() => null);
    if (r) { client = { id, secret, first: r }; return client; }
  }
  return null;
}
async function refresh(c, refreshToken) {
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({ client_id: c.id, client_secret: c.secret, refresh_token: refreshToken, grant_type: 'refresh_token' }),
    signal: AbortSignal.timeout(15000),
  });
  return res.ok ? res.json() : null;
}
let mem = null; // { token, exp }

async function accessToken(cred) {
  const t = cred?.token;
  if (!t?.access_token) return null;
  if (t.expiry && new Date(t.expiry) - Date.now() > 60000) return t.access_token;
  if (mem && mem.exp - Date.now() > 60000) return mem.token;
  if (!t.refresh_token) return null;
  const c = await oauthClient(t.refresh_token);
  if (!c) return null;
  const j = c.first || await refresh(c, t.refresh_token);
  c.first = null;
  if (!j) return null;
  mem = { token: j.access_token, exp: Date.now() + (j.expires_in || 3600) * 1000 };
  return mem.token;
}

async function fetchUsage() {
  const cred = await readCredential();
  if (!cred?.token) return { error: 'entre no Antigravity' };
  let token;
  try { token = await accessToken(cred); } catch { return { error: 'sem conexão' }; }
  if (!token) return { error: 'entre de novo no Antigravity' };
  try {
    if (!project) {
      const load = await call('loadCodeAssist', token, { metadata: { ideType: 'ANTIGRAVITY', platform: 'PLATFORM_UNSPECIFIED', pluginType: 'GEMINI' } });
      if (load.status === 401 || load.status === 403) return { error: 'abra o Antigravity para renovar' };
      const p = load.json?.cloudaicompanionProject;
      project = (typeof p === 'string' ? p : p?.id) || null;
      var plan = load.json?.currentTier?.id?.replace(/-tier$/, '') || null;
    }
    const res = await call('fetchAvailableModels', token, project ? { project } : {});
    if (res.status === 401 || res.status === 403) return { error: 'abra o Antigravity para renovar' };
    if (!res.json) return { error: `erro ${res.status}` };
    const models = pools(res.json.models);
    if (!models.length) return { error: 'sem cota informada' };
    return { models, ...(plan ? { plan } : {}) };
  } catch {
    return { error: 'sem conexão' };
  }
}

let lastPlan = null;
async function usage() {
  if (cached && Date.now() - cached.at < CACHE_MS) return cached.value;
  const value = await fetchUsage();
  if (value.plan) lastPlan = value.plan;
  else if (lastPlan && !value.error) value.plan = lastPlan;
  cached = { at: Date.now(), value };
  return value;
}

module.exports = { usage };
