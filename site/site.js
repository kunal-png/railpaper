// Railpaper website. The window at the top is the real engine (ride.html runs
// src/main.js), steered through its own window.train API.
document.documentElement.classList.add('js');
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const phone = matchMedia('(max-width: 640px) and (pointer: coarse)');

// Names of the worlds in the current art release (src/worlds.js has the rest).
const NAMES = { 'amber-dunes': 'Amber Dunes', 'alpine-meadows': 'Alpine Meadows', 'moonlit-pines': 'Moonlit Pines', 'spirit-meadow': 'Spirit Meadow', 'drowned-city': 'Drowned City', 'lunar-line': 'Lunar Line' };

// Art: the current signed release on the same host (scripts/build-site.sh marks
// the page with it), or the repo's own assets under scripts/serve-site.py.
const local = !!document.querySelector('meta[name="railpaper-server"]') || /^(localhost|127\.0\.0\.1)$/.test(location.hostname);
const ART = document.querySelector('meta[name="railpaper-art"]')?.content || '/art';

// ------------------------------------------------------------ the ride
const stage = $('#stage');
const poster = $('#poster');
const slot = $('#ride-slot');
const nowName = $('#now-name');
let frame = null; // the iframe
let win = null; // its window, once the engine is running
const want = { pace: 1, paused: false, cold: false, carriage: true, locked: false };

const hour = new Date().getHours();
const firstWorld = hour >= 20 || hour < 6 ? 'moonlit-pines' : ['amber-dunes', 'alpine-meadows', 'spirit-meadow'][Math.floor(Math.random() * 3)];
poster.src = `media/seat-${firstWorld}.webp`;
poster.alt = `A train carriage window looking out on ${NAMES[firstWorld]}`;
nowName.textContent = NAMES[firstWorld];

function boot() {
  if (frame) return;
  $('#start-ride').hidden = true;
  stage.classList.remove('mobile-film');
  $('#film').pause();
  nowName.textContent = 'Boarding…';
  frame = document.createElement('iframe');
  frame.title = 'Railpaper, running live';
  frame.src = `ride.html?world=${firstWorld}&assets=${encodeURIComponent(ART)}`;
  frame.setAttribute('tabindex', '-1');
  slot.append(frame);
  const wait = setInterval(() => {
    const w = frame.contentWindow;
    if (w?.__train?.A && w.__train.S.time > 0.5) {
      clearInterval(wait);
      win = w;
      frame.classList.add('live');
      sound.hidden = false;
      stage.classList.add('running');
      apply();
      tick();
    }
  }, 200);
}
const T = () => win?.__train;
const train = () => win?.train;

// push the visitor's settings into the engine
function apply() {
  const t = train();
  if (!t) return;
  t.pace(want.pace);
  t.pause(want.paused);
  t.cold(want.cold);
  t.carriage(want.carriage);
  want.locked ? t.lock() : t.unlock();
}

// the name of the world outside, kept up to date
let lastName = '';
function tick() {
  const t = T();
  if (t) {
    const S = t.S, A = t.A;
    let name = A.worlds[S.world]?.spec.name || '';
    if (S.follow) name = 'In a tunnel';
    else if (S.spans.some((s) => s.kind === 'tunnel' && s.covered)) name = 'In a tunnel';
    else if (S.spans.some((s) => s.kind === 'station' && s.covered)) name = 'Passing a station';
    else if (S.spans.some((s) => s.kind === 'bridge' && s.covered)) name = 'On the bridge';
    if (name !== lastName) { nowName.textContent = name; lastName = name; }
  }
  setTimeout(tick, 400);
}

function journey(kind) {
  if (!win) { boot(); return; }
  train().next(kind || undefined);
}

