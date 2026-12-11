// Soft synthesized train ambience: low rumble, wheel clacks, tunnel boom.
// Starts muted; browsers need a user gesture. Toggle with M.
export class TrainAudio {
  constructor() { this.on = false; this.ctx = null; }

  init() {
    const ac = (this.ctx = new AudioContext());
    this.master = ac.createGain();
    this.master.gain.value = 0;
    this.master.connect(ac.destination);
    // brown noise rumble
    const len = ac.sampleRate * 4;
    const buf = ac.createBuffer(1, len, ac.sampleRate);
    const d = buf.getChannelData(0);
    let last = 0;
    for (let i = 0; i < len; i++) {
      last = (last + 0.02 * (Math.random() * 2 - 1)) / 1.02;
      d[i] = last * 3.5;
    }
    this.noiseBuf = buf;
    const src = ac.createBufferSource();
    src.buffer = buf;
    src.loop = true;
    this.lp = ac.createBiquadFilter();
    this.lp.type = 'lowpass';
    this.lp.frequency.value = 260;
    this.rumble = ac.createGain();
    this.rumble.gain.value = 0;
    src.connect(this.lp).connect(this.rumble).connect(this.master);
    src.start();
  }

  toggle() {
    if (!this.ctx) this.init();
    this.on = !this.on;
    this.ctx.resume();
    this.master.gain.setTargetAtTime(this.on ? 0.55 : 0, this.ctx.currentTime, 0.4);
  }

  update(speed, tunnel) {
    if (!this.ctx || !this.on) return;
    const t = this.ctx.currentTime;
    this.rumble.gain.setTargetAtTime(0.25 * Math.min(1.5, speed) * (1 + tunnel * 1.4), t, 0.3);
    this.lp.frequency.setTargetAtTime(180 + 160 * speed + tunnel * 220, t, 0.3);
  }

  clack(speed) {
    if (!this.ctx || !this.on) return;
    const ac = this.ctx;
    const t = ac.currentTime;
    for (let k = 0; k < 2; k++) {
      const src = ac.createBufferSource();
      src.buffer = this.noiseBuf;
      const bp = ac.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.value = 520 + Math.random() * 120;
      bp.Q.value = 2.5;
      const g = ac.createGain();
      const at = t + k * 0.07;
      const v = 0.5 * Math.min(1.2, speed);
      g.gain.setValueAtTime(0, at);
      g.gain.linearRampToValueAtTime(v, at + 0.004);
      g.gain.exponentialRampToValueAtTime(0.001, at + 0.12);
      src.connect(bp).connect(g).connect(this.master);
      src.start(at, Math.random() * 3, 0.15);
    }
  }
}
