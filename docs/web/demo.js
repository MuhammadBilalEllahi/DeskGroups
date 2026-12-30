// The page is a small Mac: desktops in a row, grouped the way DeskGroups groups them.
{
const $ = id => document.getElementById(id), body = document.body;
const calm = matchMedia('(prefers-reduced-motion:reduce)').matches;
const GAP = 24;

// ---- what is on this Mac (all made up) ----
const icon = (a, b, glyph) => `<svg class="ic" viewBox="0 0 48 48" style="background:linear-gradient(${a},${b})">${glyph}</svg>`;
const line = d => `<path d="${d}" fill="none" stroke="#fff" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"/>`;
const apps = {
  readme: ['Read Me', icon('#f7f7f9', '#d3d6dd', '<path d="M14 15h20M14 22h20M14 29h20M14 36h12" stroke="#5b6270" stroke-width="2.6" stroke-linecap="round"/>')],
  code: ['Code', icon('#3b4256', '#1d2230', line('M18 16l-8 8 8 8M30 16l8 8-8 8'))],
  web: ['Browser', icon('#4db5ff', '#0b63d8', '<circle cx="24" cy="24" r="14" fill="none" stroke="#fff" stroke-width="3"/><path d="M31 17l-4.500 9.500-9.500 4.500 4.500-9.500z" fill="#fff"/>')],
  game: ['Star Miner', icon('#ff8a4c', '#c92d52', '<path d="M24 10l9 24-9-5-9 5z" fill="#fff"/>')],
  chat: ['Chat', icon('#5fe07a', '#16a03c', '<path d="M24 12c8.500 0 15 5 15 11.500S32.500 35 24 35c-1.600 0-3.200-.2-4.600-.5L12 38l1.600-6.500C10.700 29.500 9 26.700 9 23.500 9 17 15.500 12 24 12z" fill="#fff"/>')],
  music: ['Music', icon('#ff6b8b', '#e0193f', '<path d="M20 33V15l14-3v18" fill="none" stroke="#fff" stroke-width="3"/><circle cx="16.500" cy="33" r="4.500" fill="#fff"/><circle cx="30.500" cy="30" r="4.500" fill="#fff"/>')],
  design: ['Design', icon('#b78bff', '#6a35d6', '<circle cx="18" cy="19" r="7" fill="#fff"/><rect x="24" y="22" width="14" height="14" rx="3" fill="#fff" opacity=".75"/>')],
  notes: ['Notes', icon('#ffe27a', '#f5b400', '<path d="M14 18h20M14 25h20M14 32h13" stroke="#6b4e00" stroke-width="3" stroke-linecap="round"/>')],
};
const bar = t => `<div class="tb"><i class="red"></i><i></i><i></i><span${t.startsWith('localhost') ? ' class="url"' : ''}>${t}</span></div>`;
const sky = n => `style="background-image:url(web/sky-${n}.jpg)"`;
const insides = {
  code: bar('gallery.js') + `<div class="in"><ul><li>index.html</li><li class="at">gallery.js</li><li>style.css</li><li>photos</li><li>README.md</li></ul><pre><u>// Load the photos a few at a time</u>
<em>const</em> list = document.<q>querySelector</q>(<s>'.photos'</s>);
<em>let</em> page = 1;

<em>async function</em> <q>loadMore</q>() {
  <em>const</em> reply = <em>await</em> <q>fetch</q>(<s>\`/api/photos?page=\${page}\`</s>);
  <em>for</em> (<em>const</em> photo <em>of</em> <em>await</em> reply.<q>json</q>()) {
    <em>const</em> img = <em>new</em> <q>Image</q>();
    img.src = photo.small;
    img.alt = photo.title;
    list.<q>append</q>(img);
  }
  page += 1;
}

<em>new</em> <q>IntersectionObserver</q>(([end]) => {
  <em>if</em> (end.isIntersecting) <q>loadMore</q>();
}).<q>observe</q>(document.<q>querySelector</q>(<s>'#end'</s>));</pre></div>`,
  web: bar('localhost:3000') + `<div class="pic">Photos from above</div><div class="cols"><section><div ${sky('day')}></div><p>Clouds over the Pacific</p></section><section><div ${sky('night')}></div><p>The Milky Way</p></section><section><div style="background:url(web/sky-day.jpg) 90% 90%/300%"></div><p>Contrails</p></section></div>`,
  game: `<p>SCORE 04210</p><p>LEVEL 3</p><svg viewBox="0 0 600 260"><g fill="#8d8a99"><path d="M90 40l36-12 24 24-10 30-34 6-26-20z"/><path d="M420 30l30 6 10 26-22 18-28-14z"/><path d="M500 130l44-8 22 28-20 32-40-6z"/></g><path d="M300 190l18 48-18-10-18 10z" fill="#fff"/><path d="M300 176v-46M300 112V84" stroke="#ffd34d" stroke-width="4"/><path d="M292 236l8 18 8-18z" fill="#ff8a4c"/></svg>`,
  chat: bar('Travel app team') + `<div class="in"><small>Sara</small><p>The booking screen is ready to check</p><small>Omar</small><p>Can we make the map bigger?</p><p class="me">Yes, I'll change it in the design today</p><small>Sara</small><p>Great. Demo is on Thursday</p></div>`,
  music: bar('Music') + `<div class="art"></div><p>Slow orbit</p><p>Focus playlist</p><hr>`,
  design: bar('Travel app, screens') + `<div class="in"><div class="ph"><div ${sky('day')}></div><p>Where to next?</p><hr><hr style="width:55%"><hr></div><div class="ph"><div ${sky('night')}></div><p>3 nights, 2 people</p><hr><hr style="width:70%"><hr></div><div class="ph"><div style="background:url(web/sky-day.jpg) 80% 10%/260%"></div><p>Your trip</p><hr><hr style="width:40%"><hr></div></div>`,
  notes: bar('Travel app: to do') + `<div class="tx"><ul><li>Make the map bigger on the booking screen</li><li>Ask Sara for the new photos</li><li>Check the text in dark mode</li><li>Prepare the demo for Thursday</li></ul></div>`,
};
const win = { readme: document.querySelector('[data-win=readme]') };
for (const k in insides) { const e = win[k] = document.createElement('article'); e.className = `win w-${k}`; e.dataset.win = k; e.innerHTML = insides[k]; }

const first = () => ({ cur: 'd1',
  groups: [
    { id: 'a', name: 'Project 1: Website', c: 'blue', desks: ['d1', 'd2'] },
    { id: 'b', name: 'Video games', c: 'green', desks: ['d3', 'd4'] },
    { id: 'c', name: 'Project 2: Travel app', c: 'purple', desks: ['d5', 'd6'] }],
  on: { d1: ['code', 'readme'], d2: ['web'], d3: ['game'], d4: ['chat', 'music'], d5: ['design'], d6: ['notes'] } });
const colours = ['blue', 'green', 'purple', 'orange', 'pink', 'teal'];
let s = first(), last = {}, before = null;

// ---- drawing ----
const row = () => s.groups.flatMap(g => g.desks);
const home = d => s.groups.find(g => g.desks.includes(d));
const isFull = d => d === 'd3' && s.on.d3.includes('game');
const label = d => isFull(d) ? apps.game[0] : 'Desktop ' + (row().filter(x => !isFull(x)).indexOf(d) + 1);
const safe = t => t.replace(/[&<>"]/g, c => `&#${c.charCodeAt(0)};`);
const desk = {};
for (const d of row()) { const e = desk[d] = document.createElement('section'); e.className = 'desk'; e.innerHTML = '<div class="room"></div>'; $('track').append(e); }

function place(still) {
  if (still) body.classList.add('still');
  const order = row();
  order.forEach((d, i) => {
    desk[d].style.left = `calc(${i} * (100% + ${GAP}px))`;
    desk[d].classList.toggle('full', isFull(d));
    const room = desk[d].firstChild;
    s.on[d].forEach(w => { if (win[w].parentNode !== room) room.append(win[w]); });
    desk[d].inert = d !== s.cur;
  });
  const i = order.indexOf(s.cur);
  $('track').style.transform = `translateX(calc(${-i} * (100% + ${GAP}px)))`;
  if (still) { $('track').offsetWidth; body.classList.remove('still'); }
  const g = home(s.cur);
  last[g.id] = s.cur;
  document.querySelector('.bar').style.setProperty('--c', `var(--${g.c})`);
  $('group').textContent = g.name;
  body.classList.toggle('atfull', isFull(s.cur) && !body.classList.contains('mc'));
}
function strip(framed) {
  const W = innerWidth, H = innerHeight, small = W <= 640, shown = s.groups.filter(g => g.desks.length), n = row().length;
  const tw = Math.min(150, (W - (small ? 24 : 60) - shown.length * (small ? 18 : 30) - n * (small ? 5 : 9)) / n), th = Math.min(tw * H / W, small ? 74 : 92), k = tw / W;
  const e = $('strip');
  e.style.setProperty('--tw', tw + 'px'); e.style.setProperty('--th', th + 'px');
  e.innerHTML = shown.map(g => `<div class="g${framed ? ' on' : ''}" data-k="g${g.id}" style="--g:var(--${g.c})"><b>${safe(g.name).replace(/(:.*)/, '<em style="font-style:normal">$1</em>')}</b>${g.desks.map(d => `<button class="thumb" data-k="${d}" data-go="${d}"${d === s.cur ? ' aria-current="true"' : ''} aria-label="${label(d)}, in ${safe(g.name)}"><i></i><span>${label(d)}</span></button>`).join('')}</div>`).join('');
  e.querySelectorAll('.thumb').forEach(t => {
    const c = desk[t.dataset.go].cloneNode(true); c.inert = true; c.setAttribute('aria-hidden', 'true');
    c.style.cssText = `width:${W}px;height:${H}px;transform:scale(${k})`;
    t.firstChild.append(c);
  });
  body.style.setProperty('--strip', e.offsetHeight + 'px');
}
const bin = '<svg width="13" height="15" viewBox="0 0 13 15" fill="none" stroke="currentColor" stroke-width="1.300"><path d="M1 3.500h11M4.500 3.500V1.500h4v2M2.300 3.500l.6 10h7.200l.6-10M5 6v5M8 6v5"/></svg>';
function board() {
  if ($('board').hidden) return;
  const top = $('board').querySelector('.list')?.scrollTop || 0;
  $('board').innerHTML = `<div class="tb"><button class="shut" aria-label="Close DeskGroups"></button><i></i><i></i><span>DeskGroups</span></div><div class="list">` + s.groups.map((g, i) => `<div class="card" data-k="g${g.id}" data-group="${g.id}" style="--g:var(--${g.c})"><div class="head"><u></u><input id="name-${g.id}" value="${safe(g.name)}" aria-label="Group name" maxlength="28"><span>⌃⌥${i + 1}</span>
<button data-do="left"${i ? '' : ' disabled'} aria-label="Move ${safe(g.name)} left">‹</button><button data-do="right"${i < s.groups.length - 1 ? '' : ' disabled'} aria-label="Move ${safe(g.name)} right">›</button><button data-do="bin"${s.groups.length > 1 ? '' : ' disabled'} aria-label="Remove ${safe(g.name)}">${bin}</button><button data-do="go"${g.desks.length && g !== home(s.cur) ? '' : ' disabled'}>Go</button></div><div class="tiles">` +
    (g.desks.map(d => `<div class="tile${d === s.cur ? ' cur' : ''}${isFull(d) ? ' no' : ''}" data-k="${d}" data-desk="${d}"><div>${s.on[d].map(w => `<span data-k="w${w}" data-win="${w}" title="${apps[w][0]}">${apps[w][1]}</span>`).join('')}</div>${isFull(d) ? '⤢ ' : ''}${label(d)}</div>`).join('') || '<p class="q" style="color:#c3cbe6">Empty. Drag a desktop here.</p>') + `</div></div>`).join('') + `<div class="fresh" data-new="1">Drop a desktop here to start a new group</div></div>`;
  $('board').querySelector('.list').scrollTop = top;
}

/// Runs a change and lets everything glide from where it was to where it is now.
function glide(change) {
  const spots = () => [$('strip'), $('board')].flatMap(r => [...r.querySelectorAll('[data-k]')].map(e => [r.id + e.dataset.k, e, e.getBoundingClientRect()]));
  const old = new Map(spots().map(([k, , r]) => [k, r]));
  change();
  const shift = new Map();
  for (const [k, e, r] of spots()) {
    const o = old.get(k), up = e.parentNode.closest('[data-k]'), base = shift.get(up) || [0, 0];
    if (!o || !o.width) { if (r.width) e.animate([{ opacity: 0, transform: 'scale(.6)' }, {}], { duration: calm ? 1 : 350, easing: 'ease-out' }); shift.set(e, base); continue; }
    const d = [o.x - r.x, o.y - r.y]; shift.set(e, d);
    const x = d[0] - base[0], y = d[1] - base[1];
    if (Math.abs(x) + Math.abs(y) > 1) e.animate([{ transform: `translate(${x}px,${y}px)`, zIndex: 3 }, {}], { duration: calm ? 1 : 520, easing: 'cubic-bezier(.3,.9,.3,1)' });
  }
}
const changed = () => { place(true); strip(body.classList.contains('mc')); board(); };
const change = f => glide(() => { f(); changed(); });

// ---- what you can do ----
function go(d, keep) { if (home(d) !== home(s.cur) && !keep) before = s.cur; s.cur = d; place(); strip(body.classList.contains('mc')); board(); }
function swipe(by) {
  const r = row(), i = r.indexOf(s.cur) + by;
  if (r[i]) return go(r[i]);
  $('track').animate([{}, { translate: `${-by * 60}px` }, {}], { duration: 350, easing: 'ease-out' });
}
let frames = [];
function mission(open) {
  frames.forEach(clearTimeout); frames = [];
  if (open === body.classList.contains('mc')) return;
  if (open) { closeInfo(); showBoard(false); strip(false); }
  body.classList.toggle('mc', open);
  body.classList.toggle('atfull', isFull(s.cur) && !open);
  if (open) $('strip').querySelectorAll('.g').forEach((g, i) => frames.push(setTimeout(() => g.classList.add('on'), calm ? 0 : 550 + i * 380)));
}
function showBoard(on) { if ($('board').hidden === !on) return; $('board').hidden = !on; if (on) { mission(false); closeInfo(); board(); $('board').animate([{ opacity: 0, scale: .92 }, {}], { duration: calm ? 1 : 260, easing: 'ease-out' }); } }
function closeInfo() { document.querySelectorAll('.info').forEach(e => e.hidden = true); if (location.hash) history.replaceState(null, '', location.pathname); }
function moveDesk(d, gid) {
  if (home(d).id === gid) return;
  change(() => {
    const from = home(d); from.desks = from.desks.filter(x => x !== d);
    if (gid === 'new') { const id = 'n' + Date.now(); s.groups.push({ id, name: 'New group', c: colours.find(c => !s.groups.some(g => g.c === c)) || 'teal', desks: [d] }); }
    else s.groups.find(g => g.id === gid).desks.push(d);
  });
}
function moveApp(w, to) { if (isFull(to) || s.on[to].includes(w)) return; change(() => { for (const d in s.on) s.on[d] = s.on[d].filter(x => x !== w); s.on[to].push(w); }); }
function moveGroup(id, by) { change(() => { const i = s.groups.findIndex(g => g.id === id); if (!s.groups[i + by]) return; const [g] = s.groups.splice(i, 1); s.groups.splice(i + by, 0, g); }); }
function removeGroup(id) { change(() => { const i = s.groups.findIndex(g => g.id === id), g = s.groups[i], to = s.groups[i - 1] || s.groups[i + 1]; if (!to) return; i ? to.desks.push(...g.desks) : to.desks.unshift(...g.desks); s.groups.splice(i, 1); }); }
function rename(id, name) { const g = s.groups.find(g => g.id === id); if (g && name.trim()) g.name = name.trim(); place(true); strip(body.classList.contains('mc')); }

// ---- dragging, for you and for the tour ----
const ghost = $('ghost');
const spot = (kind, x, y) => { const e = document.elementFromPoint(x, y); return kind === 'desk' ? e?.closest('[data-new],[data-group]') : e?.closest('.tile:not(.no)'); };
function lift(kind, id) {
  $('board').classList.toggle('apps', kind === 'app');
  ghost.innerHTML = kind === 'app' ? apps[id][1] + apps[id][0] : s.on[id].map(w => apps[w][1]).join('') + label(id);
  ghost.hidden = false;
  $('board').querySelector(kind === 'app' ? `[data-win=${id}]` : `.tile[data-desk=${id}]`)?.classList.add('lift');
}
function hover(e) { $('board').querySelectorAll('.over').forEach(o => o !== e && o.classList.remove('over')); e?.classList.add('over'); }
function drop(kind, id, e) {
  ghost.hidden = true; hover(null); $('board').classList.remove('apps'); $('board').querySelectorAll('.lift').forEach(o => o.classList.remove('lift'));
  if (!e) return;
  kind === 'desk' ? moveDesk(id, e.dataset.new ? 'new' : e.dataset.group) : moveApp(id, e.dataset.desk);
}
$('board').addEventListener('pointerdown', ev => {
  const tile = ev.target.closest('.tile'); if (!tile || ev.button) return;
  ev.preventDefault();
  const w = ev.target.closest('[data-win]'), app = w && !tile.classList.contains('no'), kind = app ? 'app' : 'desk', id = app ? w.dataset.win : tile.dataset.desk;
  let up = false, y = 0;
  const list = $('board').querySelector('.list'), roll = setInterval(() => {      // near an edge, the list scrolls by itself
    if (!up) return; const r = list.getBoundingClientRect();
    if (y < r.top + 40) list.scrollTop -= 9; else if (y > r.bottom - 40) list.scrollTop += 9;
  }, 16);
  const move = e => {
    y = e.clientY;
    if (!up && Math.hypot(e.clientX - ev.clientX, e.clientY - ev.clientY) < 6) return;
    if (!up) { up = true; lift(kind, id); }
    ghost.style.transform = `translate(${e.clientX + 8}px,${e.clientY + 8}px)`; hover(spot(kind, e.clientX, e.clientY));
  };
  const end = e => {
    clearInterval(roll);
    removeEventListener('pointermove', move); removeEventListener('pointerup', end); removeEventListener('pointercancel', end);
    if (up) drop(kind, id, e.type === 'pointerup' ? spot(kind, e.clientX, e.clientY) : null); else if (e.type === 'pointerup') go(tile.dataset.desk);
  };
  addEventListener('pointermove', move); addEventListener('pointerup', end); addEventListener('pointercancel', end);
});
$('board').addEventListener('click', e => {
  if (e.target.closest('.shut')) return showBoard(false);
  const b = e.target.closest('[data-do]'); if (!b) return;
  const id = b.closest('.card').dataset.group, g = s.groups.find(g => g.id === id);
  ({ left: () => moveGroup(id, -1), right: () => moveGroup(id, 1), bin: () => removeGroup(id), go: () => go(last[id] && g.desks.includes(last[id]) ? last[id] : g.desks[0]) })[b.dataset.do]();
});
$('board').addEventListener('change', e => rename(e.target.closest('.card').dataset.group, e.target.value));

// ---- the tour ----
let turn = 0;                                             // a new number stops whatever was playing
const cursor = $('cursor'); let at = [innerWidth * .6, innerHeight * .5];
const say = t => $('cap').textContent = t;
function tour(mine) {
  const wait = ms => new Promise((ok, no) => setTimeout(() => mine === turn ? ok() : no('stopped'), calm ? Math.min(ms, 900) : ms));
  const fingers = (x, y) => { if (!calm) $('pad').querySelectorAll('i').forEach(i => i.animate([{ opacity: 0, translate: `${-x * 18}px ${-y * 14}px` }, { opacity: 1, offset: .25 }, { opacity: 1, offset: .7 }, { opacity: 0, translate: `${x * 18}px ${y * 14}px` }], { duration: 620, easing: 'ease-in-out' })); };
  const point = async (e, ms = 650) => {
    e = typeof e === 'string' ? document.querySelector(e) : e; e.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    const r = e.getBoundingClientRect(), to = [r.x + r.width / 2, r.y + r.height / 2], from = at;
    cursor.style.opacity = 1;
    for (let t = calm ? 1 : 0; ; t = Math.min(1, t + 16 / ms)) {
      const q = t * t * (3 - 2 * t); at = [from[0] + (to[0] - from[0]) * q, from[1] + (to[1] - from[1]) * q];
      cursor.style.transform = `translate(${at[0]}px,${at[1]}px)`; ghost.style.transform = `translate(${at[0] + 10}px,${at[1] + 12}px)`;
      if (t === 1) return; await wait(16);
    }
  };
  const press = async e => { await point(e); cursor.animate([{ scale: 1 }, { scale: .8 }, { scale: 1 }], 220); await wait(230); };
  const carry = async (kind, id, target) => {
    await point(kind === 'app' ? `#board [data-win=${id}]` : `#board .tile[data-desk=${id}]`); await wait(200);
    lift(kind, id); const e = document.querySelector(target); await point(e, 950); hover(e); await wait(450); drop(kind, id, e); await wait(900);
  };
  const open = async () => { if ($('board').hidden) { await press('#dock [data-app=self]'); showBoard(true); await wait(700); } };
  return { wait, fingers, point, press, carry, open };
}
const split = () => { const x = first(); x.groups[1].desks = ['d3']; x.groups.push({ id: 'n', name: 'Team chat', c: 'orange', desks: ['d4'] }); return x; };
const joined = () => { const x = first(); x.groups[1].desks = ['d3']; x.groups[2].desks = ['d5', 'd6', 'd4']; return x; };
const tidy = () => { const x = joined(); x.on.d4 = ['chat']; x.on.d2 = ['web', 'music']; return x; };
const scenes = [
  ['Swipe', first, false, async t => {
    say('A normal Mac, with six desktops in one long row.'); await t.wait(2600);
    for (const c of ['One swipe: still the website.', 'Two swipes: a game.', "Three swipes: a chat. You're lost in the row."]) { t.fingers(-1, 0); await t.wait(250); swipe(1); say(c); await t.wait(1750); }
  }],
  ['Groups', () => ({ ...first(), cur: 'd4' }), false, async t => {
    say('Now swipe up.'); t.fingers(0, -1); await t.wait(400); mission(true); await t.wait(700);
    say('DeskGroups has put the same row into groups, each with its own name and colour.'); await t.wait(3600);
    await t.press('#strip [data-go=d1]'); go('d1'); mission(false); say('Click one, and you are in Project 1. The menu bar takes its colour.'); await t.wait(2600);
  }],
  ['Group lock', first, false, async t => {
    say("You're working in Project 1."); await t.wait(1700);
    say('Suddenly the game opens something and pulls you out…'); await t.wait(500); go('d3', true); await t.wait(1500);
    go('d1', true); say('…and DeskGroups brings you straight back to Project 1.'); await t.wait(2800);
    mission(true); say('Your groups stay as they were. Nothing gets mixed up.'); await t.wait(3400); mission(false); await t.wait(500);
  }],
  ['New group', first, false, async t => {
    say('A team chat has ended up in Video games. Open DeskGroups to fix that.'); await t.wait(900); await t.open(); await t.wait(500);
    say('Drag the desktop out, and it gets a group of its own.'); await t.carry('desk', 'd4', '#board .fresh');
    const g = home('d4'), input = $('name-' + g.id); await t.press(input);
    say('Give it a name that means something.'); input.value = ''; for (const c of 'Team chat') { input.value += c; await t.wait(75); } rename(g.id, 'Team chat'); await t.wait(1300);
  }],
  ['Combine', split, true, async t => {
    say('That chat is about the travel app. Drop it on Project 2 to combine them.'); await t.wait(1200);
    await t.carry('desk', 'd4', '#board [data-group=c]');
    const empty = s.groups.find(g => !g.desks.length); if (empty) { say('Bin the empty group, and Project 2 has everything together.'); await t.press(`#board [data-group="${empty.id}"] [data-do=bin]`); removeGroup(empty.id); }
    await t.wait(1900);
  }],
  ['Move apps', joined, true, async t => {
    say("Drag an app's icon, and its window moves. A full-screen app fades and refuses the drop."); await t.wait(1500);
    await t.carry('app', 'music', '#board .tile[data-desk=d2]'); await t.wait(1500);
  }],
  ['Move groups', tidy, true, async t => {
    say('One click moves a whole group, with all its desktops.'); await t.wait(700);
    await t.press('#board [data-group=c] [data-do=left]'); moveGroup('c', -1); await t.wait(1700);
    showBoard(false); say('Swipe up again: both projects side by side, games at the end.'); t.fingers(0, -1); await t.wait(350); mission(true); await t.wait(3800); mission(false); await t.wait(500);
  }],
];
const yours = () => { say('Your turn. Swipe or use the arrow keys, or open DeskGroups in the Dock and drag things around.'); };
function mark(i) { [...$('chips').children].forEach((b, n) => n === i ? b.setAttribute('aria-current', 'true') : b.removeAttribute('aria-current')); $('stop').textContent = i < 0 ? 'Play all' : 'Stop'; }
function quit(quiet) { turn++; cursor.style.opacity = 0; ghost.hidden = true; hover(null); $('board').classList.remove('apps'); mark(-1); if (!quiet) yours(); }
async function play(from, all) {
  quit(true); const mine = turn, t = tour(mine);
  try {
    for (let i = from; i < (all ? scenes.length : from + 1); i++) {
      const [, start, withBoard, run] = scenes[i];
      if (i === from) { closeInfo(); mission(false); s = start(); last = {}; showBoard(withBoard); changed(); }
      mark(i); $('chips').children[i].scrollIntoView({ block: 'nearest', inline: 'center' });
      if (!withBoard && i !== 3) cursor.style.opacity = 0;
      await run(t);
    }
    quit();
  } catch (e) { if (e !== 'stopped') throw e; }
}
$('chips').innerHTML = scenes.map(([n]) => `<button>${n}</button>`).join('');
$('chips').onclick = e => { const i = [...$('chips').children].indexOf(e.target.closest('button')); if (i >= 0) play(i, false); };
$('stop').onclick = () => $('stop').textContent === 'Stop' ? quit() : play(0, true);

// ---- your hands ----
const playing = () => $('stop').textContent === 'Stop';
const mine = () => { if (playing()) quit(); };
document.addEventListener('pointerdown', e => { if (!e.target.closest('.hud')) mine(); }, true);
$('strip').onclick = e => { const b = e.target.closest('[data-go]'); if (b) { go(b.dataset.go); mission(false); } };
$('stage').addEventListener('click', () => body.classList.contains('mc') && mission(false));
$('dock').innerHTML = `<button data-app="self" aria-label="Open DeskGroups" title="DeskGroups"><img class="ic" src="web/icon.png" alt="" width="46" height="46"></button>` + ['web', 'code', 'design', 'notes', 'chat', 'music', 'game'].map(k => `<button data-app="${k}" aria-label="Go to ${apps[k][0]}" title="${apps[k][0]}">${apps[k][1]}</button>`).join('');
$('dock').onclick = e => { const k = e.target.closest('button')?.dataset.app; if (!k) return; if (k === 'self') return showBoard($('board').hidden); mission(false); go(row().find(d => s.on[d].includes(k))); };
document.querySelectorAll('.info .shut').forEach(b => b.onclick = closeInfo);
const info = () => { const e = document.querySelector('.info' + (location.hash || '#none')); document.querySelectorAll('.info').forEach(x => x.hidden = x !== e); if (e) { mine(); mission(false); showBoard(false); } return e; };
addEventListener('hashchange', info);
addEventListener('keydown', e => {
  if (e.target.matches('input') || e.metaKey) return;
  const both = e.ctrlKey && e.altKey, n = both && /^Digit[1-9]$/.test(e.code) ? +e.code[5] - 1 : -1;
  const act = both ? { ArrowLeft: () => inside(-1), ArrowRight: () => inside(1), KeyB: () => before && go(before) }[e.code] || (s.groups[n]?.desks.length ? () => go(last[s.groups[n].id] || s.groups[n].desks[0]) : null)
    : e.ctrlKey || e.altKey ? null : { ArrowLeft: () => swipe(-1), ArrowRight: () => swipe(1), ArrowUp: () => mission(true), ArrowDown: () => mission(false), Escape: () => { closeInfo(); showBoard(false); mission(false); } }[e.key];
  if (act) { e.preventDefault(); mine(); act(); }
});
const inside = by => { const g = home(s.cur).desks, d = g[g.indexOf(s.cur) + by]; if (d) go(d); };
// Two fingers on a trackpad: one movement is one swipe, however long it glides on.
let busy = 0, sum = [0, 0], quiet;
addEventListener('wheel', e => {
  if (e.target.closest('.list,.info,.chips') && Math.abs(e.deltaY) >= Math.abs(e.deltaX)) return;
  e.preventDefault(); clearTimeout(quiet); quiet = setTimeout(() => { sum = [0, 0]; busy = 0; }, 140);
  if (busy) return; sum[0] += e.deltaX; sum[1] += e.deltaY;
  if (Math.abs(sum[0]) > 45) { busy = 1; mine(); swipe(Math.sign(sum[0])); } else if (Math.abs(sum[1]) > 70) { busy = 1; mine(); mission(sum[1] > 0); }
}, { passive: false });
let touch;
$('stage').addEventListener('touchstart', e => touch = [e.touches[0].clientX, e.touches[0].clientY], { passive: true });
$('stage').addEventListener('touchend', e => { const x = e.changedTouches[0].clientX - touch[0], y = e.changedTouches[0].clientY - touch[1]; if (Math.abs(x) > 45 && Math.abs(x) > Math.abs(y)) swipe(-Math.sign(x)); else if (Math.abs(y) > 60) mission(y < 0); });
addEventListener('resize', changed);

const tick = () => $('clock').textContent = new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }); tick(); setInterval(tick, 10000);
changed(); mark(-1);
if (!info() && !calm) play(0, true); else yours();
}