// ------------------------------------------------------------ controls
const menu = $('#ride-menu');
const menuButton = $('#menu-button');
let menuY = 0;
addEventListener('scroll', () => { if (!menu.hidden && Math.abs(scrollY - menuY) > 240) setMenu(false); }, { passive: true });
function setMenu(open) {
  menuY = scrollY;
  menu.hidden = !open;
  menuButton.setAttribute('aria-expanded', open);
  if (open) { boot(); syncMenu(); }
}
menuButton.addEventListener('click', (e) => { e.stopPropagation(); setMenu(menu.hidden); });
$('#open-menu').addEventListener('click', (e) => { e.stopPropagation(); setMenu(true); menu.querySelector('input').focus({ preventScroll: true }); });
document.addEventListener('click', (e) => { if (!menu.hidden && !menu.contains(e.target)) setMenu(false); });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !menu.hidden) { setMenu(false); menuButton.focus(); } });

function syncMenu() {
  $('[data-act="pause"] span').textContent = want.paused ? 'Resume' : 'Pause';
  $('[data-act="carriage"]').setAttribute('aria-checked', want.carriage);
  $('[data-act="cold"]').setAttribute('aria-checked', want.cold);
  $('[data-act="lock"]').setAttribute('aria-checked', want.locked);
  $('#cold-toggle').setAttribute('aria-pressed', want.cold);
  $('#lock-toggle').setAttribute('aria-pressed', want.locked);
  $('#lock-toggle').textContent = want.locked ? 'Unlock' : 'Lock';
}
const speed = $('#speed');
speed.addEventListener('input', () => {
  want.pace = +speed.value;
  $('#speed-out').textContent = want.pace.toFixed(1) + '×';
  train()?.pace(want.pace);
});
function setPaused(on) { want.paused = on; train()?.pause(on); syncMenu(); }
function setCold(on) { want.cold = on; train()?.cold(on); syncMenu(); }
function setLocked(on, ask = true) {
  want.locked = on;
  stage.classList.toggle('locked', on);
  document.body.classList.toggle('is-locked', on);
  $('#ls-pass').tabIndex = on ? 0 : -1;
  if (!on) $('#ls-pass').value = '';
  if (on) { if (ask) boot(); clock(); }
  on ? train()?.lock() : train()?.unlock();
  syncMenu();
}
menu.addEventListener('click', (e) => {
  const b = e.target.closest('button[data-act]');
  if (!b) return;
  boot();
  const act = b.dataset.act;
  if (act === 'pause') setPaused(!want.paused);
  else if (act === 'next') journey('');
  else if (['tunnel', 'station', 'bridge'].includes(act)) journey(act);
  else if (act === 'carriage') { want.carriage = !want.carriage; train()?.carriage(want.carriage); }
  else if (act === 'cold') { setCold(!want.cold); coldByUser = true; }
  else if (act === 'lock') { setLocked(!want.locked); lockByUser = true; }
  syncMenu();
  if (!['carriage', 'cold', 'lock', 'pause'].includes(act)) setMenu(false);
});
$$('[data-journey]').forEach((b) => b.addEventListener('click', () => journey(b.dataset.journey)));
let coldByUser = false, lockByUser = false;
$('#cold-toggle').addEventListener('click', () => { coldByUser = true; boot(); setCold(!want.cold); });
$('#lock-toggle').addEventListener('click', () => { lockByUser = true; setLocked(!want.locked); });

// Sound: the engine's own soft rumble and wheel clacks, off until asked for.
const sound = $('#sound');
sound.hidden = true;
sound.addEventListener('click', () => {
  boot();
  const on = sound.getAttribute('aria-pressed') !== 'true';
  const send = () => {
    if (!win) { setTimeout(send, 300); return; }
    win.dispatchEvent(new win.KeyboardEvent('keydown', { key: 'm' }));
  };
  send();
  sound.setAttribute('aria-pressed', on);
  sound.textContent = on ? 'Sound on' : 'Sound off';
});

