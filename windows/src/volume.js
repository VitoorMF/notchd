// Volume geral do Windows por um PowerShell que fica aberto (volume.ps1) e responde comandos.
const { spawn } = require('child_process');
const path = require('path');
const readline = require('readline');

const RESTART_MS = 3000;
let child = null;
let current = { v: 0, m: false };
const waiting = []; // resolvers na ordem dos comandos enviados

function start() {
  child = spawn('powershell.exe',
    ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'volume.ps1')],
    { windowsHide: true });
  readline.createInterface({ input: child.stdout }).on('line', (line) => {
    try {
      const msg = JSON.parse(line);
      if (!msg.error) current = { v: msg.v, m: msg.m };
    } catch {}
    waiting.shift()?.(current);
  });
  child.on('exit', () => {
    child = null;
    while (waiting.length) waiting.shift()(current);
    setTimeout(() => { if (!child) start(); }, RESTART_MS);
  });
}

function send(cmd) {
  if (!child) start();
  return new Promise((resolve) => {
    waiting.push(resolve);
    child.stdin.write(cmd + '\n');
  });
}

const get = () => send('get');
const set = (v) => send(`set ${Math.max(0, Math.min(1, Number(v) || 0)).toFixed(3)}`);
const toggleMute = () => send('mute');
const stop = () => { if (child) { child.removeAllListeners('exit'); child.kill(); child = null; } };

module.exports = { get, set, toggleMute, stop };
