---
name: herdr-here
description: "Open, split, show, focus, zoom or close panes beside yourself in the Herdr desktop app. Use when the owner asks to open a pane or terminal to the right or below, run something beside you, show another agent or worker next to you, or close what you opened, while you run in a Herdr app terminal ($HC_TERMINAL_ID set)."
---

# herdr-here: panes beside you, not beside the focused pane

`herdr-app do pane.split`, `pane.close`, `pane.zoom`, `pane.resize` and `terminal.open --place right|down` act on the
**focused** pane when no pane is given. That is usually the owner's, often in another space. `terminal.open` and
`terminal.keep --place right|down` have no pane argument at all.

Rule: never run those without an explicit pane. Use `herdr-here`, which finds your own pane from
`$HC_TERMINAL_ID` and names it in every call. It refuses, and changes nothing, when it cannot find your pane.
Never pass `null` or an empty string as a pane: `herdr-app do` reads it as "the focused pane".

```sh
herdr-here pane                         # my pane ID
herdr-here split right|down [-- argv…]  # a terminal beside me, optionally running argv
herdr-here show <terminal> [right|down] # a pane beside me showing that terminal; prints {"pane": …}
herdr-here close <pane>                 # a pane in my tab (never mine); puts back its terminal, then closes
herdr-here zoom                         # zoom or unzoom my pane
```

## Request → command

| The owner asks | Do |
|---|---|
| "open a terminal on the right / below" | `herdr-here split right` / `herdr-here split down` |
| "run the tests below me" | `herdr-here split down -- just test` |
| "show me codex beside me" | find its terminal in `herdr-app ls` or `hc ls`, then `herdr-here show <terminal>` |
| "close that again" | `herdr-here close <pane from the split or show output>` |
| "take me to the reviewer" | `herdr-app do agent.focus --terminal <terminal>` |
| "let me see that background worker" | `herdr-here show <terminal>`, or `herdr-app do terminal.peek --terminal <terminal>` for a glance |
| "make my pane bigger / full screen" | `herdr-here zoom` |

Read the IDs from the command output or from `herdr-app ls`; do not guess them. Confirm with `herdr-app ls`.

## Pitfalls

- `agent.focus`, `pane.focus`, `space.select` and `tab.select` change what the owner sees: only on request.
- Real IDs are long hashes (`p64bdbd0b…`), not the `p12` of examples. Never pick a pane by space name or folder:
  names repeat and folders can differ from names.
- Remote terminals carry their machine (`razer/t3`). An agent on the remote machine has no Herdr app to drive.
- No `$HC_TERMINAL_ID` (a plain shell, SSH, or an agent-mcp child run) means you are not in the app: do not drive the
  window; say so.
- `pane.close` ends the pane's terminal. Close only panes you opened.
- In herdr-app 0.1.18 a plain `split` left the owner's view alone, but `show` plus `close` moved it to your space.
  Tell the owner when you use `show` from a space they are not looking at.

The full command list is `herdr-app commands`; the app's own guide is the `herdr-app` skill.