// the lock screen's password field: anything will do
$('#ls-user').addEventListener('submit', (e) => {
  e.preventDefault();
  const f = e.currentTarget;
  if (!$('#ls-pass').value) { f.classList.remove('wrong'); void f.offsetWidth; f.classList.add('wrong'); return; }
  lockByUser = true;
  setLocked(false);
  $('#ls-pass').blur();
});

// ------------------------------------------------------------ clock (menu bar and lock screen)
const fmtBar = new Intl.DateTimeFormat(undefined, { weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });
const fmtDate = new Intl.DateTimeFormat(undefined, { weekday: 'long', day: 'numeric', month: 'long' });
const fmtTime = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' });
function clock() {
  const d = new Date();
  $('#mb-clock').textContent = fmtBar.format(d);
  $('#mb-clock').dateTime = d.toISOString();
  $('#ls-date').textContent = fmtDate.format(d);
  $('#ls-time').textContent = fmtTime.format(d).replace(/\s?[AP]M$/i, '');
}
clock();
setInterval(clock, 15000);

// ------------------------------------------------------------ chapters: scrolling steers the ride
const seen = new Set();
const chapterIO = new IntersectionObserver((entries) => {
  for (const e of entries) {
    const c = e.target.dataset.chapter;
    // the lock screen and the cold glass last exactly as long as their chapter
    if (c === 'lock' && !lockByUser && want.locked !== e.isIntersecting) setLocked(e.isIntersecting, false);
    if (c === 'cold' && !coldByUser && want.cold !== e.isIntersecting) setCold(e.isIntersecting);
    if (!e.isIntersecting) continue;
    if (c === 'journeys' && !seen.has(c) && win && !reduced.matches) journey('tunnel');
    seen.add(c);
  }
}, { threshold: 0.55, rootMargin: '-32% 0px 0px 0px' }); // a plate counts until it reaches the clock's part of the screen
$$('.chapter .panel').forEach((p) => { p.dataset.chapter = p.parentElement.dataset.chapter; chapterIO.observe(p); });

// stop drawing while the window is scrolled away or the tab is hidden
const stageIO = new IntersectionObserver(([e]) => {
  if (!e.isIntersecting && !menu.hidden) setMenu(false);
  const t = train();
  if (t) t.sleep(!e.isIntersecting || document.hidden);
}, { threshold: 0 });
stageIO.observe(stage);
document.addEventListener('visibilitychange', () => {
  const t = train();
  if (t) t.sleep(document.hidden || stage.getBoundingClientRect().bottom <= 0);
});

// Start the live ride straight away on a computer. On a phone (big images,
// small memory), with reduced motion, or with data saving on, wait to be asked.
const saveData = navigator.connection?.saveData;
if (phone.matches || reduced.matches || saveData) {
  $('#start-ride').hidden = false;
  if (phone.matches && !reduced.matches && !saveData) {
    const film = $('#film');
    film.src = film.dataset.src;
    stage.classList.add('mobile-film');
    film.play().catch(() => {});
    nowName.textContent = 'Moonlit Pines';
  }
} else {
  boot();
}
$('#start-ride').addEventListener('click', boot);

// ------------------------------------------------------------ entrances
$$('.cta > *, .next-text > *, .ticket').forEach((el, i) => {
  el.classList.add('reveal');
  if (!el.style.getPropertyValue('--d')) el.style.setProperty('--d', (i % 3) * 80 + 'ms');
});
const revealIO = new IntersectionObserver((entries) => {
  for (const e of entries) if (e.isIntersecting) { e.target.classList.add('in'); revealIO.unobserve(e.target); }
}, { rootMargin: '0px 0px -8% 0px' });
$$('.reveal').forEach((el) => revealIO.observe(el));

