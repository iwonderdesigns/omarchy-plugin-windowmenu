# Window Menu for Omarchy

Press **Super+Shift+E** for a menu over the active window:

| Row | Key | What it does |
|---|---|---|
| Move to Workspace | W, then 1–9 or 0 | Moves the window to one of its monitor's ten workspaces and follows it |
| Move to Screen | S, then 1–9 | Moves it to the workspace another monitor is showing. Greyed out with a single monitor |
| Minimize | M | Sends it to the dock, as Super+M does |
| Full Screen | F | Toggles full screen |
| Close | C | Closes the window |

Arrow keys, Enter and the mouse work too. Esc goes back a level, and the shortcut pressed again closes the menu.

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
