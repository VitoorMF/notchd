// Codex (ChatGPT): limite de uso de 5 h e da semana, pela mesma consulta do /status do Codex.
// O login fica em ~/.codex/auth.json; o token só vai para chatgpt.com / auth.openai.com e nunca é logado.
const fs = require('fs');
const os = require('os');
const path = require('path');

const AUTH = path.join(os.homedir(), '.codex', 'auth.json');
const USAGE_URL = 'https://chatgpt.com/backend-api/wham/usage';
// Os mesmos valores que o Codex usa para renovar o próprio login.
const TOKEN_URL = 'https://auth.openai.com/oauth/token';
const CLIENT_ID = 'app_EMoamEEZ73f0CkXaXp7hrann';
const RENEW_MARGIN_MS = 5 * 60 * 1000;

function readAuth() {
  try {
    const root = JSON.parse(fs.readFileSync(AUTH, 'utf8'));
    return root?.tokens?.access_token ? root : null;
  } catch {
    return null;
  }
}

function expiresAt(jwt) {
  try { return JSON.parse(Buffer.from(jwt.split('.')[1], 'base64url').toString()).exp * 1000; } catch { return 0; }
}

function writeAuth(root) {
  const backup = AUTH + '.notchd-backup';
  if (!fs.existsSync(backup)) fs.copyFileSync(AUTH, backup);
  const tmp = AUTH + '.notchd-tmp';
  fs.writeFileSync(tmp, JSON.stringify(root, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, AUTH);
}

async function renew(root) {
  const refresh = root.tokens.refresh_token;
  if (!refresh) return { error: 'login vencido: rode codex login' };
  let res;
  try {
    res = await fetch(TOKEN_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ client_id: CLIENT_ID, grant_type: 'refresh_token', refresh_token: refresh, scope: 'openid profile email' }),
      signal: AbortSignal.timeout(20000),
    });
  } catch {
    return { error: 'sem conexão para renovar' };
  }
  const json = res.ok ? await res.json().catch(() => null) : null;
  if (!json?.access_token) return { error: `renovação recusada (${res.status}): rode codex login` };
  // Relê antes de gravar: o Codex pode ter renovado nesse meio-tempo.
  const fresh = readAuth() || root;
  fresh.tokens = {
    ...fresh.tokens,
    access_token: json.access_token,
    ...(json.id_token ? { id_token: json.id_token } : {}),
    // O código de renovação antigo deixa de valer: o novo precisa ser guardado.
    refresh_token: json.refresh_token || refresh,
  };
  fresh.last_refresh = new Date().toISOString();
  try { writeAuth(fresh); } catch { /* usa o token mesmo sem salvar */ }
  return { token: json.access_token, account: fresh.tokens.account_id };
}

async function token() {
  const root = readAuth();
  if (!root) return { error: 'Codex não encontrado' };
  if (expiresAt(root.tokens.access_token) - Date.now() > RENEW_MARGIN_MS) {
    return { token: root.tokens.access_token, account: root.tokens.account_id };
  }
  return renew(root);
}

function windowOf(w) {
  if (!w || typeof w.used_percent !== 'number') return null;
  const reset = w.reset_at ? w.reset_at * 1000 : w.reset_after_seconds != null ? Date.now() + w.reset_after_seconds * 1000 : null;
  return { percent: w.used_percent, resetsAt: reset ? new Date(reset).toISOString() : null, label: windowLabel(w.limit_window_seconds) };
}

// Nome da janela pela duração: 5 h, dia, semana, mês…
function windowLabel(seconds) {
  if (!seconds) return null;
  const h = seconds / 3600;
  if (h <= 6) return `${Math.round(h)} h`;
  if (h <= 30) return 'Dia';
  if (h <= 24 * 8) return 'Semana';
  return 'Mês';
}

async function usage() {
  const t = await token();
  if (t.error) return { error: t.error };
  try {
    const res = await fetch(USAGE_URL, {
      headers: {
        Authorization: `Bearer ${t.token}`,
        ...(t.account ? { 'ChatGPT-Account-Id': t.account } : {}),
        Accept: 'application/json',
        'User-Agent': 'notchd-win/0.1',
      },
      signal: AbortSignal.timeout(15000),
    });
    if (res.status === 401 || res.status === 403) return { error: `recusado (${res.status})` };
    if (!res.ok) return { error: `erro ${res.status}` };
    const body = await res.json();
    const rl = body.rate_limit || {};
    const session = windowOf(rl.primary_window), week = windowOf(rl.secondary_window);
    if (!session && !week) return { error: 'sem limites no plano' };
    return { session, week, plan: body.plan_type || null };
  } catch {
    return { error: 'sem conexão' };
  }
}

module.exports = { usage };