// ------------------------------------------------------------ download
const project = 'kunal-png/railpaper';
const repo = 'https://github.com/' + project;
const dialog = $('#download-dialog');
const installer = $('#installer');
const message = $('#download-status');
let releaseURL = document.querySelector('meta[name="railpaper-download"]')?.content;
async function download() {
  dialog.showModal();
  installer.hidden = true;
  installer.textContent = 'Download the installer';
  message.textContent = 'Looking for the latest release…';
  try {
    if (!releaseURL) {
      const response = await fetch('https://api.github.com/repos/' + project + '/releases?per_page=100', { signal: AbortSignal.timeout(6500) });
      if (!response.ok && response.status !== 404) throw new Error('Release lookup failed');
      const releases = response.ok ? await response.json() : [];
      for (const release of releases) {
        if (release.draft || release.prerelease) continue;
        const dmg = release.assets.find((asset) => /^railpaper.*\.dmg$/i.test(asset.name));
        if (dmg) { releaseURL = dmg.browser_download_url; break; }
      }
    }
    if (releaseURL) {
      installer.href = releaseURL;
      installer.hidden = false;
      message.textContent = 'Open the disk image, drag Railpaper into Applications, then open it. Your desktop turns into the window.';
    } else {
      message.textContent = 'The Mac installer hasn’t been released yet. The ride on this page is the real one, so stay as long as you like.';
    }
  } catch {
    message.textContent = 'GitHub didn’t answer. The releases page has the latest installer.';
    installer.href = repo + '/releases';
    installer.textContent = 'Open the releases page';
    installer.hidden = false;
  }
}
$$('.download').forEach((b) => b.addEventListener('click', download));
$('#dialog-close').addEventListener('click', () => dialog.close());
dialog.addEventListener('click', (e) => {
  if (e.target !== dialog) return;
  const r = dialog.getBoundingClientRect();
  if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) dialog.close();
});

// ------------------------------------------------------------ suggestions: a ticket
const hosted = !!document.querySelector('meta[name="railpaper-server"]');
const form = $('#request-form');
const idea = $('#idea');
const passenger = $('#passenger');
const status = $('.form-status');
const submit = form.querySelector('button[type="submit"]');
const stubTo = $('#stub-to');
const stubName = $('#stub-name');
const stamp = $('#stamp');
const today = new Intl.DateTimeFormat(undefined, { day: 'numeric', month: 'short' }).format(new Date());
$('#t-date').textContent = today;
$('#t-train').textContent = 'RP ' + String(100 + Math.floor(Math.random() * 900));
const PLACEHOLDER = { Destination: ['A night market on stilts', 'Somewhere new'], Feature: ['Rain on the glass', 'Something new on board'] };
// the destination field grows a line at a time, so its text always sits on its rule
function fitIdea() { idea.style.height = 'auto'; idea.style.height = idea.scrollHeight + 'px'; }
addEventListener('resize', fitIdea);
function printTicket() {
  const kind = form.elements.kind.value;
  stubTo.textContent = idea.value.trim() || PLACEHOLDER[kind][1];
  stubName.textContent = passenger.value.trim();
  fitIdea();
  $('#count').textContent = idea.value.length + ' / 140';
}
function freshTicket() {
  form.classList.remove('sent');
  stamp.textContent = '';
  submit.textContent = hosted ? 'Punch ticket' : 'Punch on GitHub';
}
idea.addEventListener('keydown', (e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); form.requestSubmit(); } });
form.addEventListener('input', () => {
  idea.setCustomValidity('');
  if (form.classList.contains('sent')) freshTicket();
  status.textContent = '';
  printTicket();
});
form.addEventListener('change', () => { idea.placeholder = PLACEHOLDER[form.elements.kind.value][0]; printTicket(); });
freshTicket();
printTicket();
if (!hosted) status.textContent = 'Your ticket opens as a GitHub issue draft.';
form.addEventListener('submit', async (event) => {
  event.preventDefault();
  if (form.classList.contains('sent')) { form.reset(); freshTicket(); printTicket(); idea.focus(); return; }
  const text = idea.value.trim();
  if (!text) {
    form.classList.remove('shake'); void form.offsetWidth; form.classList.add('shake');
    idea.setCustomValidity('Write where the line should go.'); idea.reportValidity(); return;
  }
  const kind = form.elements.kind.value;
  const name = passenger.value.trim();
  if (!hosted) {
    const body = text + (name ? '\n\nFrom ' + name : '');
    const query = new URLSearchParams({ title: kind + ' request: ' + text.slice(0, 75), body });
    window.open(repo + '/issues/new?' + query, '_blank', 'noopener,noreferrer');
    status.textContent = 'Choose “Create” on GitHub to send it.';
    return;
  }
  submit.disabled = true;
  status.textContent = 'Punching…';
  try {
    const response = await fetch('api/requests', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ kind, idea: text, name }) });
    if (!response.ok) throw new Error('Request failed');
    const ticket = await response.json();
    stamp.textContent = 'Received\nNo. ' + String(ticket.id).padStart(4, '0');
    form.classList.add('sent');
    submit.textContent = 'Write another';
    status.textContent = 'Ticket ' + String(ticket.id).padStart(4, '0') + ' is on its way. Thank you' + (name ? ', ' + name : '') + '.';
  } catch {
    status.textContent = 'That didn’t send. Your ticket is still here, so try again in a moment.';
  } finally {
    submit.disabled = false;
  }
});

