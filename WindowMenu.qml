import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// A menu over the active window. The shortcut summons it, and again to close.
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

  component Card: BorderSurface {
    default property alias rows: column.data
    readonly property real rowsY: contentTopInset
    height: column.implicitHeight + contentTopInset + contentBottomInset
    radius: Style.cornerRadius
    color: Commons.Color.menu.background
    borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
    padding: Style.spacing.md

    MouseArea { anchors.fill: parent }
    Column {
      id: column
      x: parent.contentLeftInset
      y: parent.contentTopInset
      width: parent.width - parent.contentLeftInset - parent.contentRightInset
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-windowmenu"

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onPressed: root.dismiss()
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      readonly property int margin: Style.gapsOut

      function clampX(x, width) { return Math.round(Math.max(margin, Math.min(panel.width - width - margin, x))) }
      function clampY(y, height) { return Math.round(Math.max(margin, Math.min(panel.height - height - margin, y))) }

      Keys.onPressed: function(event) {
        var key = Util.readingKey(event)
        event.accepted = true
        if (key === Qt.Key_Escape) {
          if (root.inSub) root.leaveSub()
          else root.dismiss()
        } else if (key === Qt.Key_Down || key === Qt.Key_Tab) root.step(1)
        else if (key === Qt.Key_Up || key === Qt.Key_Backtab) root.step(-1)
        else if (key === Qt.Key_Left) { if (root.inSub) root.leaveSub() }
        else if (key === Qt.Key_Right) {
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

      Card {
        id: card
        readonly property var win: root.target || ({ x: 0, y: 0, width: 0, height: 0 })
        width: Style.space(270)
        x: keyCatcher.clampX(win.x - (root.monitor ? root.monitor.x : 0) + (win.width - width) / 2, width)
        y: keyCatcher.clampY(win.y - (root.monitor ? root.monitor.y : 0) + (win.height - height) / 2, height)

        Text {
          width: parent.width
          height: Style.space(28)
          leftPadding: Style.spacing.controlPaddingX
          rightPadding: Style.spacing.controlPaddingX
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.target ? root.target.title : ""
          color: Commons.Color.menu.text
          opacity: 0.6
          elide: Text.ElideRight
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.caption
        }

        Repeater {
          id: rootRepeater
          model: root.rootRows
          delegate: MenuRow {
            required property int index
            required property var modelData
            icon: modelData.icon
            text: modelData.text
            detail: modelData.note || modelData.key
            submenu: !!modelData.submenu
            submenuBefore: subCard.before
            available: modelData.available
            selected: index === root.rootIndex
            gate: pointerGate
            onPointed: root.pointRoot(index)
            onTriggered: root.chooseRoot(index)
          }
        }
      }

      Card {
        id: subCard
        readonly property bool fitsAfter: card.x + card.width + width + keyCatcher.margin <= panel.width
        readonly property bool fitsBefore: card.x - width - keyCatcher.margin >= 0
        readonly property bool before: Commons.I18n.rightToLeft ? fitsBefore || !fitsAfter : !fitsAfter && fitsBefore
        readonly property int overlap: Style.space(2)
        visible: root.openSub !== ""
        width: Style.space(270)
        x: keyCatcher.clampX(before ? card.x - width + overlap : card.x + card.width - overlap, width)
        // Its first row level with the row that opened it.
        y: keyCatcher.clampY(card.y + Style.space(28) + root.rootIndex * Style.space(32), height)

        Repeater {
          model: root.subRows
          delegate: MenuRow {
            required property int index
            required property var modelData
            icon: modelData.icon
            text: modelData.text
            detail: modelData.note ? modelData.note + "  " + modelData.key : modelData.key
            available: modelData.available
            selected: root.inSub && index === root.subIndex
            gate: pointerGate
            onPointed: {
              hoverSwitch.stop()
              root.inSub = true
              root.subIndex = index
            }
            onTriggered: root.chooseSub(index)
          }
        }
      }
    }
  }
}
