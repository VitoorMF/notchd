const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('notchd', {
  load: () => ipcRenderer.invoke('data:load'),
  save: (data) => ipcRenderer.invoke('data:save', data),
  onData: (fn) => ipcRenderer.on('data:changed', (_e, d) => fn(d)),
  setMouseInside: (inside) => ipcRenderer.send('island:mouse', inside),
  openEditor: () => ipcRenderer.send('editor:open'),
  claudeUsage: () => ipcRenderer.invoke('claude:usage'),
  onClaudeActivity: (fn) => ipcRenderer.on('claude:activity', (_e, a) => fn(a)),
  onClaudeFinished: (fn) => ipcRenderer.on('claude:finished', (_e, f) => fn(f)),
  nowPlaying: () => ipcRenderer.invoke('media:now'),
  mediaKey: (key) => ipcRenderer.send('media:key', key),
  volumeGet: () => ipcRenderer.invoke('volume:get'),
  volumeSet: (v) => ipcRenderer.invoke('volume:set', v),
  volumeMute: () => ipcRenderer.invoke('volume:mute'),
  notify: (title, body) => ipcRenderer.send('notify', { title, body }),
});
