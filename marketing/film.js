// Every animation hangs off one paused timeline, so a frame depends only on its time. 120 BPM: a beat is 0.5 s, a bar is 2 s.
const $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)]
const tl = gsap.timeline({ paused: true }), LENGTH = 62
const OUT = 'expo.out', IN = 'expo.in', IO = 'expo.inOut', POP = 'back.out(1.7)'

// ---- Pieces ----
const PLAN = [['# ', 'Launch plan', 'hd'], ['- ', '**Draft** the brief'], ['- ', 'Review with design'], ['  - ', 'Icons', 'in'], ['  - ', 'Colors', 'in'], ['- ', 'Book the room'], ['1. ', 'Send invites', 'gap n'], ['2. ', 'Share the *final* deck', 'n']]
/** mode: raw shows the Markdown, rich the finished list, morph carries both. */
function list(sel, mode, plan = PLAN) {
  $(sel).innerHTML = plan.map(([m, t, k = '']) => {
    const tk = s => mode === 'rich' ? '' : `<span class="tk">${s}</span>`
    const strong = mode === 'raw' ? 'font-weight:400' : 'font-weight:700', it = mode === 'raw' ? '' : 'font-style:italic'
    const body = t.replace(/\*\*(.+?)\*\*/, (_, x) => `${tk('**')}<span class="st" style="${strong}">${x}</span>${tk('**')}`).replace(/\*(\w+)\*/, (_, x) => `${tk('*')}<span class="em" style="${it}">${x}</span>${tk('*')}`)
    const hd = k.includes('hd'), num = k.includes('n') && !k.includes('in')
    const bl = mode === 'raw' || hd ? '' : `<span class="bl" style="${k.includes('in') ? 'margin-left:calc(46px*var(--k))' : ''}">${num ? m.trim() : '<b></b>'}</span>`
    const hs = hd ? (mode === 'raw' ? 'font-weight:400;font-family:Inter' : 'transform:scale(1.55)') : ''
    return `<div class="row ${k.split(' ').map(x => x === 'n' ? 'num' : x).join(' ')}">${mode === 'rich' ? '' : `<span class="tk mk">${m}</span>`}${bl}<span class="tx" style="display:inline-block;${hs}">${body}</span></div>`
  }).join('')
}
function icon(sel) { $(sel).innerHTML = [[64, 78, 18, 18], [95, 81, 97, 13], [92, 119, 18, 18], [123, 121.5, 69, 13], [64, 160, 18, 18], [95, 162.5, 97, 13]].map(([x, y, w, h]) => `<u style="left:${(x - 26) / 2.04}%;top:${(y - 26) / 2.04}%;width:${w / 2.04}%;height:${h / 2.04}%"></u>`).join('') }
const split = el => { const t = el.textContent; el.innerHTML = t.split(' ').map((w, i, a) => `<span class="w">${w}${i < a.length - 1 ? ' ' : ''}</span>`).join('') }
$$('.h').forEach(split)

const show = (s, a, b) => { tl.set(s, { visibility: 'visible' }, a); if (b) tl.set(s, { visibility: 'hidden' }, b) }
const say = (s, t, o = {}) => tl.fromTo(s + ' .w', { y: 70, opacity: 0, filter: 'blur(14px)' }, { y: 0, opacity: 1, filter: 'blur(0px)', duration: .7, stagger: .07, ease: OUT, ...o }, t)
const hush = (s, t) => tl.to(s + ' .w', { y: -50, opacity: 0, filter: 'blur(12px)', duration: .24, stagger: .02, ease: 'power2.in' }, t)
const rise = (s, t, o = {}) => tl.fromTo(s, { y: 34, opacity: 0 }, { y: 0, opacity: 1, duration: .6, ease: OUT, ...o }, t)
const press = (s, t, hold = .1) => { tl.to(s, { y: 11, boxShadow: '0 0 0 1.5px rgba(20,30,40,.12),0 1px 0 #D3D5D6,0 10px 18px -8px rgba(20,40,55,.35)', background: 'linear-gradient(#F4F7FE,#E3EBFC)', duration: .06, ease: 'power2.out' }, t); if (hold) tl.to(s, { y: 0, boxShadow: '0 0 0 1.5px rgba(20,30,40,.12),0 12px 0 #D3D5D6,0 34px 50px -12px rgba(20,40,55,.35)', background: 'linear-gradient(#FFFFFF,#F1F1EF)', duration: .22, ease: 'back.out(2)' }, t + hold) }

