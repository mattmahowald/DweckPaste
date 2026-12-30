# The DweckPaste film

`DweckPaste.mp4` is a 62-second film of how the app works: 1920 × 1080, 60 frames a second, with sound. It plays at [dweckpaste.app/film](https://dweckpaste.app/film/), because GitHub won’t play a video this big.

Everything in it is made by the code here. The windows and cards are redrawn from the app's own look with made-up content, and the music is synthesized by `music.py`, so there are no samples or stock tracks to license.

| | |
|---|---|
| `film.html`, `film.js` | The scenes, and one timeline that moves them. Open `film.html#play` in a browser to watch it without sound |
| `music.py` | The soundtrack and the key clicks, on the same clock: 120 BPM, so a beat is half a second |
| `render.cjs` | Draws every frame. `node render.cjs --stills out 16.5 34` saves single frames to look at |
| `build.sh` | Makes the film. Takes a few minutes |

If you move a scene, move its sounds in `music.py` too.

The main README shows `docs/film.gif`, a silent preview cut from 4.4–11.4 s and 12.3–19.5 s of the film. Make it again if those scenes change.
