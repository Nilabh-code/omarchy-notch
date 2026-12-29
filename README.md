# Notch

A top-center prompt pill for [Omarchy](https://omarchy.org) (Hyprland + the
Quickshell shell). One pill, the whole loop:

- **Input mode** — summon it with a hotkey anywhere, type a prompt, hit Enter.
  The prompt is delivered straight into an OpenCode session through the
  OpenCode API, so you never change windows to command your agent.
- **Agent routing** — prefix any prompt with `hey <agent>` to run it through
  a different AI instead (Hermes and its profiles, Claude, Codex); a bare
  `hey <agent>` pins that agent for every following prompt. See below.
- **Session picker** — `Tab` cycles which session receives the prompt
  (the `◈` label shows the current target).
- **Rich output bubbles** — anything can pop a wrapped, scrollable answer
  card with a copy button (`omarchy-shell notch show "long text"`); short
  one-liners still auto-hide after a few seconds.
- **Live progress cards** — `omarchy-shell notch progress "…"` shows a card
  that stays on screen and refreshes in place while a long job runs;
  `notch done "…"` replaces it with the final result.
- **Clickable question cards** — `omarchy-shell notch ask "approve this?"
  '[{"label":"approve","cmd":"…"},{"label":"deny","cmd":"…"}]'` pops a card
  with up to 3 action buttons; clicking one runs its shell command.
- **Bubble history** — every bubble you receive is logged to
  `~/.config/omarchy/notch-state/history.jsonl`; `Ctrl + H` (or
  `omarchy-shell notch history`) opens the last 30, click an entry to re-show
  it.
- **Voice dictation** — the 🎤 button in the pill starts/stops Superwhisper;
  with auto-paste on, your words commit straight into the input.
- **Job notifier** — `notch-done "label" -- cmd …` runs a long command and
  pops a ✅/❌ bubble with the duration when it finishes.
- **Settings** — `Ctrl + S` inside the pill: accent color, pill width, top
  margin, opacity. Persisted to `~/.config/omarchy/notch-state/`.

| input | typing | output bubble |
|---|---|---|
| ![input](docs/input.png) | ![typing](docs/typing.png) | ![bubble](docs/bubble.png) |

## Agent routing — `hey <agent>`

The router lives in `bin/notch-agent.py` (install it anywhere on your `PATH`
as `notch-agent`; the QML looks for it at `~/.local/bin/notch-agent`). Any
prompt starting with `hey` is handed to it instead of the OpenCode session:

| you type | what happens |
|---|---|
| `hey hermes <prompt>` | runs `hermes chat` (default profile) |
| `hey orchestrator <prompt>` | runs the `orchestrator` Hermes profile |
| `hey design 3d bot <prompt>` | runs the `design3d` Hermes profile (suffixes like `bot`/`agent`/`ai` are stripped; spaces in profile names are fine) |
| `hey claude <prompt>` | runs `claude -p` |
| `hey codex <prompt>` | runs `codex exec` |
| `hey frost <prompt>` | **instant local answer** — Cyber-Frost-35B via basalt/rhyolite on `127.0.0.1:8080` (no cloud, ~0.5s; needs the server running) |
| `hey opencode <prompt>` | hands the prompt to the OpenCode session (the normal flow) |
| `hey <agent>` (nothing else) | **pins** that agent — every following prompt goes to it until you pin another (or `hey opencode`) |

The pinned agent shows up as the green label on the pill's right side while
sending; answers appear as the usual notch bubbles (one-liners auto-hide,
multi-line answers stay as a card with a copy button). Unknown agents are
rejected with a hint, never guess-routed.

```sh
# router CLI (also usable standalone)
notch-agent "hey hermes what is 2+2?"     # -> answer on stdout
notch-agent "hey design3d"                # -> pins the profile, 📌 on stdout
```

Exit codes: `0` success (stdout = answer/confirmation), `1` error
(⚠ message), `3` opencode handoff (stdout = the extracted prompt — the QML
delivers that to the session instead).

## Companion: Draw

`draw/` is a second, optional plugin: a fullscreen annotation layer so you can
draw pens strokes, arrows and boxes over *anything* on your screen — like the
boxes and arrows in a screenshot you are explaining to someone.

| keys | action |
|---|---|
| `Super + Shift + D` | toggle draw mode |
| `1` / `2` / `3` | pen / arrow / rectangle |
| `V` | cycle stroke color |
| `C` | clear all strokes |
| `Esc` | keep strokes on screen, release the mouse |

