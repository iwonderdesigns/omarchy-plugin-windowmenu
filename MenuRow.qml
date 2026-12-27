import QtQuick
import qs.Commons
import qs.Commons as Commons

// One row of the window menu: icon, label, then a dim detail (a shortcut key
// or a note) and a mark for a submenu.
Rectangle {
  id: row

  property string icon: ""
  property string text: ""
  property string detail: ""
  property bool submenu: false
  property bool submenuBefore: false
  property bool selected: false
  property bool available: true
  property var gate: null
  readonly property color ink: selected && available ? Commons.Color.menu.selectedText : Commons.Color.menu.text
  signal pointed()
  signal triggered()

  width: parent ? parent.width : 0
  height: Style.space(32)
  radius: Style.cornerRadius
  color: selected && available ? Commons.Color.menu.selectedBackground : "transparent"

  component Label: Text {
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    color: row.ink
    opacity: row.available ? 1 : 0.4
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }

  Label {
    id: glyph
    anchors.left: parent.left
    anchors.leftMargin: Style.spacing.controlPaddingX
    width: Style.space(20)
    text: row.icon
    font.pixelSize: Style.font.title
  }

  Label {
    anchors.left: glyph.right
    anchors.leftMargin: Style.spacing.md
    anchors.right: note.left
    anchors.rightMargin: Style.spacing.md
    text: row.text
    elide: Text.ElideRight
  }

  Label {
    id: note
    anchors.right: mark.left
    text: row.detail
    opacity: row.available ? 0.5 : 0.4
    font.pixelSize: Style.font.caption
  }

  Label {
    id: mark
    anchors.right: parent.right
    anchors.rightMargin: Style.spacing.controlPaddingX
    width: Style.space(14)
    horizontalAlignment: Text.AlignRight
    text: !row.submenu ? "" : row.submenuBefore ? "‹" : "›"
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: row.available ? Qt.PointingHandCursor : Qt.ArrowCursor
    onPositionChanged: function(mouse) {
      if (row.gate && row.gate.moved(mouseArea, mouse)) row.pointed()
    }
    onClicked: row.triggered()
  }
}