// ---- 1. You copied this (0–4) ----
list('#chatlist', 'rich'); show('#s1', 0, 4.4)
say('#h1', .1, { stagger: .12 })
tl.to('#h1', { y: -378, duration: .9, ease: IO }, 1.3)
tl.fromTo('#chat', { y: 900 }, { y: 0, duration: 1, ease: OUT }, 1.75)
tl.fromTo('#chatlist .row', { opacity: 0, y: 26 }, { opacity: 1, y: 0, duration: .5, stagger: .09, ease: OUT }, 2)
tl.to('#s1', { x: -1920, duration: .8, ease: IO }, 3.6)

// ---- 2. And pasted this (4–8) ----
list('#rawlist', 'raw'); show('#s2', 3.6, 8.5)
tl.fromTo('#s2', { x: 1920 }, { x: 0, duration: .8, ease: IO }, 3.6)
say('#h2', 3.95)
tl.fromTo('#rawlist .row', { opacity: 0 }, { opacity: 1, duration: .01, stagger: .125 }, 4.5)
tl.to('#rawlist .tk', { color: '#D9583B', fontWeight: 700, duration: .25, stagger: .04 }, 6)
tl.to('#doc1', { x: -8, duration: .06, repeat: 5, yoyo: true, ease: 'none' }, 6)
tl.to('#doc1', { scale: 1.06, transformOrigin: '30% 40%', duration: 1.9, ease: 'power1.inOut' }, 6)

// ---- 3. The icon (8–12). It starts as the whole screen and shrinks into an icon. ----
icon('#ico1'); show('#s3', 7.55, 12.5)
tl.set('#s3', { background: 'transparent' }, 0).set('#s3', { background: '#fff' }, 8.05)
tl.fromTo('#ico1', { left: 562, top: 520, width: 16, height: 16, borderRadius: '50%' }, { left: -100, top: -520, width: 2120, height: 2120, borderRadius: '0%', duration: .5, ease: IN }, 7.48)
tl.fromTo('#ico1 u:nth-child(odd)', { scale: 0 }, { scale: 1, duration: .5, stagger: .125, ease: POP }, 8)
tl.fromTo('#ico1 u:nth-child(even)', { scaleX: 0, transformOrigin: '0 50%' }, { scaleX: 1, duration: .55, stagger: .125, ease: OUT }, 8.08)
tl.to('#ico1', { left: 400, top: 385, width: 310, height: 310, borderRadius: '22.5%', duration: .95, ease: IO }, 8.7)
say('#h3', 9.35, { duration: .8 }); rise('#sub3', 9.75)
tl.fromTo('#s3', { scale: 1 }, { scale: 1.035, duration: 2.6, ease: 'sine.inOut' }, 9.6)

