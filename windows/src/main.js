const { app, BrowserWindow, ipcMain, screen, Tray, Menu, nativeImage, Notification, shell } = require('electron');
const path = require('path');
const store = require('./store');
const claude = require('./claude');
const codex = require('./codex');
const gemini = require('./gemini');
const media = require('./media');
const volume = require('./volume');

// Tamanho da área da ilha (a parte transparente deixa os cliques passarem).
const ISLAND_W = 1040;
const ISLAND_H = 300;

let island = null;
let editor = null;
let tray = null;

function createIsland() {
  const { bounds } = screen.getPrimaryDisplay();
  island = new BrowserWindow({
    width: ISLAND_W,
    height: ISLAND_H,
    x: Math.round(bounds.x + (bounds.width - ISLAND_W) / 2),
    y: bounds.y,
    frame: false,
    transparent: true,
    resizable: false,
    movable: false,
    skipTaskbar: true,
    alwaysOnTop: true,
    hasShadow: false,
    focusable: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js') },
  });
  island.setAlwaysOnTop(true, 'screen-saver');
  island.setVisibleOnAllWorkspaces(true);
  island.setIgnoreMouseEvents(true, { forward: true });
  island.loadFile(path.join(__dirname, 'island.html'));
}

function openEditor() {
  if (editor && !editor.isDestroyed()) { editor.show(); editor.focus(); return; }
  editor = new BrowserWindow({
    width: 1060,
    height: 840,
    minWidth: 900,
    minHeight: 640,
    title: 'notchd — editor',
    backgroundColor: '#0b0c0e',
    // Sem a barra cinza do Windows: o topo do editor faz o papel dela, com os botões nativos por cima.
    titleBarStyle: 'hidden',
    titleBarOverlay: { color: '#0b0c0e', symbolColor: '#8b8f96', height: 48 },
    autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js') },
  });
  editor.loadFile(path.join(__dirname, 'editor.html'));
}

function trayIcon() {
  // Pílula preta 16x16 desenhada em SVG (sem arquivo de ícone).
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect x="1" y="5" width="14" height="6" rx="3" fill="#7fe3d6"/></svg>`;
  return nativeImage.createFromDataURL('data:image/svg+xml;base64,' + Buffer.from(svg).toString('base64'));
}

function createTray() {
  tray = new Tray(trayIcon());
  tray.setToolTip('notchd');
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: 'Editar widgets…', click: openEditor },
    { label: 'Iniciar com o Windows', type: 'checkbox', checked: app.getLoginItemSettings().openAtLogin,
      click: (item) => app.setLoginItemSettings({ openAtLogin: item.checked }) },
    { type: 'separator' },
    { label: 'Sair', click: () => app.quit() },
  ]));
  tray.on('click', openEditor);
}

function broadcast(channel, payload) {
  for (const win of BrowserWindow.getAllWindows()) {
    if (!win.isDestroyed()) win.webContents.send(channel, payload);
  }
}

// ---- IPC ----
ipcMain.handle('data:load', () => store.load());
ipcMain.handle('data:save', (_e, data) => {
  const saved = store.save(data);
  broadcast('data:changed', saved);
  return saved;
});
ipcMain.on('island:mouse', (_e, inside) => {
  if (island && !island.isDestroyed()) island.setIgnoreMouseEvents(!inside, { forward: true });
});
ipcMain.on('editor:open', openEditor);
ipcMain.handle('claude:usage', async () => {
  // As três IAs em paralelo; uma falha não derruba as outras.
  const [c, x, g] = await Promise.all([claude.usage(), codex.usage(), gemini.usage()].map((p) => p.catch(() => ({ error: 'falhou' }))));
  return { claude: c, codex: x, gemini: g };
});
ipcMain.handle('media:now', () => media.nowPlaying());
ipcMain.on('media:key', (_e, key) => media.press(key, (url) => shell.openExternal(url)));
ipcMain.handle('volume:get', () => volume.get());
ipcMain.handle('volume:set', (_e, v) => volume.set(v));
ipcMain.handle('volume:mute', () => volume.toggleMute());
ipcMain.on('notify', (_e, { title, body }) => {
  if (Notification.isSupported()) new Notification({ title, body, silent: false }).show();
});

app.whenReady().then(() => {
  createIsland();
  createTray();
  claude.watch((activity) => broadcast('claude:activity', activity), (finished) => {
    broadcast('claude:finished', finished);
    if (Notification.isSupported()) {
      new Notification({ title: 'Claude terminou', body: finished.project || finished.title || 'Sessão concluída' }).show();
    }
  });
  screen.on('display-metrics-changed', () => {
    const { bounds } = screen.getPrimaryDisplay();
    island?.setPosition(Math.round(bounds.x + (bounds.width - ISLAND_W) / 2), bounds.y);
  });
});

app.on('window-all-closed', (e) => e.preventDefault());
app.on('will-quit', () => { media.stop(); volume.stop(); });
if (!app.requestSingleInstanceLock()) app.quit();
else app.on('second-instance', openEditor);
