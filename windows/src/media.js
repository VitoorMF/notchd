// "Tocando agora": um PowerShell fica lendo a central de mídia do Windows (media.ps1)
// e entrega música, artista, posição, duração e capa do Spotify. Os controles usam teclas de mídia.
const { spawn, execFile } = require('child_process');
const path = require('path');
const readline = require('readline');

const RESTART_MS = 5000;
let state = { running: false };
let art = null;
let artKey = '';

function startReader() {
  const child = spawn('powershell.exe',
    ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'media.ps1')],
    { windowsHide: true });
  readline.createInterface({ input: child.stdout }).on('line', (line) => {
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    const key = `${msg.title}|${msg.artist}`;
    if (msg.art) { art = msg.art; artKey = key; }
    else if (key !== artKey) art = null; // música nova sem capa (ainda)
    state = { ...msg, art: undefined, at: Date.now() };
  });
  child.on('exit', () => { state = { running: false }; setTimeout(startReader, RESTART_MS); });
  return child;
}

let reader = null;
function nowPlaying() {
  if (!reader) reader = startReader();
  return { ...state, art };
}

const KEYS = { playpause: 0xB3, next: 0xB0, prev: 0xB1 };

function sendKey(key) {
  const vk = KEYS[key];
  if (!vk) return;
  execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command',
    `Add-Type -Name K -Namespace W -MemberDefinition '[DllImport("user32.dll")] public static extern void keybd_event(byte b, byte s, uint f, System.UIntPtr e);'; [W.K]::keybd_event(${vk},0,1,[UIntPtr]::Zero); [W.K]::keybd_event(${vk},0,3,[UIntPtr]::Zero)`],
    { windowsHide: true, timeout: 5000 }, () => {});
}

const LAUNCH_TIMEOUT_MS = 20000;
const LAUNCH_CHECK_MS = 500;
const LAUNCH_SETTLE_MS = 1500;
let launching = false;

const SPOTIFY_ALIAS = path.join(process.env.LOCALAPPDATA || '', 'Microsoft', 'WindowsApps', 'Spotify.exe');

// Minimiza a janela do Spotify, caso ele tenha aberto na frente mesmo com --minimized.
function minimizeSpotify() {
  execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command',
    `Add-Type -Name S -Namespace W -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int c);'; Get-Process Spotify -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { [W.S]::ShowWindow($_.MainWindowHandle, 6) | Out-Null }`],
    { windowsHide: true, timeout: 5000 }, () => {});
}

// Spotify fechado: abre minimizado e dá play quando ele aparecer na central de mídia.
function launchAndPlay(openExternal) {
  if (launching) return;
  launching = true;
  try {
    spawn(SPOTIFY_ALIAS, ['--minimized'], { detached: true, stdio: 'ignore', windowsHide: true }).on('error', () => openExternal('spotify:')).unref();
  } catch {
    openExternal('spotify:');
  }
  const started = Date.now();
  const timer = setInterval(() => {
    if (state.running) {
      clearInterval(timer);
      minimizeSpotify();
      // Espera o app terminar de carregar; se ele já começou a tocar sozinho, não pausa.
      setTimeout(() => { if (!state.playing) sendKey('playpause'); minimizeSpotify(); launching = false; }, LAUNCH_SETTLE_MS);
    } else if (Date.now() - started > LAUNCH_TIMEOUT_MS) {
      clearInterval(timer);
      launching = false;
    }
  }, LAUNCH_CHECK_MS);
}

function press(key, openExternal) {
  if (key === 'playpause' && !state.running) launchAndPlay(openExternal);
  else sendKey(key);
}

function stop() {
  if (reader) { reader.removeAllListeners('exit'); reader.kill(); reader = null; }
}

module.exports = { nowPlaying, press, stop };