// ---- 4. Copy, paste, keep (12–20) ----
list('#chat2list', 'rich'); list('#morph', 'morph'); show('#s4', 11.6, 20.05)
tl.to('#s3', { y: -1080, duration: .7, ease: IO }, 11.6)
tl.fromTo('#s4', { y: 1080 }, { y: 0, duration: .7, ease: IO }, 11.6)
say('#h4a', 12)
tl.fromTo('#chat2', { y: 300, rotationY: -16, transformPerspective: 2200 }, { y: 0, rotationY: -5, duration: 1, ease: OUT }, 11.8)
tl.fromTo(['#k4a', '#k4b'], { scale: 0, opacity: 0 }, { scale: 1, opacity: 1, duration: .5, stagger: .06, ease: POP }, 12.4)
tl.to('#sel', { height: 598, duration: .55, ease: 'power2.inOut' }, 12.5)
press('#k4a', 13.0, .2); press('#k4b', 13.06, .14)
tl.to('#chat2', { scale: .97, duration: .1, yoyo: true, repeat: 1 }, 13.05)
tl.to('#chat2', { x: 900, rotationY: 28, opacity: 0, duration: .6, ease: IN }, 13.5)
tl.to('#h4a', { opacity: .22, duration: .3 }, 13.9); say('#h4b', 13.95)
tl.fromTo('#doc2', { x: 900, rotationY: 28, transformPerspective: 2200 }, { x: 0, rotationY: -5, duration: .85, ease: OUT }, 13.95)
tl.to('#k4b', { rotationX: 90, duration: .15, ease: 'power1.in' }, 14.2)
tl.fromTo('#k4c', { rotationX: -90, opacity: 0 }, { rotationX: 0, opacity: 1, duration: .2, ease: 'power1.out' }, 14.35)
for (let i = 0; i < 4; i++) tl.set('#caret', { opacity: i % 2 }, 14.25 + i * .25)
press('#k4a', 15.5, .2); press('#k4c', 15.56, .14)
tl.set('#caret', { opacity: 0 }, 15.56)
tl.to('#h4b', { opacity: .22, duration: .3 }, 15.9); say('#h4c', 15.95)
// The words land with their Markdown, and each line turns into the real thing on an eighth note.
$$('#morph .row').forEach((r, i) => {
  const t = 16 + i * .25, q = s => [...r.querySelectorAll(s)]
  tl.fromTo(r, { opacity: 0, y: 16 }, { opacity: 1, y: 0, duration: .25, ease: 'power2.out' }, 15.56 + i * .03)
  q('.tk').forEach(k => tl.fromTo(k, { width: k.offsetWidth, opacity: 1 }, { width: 0, opacity: 0, duration: .32, ease: 'power3.inOut' }, t))
  if (i) { q('.bl').forEach(b => { const m = r.classList.contains('in') ? 52.44 : 0; tl.fromTo(b, { width: 0, marginLeft: 0 }, { width: 52.44, marginLeft: m, duration: .32, ease: 'power3.inOut' }, t) }); tl.fromTo(q('.bl b, .bl.n'), { scale: 0 }, { scale: 1, duration: .45, ease: 'back.out(3)' }, t + .12) }
  else tl.fromTo(q('.tx'), { scale: 1, fontWeight: 400 }, { scale: 1.55, fontWeight: 700, duration: .45, ease: POP }, t)
  q('.st').forEach(b => tl.set(b, { fontWeight: 400 }, 0).set(b, { fontWeight: 700 }, t + .14))
  q('.em').forEach(b => tl.set(b, { fontStyle: 'normal' }, 0).set(b, { fontStyle: 'italic' }, t + .14))
})
tl.to('#doc2', { rotationY: 0, scale: 1.05, duration: 2.4, ease: 'power2.inOut' }, 17.2)
tl.to(['#k4a', '#k4c'], { opacity: 0, y: 40, duration: .3, ease: 'power2.in' }, 16.6)

// ---- 5. Every app, one to a beat (20–24) ----
const APPS = [['Word', '#2B579A'], ['Outlook', '#1B72C0'], ['Mail', '#2C8FD6'], ['PowerPoint', '#BF4A2B'], ['Teams', '#5558AF'], ['Slack', '#5A2A5C'], ['Notes', '#A98514'], ['Pages', '#D9702B']]
list('#list5', 'rich'); show('#s5', 20, 24.4)
$('#s5bgs').innerHTML = APPS.map(a => `<div class="abs" style="inset:0;background:${a[1]}"></div>`).join('')
$('#apps').innerHTML = APPS.map(a => `<div class="h" style="left:124px;top:460px;font-size:172px;color:#fff">${a[0]}.</div>`).join('')
$$('#s5bgs>div').forEach((d, i) => { if (i) tl.fromTo(d, { clipPath: 'inset(100% 0% 0% 0%)' }, { clipPath: 'inset(0% 0% 0% 0%)', duration: .26, ease: 'power3.inOut' }, 20 + i * .5 - .13) })
$$('#apps>div').forEach((d, i) => {
  const t = 20 + i * .5
  tl.fromTo(d, { y: i ? 130 : 0, opacity: 0 }, { y: 0, opacity: 1, duration: .22, ease: 'power3.out' }, t - .06)
  if (i < 7) tl.to(d, { y: -130, opacity: 0, duration: .13, ease: 'power2.in' }, t + .37)
  tl.fromTo('#p5', { scale: 1.035 }, { scale: 1, duration: .4, ease: OUT, immediateRender: false }, t)
})

