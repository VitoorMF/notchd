// Persistência em %APPDATA%/notchd-win/dados.json — mesmo formato do AppData do notchd.
const { app } = require('electron');
const fs = require('fs');
const path = require('path');
const { randomUUID } = require('crypto');

const file = () => path.join(app.getPath('userData'), 'dados.json');

function dayKey(d) {
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}
function inDays(n) {
  const d = new Date();
  d.setDate(d.getDate() + n);
  return dayKey(d);
}
const block = (time, title, duration) => ({ time, title, key: randomUUID(), duration });

function defaults() {
  const exercicio = { id: 'exercicio', name: 'Exercício', icon: 'run' };
  const estudo = { id: 'estudo', name: 'Estudar para a prova', nameAfterExam: 'Projeto pessoal', icon: 'book' };
  const leitura = { id: 'leitura', name: 'Leitura', icon: 'book-open' };
  const agua = { id: 'agua', name: 'Beber água', icon: 'drop' };
  const dormir = { id: 'dormir', name: 'Dormir no horário', icon: 'moon' };
  return {
    vacationStart: inDays(0),
    vacationEnd: inDays(60),
    examDate: inDays(30),
    examLabel: 'Prova',
    periodLabel: 'Férias',
    weekdayHabits: [exercicio, estudo, leitura, agua, dormir],
    weekendHabits: [exercicio, leitura, dormir],
    weekdaySchedule: [
      block('08:00', 'Acordar', 30), block('08:30', 'Exercício', 90), block('10:00', 'Estudo', 150),
      block('12:30', 'Almoço', 90), block('14:00', 'Projeto', 180), block('17:00', 'Leitura', 120),
      block('19:00', 'Livre', 180),
    ],
    weekendSchedule: [block('09:00', 'Exercício', 120), block('11:00', 'Revisão leve', 120), block('13:00', 'Livre', 360)],
    completions: {},
    notified: {},
    water: {},
    widgets: [
      { id: randomUUID(), kind: 'habits' },
      { id: randomUUID(), kind: 'agenda' },
      { id: randomUUID(), kind: 'pomodoro' },
      { id: randomUUID(), kind: 'spotify' },
    ],
  };
}

function load() {
  try {
    const raw = fs.readFileSync(file(), 'utf8');
    return { ...defaults(), ...JSON.parse(raw) };
  } catch {
    const data = defaults();
    save(data);
    return data;
  }
}

function save(data) {
  fs.mkdirSync(path.dirname(file()), { recursive: true });
  const tmp = file() + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2));
  fs.renameSync(tmp, file()); // escrita atômica
  return data;
}

module.exports = { load, save };
