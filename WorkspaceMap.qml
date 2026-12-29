import QtQuick
import qs.Commons
import qs.Commons as Commons

// A workspace at a glance: where its windows are, in the proportions of its
// screen, over the icons of the apps they belong to.
Column {
  id: view

  property var map: null             // { aspect, windows: [{ x, y, width, height }], apps: [class] }
  property var iconFor: null
  property color ink: Commons.Color.menu.text
  readonly property int maxIcons: 4
  readonly property var apps: map ? map.apps : []

  spacing: Style.space(4)

  Item {
    anchors.horizontalCenter: parent.horizontalCenter
    width: Style.space(66)
    height: Style.space(37)

    Rectangle {
      id: frame
      readonly property real aspect: view.map ? view.map.aspect : 1
      anchors.centerIn: parent
      width: Math.round(Math.min(parent.width, parent.height * aspect))
      height: Math.round(Math.min(parent.height, parent.width / aspect))
      color: Util.alpha(view.ink, 0.06)
      border.width: 1
      border.color: Util.alpha(view.ink, 0.25)

      Repeater {
        model: view.map ? view.map.windows : []
        delegate: Rectangle {
          required property var modelData
          x: 2 + modelData.x * (frame.width - 4)
          y: 2 + modelData.y * (frame.height - 4)
          width: Math.max(2, modelData.width * (frame.width - 4))
          height: Math.max(2, modelData.height * (frame.height - 4))
          // Opaque, so a floating window reads as on top of the others.
          color: Qt.tint(Commons.Color.menu.background, Util.alpha(view.ink, 0.25))
          border.width: 1
          border.color: Util.alpha(view.ink, 0.6)
        }
      }
    }
  }

  // Keeps its height when empty, so every workspace lines up.
  Item {
    anchors.horizontalCenter: parent.horizontalCenter
    width: icons.width
    height: Style.space(14)

    Row {
      id: icons
      height: parent.height
      spacing: Style.space(3)

      Repeater {
        model: view.apps.slice(0, view.apps.length > view.maxIcons ? view.maxIcons - 1 : view.maxIcons)
        delegate: Image {
          required property string modelData
          width: Style.space(14)
          height: width
          sourceSize.width: width * 2
          sourceSize.height: width * 2
          asynchronous: true
          source: view.iconFor ? view.iconFor(modelData) : ""
        }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: view.apps.length > view.maxIcons
        textFormat: Text.PlainText
        text: "+" + Commons.I18n.formatNumber(view.apps.length - view.maxIcons + 1)
        color: view.ink
        opacity: 0.6
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}