// ---- 6. Hold ⌘ (24–32) ----
const S = { text: '<path d="M4 7h22M4 13h14M4 19h22M4 25h14"/>', link: '<path d="M13 17a6 6 0 0 0 8.5 0l4-4A6 6 0 0 0 17 4.500l-2 2M17 13a6 6 0 0 0-8.500 0l-4 4A6 6 0 0 0 13 25.500l2-2"/>', pic: '<rect x="3" y="5" width="24" height="20" rx="3"/><path d="m4 22 7-7 5 5 4-4 6 6"/><circle cx="20" cy="11" r="1.500"/>', file: '<path d="M7 3h10l6 6v18H7zM17 3v6h6"/>', col: '<path d="M15 3a12 12 0 1 0 0 24c3 0 2-3 1.500-4.500S18 19 20 19h4c2 0 3-2 3-4C27 8 22 3 15 3z"/><circle cx="10" cy="12" r="1"/><circle cx="16" cy="9" r="1"/><circle cx="21" cy="13" r="1"/>' }
const ITEMS = [['text', '# Launch plan'], ['link', 'https://www.example.com/coast'], ['pic', 'Picture 640 × 400'], ['text', 'The meeting moved to Thursday at 2:30. Sa…'], ['file', 'Budget 2027.xlsx and 1 more'], ['col', '#2F7F86'], ['text', 'Thanks for the quick turnaround!'], ['text', '14 Harbor Street, Suite 3'], ['link', 'https://www.example.com/tickets']]
$('#items').innerHTML = ITEMS.map(([k, t]) => { const x = `<svg viewBox="0 0 30 30">${S[k]}</svg>${t}`; return `<div class="li" style="margin-bottom:3.500px">${x}<div class="wht">${x}</div></div>` }).join('')
show('#s6', 23.7, 32.5)
tl.fromTo('#s6', { clipPath: 'circle(0% at 12% 66%)' }, { clipPath: 'circle(125% at 12% 66%)', duration: .75, ease: 'power3.inOut' }, 23.7)
say('#h6a', 24.15)
tl.fromTo(['#k6a', '#k6b'], { y: 120, opacity: 0 }, { y: 0, opacity: 1, duration: .6, stagger: .08, ease: OUT }, 24.1)
tl.fromTo('#mail', { x: 260, opacity: 0 }, { x: 0, opacity: 1, duration: .8, ease: OUT }, 24)
tl.set('#pasted', { opacity: 0 }, 0)
press('#k6a', 25, 4.5); press('#k6b', 25.06, .14)
tl.fromTo('#pop', { scale: .86, opacity: 0, transformOrigin: '50% 30%' }, { scale: 1, opacity: 1, duration: .42, ease: 'back.out(1.5)' }, 25.5)
tl.fromTo('#mail', { filter: 'brightness(1)' }, { filter: 'brightness(.93)', duration: .3 }, 25.5)
rise('#t6a', 25.45)
hush('#h6a', 26.65); tl.to('#t6a', { opacity: 0, duration: .2 }, 26.65); say('#h6b', 26.9); rise('#t6b', 27)
const wh = $$('#items .wht'); tl.set(wh[0], { opacity: 1 }, 0)
;[27.5, 28, 28.5].forEach((t, i) => { press('#k6b', t, .12); tl.to('#hl', { y: (i + 1) * 65.5, duration: .16, ease: 'power3.out' }, t); tl.to(wh[i], { opacity: 0, duration: .08 }, t).to(wh[i + 1], { opacity: 1, duration: .08 }, t + .03) })
hush('#h6b', 29.15); tl.to('#t6b', { opacity: 0, duration: .2 }, 29.15); say('#h6c', 29.4)
tl.to('#pop', { scale: .94, opacity: 0, duration: .18, ease: 'power2.in' }, 29.5).to('#mail', { filter: 'brightness(1)', duration: .3 }, 29.6)
tl.fromTo('#pasted', { opacity: 0, y: 14, backgroundColor: 'rgba(47,111,237,.22)' }, { opacity: 1, y: 0, duration: .3, ease: OUT, immediateRender: false }, 30)
tl.to('#pasted', { backgroundColor: 'rgba(47,111,237,0)', duration: .8 }, 30.5); rise('#t6c', 30)
tl.to('#mail', { scale: 1.04, duration: 1.8, ease: 'power1.inOut' }, 30)

