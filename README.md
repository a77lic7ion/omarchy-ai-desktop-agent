# AI Desktop Agent

A desk robot that sits at the bottom of the screen and reacts to **Hermes** and
**OpenCode** sessions:

- **working** — an agent is running a tool / turn
- **waiting** — the agent needs your input (e.g. an OpenCode permission prompt)
- **done** — a turn finished (rings the bell, held briefly)
- **idle** — session ended; the pet hides itself

## Install

From the marketplace:

```sh
omarchy plugin add https://github.com/a77lic7ion/omarchy-ai-desktop-agent.git --enable
```

If the bar button is not already visible, add `ai.desktop-agent` to a section of
`bar.layout` in `~/.config/omarchy/shell.json` and run `omarchy restart shell`.

The plugin lives at `~/.config/omarchy/plugins/ai.desktop-agent/` and is already
registered in `~/.config/omarchy/shell.json` (services list + right bar section).
Enable/disable via the bell button in the bar, or:

```sh
omarchy-shell agent-pet toggle          # master switch
omarchy-shell agent-pet state           # full status JSON
omarchy-shell agent-pet send '{"agent":"hermes","session":"x","state":"working"}'
```

## How it hears events

Two bridges push JSON lines to a Unix socket (`$XDG_RUNTIME_DIR/agent-pet/events.sock`):

1. **Hermes** — shell hooks in `~/.hermes/config.yaml` run
   `hooks/hermes/agent-pet-hook.sh` on `pre_tool_call`, `post_tool_call`,
   `pre_verify`, `stop`, `subagent_stop`, `session_start`, `session_end`.
2. **OpenCode** — the plugin at `~/.config/opencode/plugins/agent-pet/index.ts`
   subscribes to session events and classifies them (no npm deps).

The `bin/pet-event` helper sends a one-shot event from a shell.

## Visibility and controls

The pet appears **only while a Hermes or OpenCode turn is actively working**.
Completed turns, `doneHold`/`restTtl` and disabled state all keep it hidden.
Right-click the robot to dismiss it until the next busy event. Drag it anywhere
on screen; left-drag throws it, gravity lands it on the floor.

```sh
omarchy-shell agent-pet state              # current state
omarchy-shell agent-pet setEnabled off     # hide and silence it
omarchy-shell agent-pet setEnabled on
omarchy-shell agent-pet setSound off       # keep the robot, silence the bell
omarchy-shell agent-pet setSound on
omarchy-shell agent-pet dismiss            # same as right-click
```

All changes persist to `~/.config/agent-pet/config.json`, which you can also
edit directly.

## Pets and sounds

Three pet designs ship: **Agent Orc**, **Agent AI-E** and **AI Paperclip**.
The panel's Agent row switches the active pet; with random-agent mode on, it
picks one of the three for each turn.

Sounds are per-pet. Open the panel, select a pet, and choose start, waiting and
completion cues; these write `agentSounds` for that pet in
`~/.config/agent-pet/config.json` and override the global cues. **Reset to
global** removes that pet's overrides. Random mode uses the selected pet's
overrides, so each pet can have its own defaults. `Agent bell` previews the
selected pet's completion file.

## Remove

```sh
omarchy plugin disable ai.desktop-agent
omarchy plugin remove ai.desktop-agent
```

Then remove the id from `plugins[]` and `bar.layout` in
`~/.config/omarchy/shell.json` if it is still there, and restart the shell. The
two event bridges are external to the plugin and are left behind on purpose so a
reinstall works instantly — remove them by hand if you want a complete clean-up:
the `~/.hermes/config.yaml` shell hooks pointing at
`hooks/hermes/agent-pet-hook.sh`, and the OpenCode plugin at
`~/.config/opencode/plugins/agent-pet/`.

## Config

Defaults in `assets/config.json`, overridable per-user at
`~/.config/agent-pet/config.json`:

| key           | default | meaning                                       |
|---------------|---------|-----------------------------------------------|
| `size`        | 280     | pet canvas width (px)                         |
| `enabled`     | true    | master switch: shows the pet and allows sound |
| `sound`       | true    | master bell switch ("false" = silent)         |
| `screen`      | ""      | screen name; empty = first screen             |
| `layer`       | "top"   | `top` or `overlay`                            |
| `gravity`     | 1400    | fall acceleration (px/s²)                     |
| `throwPower`  | 1.0     | drag-throw multiplier                         |
| `bottomMargin`| 0       | clearance above the floor (e.g. dock height)  |
| `sessionTtl`  | 900     | forget a session after N s                    |
| `workingTtl`  | 90      | stop showing "working" after N s of silence   |
| `doneHold`    | 4       | show the bell pose for N s                    |
| `startX`      | 0.5     | initial horizontal position (0..1)            |
| `autoHide`    | true    | hide pet when no agent session is live        |
| `restTtl`     | 900     | legacy (visibility is now busy-only)          |
| `bellRings`   | 3       | bell rings total per finish (1 now + repeats) |
| `bellInterval`| 300     | seconds between repeat bell rings             |
| `bellSound`   | ""      | wav path ("off" = silent; "" = bundled assets/bell.wav) |
| `bellVolume`  | 0.9     | bell volume 0.0–1.0                           |
| `agentSounds` | {}      | per-pet overrides, e.g. `{"agent-paperclip":{"startSound":"...","waitingSound":"...","completionSound":"..."}}`; written by the panel |
