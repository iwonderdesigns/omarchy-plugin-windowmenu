import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// A radial menu over the active window: actions in a ring, the workspaces or screens to
// move to in a second ring around it, and a screen's workspaces in a third. The shortcut summons it, and again to close.
// The window is looked up once, on opening, and every action names it by
// address, so nothing that takes focus meanwhile can be hit instead.
//
// The shortcut lives in ~/.config/omarchy/windowmenu.json and applies on save.
Item {
  id: root

  property var shell: null
  property var manifest: null
  readonly property string pluginId: (root.manifest && root.manifest.id) || "iwonderdesigns.windowmenu"

  property bool opened: false
  property bool loading: false
  property string wantedAddress: ""  // {"address": "0x…"}: a window other than the active one
  property var target: null
  property var blocks: ({})
  property var clients: ({})         // workspace id -> its windows, as of opening
  property string shortcut: ""

  property int rootIndex: 0
  property int subIndex: 0
  property string openSub: ""        // "", "workspace" or "screen"
  property bool inSub: false         // whether the keyboard is in the submenu, or further out
  property int slotIndex: 0
  property string openScreen: ""     // the screen whose workspaces are in the third ring
  property bool inSlots: false       // whether the keyboard is in the third ring

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // --- Shell entry points -------------------------------------------------

  function open(payloadJson) {
    if (root.opened || root.loading) { root.dismiss(); return }
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) { payload = {} }
    root.wantedAddress = Model.validAddress(payload.address) ? payload.address : ""
    root.loading = true
    windowProc.command = ["hyprctl", root.wantedAddress ? "clients" : "activewindow", "-j"]
    windowProc.running = true
    clientsProc.running = true
  }

  function close() {
    hoverSwitch.stop()
    root.opened = false
    root.loading = false
  }

  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
  }

  Process {
    id: windowProc
    stdout: StdioCollector { onStreamFinished: root.show(text) }
    onExited: function(code) { if (code !== 0 && root.loading) root.dismiss() }
  }

  Process {
    id: clientsProc
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector { onStreamFinished: root.clients = Model.parseClients(text) }
  }

  function show(raw) {
    if (!root.loading) return
    root.loading = false
    root.target = Model.parseWindow(raw, root.wantedAddress)
    if (!root.target) { root.dismiss(); return }
    root.rootIndex = 0
    root.leaveSub()
    root.opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  // --- Rows ---------------------------------------------------------------

  readonly property var monitor: {
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++)
      if (root.target && monitors[i].id === root.target.monitorId) return monitors[i]
    return Hyprland.focusedMonitor
  }

  readonly property var rootRows: {
    var regular = !!root.target && root.target.workspaceId > 0
    var single = Hyprland.monitors.values.length < 2
    return [
      { id: "workspace", icon: "󰕰", key: "W", text: strings.t("moveToWorkspace"), submenu: true, available: true },
      { id: "screen", icon: "󰍹", key: "S", text: strings.t("moveToScreen"), submenu: true, available: !single,
        note: single ? strings.t("onlyScreen") : "" },
      { id: "minimize", icon: "󰖰", key: "M", text: strings.t("minimize"), available: regular },
      { id: "fullscreen", icon: root.target && root.target.fullscreen ? "󰊔" : "󰊓", key: "F",
        text: strings.t(root.target && root.target.fullscreen ? "exitFullscreen" : "fullscreen"), available: true },
      { id: "close", icon: "󰅖", key: "C", text: strings.t("close"), available: true }
    ]
  }

  function monitorNamed(name) {
    return Hyprland.monitors.values.find(function(monitor) { return monitor.name === name }) || null
  }

  function firstWorkspace(monitor) {
    var active = monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    return Model.blockFor(root.blocks, monitor.name, active) * Model.SLOTS + 1
  }

  function workspaceRows(monitor) {
    if (!monitor) return []
    var base = root.firstWorkspace(monitor) - 1
    var area = Model.monitorArea(monitor, monitor.lastIpcObject)
    var rows = []
    for (var slot = 1; slot <= Model.SLOTS; slot++) {
      var windows = root.clients[base + slot] || []
      var count = windows.length
      var here = !!root.target && root.target.workspaceId === base + slot
      rows.push({
        slot: slot, key: String(slot % 10) + (here ? " 󰄬" : ""), available: !here,
        map: { aspect: area.width / area.height, windows: Model.arrangement(windows, area), apps: Model.apps(windows) },
        text: strings.t("workspace").arg(Commons.I18n.formatNumber(slot)),
        note: count ? strings.tn("windows", count).arg(Commons.I18n.formatNumber(count)) : ""
      })
    }
    return rows
  }

  function iconFor(appClass) {
    // Read so that icons are looked up again once the app list has loaded.
    var appsRevision = DesktopEntries.applications.values.length
    var entry = DesktopEntries.heuristicLookup(appClass)
    var candidates = [entry ? entry.icon : "", appClass, appClass.toLowerCase(),
      appClass.indexOf("org.omarchy.") === 0 ? "omarchy" : ""]
    for (var i = 0; i < candidates.length; i++) {
      if (!candidates[i]) continue
      if (candidates[i].charAt(0) === "/") return Util.fileUrl(candidates[i])
      var themed = Quickshell.iconPath(candidates[i], true)
      if (themed) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  readonly property var screenRows: {
    var monitors = Hyprland.monitors.values.slice().sort(function(a, b) { return a.x - b.x || a.y - b.y })
    return monitors.map(function(monitor, index) {
      var ipc = monitor.lastIpcObject || {}
      var here = !!root.target && monitor.id === root.target.monitorId
      return {
        monitor: monitor.name, key: String(index + 1), icon: here ? "󰄬" : "", available: !here,
        text: Model.isInternal(monitor.name) ? strings.t("builtIn")
          : Model.monitorLabel(ipc.make, ipc.model) || monitor.name,
        note: monitor.name
      }
    })
  }

  readonly property var subRows: root.openSub === "workspace" ? root.workspaceRows(root.monitor)
    : root.openSub === "screen" ? root.screenRows : []

  readonly property var slotRows: root.openScreen ? root.workspaceRows(root.monitorNamed(root.openScreen)) : []

  // --- Choosing -----------------------------------------------------------

  // The next row that can be chosen, wrapping; -1 when there is none.
  function nextRow(rows, from, delta) {
    for (var i = 1; i <= rows.length; i++) {
      var index = ((from + delta * i) % rows.length + rows.length) % rows.length
      if (rows[index].available) return index
    }
    return -1
  }

  function step(delta) {
    pointerGate.reset()
    hoverSwitch.stop()
    if (root.inSlots) { root.slotIndex = root.nextRow(root.slotRows, root.slotIndex, delta); return }
    root.openScreen = ""
    if (root.inSub) { root.subIndex = root.nextRow(root.subRows, root.subIndex, delta); return }
    root.openSub = ""
    root.rootIndex = root.nextRow(root.rootRows, root.rootIndex, delta)
  }

  function enterSub(id) {
    root.leaveSub()
    root.openSub = id
    root.subIndex = root.nextRow(root.subRows, -1, 1)
    root.inSub = true
  }

  // Starts on the workspace the screen is showing, so choosing twice moves there.
  function enterSlots(index) {
    pointerGate.reset()
    hoverSwitch.stop()
    root.subIndex = index
    root.inSub = true
    root.openScreen = root.subRows[index].monitor
    var monitor = root.monitorNamed(root.openScreen)
    var shown = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id - root.firstWorkspace(monitor) : -1
    root.slotIndex = shown >= 0 && shown < Model.SLOTS ? shown : 0
    root.inSlots = true
  }

  function leaveSlots() {
    pointerGate.reset()
    hoverSwitch.stop()
    root.inSlots = false
    root.openScreen = ""
  }

  function leaveSub() {
    root.leaveSlots()
    root.inSub = false
    root.openSub = ""
  }

  function back() {
    if (root.inSlots) root.leaveSlots()
    else if (root.openSub) root.leaveSub()
    else return false
    return true
  }

  // Pointing at a segment opens what it leads to. The way to an open ring may
  // cross other segments, so switching to another one takes a moment.
  function point(ring, index) {
    var switches = ring === "root" ? root.openSub && root.rootRows[index].id !== root.openSub
      : ring === "sub" ? root.openScreen && root.subRows[index].monitor !== root.openScreen : false
    if (switches) {
      hoverSwitch.ring = ring
      hoverSwitch.index = index
      hoverSwitch.restart()
      return
    }
    hoverSwitch.stop()
    root.applyPoint(ring, index)
  }

  function applyPoint(ring, index) {
    if (ring === "slots") {
      root.inSub = true
      root.inSlots = true
      root.slotIndex = index
      return
    }
    root.inSlots = false
    if (ring === "sub") {
      var target = root.subRows[index]
      if (!target) return
      root.inSub = true
      root.subIndex = index
      root.openScreen = target.monitor && target.available ? target.monitor : ""
      return
    }
    var row = root.rootRows[index]
    root.rootIndex = index
    root.inSub = false
    root.openScreen = ""
    root.openSub = row.submenu && row.available ? row.id : ""
  }

  Timer {
    id: hoverSwitch
    property string ring: ""
    property int index: 0
    interval: 180
    onTriggered: root.applyPoint(ring, index)
  }

  function chooseRoot(index) {
    var row = root.rootRows[index]
    if (!row || !row.available) return
    root.rootIndex = index
    if (row.submenu) { root.enterSub(row.id); return }
    var address = root.target.address
    root.dismiss()
    if (row.id === "minimize") root.minimize(address)
    else if (row.id === "fullscreen") Hyprland.dispatch(Model.toggleFullscreen(address))
    else if (row.id === "close") Hyprland.dispatch(Model.closeWindow(address))
  }

  function chooseSub(index) {
    var row = root.subRows[index]
    if (!row || !row.available) return
    if (row.monitor) root.enterSlots(index)
    else root.moveTo(root.monitor.name, row.slot)
  }

  function chooseSlot(index) {
    var row = root.slotRows[index]
    if (row && row.available) root.moveTo(root.openScreen, row.slot)
  }

  function moveTo(monitorName, slot) {
    var address = root.target.address
    root.dismiss()
    if (Model.validMonitor(monitorName)) Hyprland.dispatch(Model.moveToWorkspace(address, monitorName, slot))
  }

  // Omarchy's own minimize, which does nothing while the dock is off.
  function minimize(address) {
    Quickshell.execDetached(["bash", "-c",
      'if [[ $(omarchy-dock visibility) == off ]]; then omarchy-notification-send "$2" "$3"; else omarchy-hyprland-window-minimize "$1"; fi',
      "windowmenu", address, strings.t("minimize"), strings.t("dockOff")])
  }

  function keyRow(rows, text) {
    var key = String(text || "").toUpperCase()
    for (var i = 0; key && i < rows.length; i++) if (rows[i].key === key) return i
    return -1
  }

  // --- Shortcut -----------------------------------------------------------

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.blocks = Model.parseBlocks(text())
    onLoadFailed: root.blocks = ({})
  }

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/windowmenu.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.shortcut = Model.parseShortcut(text()); registerShortcut.restart() }
    onLoadFailed: { root.shortcut = Model.DEFAULT_SHORTCUT; registerShortcut.restart() }
  }

  // Runtime binds vanish when Hyprland rebuilds its Lua state on a reload.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && event.name === "configreloaded") registerShortcut.restart()
    }
  }

  Timer {
    id: registerShortcut
    interval: 50
    onTriggered: {
      if (bindProc.running) { restart(); return }
      if (!root.shortcut) return
      var file = String(Qt.resolvedUrl("bindings.lua")).replace(/^file:\/\//, "")
      bindProc.command = ["hyprctl", "eval", "assert(loadfile(" + JSON.stringify(decodeURIComponent(file)) + "))(\"" + root.shortcut + "\")"]
      bindProc.running = true
    }
  }

  Process {
    id: bindProc
    onExited: function(code) { if (code !== 0) console.warn("Window menu: shortcut registration failed") }
  }

  // --- UI -----------------------------------------------------------------

  PointerMoveGate { id: pointerGate; referenceItem: panel.contentItem }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-windowmenu"

    // One pointer area for everything: segments are told apart by angle and
    // distance from the middle, and anywhere outside the rings dismisses.
    MouseArea {
      id: pointer
      property var hit: ({ ring: "", index: -1 })
      property var pressedHit: null
      readonly property var row: hit.ring === "root" ? root.rootRows[hit.index]
        : hit.ring === "sub" ? root.subRows[hit.index]
        : hit.ring === "slots" ? root.slotRows[hit.index] : null
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.AllButtons
      cursorShape: row && row.available ? Qt.PointingHandCursor : Qt.ArrowCursor

      onPositionChanged: function(mouse) {
        hit = menu.hitTest(mouse.x, mouse.y)
        if (!pointerGate.moved(pointer, mouse)) return
        if (hit.index >= 0) root.point(hit.ring, hit.index)
        else hoverSwitch.stop()
      }
      onPressed: function(mouse) {
        pressedHit = menu.hitTest(mouse.x, mouse.y)
        if (pressedHit.ring === "") root.dismiss()
      }
      onClicked: function(mouse) {
        var at = menu.hitTest(mouse.x, mouse.y)
        if (mouse.button !== Qt.LeftButton || !pressedHit
          || at.ring !== pressedHit.ring || at.index !== pressedHit.index) return
        if (at.ring === "root") root.chooseRoot(at.index)
        else if (at.ring === "sub") root.chooseSub(at.index)
        else if (at.ring === "slots") root.chooseSlot(at.index)
        else if (at.ring === "hub") root.back()
      }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      readonly property int margin: Style.gapsOut

      function clampX(x, width) { return Math.round(Math.max(margin, Math.min(panel.width - width - margin, x))) }
      function clampY(y, height) { return Math.round(Math.max(margin, Math.min(panel.height - height - margin, y))) }

      Keys.onPressed: function(event) {
        var key = event.key  // not readingKey: clockwise is the same in every language
        event.accepted = true
        if (key === Qt.Key_Escape) {
          if (!root.back()) root.dismiss()
        } else if (key === Qt.Key_Right || key === Qt.Key_Tab) root.step(1)
        else if (key === Qt.Key_Left || key === Qt.Key_Backtab) root.step(-1)
        else if (key === Qt.Key_Down) root.back()
        else if (key === Qt.Key_Up) {
          if (root.openSub === "screen" && root.inSub && !root.inSlots) root.chooseSub(root.subIndex)
          else if (!root.inSub && root.rootRows[root.rootIndex].submenu) root.chooseRoot(root.rootIndex)
        } else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
          if (event.isAutoRepeat) return
          if (root.inSlots) root.chooseSlot(root.slotIndex)
          else if (root.inSub) root.chooseSub(root.subIndex)
          else root.chooseRoot(root.rootIndex)
        } else if (!event.isAutoRepeat && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
          // Digits pick from the outermost ring as soon as it shows, letters from the menu.
          var index = root.keyRow(root.openScreen ? root.slotRows : root.subRows, event.text)
          if (index >= 0 && root.openScreen) root.chooseSlot(index)
          else if (index >= 0) root.chooseSub(index)
          else root.chooseRoot(root.keyRow(root.rootRows, event.text))
        }
      }

      Item {
        id: menu
        readonly property var win: root.target || ({ x: 0, y: 0, width: 0, height: 0 })
        readonly property real hubRadius: Style.space(62)
        readonly property real rootInner: Style.space(68)
        readonly property real rootOuter: Style.space(164)
        readonly property real subInner: Style.space(170)
        readonly property real subOuter: Style.space(272)
        readonly property real slotsInner: Style.space(278)
        readonly property real slotsOuter: Style.space(382)
        readonly property real rootSweep: 360 / root.rootRows.length
        readonly property var subRing: Model.outerRing(root.subRows.length, -90 + root.rootIndex * rootSweep)
        readonly property var slotsRing: Model.outerRing(root.slotRows.length, -90)
        // Sized for every ring, so opening one moves nothing.
        readonly property real shrink: Math.min(1, Math.max(0.1,
          (Math.min(panel.width, panel.height) - 2 * keyCatcher.margin) / width))
        readonly property real inset: width * (1 - shrink) / 2

        width: slotsOuter * 2 + Style.space(2)
        height: width
        scale: shrink
        x: keyCatcher.clampX(win.x - (root.monitor ? root.monitor.x : 0) + win.width / 2 - width * shrink / 2, width * shrink) - inset
        y: keyCatcher.clampY(win.y - (root.monitor ? root.monitor.y : 0) + win.height / 2 - height * shrink / 2, height * shrink) - inset

        // What is at a point of the panel: ring "hub", "root", "sub", "slots",
        // "gap" for the space a ring encloses, or "" outside.
        function hitTest(px, py) {
          var point = menu.mapFromItem(pointer, px, py)
          var dx = point.x - width / 2
          var dy = point.y - height / 2
          var distance = Math.hypot(dx, dy)
          if (distance < rootInner) return { ring: "hub", index: -1 }
          if (distance <= rootOuter)
            return { ring: "root", index: Model.segmentAt(dx, dy, -90, rootSweep, root.rootRows.length) }
          if (root.openSub && distance <= subOuter) {
            var index = Model.segmentAt(dx, dy, subRing.start, subRing.sweep, root.subRows.length)
            if (index >= 0) return { ring: "sub", index: index }
          }
          if (root.openScreen && distance <= slotsOuter) {
            if (distance < slotsInner) return { ring: "gap", index: -1 }
            return { ring: "slots", index: Model.segmentAt(dx, dy, slotsRing.start, slotsRing.sweep, root.slotRows.length) }
          }
          return { ring: "", index: -1 }
        }

        Repeater {
          model: root.rootRows
          delegate: MenuSegment {
            required property int index
            required property var modelData
            icon: modelData.icon
            text: modelData.text
            detail: modelData.note || modelData.key
            available: modelData.available
            selected: index === root.rootIndex
            innerRadius: menu.rootInner
            outerRadius: menu.rootOuter
            angle: -90 + index * menu.rootSweep
            sweep: menu.rootSweep
            labelWidth: Style.space(92)
          }
        }

        Repeater {
          model: root.subRows
          delegate: MenuSegment {
            required property int index
            required property var modelData
            icon: modelData.icon || modelData.key
            text: modelData.monitor ? modelData.text : ""
            detail: modelData.monitor ? modelData.note : ""
            map: modelData.map || null
            iconFor: root.iconFor
            available: modelData.available
            selected: root.inSub && index === root.subIndex
            innerRadius: menu.subInner
            outerRadius: menu.subOuter
            angle: menu.subRing.start + index * menu.subRing.sweep
            sweep: menu.subRing.sweep
            labelWidth: Style.space(84)
          }
        }

        Repeater {
          model: root.slotRows
          delegate: MenuSegment {
            required property int index
            required property var modelData
            icon: modelData.key
            map: modelData.map
            iconFor: root.iconFor
            available: modelData.available
            selected: root.inSlots && index === root.slotIndex
            innerRadius: menu.slotsInner
            outerRadius: menu.slotsOuter
            angle: menu.slotsRing.start + index * menu.slotsRing.sweep
            sweep: menu.slotsRing.sweep
            labelWidth: Style.space(84)
          }
        }

        // The middle names the window, or the workspace or screen pointed at.
        Rectangle {
          id: hub
          readonly property var row: root.inSlots ? root.slotRows[root.slotIndex] || null
            : root.inSub ? root.subRows[root.subIndex] || null : null
          anchors.centerIn: parent
          width: menu.hubRadius * 2
          height: width
          radius: width / 2
          color: Commons.Color.menu.background
          border.color: Commons.Color.menu.border
          border.width: Math.max(1, Style.space(1))

          Column {
            anchors.centerIn: parent
            spacing: Style.space(2)

            Text {
              width: Style.space(96)
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: hub.row ? hub.row.text : root.target ? root.target.title : ""
              color: Commons.Color.menu.text
              opacity: hub.row ? 1 : 0.6
              wrapMode: Text.Wrap
              maximumLineCount: 3
              elide: Text.ElideRight
              font.family: Style.font.menuFamily
              font.pixelSize: hub.row ? Style.font.body : Style.font.caption
            }
            Text {
              width: Style.space(96)
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              visible: text !== ""
              text: hub.row ? hub.row.note : ""
              color: Commons.Color.menu.text
              opacity: 0.6
              elide: Text.ElideRight
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
  }
}