// ---- 7. The cards (32–40) ----
const foot = (a, i) => `<div class="cf"><span>${a}</span><span>${i ? '⌘' + i : ''}</span></div>`
const card = (tint, kind, img, body, a = '', i = 0) => `<div class="card"><div class="ch" style="background:${tint}">${kind}<small>Just now</small>${img ? `<img src="assets/${img}.png">` : ''}</div>${body}${foot(a, i)}</div>`
const B = t => `<div class="cb">${t}</div>`
const PASS = '<div class="pass"><small>GATE</small><b>B14</b><small>BOARDS</small><b style="font-size:30px;line-height:32px;margin:0">6:45 AM</b></div>'
$('#cards7').innerHTML = [
  card('#7F7030', 'Text', 'notes', B('The meeting moved to Thursday at 2:30. Same room as last time.'), '62 characters', 1),
  card('#AC5C43', 'Text', 'claude', B('# Launch plan\n\n- **Draft** the brief\n- Review with design\n  - Icons\n  - Colors'), '137 characters', 2),
  card('#4A73B3', 'Link', 'safari', '<div style="height:116px;background:linear-gradient(60deg,#55B9D0,#3F88F5 50%,#DDC546)"></div><div class="cb" style="font-weight:600;padding-top:13px">A weekend on the coast<div style="font-weight:400;color:#85888d;font-size:17px">example.com</div></div>', '', 3),
  card('#5874B4', 'Picture', 'preview', PASS, '640 × 400', 4),
  card('#5874B4', 'Color', 'preview', '<div class="abs" style="inset:70px 0 0;background:#2F7F86;color:#fff;font-size:27px;font-weight:600;display:flex;align-items:center;justify-content:center">#2F7F86</div>', '', 0),
  card('#5D6675', 'Text', '', B('Thanks for the quick turnaround! I’ll send comments by Friday.'), '62 characters', 6),
].join('')
const c7 = $$('#cards7 .card'), X = i => 32 + i * 343
c7.forEach((c, i) => gsap.set(c, { left: X(i), top: 106 }))
show('#s7', 31.6, 40.4)
tl.fromTo('#s7', { clipPath: 'inset(100% 0% 0% 0%)' }, { clipPath: 'inset(0% 0% 0% 0%)', duration: .7, ease: IO }, 31.55)
gsap.set('#k7', { position: 'absolute', left: 796, top: 480 })
tl.fromTo('#k7 .key', { scale: 0 }, { scale: 1, duration: .35, stagger: .05, ease: POP }, 31.95)
press('#k7 .key', 32.45, .15); tl.to('#k7', { opacity: 0, scale: .8, transformOrigin: '164px 48px', duration: .2 }, 32.75)
say('#h7a', 32.7)
tl.fromTo('#shelf', { y: 720, rotationX: -24, transformPerspective: 1800, transformOrigin: '50% 100%' }, { y: 0, rotationX: 0, duration: .95, ease: OUT }, 32.6)
tl.fromTo(c7, { y: 260, opacity: 0 }, { y: 0, opacity: 1, duration: .75, stagger: .07, ease: 'back.out(1.2)' }, 32.8)
tl.fromTo('#ring7', { opacity: 0 }, { opacity: 1, duration: .1 }, 33.5)
;[34, 34.5, 35].forEach((t, i) => tl.to('#ring7', { x: (i + 1) * 343, duration: .22, ease: 'power3.out' }, t))
tl.to('#ring7', { x: 0, duration: .22, ease: 'power3.out' }, 35.5)
hush('#h7a', 35.6); say('#h7b', 35.9)
tl.set('#ph', { opacity: 0 }, 36.5)
;['g', 'ga', 'gat', 'gate'].forEach((s, i) => tl.set('#q', { textContent: s }, 36.5 + i * .125)); tl.set('#q', { textContent: '' }, 0)
c7.forEach((c, i) => { if (i !== 3) tl.to(c, { opacity: 0, scale: .8, duration: .28, ease: 'power2.in' }, 36.9 + i * .02) })
tl.to('#ring7', { opacity: 0, duration: .1 }, 36.9)
tl.set(c7[3].querySelector('.cf span:last-child'), { textContent: '⌘1' }, 37.05); tl.to(c7[3], { left: X(0), duration: .55, ease: IO }, 37.05); tl.to('#ring7', { opacity: 1, duration: .15 }, 37.6)
hush('#h7b', 37.65); say('#h7c', 37.9)
tl.to('#shelf', { scale: 1.5, x: 440, y: 40, transformOrigin: '0% 50%', duration: 1.1, ease: IO }, 37.6)

