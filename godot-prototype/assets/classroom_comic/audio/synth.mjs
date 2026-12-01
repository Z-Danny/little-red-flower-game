import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';

if (!process.argv[2]) throw new Error('Usage: node synth.mjs <output-dir>');
const folder = path.resolve(process.argv[2]);
fs.mkdirSync(folder, {recursive: true});
const rate = 32000;
const tau = 2 * Math.PI;
const midi = key => 440 * 2 ** ((key - 69) / 12);
const smooth = x => { const y = Math.min(1, Math.max(0, x)); return y * y * (3 - 2 * y); };
function sound(duration) {
  const frames = Math.round(rate * duration);
  return [new Float64Array(frames), new Float64Array(frames)];
}
function place(track, start, length, amount, pan, sample) {
  const frames = track[0].length;
  const offset = Math.round(start * rate);
  const left = Math.sqrt(0.5 * (1 - pan)) * amount;
  const right = Math.sqrt(0.5 * (1 + pan)) * amount;
  for (let i = 0; i < Math.round(length * rate); i++) {
    const j = (offset + i) % frames;
    const t = i / rate;
    const value = sample(t, i) * smooth((length - t) / 0.071);
    track[0][j] += value * left;
    track[1][j] += value * right;
  }
}
function keys(track, start, key, amount, pan = 0, length = 1.9) {
  const f = midi(key);
  place(track, start, length, amount, pan, t => {
    const phase = tau * f * t;
    const fundamental = Math.sin(phase) * Math.exp(-t * 2.65);
    const overtones = 0.25 * Math.sin(phase * 2.001) * Math.exp(-t * 5.5) +
      0.092 * Math.sin(phase * 3.007) * Math.exp(-t * 7.4) +
      0.032 * Math.sin(phase * 4.016) * Math.exp(-t * 10);
    return (fundamental + overtones) * smooth(t / 0.016);
  });
}
function bell(track, start, key, amount, pan = 0, length = 0.86) {
  const f = midi(key);
  place(track, start, length, amount, pan, t => {
    const phase = tau * f * t;
    return (Math.sin(phase) * Math.exp(-t * 4.4)
      + 0.22 * Math.sin(phase * 2.01) * Math.exp(-t * 11)
      + 0.055 * Math.sin(phase * 3.98) * Math.exp(-t * 16)) * smooth(t / 0.01);
  });
}
function hum(track, start, key, amount, pan, phaseOffset) {
  const length = 4.94;
  const base = midi(key);
  place(track, start, length, amount, pan, t => {
    const envelope = smooth(t / 0.76) * smooth((length - t) / 1.19);
    const a = tau * base * t + phaseOffset + 0.16 * Math.sin(tau * 0.79 * t + phaseOffset);
    const b = tau * base * 1.0024 * t + phaseOffset * 0.63 + 0.10 * Math.sin(tau * 0.59 * t);
    return envelope * (0.51 * Math.sin(a) + 0.31 * Math.sin(b) +
      0.26 * Math.sin(2 * a) + 0.18 * Math.sin(3 * b) +
      0.075 * Math.sin(4 * a) + 0.045 * Math.sin(5 * b) +
      0.018 * Math.sin(7 * a));
  });
}
function wood(track, start, key, amount, pan) {
  const f = midi(key);
  place(track, start, 0.21, amount, pan, t => {
    const p = tau * f * t;
    return smooth(t / 0.005) * (Math.sin(p) * Math.exp(-22*t) +
      0.36 * Math.sin(p*2.72) * Math.exp(-43*t) + 0.1 * Math.sin(p*5.8) * Math.exp(-125*t));
  });
}
function closeCue(track) {
  const n = track[0].length;
  for (let i = 0; i < n; i++) for (const channel of track) {
    channel[i] *= smooth(i / (rate * 0.008)) * smooth((n - i - 1) / (rate * 0.020));
  }
}
function write(name, track) {
  const n = track[0].length;
  const data = Buffer.alloc(44 + n * 4);
  let peak = 0, squares = 0;
  data.write('RIFF', 0);
  data.writeUInt32LE(data.length - 8, 4);
  data.write('WAVEfmt ', 8);
  data.writeUInt32LE(16, 16);
  data.writeUInt16LE(1, 20);
  data.writeUInt16LE(2, 22);
  data.writeUInt32LE(rate, 24);
  data.writeUInt32LE(rate * 4, 28);
  data.writeUInt16LE(4, 32);
  data.writeUInt16LE(16, 34);
  data.write('data', 36);
  data.writeUInt32LE(n * 4, 40);
  for (let i = 0; i < n; i++) for (let ch = 0; ch < 2; ch++) {
    const x = track[ch][i];
    peak = Math.max(peak, Math.abs(x));
    squares += x * x;
    data.writeInt16LE(Math.round(x * 32767), 44 + (2 * i + ch) * 2);
  }
  const staging = fs.mkdtempSync(path.join(os.tmpdir(), 'classroom-comic-wave-'));
  const src = path.join(staging, name + '.wav');
  const dest = path.join(folder, name + '.ogg');
  try {
    fs.writeFileSync(src, data);
    execFileSync('ffmpeg', ['-y','-v','error','-i',src,'-c:a','vorbis','-strict','-2','-q:a','3',dest]);
  } finally {
    fs.unlinkSync(src);
    fs.rmdirSync(staging);
  }
  return {name, samples: n, seconds: n / rate, source_peak: peak, source_rms: Math.sqrt(squares/(2*n)), source_boundary: track.map(ch => Number((ch[0] - ch[n - 1]).toFixed(7)))};
}
// Six four-second harmonies with overlapping circular releases. The last
// chord and note tails carry through the loop boundary instead of fading to zero.
const melody = sound(24);
const harmonies = [
  [48, [55, 59, 62, 64], [[0.52, 64],[1.42, 67],[2.63, 62],[3.35, 64]]],
  [45, [55, 59, 60, 64], [[0.65, 64],[1.48, 60],[2.75, 67]]],
  [41, [53, 57, 60, 64], [[0.53, 65],[1.53, 64],[2.51, 60],[3.32, 57]]],
  [38, [53, 57, 60, 64], [[0.55, 57],[1.45, 60],[2.75, 64]]],
  [43, [53, 57, 62, 67], [[0.52, 62],[1.52, 67],[2.76, 69]]],
  [43, [53, 55, 62, 67], [[0.73, 67],[1.63, 62],[2.57, 59],[3.44, 62]]],
];
for (const [i, [bass, chords, topline]] of harmonies.entries()) {
  const start = 4 * i;
  for (const [j, note] of chords.entries()) {
    hum(melody, start - 0.10 + (i === 0 ? 24 : 0), note, 0.011 * (1 - j * 0.11), [0.12,-0.52,0.49,-0.17][j], 1.9 * j + 0.37 * i);
  }
  keys(melody, start + 0.08, bass, 0.030, -0.18, 2.5);
  keys(melody, start + 1.91, chords[0], 0.013, 0.29, 1.6);
  for (const [j,[time,note]] of topline.entries()) {
    keys(melody,start + time,note,[.061,.045,.049,.034][j],[-.25,.05,.25,-.07][j],1.9);
    if (j === 1 && i % 2 === 0) bell(melody,start+time+0.013,note+12,.009,.38,1.24);
  }
}
const page = sound(0.38);
let noiseState = 0x4ae1281, slow = 0, fast = 0;
place(page, 0, 0.38, .29, -0.16, (t) => {
  noiseState = (Math.imul(1664525, noiseState) + 1013904223) >>> 0;
  const next = (noiseState / 4294967296) * 2 - 1;
  fast += .24*(next-fast);
  slow += .035*(next-slow);
  const mid = fast - slow;
  const wave = Math.exp(-(((t - .082) / .04) ** 2)) + .76 * Math.exp(-(((t - .19) / .063) ** 2));
  return wave * mid * (.71 + .25 * Math.sin(t*105));
});
wood(page,.226,51,.017,.19);
const valid = sound(.66);
bell(valid,0,73,.206,-.15,.56);
bell(valid,.102,76,.157,.14,.55);
const invalid = sound(.41);
wood(invalid,.008,54,.243,-.13);
wood(invalid,.142,49,.258,.13);
const ending = sound(1.38);
for(const [i,key] of [60,64,67,74].entries()) keys(ending,i*.076,key,.139-i*.015,i*.18-.24,1.1);
bell(ending,.31,79,.059,.27,.92);
for(const cue of [page,valid,invalid,ending]) closeCue(cue);
const report = [write('music',melody),write('page',page),write('correct',valid),write('wrong',invalid),write('nod',ending)];
console.log(JSON.stringify(report,null,2));