While draw mode is off the layer is fully transparent and click-through, so
annotations just sit on the desktop without blocking anything.

## Companion: Virtual Cursors

`cursors/` is a third optional plugin: one named, colored pointer per agent,
so parallel bots (a Blender bot and a food bot, say) never fight over the one
real mouse. Each agent initializes its cursor (`cursor_init` over the
[desktop-control MCP](https://github.com/Nilabh-code/desktop-control)), moves
it visually with `cursor_move`, and clicks/types through its own slot while a
device lock serializes real gestures. The overlay is paint-only and never
blocks input.

```sh
omarchy-shell cursors add <name> <color> <x> <y>
omarchy-shell cursors move <name> <x> <y>
omarchy-shell cursors remove <name>
omarchy-shell cursors clear
```

## Install

1. Copy the plugin folders to your user plugins:

   ```sh
   cp -r . ~/.config/omarchy/plugins/nilabh.notch        # this repo is the notch
   cp -r draw ~/.config/omarchy/plugins/nilabh.draw      # optional companion
   cp -r cursors ~/.config/omarchy/plugins/nilabh.cursors # optional companion
   ```

2. Enable them so the shell mounts them:

   ```sh
   omarchy plugin enable nilabh.notch
   omarchy plugin enable nilabh.draw
   omarchy plugin enable nilabh.cursors
   ```

3. Bind hotkeys in `~/.config/hypr/bindings.lua`:

   ```lua
   o.bind("SUPER + N", "Notch", "omarchy-shell notch toggle")
   o.bind("SUPER + SHIFT + D", "Draw", "omarchy-shell draw toggle")
   ```

4. Reload Hyprland (`hyprctl reload`). The shell picks the overlays up on the
   next `omarchy restart shell` if it was already running.

## Usage

| action | how |
|---|---|
| summon / dismiss | `Super + N` (or `omarchy-shell notch toggle`) |
| send prompt | type, then **Enter** |
| newline in prompt | **Shift + Enter** |
| cycle target session | **Tab** |
| settings | **Ctrl + S** |
| dismiss without sending | **Esc**, or click outside |
| pop an answer bubble | `omarchy-shell notch show "<text>"` |
| hide a bubble early | `omarchy-shell notch hide` |

Input delivery targets the session you pick with `Tab`; with no sessions
detected it falls back to the most recently updated OpenCode session in
`$HOME`.

## IPC surface

```sh
omarchy-shell notch toggle   # show/hide the input pill
omarchy-shell notch open     # show the input pill
omarchy-shell notch close    # hide whatever is showing
omarchy-shell notch show "text"   # pop an output bubble (rich if multiline)
omarchy-shell notch hide     # hide the bubble early
omarchy-shell notch progress "text"   # live progress card (stays open, refresh in place)
omarchy-shell notch done "text"       # replace the progress card with the result
omarchy-shell notch ask "question" '[{"label":"approve","cmd":"shell cmd"}]'   # clickable buttons
omarchy-shell notch history  # open the bubble history view

omarchy-shell draw toggle    # toggle the annotation layer
omarchy-shell draw clear     # wipe all strokes
omarchy-shell draw hide      # hide the layer entirely
```

## Job notifier: `notch-done`

`bin/notch-done` wraps any long command and pings the notch when it ends:

```sh
notch-done "video render" -- node render.js --spec specs/x.json   # ✅/❌ bubble + duration
notch-done "scan done for example.com"                            # ping only
```

Install it on your `PATH` (`ln -s …/bin/notch-done ~/.local/bin/notch-done`).
It exits with the command's own exit code, so it composes with scripts.

## Optional: let your coding agent pop bubbles

If you drive your desktop through an MCP server, give it a `show_bubble` tool
that shells out to the same IPC:

```js
case "show_bubble": {
  const r = await run("omarchy-shell", ["notch", "show", String(args.text || "")]);
  return { content: [{ type: "text", text: r.code === 0 ? "Bubble shown on screen" : "Bubble failed" }] };
}
```

Then answers can appear on screen as bubbles — one line, or a rich card for
multi-line text — instead of lines of chat.

## Requirements

- Omarchy shell (the Quickshell-based bar/overlay stack)
- Hyprland
- [OpenCode](https://opencode.ai) running (only needed for input delivery)

## License

MIT