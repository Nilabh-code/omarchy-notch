# Notch

A top-center prompt pill for [Omarchy](https://omarchy.org) (Hyprland + the
Quickshell shell). Two modes, one pill:

- **Input mode** — summon it with a hotkey anywhere, type a prompt, hit Enter.
  The prompt is delivered straight into your most recent OpenCode session
  through the OpenCode API, so you never change windows to command your agent.
- **Output bubble mode** — any process (an agent, a script) can pop a one-line
  bubble on screen to answer you quickly:
  `omarchy-shell notch show "some answer"`. It hides itself after a few
  seconds, never steals the keyboard, and never blocks clicks.

| input | typing | output bubble |
|---|---|---|
| ![input](docs/input.png) | ![typing](docs/typing.png) | ![bubble](docs/bubble.png) |

## Install

1. Copy this folder to your user plugins:

   ```sh
   cp -r . ~/.config/omarchy/plugins/nilabh.notch
   ```

2. Enable it so the shell mounts it:

   ```sh
   omarchy plugin enable nilabh.notch
   ```

3. Bind a hotkey in `~/.config/hypr/bindings.lua`:

   ```lua
   o.bind("SUPER + N", "Notch", "omarchy-shell notch toggle")
   ```

4. Reload Hyprland (`hyprctl reload`). The shell picks the overlay up on the
   next `omarchy restart shell` if it was already running.

## Usage

| action | how |
|---|---|
| summon / dismiss | `Super + N` (or `omarchy-shell notch toggle`) |
| send prompt | type, then **Enter** |
| newline in prompt | **Shift + Enter** |
| dismiss without sending | **Esc**, or click outside |
| pop a one-line bubble | `omarchy-shell notch show "<text>"` |
| hide a bubble early | `omarchy-shell notch hide` |

Input delivery targets the most recently updated OpenCode session in `$HOME`,
so the pill always follows the conversation you are actually in.

## IPC surface

```sh
omarchy-shell notch toggle   # show/hide the input pill
omarchy-shell notch open     # show the input pill
omarchy-shell notch close    # hide whatever is showing
omarchy-shell notch show "text"   # pop a one-line output bubble
omarchy-shell notch hide     # hide the bubble early
```

## Optional: let your coding agent pop bubbles

If you drive your desktop through an MCP server, give it a `show_bubble` tool
that shells out to the same IPC:

```js
case "show_bubble": {
  const r = await run("omarchy-shell", ["notch", "show", String(args.text || "")]);
  return { content: [{ type: "text", text: r.code === 0 ? "Bubble shown on screen" : "Bubble failed" }] };
}
```

Then short factual answers can appear on screen as bubbles instead of lines of
chat.

## Requirements

- Omarchy shell (the Quickshell-based bar/overlay stack)
- Hyprland
- [OpenCode](https://opencode.ai) running (only needed for input delivery)

## License

MIT