-- Window menu shortcut (plugin: iwonderdesigns.windowmenu)
-- Loaded at runtime by WindowMenu.qml, replacing whatever held the shortcut. A
-- config reload clears this Lua state and brings the replaced binding back;
-- WindowMenu.qml then runs this again.
local chord = ...
if iwonder_windowmenu_chord == chord then return end
if iwonder_windowmenu_chord then
  hl.exec_cmd("hyprctl reload config-only")
  return
end
o.rebind(chord, "Window menu", "omarchy-shell -q shell summon iwonderdesigns.windowmenu '{}'")
iwonder_windowmenu_chord = chord
