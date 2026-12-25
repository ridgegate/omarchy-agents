# Omarchy Agents

A bar widget for [Omarchy](https://github.com/basecamp/omarchy) that gives every
coding agent its own global keyboard shortcut, on top of Omarchy's own Agents
panel: subscription limits, balances, local models, and the default agent.

It is a fork of Omarchy's built-in `omarchy.agents` widget. Since 2.0 the panel
is upstream's, copied unchanged from Omarchy 4.6.1 apart from a few lines that
place this fork's **Shortcuts** section; everything for that section lives in
`AgentShortcuts.qml` and `agents.sh`.

## Features

- **Everything in the stock Agents panel** — usage limits, balances and spend,
  accounts, local models, the default-agent star, and a terminal button per
  subscription. See Omarchy's own `shell/plugins/agents/README.md`.
- **Keyboard shortcuts** — a **Shortcuts** section lists every installed agent.
  Click the chip at the right of its line, press the combo, and Enter. The panel
  warns when the combo is already bound and takes it over from the existing
  binding.
- **Open or switch** — clicking an agent's line, or pressing its shortcut,
  focuses that agent's terminal if it is open, or launches it otherwise. Your
  default agent is never changed.
- **Show or hide agents** — **Edit** in the section's header puts an eye on
  every line; hide the agents you don't want listed. Hidden agents keep their
  shortcuts.
- **Fold the section** — click the **Shortcuts** header to fold it down to one
  line ("Shortcuts · 4 set"). The choice is remembered.
- **Starts where you work** — a new agent terminal opens in the focused
  terminal's directory (or `~/Work` when that is `$HOME`).

## Requirements

- Omarchy 4.6 or later with the shell running. The panel imports two stock
  modules from `/usr/share/omarchy/shell/plugins/panels/`.
- `bash`, `jq`, and `hyprctl`, all present on a stock Omarchy install.
- At least one coding agent installed. The Shortcuts section lists only agents
  Omarchy treats as installed: a real install at `~/.local/bin/<id>`, or a
  package actually present in `mise`.

## Install

```bash
omarchy plugin add https://github.com/ridgegate/omarchy-agents.git --enable
```

This clones the repo to `~/.config/omarchy/plugins/agentselector.agents`,
validates it, and adds it to your bar. Since it declares
`omarchy.clonedFrom: omarchy.agents`, it takes the built-in's place in the bar.

If you end up with two Agents icons, remove the built-in one:

```bash
omarchy plugin disable omarchy.agents
```

### Manual install (plain git)

```bash
git clone https://github.com/ridgegate/omarchy-agents.git \
  ~/.config/omarchy/plugins/agentselector.agents
omarchy-shell shell rescanPlugins
omarchy plugin enable agentselector.agents
```

The folder name must match the plugin `id` in `manifest.json` (`agentselector.agents`).

### Update

```bash
omarchy plugin update agentselector.agents
omarchy restart shell
```

The shell hot-reloads `Panel.qml` but keeps its cached copy of
`AgentShortcuts.qml`, so restart it after an update or a hand edit.

### Uninstall

Clear any agent shortcuts first so their keys are released:

```bash
p=~/.config/omarchy/plugins/agentselector.agents
for id in $(jq -r 'keys[]' ~/.config/omarchy/agent-shortcuts.json 2>/dev/null); do
  "$p/agents.sh" shortcut clear "$id"
done
omarchy plugin disable agentselector.agents
omarchy plugin remove agentselector.agents
```

## Usage

- Bar icon: as the stock Agents widget.
- **Shortcuts** section, at the bottom of the panel:
  - click an agent's line to open or switch to it;
  - click its chip (**Set key** or its combo) to record a shortcut;
  - click the header to fold or unfold the section;
  - click **Edit**, then an agent's eye, to hide or show it, and **Done**.
- IPC uses the built-in target: `omarchy-shell omarchy.agents toggle` (also
  `open`, `close`, `refresh`).

## How it works

`agents.sh`, next to `Panel.qml`, does the work:

- **Installed** — an agent is offered only when Omarchy would treat it as
  installed: a real install at `~/.local/bin/<id>` (a symlink, or a script
  Omarchy did not write), or a package that is actually in `mise`. Each id's
  label, glyph, and icon font live in `agents.json`. Its mark is the stock
  `assets/<id>.svg` when there is one.
- **Open / focused** — `hyprctl clients -j` gives the pid of every
  `org.omarchy.agent` window; the agent is whichever known binary appears in
  that window's process tree.
- **Activate** — `agents.sh activate ID` focuses the agent's window if it is
  open, else launches it with `omarchy-agent --agent ID`, which gives each agent
  its usual unattended flags without touching the default.
- **Hidden / folded** — `~/.config/omarchy/agents-hidden.json` (a list of ids)
  and `~/.config/omarchy/agents-shortcuts-collapsed` (present while folded),
  written by `agents.sh hide|show ID` and `agents.sh collapse on|off`.

## Keyboard shortcuts

Shortcuts are stored in `~/.config/omarchy/agent-shortcuts.json`
(`{"claude": "SUPER + SHIFT + A"}`) and compiled into
`~/.config/hypr/agent-shortcuts.lua`, where each one runs
`agents.sh activate <id>`. Saving a shortcut appends
`require("hypr.agent-shortcuts")` to the end of `~/.config/hypr/bindings.lua`
if it is missing, so agent shortcuts win over earlier bindings on the same keys.
Each combo is unbound before it is bound, which is how it takes over an Omarchy
default. A combo Hyprland rejects is rolled back.

If an Omarchy update resets `bindings.lua`, the `require` line goes with it;
`agents.sh shortcut apply` puts it back.

In the editor, hold the modifiers and press a key, or toggle the Super / Shift /
Ctrl / Alt chips and press just the key. A combo needs Super, Ctrl, or Alt (a
function key may stand alone). Enter saves, Esc cancels, **Remove** drops the
shortcut. A combo belongs to one agent at a time.

The same thing from a terminal:

```bash
agents.sh shortcut set codex "SUPER + ALT + C"
agents.sh shortcut clear codex
agents.sh shortcut apply    # rebuild the Lua module and reload Hyprland
```

## Syncing with upstream

To follow a newer Omarchy panel, copy `Panel.qml`, `Main.qml`, `Agent.qml`,
`collectors.py`, and `assets/` from `/usr/share/omarchy/shell/plugins/agents/`,
then re-apply this fork's changes to `Panel.qml`. Each one is marked
`agentselector.agents`:

- the two `../panels/...` imports, rewritten as `file:///usr/share/omarchy/shell/plugins/panels/...`;
- `|| agentShortcuts.recording` on the key catcher's `blocked`;
- the `AgentShortcuts { }` section after "Make something cool".

## Settings

Settings live in the widget's entry in `~/.config/omarchy/shell.json`, set with
`omarchy bar set agentselector.agents <key> <value>`:

| Key | Default | What it does |
|---|---|---|
| `refreshIntervalSec` | `900` | How often the usage records regenerate |
| `syncMode` | `"Off"` | `"On"` writes this machine's snapshot and merges the others |
| `syncDir` | `""` | A folder synced by Syncthing, Dropbox, rsync, … |
| `syncFileName` | `<hostname>.json` | This machine's snapshot file |
| `syncDeviceId` | hostname | Stable device name inside the snapshot |

Per-subscription enablement is nested under `providers` (see `manifest.json`
for every id); pass the whole object as JSON:

```bash
omarchy bar set agentselector.agents providers '{
  "claude": { "enabled": true },
  "codex":  { "enabled": false }
}' --json
```

## The plugin id

The id is `agentselector.agents`, so `omarchy plugin add` installs it to
`~/.config/omarchy/plugins/agentselector.agents`. The id is just a namespace — it must
be unique on the machine and outside Omarchy's reserved `omarchy.*` namespace.
The widget finds its helper relative to its own file, so it keeps working if you
rename the id and folder together.

## Credits and license

Forked from Omarchy's built-in `omarchy.agents` widget — the usage dashboard and
the `assets/` marks are upstream work by the Omarchy authors. The Shortcuts
section (`AgentShortcuts.qml`), `agents.sh`, and `agents.json` are additions in
this fork.

MIT — see [LICENSE](LICENSE). Original copyright © David Heinemeier Hansson;
modifications © ridgegate.
