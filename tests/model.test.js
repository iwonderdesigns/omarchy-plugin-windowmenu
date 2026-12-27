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
