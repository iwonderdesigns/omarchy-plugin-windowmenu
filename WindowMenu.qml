import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// A radial menu over the active window: actions in a ring, and the workspaces or
// screens to move to in a second ring around it. The shortcut summons it, and again to close.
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
  property string shortcut: ""

  property int rootIndex: 0
  property int subIndex: 0
  property string openSub: ""        // "", "workspace" or "screen"
  property bool inSub: false         // whether the keyboard is in the submenu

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

  function show(raw) {
    if (!root.loading) return
    root.loading = false
    root.target = Model.parseWindow(raw, root.wantedAddress)
    if (!root.target) { root.dismiss(); return }
    root.rootIndex = 0
    root.openSub = ""
    root.inSub = false
    pointerGate.reset()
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

  readonly property var workspaceRows: {
    if (!root.monitor) return []
    var active = root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
    var base = Model.blockFor(root.blocks, root.monitor.name, active) * Model.SLOTS
    var counts = {}
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var workspace = toplevels[i].workspace
      if (workspace) counts[workspace.id] = (counts[workspace.id] || 0) + 1
    }
    var rows = []
    for (var slot = 1; slot <= Model.SLOTS; slot++) {
      var count = counts[base + slot] || 0
      var here = !!root.target && root.target.workspaceId === base + slot
      rows.push({
        slot: slot, key: String(slot % 10), icon: here ? "󰄬" : "", available: !here,
        text: strings.t("workspace").arg(Commons.I18n.formatNumber(slot)),
        note: count ? strings.tn("windows", count).arg(Commons.I18n.formatNumber(count)) : ""
      })
    }
    return rows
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

  readonly property var subRows: root.openSub === "workspace" ? root.workspaceRows
    : root.openSub === "screen" ? root.screenRows : []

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
    if (root.inSub) { root.subIndex = root.nextRow(root.subRows, root.subIndex, delta); return }
    root.openSub = ""
    root.rootIndex = root.nextRow(root.rootRows, root.rootIndex, delta)
  }

  function enterSub(id) {
    pointerGate.reset()
    hoverSwitch.stop()
    root.openSub = id
    root.subIndex = root.nextRow(root.subRows, -1, 1)
    root.inSub = true
  }

  function leaveSub() {
    pointerGate.reset()
    root.inSub = false
    root.openSub = ""
  }

  function pointRoot(index) {
    var row = root.rootRows[index]
    if (root.openSub && row.id !== root.openSub) {
      // The way to the submenu may cross other rows, so give it a moment.
      hoverSwitch.index = index
      hoverSwitch.restart()
      return
    }
    hoverSwitch.stop()
    root.applyPoint(index)
  }

  function applyPoint(index) {
    var row = root.rootRows[index]
    root.rootIndex = index
    root.inSub = false
    root.openSub = row.submenu && row.available ? row.id : ""
  }

  function pointSub(index) {
    hoverSwitch.stop()
    root.inSub = true
    root.subIndex = index
  }

  Timer {
    id: hoverSwitch
    property int index: 0
    interval: 180
    onTriggered: root.applyPoint(index)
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
    var address = root.target.address
    var monitorName = row.monitor || root.monitor.name
    root.dismiss()
    if (!Model.validMonitor(monitorName)) return
    Hyprland.dispatch(row.monitor ? Model.moveToMonitor(address, monitorName)
      : Model.moveToWorkspace(address, monitorName, row.slot))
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
        : hit.ring === "sub" ? root.subRows[hit.index] : null
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.AllButtons
      cursorShape: row && row.available ? Qt.PointingHandCursor : Qt.ArrowCursor

      onPositionChanged: function(mouse) {
        hit = menu.hitTest(mouse.x, mouse.y)
        if (!pointerGate.moved(pointer, mouse)) return
        if (hit.ring === "root") root.pointRoot(hit.index)
        else {
          hoverSwitch.stop()
          if (hit.ring === "sub") root.pointSub(hit.index)
        }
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
        else if (at.ring === "hub" && root.openSub) root.leaveSub()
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
          if (root.inSub) root.leaveSub()
          else root.dismiss()
        } else if (key === Qt.Key_Right || key === Qt.Key_Tab) root.step(1)
        else if (key === Qt.Key_Left || key === Qt.Key_Backtab) root.step(-1)
        else if (key === Qt.Key_Down) { if (root.inSub) root.leaveSub() }
        else if (key === Qt.Key_Up) {
          if (!root.inSub && root.rootRows[root.rootIndex].submenu) root.chooseRoot(root.rootIndex)
        } else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
          if (event.isAutoRepeat) return
          if (root.inSub) root.chooseSub(root.subIndex)
          else root.chooseRoot(root.rootIndex)
        } else if (!event.isAutoRepeat && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
          // Digits pick from the submenu as soon as it shows, letters from the menu.
          var index = root.keyRow(root.subRows, event.text)
          if (index >= 0) root.chooseSub(index)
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
        readonly property real rootSweep: 360 / root.rootRows.length
        readonly property var subRing: Model.outerRing(root.subRows.length, -90 + root.rootIndex * rootSweep)
        // Sized for both rings, so opening the outer one moves nothing.
        readonly property real shrink: Math.min(1, Math.max(0.1,
          (Math.min(panel.width, panel.height) - 2 * keyCatcher.margin) / width))
        readonly property real inset: width * (1 - shrink) / 2

        width: subOuter * 2 + Style.space(2)
        height: width
        scale: shrink
        x: keyCatcher.clampX(win.x - (root.monitor ? root.monitor.x : 0) + win.width / 2 - width * shrink / 2, width * shrink) - inset
        y: keyCatcher.clampY(win.y - (root.monitor ? root.monitor.y : 0) + win.height / 2 - height * shrink / 2, height * shrink) - inset

        // What is at a point of the panel: ring "hub", "root", "sub", or "" outside.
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
            icon: modelData.monitor ? modelData.icon || modelData.key : modelData.key
            text: modelData.monitor ? modelData.text : modelData.icon
            detail: modelData.note
            available: modelData.available
            selected: root.inSub && index === root.subIndex
            innerRadius: menu.subInner
            outerRadius: menu.subOuter
            angle: menu.subRing.start + index * menu.subRing.sweep
            sweep: menu.subRing.sweep
            labelWidth: Style.space(84)
          }
        }

        // The middle names the window, or the workspace or screen pointed at.
        Rectangle {
          id: hub
          readonly property var row: root.inSub ? root.subRows[root.subIndex] || null : null
          anchors.centerIn: parent
          width: menu.hubRadius * 2
          height: width
          radius: width / 2
          color: Commons.Color.menu.background
          border.color: Commons.Color.menu.border
          border.width: Math.max(1, Style.space(1))

          Text {
            anchors.centerIn: parent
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
        }
      }
    }
  }
}