// ---- 8. Several at once (40–44) ----
const PARTS = [card('#AC5C43', 'Text', 'claude', B('- **Draft** the brief\n- Review with design'), '41 characters'), card('#7F7030', 'Text', 'notes', B('Same room as last time.'), '23 characters'), card('#5D6675', 'Text', '', B('1. Send invites\n2. Share the *final* deck'), '41 characters')]
$('#cards8').innerHTML = PARTS.map((c, i) => `<div class="abs p8" style="left:${329.5 + i * 470}px;top:460px;width:321px;height:318px">${c}<div class="ring" style="inset:-6px"></div><div class="badge" style="left:16px;top:12px;color:${["#AC5C43","#7F7030","#5D6675"][i]}">${i + 1}</div></div>`).join('')
list('#onelist', 'rich', [['- ', '**Draft** the brief'], ['- ', 'Review with design']])
$('#onelist').innerHTML += '<div class="row">Same room as last time.</div>'
{ const d = document.createElement('div'); d.id = 'tmp'; document.body.append(d); list('#tmp', 'rich', [['1. ', 'Send invites', 'n'], ['2. ', 'Share the *final* deck', 'n']]); $('#onelist').innerHTML += d.innerHTML; d.remove() }
show('#s8', 39.65, 44.5)
tl.fromTo('#s8', { x: 1920 }, { x: 0, duration: .7, ease: IO }, 39.65); tl.to('#s7', { x: -600, duration: .7, ease: IO }, 39.65)
say('#h8a', 40)
tl.fromTo('.p8', { y: 500, scale: 1.3, rotation: i => [-9, 3, 10][i] }, { y: 0, rotation: 0, duration: .75, stagger: .06, ease: OUT }, 39.85)
$$('.p8').forEach((p, i) => { const t = 40.5 + i * .5; tl.fromTo(p.querySelector('.ring'), { opacity: 0 }, { opacity: 1, duration: .06 }, t); tl.fromTo(p.querySelector('.badge'), { scale: 0 }, { scale: 1, duration: .35, ease: 'back.out(3)' }, t); tl.fromTo(p.querySelector('.ch'), { paddingLeft: 18 }, { paddingLeft: 76, duration: .25, ease: 'power3.out' }, t); tl.to(p, { scale: 1.36, duration: .08, yoyo: true, repeat: 1 }, t) })
hush('#h8a', 41.75); say('#h8b', 42)
tl.to('.p8', { left: 800, top: 520, scale: .6, rotation: i => (i - 1) * 8, duration: .42, ease: IN }, 41.62).to('.p8', { opacity: 0, duration: .08 }, 42)
tl.fromTo('#one', { scale: .4, opacity: 0 }, { scale: 1, opacity: 1, duration: .55, ease: 'back.out(1.3)' }, 42)
tl.fromTo('#onelist .row', { opacity: 0, y: 24 }, { opacity: 1, y: 0, duration: .4, stagger: .09, ease: OUT }, 42.15)

