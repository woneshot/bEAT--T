import fs from "node:fs";
import path from "node:path";

// Deterministic, dependency-free WAV fixtures for AudioAnalyzer and BeatmapGenerator tests.
// They deliberately contrast calm/sparse, regular medium, and fast/dense music.

const sampleRate = 22050;
const durationSeconds = 16;
const sampleCount = sampleRate * durationSeconds;

function makeTrack() {
  return new Float32Array(sampleCount);
}

function addWave(buffer, startSeconds, lengthSeconds, renderSample) {
  const start = Math.floor(startSeconds * sampleRate);
  const length = Math.floor(lengthSeconds * sampleRate);
  for (let i = 0; i < length && start + i < sampleCount; i++) {
    buffer[start + i] += renderSample(i / sampleRate, i);
  }
}

function addPluck(buffer, start, frequency, amplitude, decay = 0.42, attack = 0.012) {
  addWave(buffer, start, decay * 5, (t) => {
    const env = Math.min(1, t / attack) * Math.exp(-t / decay);
    const tone =
      Math.sin(2 * Math.PI * frequency * t) +
      0.32 * Math.sin(2 * Math.PI * frequency * 2 * t) +
      0.12 * Math.sin(2 * Math.PI * frequency * 3 * t);
    return tone * env * amplitude;
  });
}

function addKick(buffer, start, amplitude, accent = false) {
  let phase = 0;
  addWave(buffer, start, 0.34, (t) => {
    const frequency = 46 + 125 * Math.exp(-t * 24);
    phase += (2 * Math.PI * frequency) / sampleRate;
    const env = Math.exp(-t / (accent ? 0.115 : 0.085));
    const body = Math.sin(phase) * env * amplitude;
    const click = t < 0.012 ? Math.sin(2 * Math.PI * 1450 * t) * (1 - t / 0.012) * 0.18 * amplitude : 0;
    return body + click;
  });
}

function addSnare(buffer, start, amplitude) {
  addWave(buffer, start, 0.22, (t, i) => {
    const env = Math.exp(-t / 0.065);
    const noise = Math.sin((i + 17) * 12.9898 + Math.sin(i * 0.137)) * 43758.5453;
    const white = (noise - Math.floor(noise)) * 2 - 1;
    const tone = Math.sin(2 * Math.PI * 185 * t);
    return (white * 0.72 + tone * 0.28) * env * amplitude;
  });
}

function addHat(buffer, start, amplitude) {
  addWave(buffer, start, 0.075, (t, i) => {
    const fakeNoise = Math.sin((i + 5) * 78.233) * 12345.6789;
    const white = (fakeNoise - Math.floor(fakeNoise)) * 2 - 1;
    return (white * 0.68 + Math.sin(2 * Math.PI * 3100 * t) * 0.32) * Math.exp(-t / 0.022) * amplitude;
  });
}

function writeWav(filename, samples) {
  const pcm = Buffer.alloc(sampleCount * 2);
  let peak = 0;
  for (let i = 0; i < sampleCount; i++) peak = Math.max(peak, Math.abs(samples[i]));
  const gain = peak > 0.94 ? 0.94 / peak : 1;
  for (let i = 0; i < sampleCount; i++) {
    const value = Math.tanh(samples[i] * gain * 1.05);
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
  const output = path.resolve("assets/audio/fixtures", filename);
  fs.mkdirSync(path.dirname(output), { recursive: true });
  fs.writeFileSync(output, Buffer.concat([header, pcm]));
  console.log(`Generated ${output}`);
}

function buildCalm() {
  const track = makeTrack();
  const beat = 60 / 80;
  const offset = 0.4;
  // Soft warm pad with slow attacks, then sparse plucked chimes every two beats.
  for (let bar = 0; bar < 5; bar++) {
    const start = offset + bar * beat * 3;
    addWave(track, start, 0.25, () => 0); // keep deterministic structure explicit
    addPluck(track, start, 220, 0.11, 0.95, 0.11);
    addPluck(track, start, 329.63, 0.07, 1.1, 0.16);
  }
  for (let k = 0; k < 11; k++) {
    const t = offset + k * beat * 2;
    addPluck(track, t, k % 2 === 0 ? 392 : 440, 0.2, 0.62, 0.028);
  }
  return track;
}

function buildRegular() {
  const track = makeTrack();
  const beat = 60 / 120;
  const offset = 0.25;
  for (let k = 0; k < 31; k++) {
    const t = offset + k * beat;
    const accent = k % 4 === 0;
    addKick(track, t, accent ? 0.72 : 0.46, accent);
    addPluck(track, t, accent ? 220 : 196, accent ? 0.19 : 0.1, 0.23, 0.008);
    if (k % 4 === 2) addSnare(track, t, 0.21);
  }
  return track;
}

function buildDense() {
  const track = makeTrack();
  const beat = 60 / 170;
  const offset = 0.2;
  for (let bar = 0; bar < 11; bar++) {
    for (let step = 0; step < 4; step++) {
      const k = bar * 4 + step;
      const t = offset + k * beat;
      if (t >= durationSeconds - 0.12) break;
      const accent = step === 0;
      addKick(track, t, accent ? 0.78 : 0.52, accent);
      addSnare(track, t, step % 2 === 1 ? 0.32 : 0.18);
      const offbeat = t + beat * 0.5;
      if (offbeat < durationSeconds - 0.1) addHat(track, offbeat, 0.3);
      if (step === 2 && bar % 2 === 0) {
        const ghostA = t + beat * 0.75;
        const ghostB = t + beat * 0.25;
        if (ghostA < durationSeconds - 0.1) addHat(track, ghostA, 0.26);
        if (ghostB < durationSeconds - 0.1) addHat(track, ghostB, 0.18);
      }
    }
  }
  return track;
}

writeWav("calm_sparse.wav", buildCalm());
writeWav("beat_regular.wav", buildRegular());
writeWav("beat_dense.wav", buildDense());