// ------------------------------------------------------------ footer: the name leaves as a train
// Hover (or tap, or Enter) and the letters get wheels, rails slide in under
// them, the l puffs smoke, and the word pulls out to the right and comes back
// round from the left.
const depot = $('#depot');
const trainEl = $('#foot-train');
const chimney = $('.foot-mark .chimney');
$$('.foot-mark span').forEach((el, i) => el.style.setProperty('--i', i));
let trip = null;
function puff(strength = 1) {
  const d = depot.getBoundingClientRect(), c = chimney.getBoundingClientRect();
  const size = Math.max(14, c.width * (0.5 + Math.random() * 0.4));
  const el = document.createElement('span');
  el.className = 'puff';
  el.style.width = el.style.height = size + 'px';
  el.style.left = c.left - d.left + c.width / 2 - size / 2 + 'px';
  el.style.top = c.top - d.top - size * 0.3 + 'px';
  depot.append(el);
  const drift = -(30 + Math.random() * 60) * strength;
  el.animate([
    { transform: 'translate(0, 0) scale(0.4)', opacity: 0.9 },
    { transform: `translate(${drift}px, ${-size * (2.2 + Math.random())}px) scale(${1.8 + Math.random()})`, opacity: 0 },
  ], { duration: 1300 + Math.random() * 500, easing: 'cubic-bezier(0.2, 0.6, 0.4, 1)' }).onfinish = () => el.remove();
}
async function sendTrain() {
  if (trip) return;
  depot.classList.add('on');
  if (reduced.matches) { trip = setTimeout(() => { trip = null; }, 600); for (let i = 0; i < 3; i++) setTimeout(() => puff(0.3), i * 250); return; }
  trip = true;
  let smoke = 380;
  let smoking = true;
  const chuff = () => { if (!smoking) return; puff(); setTimeout(chuff, smoke); };
  await new Promise((r) => setTimeout(r, 450));
  chuff();
  await new Promise((r) => setTimeout(r, 650));
  depot.classList.add('moving');
  smoke = 160;
  const away = innerWidth + 40;
  await trainEl.animate([{ transform: 'translateX(0)' }, { transform: `translateX(${away}px)` }],
    { duration: 1900, easing: 'cubic-bezier(0.55, 0, 0.85, 0.35)', fill: 'forwards' }).finished;
  smoking = false;
  const back = -(trainEl.offsetWidth + 40);
  await trainEl.animate([{ transform: `translateX(${back}px)` }, { transform: 'translateX(0)' }],
    { duration: 1700, easing: 'cubic-bezier(0.15, 0.65, 0.3, 1)', fill: 'forwards' }).finished;
  depot.classList.remove('moving');
  smoking = true; smoke = 600; chuff();
  setTimeout(() => { smoking = false; }, 1300);
  trainEl.getAnimations().forEach((a) => a.cancel());
  trip = null;
  if (!depot.matches(':hover')) setTimeout(() => { if (!trip) depot.classList.remove('on'); }, 900);
}
depot.addEventListener('pointerenter', (e) => { if (e.pointerType === 'mouse') sendTrain(); });
depot.addEventListener('pointerleave', () => { if (!trip) depot.classList.remove('on'); });
depot.addEventListener('click', sendTrain);
depot.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); sendTrain(); } });

