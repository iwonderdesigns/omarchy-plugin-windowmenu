// Logic for the window menu that needs no QML, so tests/ can run it in node.

var DEFAULT_SHORTCUT = "SUPER + SHIFT + E"
var MODIFIERS = ["SUPER", "CTRL", "ALT", "SHIFT"]
var SLOTS = 10

// "super+shift+e" -> "SUPER + SHIFT + E", or "" when it isn't a usable shortcut.
// The result goes into a Lua string, so only plain key names get through.
function normalizeShortcut(value) {
  if (typeof value !== "string" || value.length > 64) return ""
  var parts = value.split("+").map(function(part) { return part.trim() })
  var key = parts.pop()
  if (!/^(\w+|code:\d+)$/.test(key) || MODIFIERS.indexOf(key.toUpperCase()) !== -1) return ""
  var held = parts.map(function(part) { return part.toUpperCase() })
  if (held.some(function(part) { return MODIFIERS.indexOf(part) === -1 })) return ""
  // A bare or shifted key would take that character away from every app.
  if (!held.some(function(part) { return part !== "SHIFT" }) && !/^(F\d+|XF86\w+)$/i.test(key)) return ""
  var modifiers = MODIFIERS.filter(function(modifier) { return held.indexOf(modifier) !== -1 })
  return modifiers.concat(key.length === 1 ? key.toUpperCase() : key).join(" + ")
}

function parseShortcut(raw) {
  try { return normalizeShortcut(JSON.parse(raw).shortcut) || DEFAULT_SHORTCUT } catch (e) { return DEFAULT_SHORTCUT }
}

function validAddress(address) {
  return typeof address === "string" && /^0x[0-9a-f]+$/i.test(address)
}

// The window to act on, from `hyprctl clients -j` or `activewindow -j`. The
// active window unless an address names another; null when there is none.
function parseWindow(raw, address) {
  var data
  try { data = JSON.parse(raw) } catch (e) { return null }
  if (address) data = Array.isArray(data) ? data.find(function(w) { return w.address === address }) : null
  if (!data || !validAddress(data.address) || !data.workspace
    || !Array.isArray(data.at) || !Array.isArray(data.size)) return null
  return {
    address: data.address,
    title: String(data.title || data["class"] || "").slice(0, 200),
    workspaceId: Number(data.workspace.id),
    monitorId: Number(data.monitor),
    fullscreen: (Number(data.fullscreen) & 2) !== 0,
    x: Number(data.at[0]), y: Number(data.at[1]),
    width: Number(data.size[0]), height: Number(data.size[1])
  }
}

// Connector -> block of ten workspaces, from Omarchy's state file. Every
// monitor has workspaces 1-10 of its own; see default/hypr/monitor-workspaces.lua.
function parseBlocks(text) {
  var blocks = {}
  String(text || "").split("\n").forEach(function(line) {
    var fields = line.split("\t")
    if (fields.length >= 3 && fields[1] && /^\d+$/.test(fields[0])) blocks[fields[1]] = Number(fields[0])
  })
  return blocks
}

function blockFor(blocks, monitorName, activeWorkspaceId) {
  if (blocks[monitorName] !== undefined) return blocks[monitorName]
  return activeWorkspaceId > 0 ? Math.floor((activeWorkspaceId - 1) / SLOTS) : 0
}

// "Lenovo Group Limited", "T24i-30" -> "Lenovo T24i-30"; "" when unknown.
function monitorLabel(make, model) {
  var brand = String(make || "").split(/\s+/)[0]
  return (brand + " " + String(model || "")).trim().slice(0, 60)
}

function isInternal(name) {
  return /^(eDP|LVDS|DSI)/.test(name)
}

// --- Lua for Hyprland.dispatch ---------------------------------------------

function target(address) {
  return 'window = "address:' + address + '"'
}

function validMonitor(name) {
  return typeof name === "string" && /^[\w.:-]+$/.test(name)
}

function moveToWorkspace(address, monitorName, slot) {
  return 'function() local monitor = hl.get_monitor("' + monitorName + '") if not monitor then return end '
    + 'local id = o.workspaces.workspace_id(monitor, ' + Number(slot) + ') '
    + 'hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = true, ' + target(address) + ' })) end'
}

function moveToMonitor(address, monitorName) {
  return 'hl.dsp.window.move({ monitor = "' + monitorName + '", follow = true, ' + target(address) + ' })'
}

function toggleFullscreen(address) {
  return 'hl.dsp.window.fullscreen({ mode = "fullscreen", ' + target(address) + ' })'
}

function closeWindow(address) {
  return 'hl.dsp.window.close({ ' + target(address) + ' })'
}

if (typeof module !== "undefined") {
  module.exports = {
    DEFAULT_SHORTCUT: DEFAULT_SHORTCUT, SLOTS: SLOTS,
    normalizeShortcut: normalizeShortcut, parseShortcut: parseShortcut, validAddress: validAddress,
    parseWindow: parseWindow, parseBlocks: parseBlocks, blockFor: blockFor, monitorLabel: monitorLabel,
    isInternal: isInternal, validMonitor: validMonitor, moveToWorkspace: moveToWorkspace,
    moveToMonitor: moveToMonitor, toggleFullscreen: toggleFullscreen, closeWindow: closeWindow
  }
}
