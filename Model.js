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

// Workspace id -> its windows, from `hyprctl clients -j`, in the order to draw
// them: tiled, floating, then full screen, the last used on top of its kind.
function parseClients(raw) {
  var data
  try { data = JSON.parse(raw) } catch (e) { return {} }
  if (!Array.isArray(data)) return {}
  var workspaces = {}
  data.forEach(function(w) {
    if (!w || w.mapped === false || !w.workspace || !(w.workspace.id > 0)
      || !Array.isArray(w.at) || !Array.isArray(w.size)) return
    var id = w.workspace.id
    if (!workspaces[id]) workspaces[id] = []
    workspaces[id].push({
      app: String(w["class"] || w.initialClass || "").slice(0, 200),
      x: Number(w.at[0]), y: Number(w.at[1]), width: Number(w.size[0]), height: Number(w.size[1]),
      hidden: w.hidden === true,  // behind another tab of its group
      layer: Number(w.fullscreen) > 0 ? 2 : w.floating ? 1 : 0,
      age: Number(w.focusHistoryID) || 0
    })
  })
  for (var key in workspaces) workspaces[key].sort(function(a, b) { return a.layer - b.layer || b.age - a.age })
  return workspaces
}

// The part of the layout windows can use on a monitor, in the units windows are
// placed in: turned and scaled, without the bar.
function monitorArea(monitor, ipc) {
  var scale = monitor.scale > 0 ? monitor.scale : 1
  var turned = ipc && Number(ipc.transform) % 2 === 1
  var width = (turned ? monitor.height : monitor.width) / scale
  var height = (turned ? monitor.width : monitor.height) / scale
  var reserved = ipc && Array.isArray(ipc.reserved) && ipc.reserved.length === 4 ? ipc.reserved.map(Number) : [0, 0, 0, 0]
  return {
    x: monitor.x + reserved[0], y: monitor.y + reserved[1],
    width: Math.max(1, width - reserved[0] - reserved[2]), height: Math.max(1, height - reserved[1] - reserved[3])
  }
}

// Where windows are within an area, as fractions of it. What reaches outside is
// cut off, and a window wholly outside, scrolled out of view, is left out.
function arrangement(windows, area) {
  function within(value) { return Math.max(0, Math.min(1, value)) }
  return windows.filter(function(w) { return !w.hidden }).map(function(w) {
    var left = within((w.x - area.x) / area.width)
    var top = within((w.y - area.y) / area.height)
    return {
      x: left, y: top,
      width: within((w.x + w.width - area.x) / area.width) - left,
      height: within((w.y + w.height - area.y) / area.height) - top
    }
  }).filter(function(w) { return w.width > 0 && w.height > 0 })
}

// The apps with a window here, each once, the last used first.
function apps(windows) {
  return windows.slice().sort(function(a, b) { return a.age - b.age })
    .map(function(w) { return w.app })
    .filter(function(app, index, all) { return app && all.indexOf(app) === index })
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

// --- Ring geometry ----------------------------------------------------------
// Angles are in degrees, clockwise from the right, so -90 is the top. A ring's
// start is the middle of its first segment.

function polar(center, radius, angle) {
  var radians = angle * Math.PI / 180
  return { x: center + radius * Math.cos(radians), y: center + radius * Math.sin(radians) }
}

// A ring around another: all the way round from the top when it is full, otherwise a
// fan around the segment that opened it.
function outerRing(count, parentAngle) {
  var sweep = Math.min(36, 360 / Math.max(1, count))
  return { sweep: sweep, start: count * sweep >= 360 ? -90 : parentAngle - (count - 1) / 2 * sweep }
}

// The segment in the direction of (dx, dy) from the middle; -1 when none is.
function segmentAt(dx, dy, start, sweep, count) {
  var angle = Math.atan2(dy, dx) * 180 / Math.PI
  var index = Math.floor((((angle - start + sweep / 2) % 360 + 360) % 360) / sweep)
  return index < count ? index : -1
}

// An SVG path for one segment, drawn short of its neighbours by an even gap.
function segmentPath(center, inner, outer, angle, sweep, gap) {
  if (!(inner > gap) || !(outer > inner)) return ""
  function at(radius, side) {
    var trim = Math.asin(gap / 2 / radius) * 180 / Math.PI
    var point = polar(center, radius, angle + side * (sweep / 2 - trim))
    return point.x.toFixed(3) + " " + point.y.toFixed(3)
  }
  var large = sweep > 180 ? 1 : 0
  return "M " + at(inner, -1) + " L " + at(outer, -1)
    + " A " + outer + " " + outer + " 0 " + large + " 1 " + at(outer, 1)
    + " L " + at(inner, 1)
    + " A " + inner + " " + inner + " 0 " + large + " 0 " + at(inner, -1) + " Z"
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
    parseWindow: parseWindow, parseClients: parseClients, monitorArea: monitorArea,
    arrangement: arrangement, apps: apps, parseBlocks: parseBlocks, blockFor: blockFor, monitorLabel: monitorLabel,
    isInternal: isInternal, validMonitor: validMonitor, moveToWorkspace: moveToWorkspace,
    toggleFullscreen: toggleFullscreen, closeWindow: closeWindow,
    polar: polar, outerRing: outerRing, segmentAt: segmentAt, segmentPath: segmentPath
  }
}
