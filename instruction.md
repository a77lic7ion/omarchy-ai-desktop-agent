# Sprite set instructions — AI Desktop Agent

This file is for an agent that can **generate images/video**. Its job is to
produce a replacement set of three animations for the desk robot in this plugin.
It must follow the contract below exactly. Do **not** change any QML code.

## 0. What the plugin actually loads

`Pet.qml` loads three files by fixed name:

```
~/.config/omarchy/plugins/ai.desktop-agent/assets/webp/
├── waiting.webp     # idle / resting pose
├── working.webp     # shown while Hermes or OpenCode is busy
├── done.webp        # finish pose (brief)
└── manifest.json    # informational only: {"fps": 15, "width": 480}
```

`AnimatedImage` plays them with `playing: true`, `cache: false`. Swapping the
files changes the pet on the next reload; no code change is needed.

## 1. Hard contract — match these numbers exactly

Every frame of every WebP:

| Property | Required value |
|---|---|
| Canvas | **480 × 270 px** (16:9) |
| Colour mode | **RGBA**, transparent background |
| Frame rate | **15 fps** (manifest says 15; encode at 15) |
| Duration | **3–5 s** → 45–75 frames per pose |
| Subject content box | **x = 149…330 (181 px wide), y = 0…247 (247 px tall)** |
| Feet baseline | **y = 247** (feet/bottom of subject touches this line) |
| Transparent area | Everything outside the subject box must be alpha 0 |
| Looping | Seamless: last frame flows into first frame |

Why: `Pet.qml` derives the clickable/draggable `hitArea` from these exact
constants (`149/480`, `181/480`, `247/270`) and computes the floor from the
canvas height. If the art is bigger, smaller or offset, the robot will look
wrong and **input will miss it**. Resize the art to fit this box — never change
the QML constants.

Reference measurements from the current, working set:
`waiting.webp` 480×270 RGBA, 34 frames; `working.webp` 88 frames;
`done.webp` 29 frames. Alpha bounding box is `(148, 0, 328, 246)` — i.e. the
existing art lands within 1 px of the contract. Match that footprint.

## 2. Prompt for the image/video generator

Use one prompt per pose, changing only the action. Example for `working`:

