import fs from "node:fs";
import path from "node:path";

// Deterministic 16-second 120 BPM metronome used until the licensed track is supplied.
const sampleRate = 22050;
const durationSeconds = 16;
const sampleCount = sampleRate * durationSeconds;
const samples = new Float32Array(sampleCount);

function addTone(startSeconds, lengthSeconds, frequency, volume, decay) {
  const start = Math.floor(startSeconds * sampleRate);
  const length = Math.floor(lengthSeconds * sampleRate);
  for (let i = 0; i < length && start + i < sampleCount; i++) {
    const t = i / sampleRate;
    const envelope = Math.exp(-t / decay);
    const attack = Math.min(1, t / 0.004);
    samples[start + i] += Math.sin(2 * Math.PI * frequency * t) * envelope * attack * volume;
  }
}

for (let beat = 0; beat < durationSeconds * 2; beat++) {
  const start = beat * 0.5;
  const accent = beat % 4 === 0;
  addTone(start, 0.09, accent ? 1320 : 880, accent ? 0.55 : 0.38, 0.022);
  addTone(start, 0.42, accent ? 110 : 82.5, 0.17, 0.13);
  addTone(start, 0.30, accent ? 220 : 165, 0.08, 0.10);
}

const pcm = Buffer.alloc(sampleCount * 2);
for (let i = 0; i < sampleCount; i++) {
  const value = Math.tanh(samples[i] * 1.15);
  pcm.writeInt16LE(Math.round(Math.max(-1, Math.min(1, value)) * 32767), i * 2);
}

const header = Buffer.alloc(44);
header.write("RIFF", 0);
header.writeUInt32LE(36 + pcm.length, 4);
header.write("WAVE", 8);
header.write("fmt ", 12);
header.writeUInt32LE(16, 16);
header.writeUInt16LE(1, 20);
header.writeUInt16LE(1, 22);
header.writeUInt32LE(sampleRate, 24);
header.writeUInt32LE(sampleRate * 2, 28);
header.writeUInt16LE(2, 32);
header.writeUInt16LE(16, 34);
header.write("data", 36);
header.writeUInt32LE(pcm.length, 40);

const output = path.resolve("assets/audio/placeholder/click_120bpm.wav");
fs.mkdirSync(path.dirname(output), { recursive: true });
fs.writeFileSync(output, Buffer.concat([header, pcm]));
console.log(`Generated ${output} (${durationSeconds}s, ${sampleRate} Hz mono)`);
