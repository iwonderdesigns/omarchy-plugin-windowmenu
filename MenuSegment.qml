import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// One segment of a ring of the window menu: an icon or number, a label, then a
// dim detail (a shortcut key or a note) or a workspace's map. It fills the menu's square and draws
// around its middle. Pointer input is the menu's, as segments overlap as boxes.
Item {
  id: segment

  property string icon: ""
  property string text: ""
  property string detail: ""
  property var map: null             // see WorkspaceMap
  property var iconFor: null
  property bool selected: false
  property bool available: true
  property real innerRadius: 0
  property real outerRadius: 0
  property real angle: 0             // of its middle, in degrees clockwise from the right
  property real sweep: 0
  property real labelWidth: 0
  readonly property bool lit: selected && available
  readonly property color ink: lit ? Commons.Color.menu.selectedText : Commons.Color.menu.text
  readonly property point middle: Model.polar(width / 2, (innerRadius + outerRadius) / 2, angle)

  anchors.fill: parent

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: Math.max(1, Style.space(1))
      strokeColor: Commons.Color.menu.border
      joinStyle: ShapePath.RoundJoin
      fillColor: segment.lit ? Qt.tint(Commons.Color.menu.background, Commons.Color.menu.selectedBackground)
        : Commons.Color.menu.background
      PathSvg {
        path: Model.segmentPath(segment.width / 2, segment.innerRadius, segment.outerRadius,
          segment.angle, segment.sweep, Style.space(6))
      }
    }
  }

  component Label: Text {
    width: segment.labelWidth
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    color: segment.ink
    opacity: segment.available ? 1 : 0.4
    elide: Text.ElideRight
    visible: text !== ""
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }

  Column {
    x: segment.middle.x - width / 2
    y: segment.middle.y - height / 2
    spacing: Style.space(2)

    Label { text: segment.icon; font.pixelSize: Style.font.title * (segment.map ? 1.15 : 1.4) }
    Label { text: segment.text; wrapMode: Text.WordWrap; maximumLineCount: 2 }
    Loader {
      anchors.horizontalCenter: parent.horizontalCenter
      active: !!segment.map
      visible: active
      opacity: segment.available ? 1 : 0.4
      sourceComponent: WorkspaceMap { map: segment.map; iconFor: segment.iconFor; ink: segment.ink }
    }
    Label {
      text: segment.detail
      opacity: segment.available ? 0.5 : 0.4
      font.pixelSize: Style.font.caption
    }
  }
}