> A small friendly robot-cat desk companion, full body visible, standing
> upright, typing on a tiny glowing keyboard with both paws, cheerful focused
> expression, clean flat vector-to-3D hybrid style, soft rim light, bold simple
> silhouette, **centered in frame**, feet near the bottom edge, plain pure
> green (#00FF00) background, no floor, no shadow, no text, no watermark, no
> border, 16:9 composition, 4 seconds, smooth loop, consistent character design.

For `waiting`: idle, gentle breathing, blinking, paws at sides or relaxed.
For `done`: a short celebratory/acknowledgement gesture (small nod, wave, or
happy blink) that returns to the idle pose.

Rules for the generator:

- Generate at **1024 × 576** (or 1280 × 720) with a **flat pure green**
  background — video models rarely output alpha, so we key it out.
- Keep the **same character model/detail/palette across all three poses**.
  The silhouette must stay inside the same box or the hit area will not line up.
- No camera movement, no zoom, no panning. Static camera, animated subject.
- No extra objects on screen. No ground plane. No captions.

## 3. From generated video to plugin frames

Work in a scratch directory; do not overwrite the live files until validated.

```sh
mkdir -p ~/Work/pet-set/{src,frames,out}
# save the three generated videos as src/waiting.mp4, src/working.mp4, src/done.mp4
```

### 3.1 Extract + key out the green background

```sh
for pose in waiting working done; do
  mkdir -p "~/Work/pet-set/frames/$pose"
  ffmpeg -y -i "$HOME/Work/pet-set/src/$pose.mp4" \
    -vf "fps=15,scale=1024:576,chromakey=color=0x00FF00:similarity=0.10:blend=0.03,format=rgba" \
    "$HOME/Work/pet-set/frames/$pose/raw_%03d.png"
done
```

If the key leaves green fringes, increase `similarity` slightly or add
`despill=green` before `format=rgba`.

### 3.2 Place every frame into the exact 480×270 contract

Save this as `~/Work/pet-set/place.py` and run it once per pose. It crops the
subject, fits it into the 181×247 content box **without stretching**, anchors
the feet at y=247, and pastes onto a transparent 480×270 canvas.

```python
import sys
from pathlib import Path
from PIL import Image

pose = sys.argv[1]
src = Path.home() / "Work/pet-set/frames" / pose
out = Path.home() / "Work/pet-set/out" / pose
out.mkdir(parents=True, exist_ok=True)

BOX_X, BOX_W, FOOT_Y, BOX_H = 149, 181, 247, 247

for i, path in enumerate(sorted(src.glob("raw_*.png"))):
    im = Image.open(path).convert("RGBA")
    alpha = im.getchannel("A")
    bbox = alpha.getbbox()
    if not bbox:                      # fully keyed frame — keep a blank frame
        frame = Image.new("RGBA", (480, 270), (0, 0, 0, 0))
    else:
        subject = im.crop(bbox)
        scale = min(BOX_W / subject.width, BOX_H / subject.height)
        new = (max(1, round(subject.width * scale)),
               max(1, round(subject.height * scale)))
        subject = subject.resize(new, Image.LANCZOS)
        frame = Image.new("RGBA", (480, 270), (0, 0, 0, 0))
        x = BOX_X + (BOX_W - new[0]) // 2
        y = FOOT_Y - new[1]
        frame.paste(subject, (x, y), subject)
    frame.save(out / f"{i:03d}.png")
print(f"{pose}: {len(list(out.glob('*.png')))} frames")
```

```sh
for pose in waiting working done; do python3 ~/Work/pet-set/place.py "$pose"; done
```

### 3.3 Trim to 45–75 frames and encode animated WebP

If a 4 s clip produced 60 frames, keep 45–60. Loop-smooth by making the last
few frames match the first few.

```sh
for pose in waiting working done; do
  ffmpeg -y -framerate 15 -start_number 0 \
    -i "$HOME/Work/pet-set/out/$pose/%03d.png" \
    -loop 0 -pix_fmt rgba \
    "$HOME/Work/pet-set/out/$pose.webp"
done
```

## 4. Validate before installing

```python
from PIL import Image
from pathlib import Path
for pose in ("waiting", "working", "done"):
    p = Path.home() / "Work/pet-set/out" / f"{pose}.webp"
    im = Image.open(p)
    frames = getattr(im, "n_frames", 1)
    im.seek(0)
    bbox = im.convert("RGBA").getchannel("A").getbbox()
    print(pose, im.size, im.mode, f"{frames} frames", "alpha bbox", bbox)
    assert im.size == (480, 270), "wrong canvas"
    assert im.mode == "RGBA", "must have alpha"
    assert 45 <= frames <= 75, "wrong length"
    assert bbox and bbox[0] >= 148 and bbox[2] <= 330 and bbox[3] <= 247, "outside content box"
```

Also eyeball one frame per pose: feet on the same line, silhouette width
consistent, no green fringe, transparent corners.

## 5. Install / switch pets

Keep the original set safe:

```sh
mkdir -p ~/.config/omarchy/plugins/ai.desktop-agent/assets/webp/original
cp ~/.config/omarchy/plugins/ai.desktop-agent/assets/webp/{waiting,working,done}.webp \
   ~/.config/omarchy/plugins/ai.desktop-agent/assets/webp/original/
```

Install the new set:

```sh
cp ~/Work/pet-set/out/{waiting,working,done}.webp \
   ~/.config/omarchy/plugins/ai.desktop-agent/assets/webp/
omarchy restart shell
omarchy-shell agent-pet state
```

To switch between designs later, keep each set in its own folder
(`~/Work/pet-sets/<name>/`) and copy the chosen three files in. The plugin
always reads the same filenames, so no manifest or code edit is needed.

## 6. Things the agent must NOT do

- Do not edit `Pet.qml`, `PetWindow.qml`, `Service.qml` or `manifest.json`.
- Do not change the canvas size, content box, or feet baseline — scale the art.
- Do not ship opaque/black/green backgrounds; alpha must be 0 outside the art.
- Do not include text, logos, watermarks, shadows outside the box, or props.
- Do not make the three poses different characters or different proportions.
- Do not add new filenames — the plugin only reads `waiting/working/done.webp`.
