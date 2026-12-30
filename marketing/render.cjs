// Usage: node render.cjs out.mp4 [scale]           the whole film, silent, at 1080p. Drawn at [scale] times that, then shrunk
//        node render.cjs --stills dir t1 t2 ...    single frames to look at
const { chromium } = require('playwright'), { spawn } = require('child_process'), fs = require('fs'), path = require('path')
const FPS = 60, WORKERS = 4
async function open(scale) {
  const b = await chromium.launch({ args: ['--allow-file-access-from-files'] })
  const p = await b.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: scale })
  p.on('pageerror', e => { console.error(e); process.exit(1) })
  await p.goto('file://' + path.join(__dirname, 'film.html')); await p.evaluate(() => document.fonts.ready)
  return { b, p }
}
const shot = async (p, t, o) => { await p.evaluate(t => { seek(t) }, t); return p.screenshot(o) }
;(async () => {
  const a = process.argv.slice(2)
  if (a[0] === '--stills') {
    const { b, p } = await open(1); fs.mkdirSync(a[1], { recursive: true })
    for (const t of a.slice(2)) await shot(p, +t, { path: `${a[1]}/${(+t).toFixed(2).padStart(5, '0')}.png` })
    return b.close()
  }
  const scale = +(a[1] || 2), probe = await open(1), total = Math.round(await probe.p.evaluate(() => LENGTH) * FPS); await probe.b.close()
  // Short chunks in a shared queue, so no worker is left with all the slow scenes.
  const CHUNK = 60, chunks = Array.from({ length: Math.ceil(total / CHUNK) }, (_, i) => i), name = c => `${a[0]}.${String(c).padStart(3, '0')}.mkv`
  const all = chunks.map(name); let reused = 0
  await Promise.all(Array.from({ length: WORKERS }, async () => {
    const { b, p } = await open(scale); let last = '', jpeg
    while (chunks.length) {
      const c = chunks.shift(), f = spawn('ffmpeg', ['-v', 'error', '-y', '-f', 'image2pipe', '-c:v', 'mjpeg', '-r', FPS, '-i', '-', '-vf', 'scale=1920:1080:in_color_matrix=bt601:in_range=pc:out_color_matrix=bt709:out_range=tv:flags=area+accurate_rnd+full_chroma_int,format=yuv420p', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '8', name(c)], { stdio: ['pipe', 'inherit', 'inherit'] })
      const done = new Promise((ok, no) => f.on('close', x => x ? no(Error('ffmpeg ' + x)) : ok()))
      for (let i = c * CHUNK; i < Math.min(total, (c + 1) * CHUNK); i++) {
        // A frame whose page is the same as the one before looks the same, so it isn't drawn again.
        const now = await p.evaluate(t => { seek(t); return document.getElementById('stage').outerHTML }, i / FPS)
        if (now !== last) { jpeg = await p.screenshot({ type: 'jpeg', quality: 96 }); last = now } else reused++
        if (!f.stdin.write(jpeg)) await new Promise(r => f.stdin.once('drain', r))
      }
      f.stdin.end(); await done
      if (c % 8 === 0) console.log(`${c * CHUNK} of ${total}`)
    }
    await b.close()
  }))
  console.log(`${reused} frames reused`)
  fs.writeFileSync(a[0] + '.txt', all.map(p => `file '${path.resolve(p)}'`).join('\n'))
  await new Promise(r => spawn('ffmpeg', ['-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', a[0] + '.txt', '-c', 'copy', a[0]], { stdio: 'inherit' }).on('close', r))
  all.concat(a[0] + '.txt').forEach(p => fs.unlinkSync(p))
})()
