# Window Menu for Omarchy

Press **Super+Shift+E** for a radial menu over the active window:

<img src="docs/screenshots/actions.png" width="480" alt="The menu: a ring of five actions around the window's title">

| Segment | Key | What it does |
|---|---|---|
| Move to Workspace | W, then 1–9 or 0 | Moves the window to one of its monitor's ten workspaces and follows it |
| Move to Screen | S, then 1–9, then 1–9 or 0 | Moves it to one of another monitor's ten workspaces. Press Enter after picking the monitor for the workspace it is showing. Greyed out with a single monitor |
| Minimize | M | Sends it to the dock, as Super+M does |
| Full Screen | F | Toggles full screen |
| Close | C | Closes the window |

Workspaces and screens open in a second ring around the first, and a screen's own workspaces in a third. Each workspace shows a small map of its windows and the icons of their apps:

| Move to Workspace | Move to Screen |
|---|---|
| ![Ten workspaces in a ring around the actions, each with a map of its windows and app icons](docs/screenshots/workspaces.png) | ![Three screens beside Move to Screen, and a ring of the chosen screen's workspaces around them](docs/screenshots/screens.png) |

The mouse works too, as do the arrow keys: Left and Right go round a ring, Up moves out a ring and Down back in, and Enter chooses. Esc or a click in the middle goes back a level. The shortcut pressed again, or a click outside, closes the menu.

## Install

Needs an Omarchy with the Quickshell-based shell and the Lua Hyprland config. Tested on Hyprland 0.57.

```bash
omarchy plugin add https://github.com/iwonderdesigns/omarchy-plugin-windowmenu.git --enable
```

Update it with `omarchy plugin update iwonderdesigns.windowmenu`, then `omarchy restart shell`.

## Shortcut

The plugin registers its shortcut at runtime and replaces whatever was on it. By default that is Omarchy's **Email** shortcut. To use another, create `~/.config/omarchy/windowmenu.json`; it applies on save, and the replaced binding comes back:

```json
{ "shortcut": "SUPER + ALT + E" }
```

After disabling or removing the plugin, run `hyprctl reload` to get the replaced binding back.

## Development

`node --test tests/` runs the unit tests. The shell caches QML, so run `omarchy restart shell` after editing it. To open the menu on a particular window:

```bash
omarchy-shell shell summon iwonderdesigns.windowmenu '{"address":"0x…"}'
```