// ---- 9. Links (44–48) ----
const TRK = '?utm_source=newsletter&fbclid=IwAR2xK9'
$('#trk').innerHTML = [...TRK].map(c => `<span style="display:inline-block">${c}</span>`).join('')
show('#s9', 43.65, 48.2)
tl.to('#s8', { y: -400, duration: .7, ease: IO }, 43.65); tl.fromTo('#s9', { y: 1080 }, { y: 0, duration: .7, ease: IO }, 43.65)
say('#h9a', 44); tl.fromTo('#url', { scaleX: .3, opacity: 0 }, { scaleX: 1, opacity: 1, duration: .7, ease: OUT }, 44.1)
tl.to('#trk span', { opacity: .55, duration: .12, yoyo: true, repeat: 3 }, 45)
{ const n = TRK.length; $$('#trk span').forEach((s, i) => tl.to(s, { y: ((i * 37) % 11 - 5) * 14, x: 30 + (i * 53) % 90, rotation: ((i * 29) % 13 - 6) * 12, opacity: 0, duration: .45, ease: 'power2.in' }, 45.6 + (n - i) * .009)) }
{ const w = $('#trk').offsetWidth; tl.fromTo('#trk', { width: w }, { width: 0, duration: .55, ease: IO }, 46.1) }
tl.to('#url', { left: 660, width: 600, duration: .55, ease: IO }, 46.1); tl.to('#url', { scale: 1.12, duration: .5, ease: POP }, 46.55); rise('#t9', 46.2)

// ---- 10. Private (48–54) ----
show('#s10', 47.75, 54.1)
tl.fromTo('#s10', { opacity: 0 }, { opacity: 1, duration: .25 }, 47.75)
tl.fromTo('#pw', { scale: .7, opacity: 0, rotationY: 40, transformPerspective: 1400 }, { scale: 1.2, opacity: 1, rotationY: 0, duration: .9, ease: OUT }, 48)
say('#h10a', 48.3, { stagger: .1 }); rise('#t10', 48.9)
let seed = 7; const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647
$('#dust').innerHTML = Array.from({ length: 380 }, () => { const x = rnd(), y = rnd(); return `<div class="abs" data-x="${x}" style="left:${767 + x * 385}px;top:${208 + y * 382}px;width:7px;height:7px;border-radius:50%;background:${y < .22 ? '#6E8A7D' : '#E8EAEB'};opacity:0"></div>` }).join('')
tl.to('#pw', { clipPath: 'inset(0% 0% 0% 100%)', duration: .6, ease: 'power1.inOut' }, 50).set('#pw', { clipPath: 'inset(0% 0% 0% 0%)' }, 0)
$$('#dust>div').forEach(d => { const t = 50 + d.dataset.x * .55; tl.set(d, { opacity: .95 }, t); tl.to(d, { x: 60 + rnd() * 260, y: -40 - rnd() * 240, scale: .1, opacity: 0, duration: .5 + rnd() * .6, ease: 'power1.out' }, t) })
hush('#h10a', 51.1); tl.to('#t10', { opacity: 0, duration: .2 }, 51.1)
;['#n1', '#n2', '#n3'].forEach((s, i) => { say(s, 51.45 + i * .5, { duration: .5 }) })

// ---- 11. The end (54–62) ----
icon('#ico2'); show('#s11', 53.7)
tl.fromTo('#s11', { clipPath: 'circle(0% at 50% 50%)' }, { clipPath: 'circle(80% at 50% 50%)', duration: .6, ease: 'power3.in' }, 53.45).set('#s11', { visibility: 'visible' }, 53.45)
tl.fromTo('#ico2', { scale: 0, rotation: -14 }, { scale: 1, rotation: 0, duration: .8, ease: 'back.out(1.6)' }, 54)
tl.fromTo('#ico2 u:nth-child(odd)', { scale: 0 }, { scale: 1, duration: .45, stagger: .125, ease: POP }, 54.3)
tl.fromTo('#ico2 u:nth-child(even)', { scaleX: 0, transformOrigin: '0 50%' }, { scaleX: 1, duration: .5, stagger: .125, ease: OUT }, 54.38)
say('#h11', 54.5, { duration: .9 }); rise('#t11', 55.5)
tl.fromTo('#u11', { scale: .8, opacity: 0 }, { scale: 1, opacity: 1, duration: .55, ease: POP }, 56.5); rise('#v11', 57)
tl.fromTo('#s11', { scale: 1 }, { scale: 1.04, duration: 5.6, ease: 'sine.inOut' }, 56.4); tl.to('#s11', { opacity: 0, duration: .7, ease: 'power1.inOut' }, 61.3)
tl.set({}, {}, LENGTH)
tl.progress(1).progress(0)
window.LENGTH = LENGTH; window.seek = t => tl.time(t)
if (location.hash === '#play') tl.play()
