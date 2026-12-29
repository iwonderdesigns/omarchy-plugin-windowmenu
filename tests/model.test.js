// node --test tests/
const test = require("node:test")
const assert = require("node:assert")
const M = require("../Model.js")

test("shortcuts are normalized, and unsafe ones refused", () => {
  assert.equal(M.normalizeShortcut("super+shift+e"), "SUPER + SHIFT + E")
  assert.equal(M.normalizeShortcut("Shift + Super + code:12"), "SUPER + SHIFT + code:12")
  assert.equal(M.normalizeShortcut("F9"), "F9")
  for (const bad of ["", "E", "SHIFT + E", "SUPER", "HYPER + E", 'SUPER + E")os.exit("', null, 3])
    assert.equal(M.normalizeShortcut(bad), "", String(bad))
})

test("a missing or broken config keeps the default shortcut", () => {
  for (const raw of ["", "{", "null", "[]", "{}", '{"shortcut":"E"}'])
    assert.equal(M.parseShortcut(raw), M.DEFAULT_SHORTCUT)
  assert.equal(M.parseShortcut('{"shortcut":"ALT+w"}'), "ALT + W")
})

const win = { address: "0xab", title: "<img src=x>", workspace: { id: 3 }, monitor: 1, fullscreen: 2, at: [1, 2], size: [3, 4] }

test("windows are read from hyprctl", () => {
  assert.equal(M.parseWindow("{}"), null)
  assert.equal(M.parseWindow("oops"), null)
  const parsed = M.parseWindow(JSON.stringify(win))
  assert.equal(parsed.fullscreen, true)
  assert.equal(parsed.title, "<img src=x>")
  assert.equal(M.parseWindow(JSON.stringify({ ...win, fullscreen: 1 })).fullscreen, false)
  assert.equal(M.parseWindow(JSON.stringify([win]), "0xab").address, "0xab")
  assert.equal(M.parseWindow(JSON.stringify([win]), "0xcd"), null)
  assert.equal(M.parseWindow(JSON.stringify({ ...win, address: '0x1" }' })), null)
})

test("each monitor has its own block of workspaces", () => {
  const blocks = M.parseBlocks("0\teDP-1\tBOE\n1\t\tUnplugged\n2\tDP-3\tLenovo\n")
  assert.deepEqual(blocks, { "eDP-1": 0, "DP-3": 2 })
  assert.equal(M.blockFor(blocks, "DP-3", 1), 2)
  assert.equal(M.blockFor({}, "DP-9", 14), 1)
  assert.equal(M.blockFor({}, "DP-9", -99), 0)
})

test("monitor names", () => {
  assert.equal(M.monitorLabel("Lenovo Group Limited", "T24i-30"), "Lenovo T24i-30")
  assert.equal(M.monitorLabel("", ""), "")
  assert.ok(M.validMonitor("HDMI-A-1"))
  assert.ok(!M.validMonitor('x" })'))
})

test("pointing at a ring finds the segment in that direction", () => {
  const root = (dx, dy) => M.segmentAt(dx, dy, -90, 72, 5)
  assert.equal(root(0, -10), 0)
  assert.equal(root(-1, -10), 0)
  assert.equal(root(10, 0), 1)
  assert.equal(root(-10, 0), 4)
  for (let i = 0; i < 10; i++) {
    const p = M.polar(0, 100, -90 + i * 36)
    assert.equal(M.segmentAt(p.x, p.y, -90, 36, 10), i)
  }
})

test("the outer ring is full for workspaces and a fan for screens", () => {
  assert.deepEqual(M.outerRing(10, -18), { sweep: 36, start: -90 })
  assert.deepEqual(M.outerRing(3, -18), { sweep: 36, start: -54 })
  const at = (angle) => { const p = M.polar(0, 9, angle); return M.segmentAt(p.x, p.y, -54, 36, 3) }
  assert.deepEqual([-54, -18, 18, 90, 180].map(at), [0, 1, 2, -1, -1])
})

test("segment paths", () => {
  assert.equal(M.segmentPath(0, 0, 0, 0, 72, 6), "")
  const path = M.segmentPath(100, 40, 90, -90, 72, 6)
  assert.match(path, /^M .* Z$/)
  assert.ok(!path.includes("NaN"))
})

const client = (id, app, at, size, extra) => ({ workspace: { id }, class: app, at, size, mapped: true, hidden: false, floating: false, fullscreen: 0, focusHistoryID: 0, ...extra })

test("windows are grouped by workspace, in drawing order", () => {
  for (const raw of ["", "{}", "null", "[null, {}]"]) assert.deepEqual(M.parseClients(raw), {})
  const by = M.parseClients(JSON.stringify([
    client(3, "float", [0, 0], [1, 1], { floating: true, focusHistoryID: 5 }),
    client(3, "new", [0, 0], [1, 1], { focusHistoryID: 1 }),
    client(3, "old", [0, 0], [1, 1], { focusHistoryID: 2 }),
    client(-98, "minimized", [0, 0], [1, 1]),
    { ...client(4, "x", [0, 0], [1, 1]), workspace: { id: null } }
  ]))
  assert.deepEqual(Object.keys(by), ["3"])
  assert.deepEqual(by[3].map(w => w.app), ["old", "new", "float"])
  assert.deepEqual(M.apps([...by[3], by[3][0]]), ["new", "old", "float"])
})

test("a monitor's area is scaled, turned, and without the bar", () => {
  const monitor = { x: 2400, y: 243, width: 1920, height: 1080, scale: 1.25 }
  assert.deepEqual(M.monitorArea(monitor, { transform: 0, reserved: [0, 22, 0, 0] }), { x: 2400, y: 265, width: 1536, height: 842 })
  assert.deepEqual(M.monitorArea(monitor, { transform: 1 }), { x: 2400, y: 243, width: 864, height: 1536 })
  assert.equal(M.monitorArea(monitor, undefined).width, 1536)
})

test("windows are placed as fractions, cut to the screen", () => {
  const area = { x: 100, y: 0, width: 200, height: 100 }
  const at = (x, y, width, height, hidden) => M.arrangement([{ x, y, width, height, hidden: !!hidden }], area)
  assert.deepEqual(at(200, 0, 100, 100), [{ x: 0.5, y: 0, width: 0.5, height: 1 }])
  assert.deepEqual(at(50, 0, 100, 100), [{ x: 0, y: 0, width: 0.25, height: 1 }])
  assert.deepEqual(at(400, 0, 100, 100), [])
  assert.deepEqual(at(200, 0, 100, 100, true), [])
})