// ------------------------------------------------------------ one swipe, one stop
// CSS snapping handles touch and keys. A trackpad swipe or a wheel notch is
// read here as one intent: it moves to the next section, never to a gap.
const stops = () => [...document.querySelectorAll('.chapter, .board, .next, .foot')];
let wheelTail = false, wheelBusy = 0, wheelLast = 0, wheelAcc = 0, wheelSpent = false, wheelDir = 0, glideTo = null, glideEnd = 0;
const wheelHist = []; // recent |delta|s, to tell a fresh swipe from a fading one
addEventListener('wheel', (e) => {
  if (e.ctrlKey || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return;
  if (e.target.closest && e.target.closest('.menu, dialog, textarea')) return;
  const dir = Math.sign(e.deltaY);
  if (!dir) return;
  const vh = innerHeight;
  // inside a section taller than the window, read it normally until its edge
  const cur = stops().find((s) => { const r = s.getBoundingClientRect(); return r.top <= 2 && r.bottom > 2; });
  if (cur) {
    const r = cur.getBoundingClientRect();
    if (r.height > vh + 4 && (dir > 0 ? r.bottom > vh + 4 : r.top < -4)) return;
  }
  e.preventDefault();
  const now = performance.now();
  const d = Math.abs(e.deltaY) * (e.deltaMode === 1 ? 16 : 1);
  const h = wheelHist, n = h.length;
  // once a swipe is fading out (momentum), a clear rise over its floor is a new swipe
  if (n >= 4 && h[n - 1] <= h[n - 2] && h[n - 2] <= h[n - 3] && h[n - 3] <= h[n - 4]) wheelTail = true;
  const floor = n ? Math.min(...h.slice(-4)) : 0;
  const gap = now - wheelLast > 160;
  const fresh = dir !== wheelDir || gap || (wheelTail && d > floor * 2 + 10);
  wheelLast = now; wheelDir = dir;
  if (fresh) { wheelAcc = 0; wheelSpent = false; wheelTail = false; wheelHist.length = 0; }
  wheelHist.push(d); if (wheelHist.length > 6) wheelHist.shift();
  if (wheelSpent || now < wheelBusy) return; // the tail of a swipe already used
  wheelAcc += d * dir;
  if (Math.abs(wheelAcc) < 24) return;
  wheelSpent = true;
  wheelBusy = now + 200;
  const max = document.documentElement.scrollHeight - vh;
  // still gliding? count from where the glide is going, so the swipe is never lost
  const y = glideTo !== null && now < glideEnd && Math.abs(scrollY - glideTo) > 4 ? glideTo : scrollY;
  const marks = [0, max];
  for (const sec of stops()) {
    const r = sec.getBoundingClientRect(), top = r.top + scrollY;
    if (sec.classList.contains('foot')) continue; // the footer rests at the very end
    marks.push(top);
    if (r.height > vh + 4) marks.push(top + r.height - vh);
  }
  const to = dir > 0
    ? Math.min(...marks.filter((m) => m > y + 4), max)
    : Math.max(...marks.filter((m) => m < y - 4), 0);
  glideTo = Math.min(max, Math.max(0, to)); glideEnd = now + 900;
  scrollTo({ top: glideTo, behavior: reduced.matches ? 'auto' : 'smooth' });
}, { passive: false });
