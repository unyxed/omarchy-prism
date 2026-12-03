import QtQuick
import qs.Commons

// Drag-only slider for the Prism settings popup.
//
// Same look and API as the shared PanelSlider, minus its scroll-wheel
// handling: a wheel over the knob was eaten by the slider and retuned the
// setting instead of scrolling the popup. With no wheel handler here, wheel
// events propagate to the surrounding Flickable and the list scrolls.
// Values change on press/drag only.
Item {
  id: root

  property real value: 0
  property real minimum: 0
  property real maximum: 1
  property real step: 0.05
  property bool integer: false
  property color trackColor: "#333"
  property color fillColor: "#fff"
  property color knobColor: "#fff"
  property color borderColor: "#101315"
  property bool dragging: false
  property real trackHeight: Math.max(4, Math.round(Style.spacing.controlHeight * 0.11))
  property real knobSize: Math.max(14, Math.round(Style.spacing.controlHeight * 0.38))
  property real liveValue: value

  onValueChanged: if (!dragging) liveValue = value

  signal moved(real value)
  signal released(real value)

  implicitWidth: Style.space(200)
  implicitHeight: Math.max(Style.space(22), knobSize + Style.spacing.md)

  readonly property real range: Math.max(0.0001, maximum - minimum)
  readonly property real progress: Math.max(0, Math.min(1, (liveValue - minimum) / range))
  readonly property bool hot: hover.hovered || root.dragging

  function valueFromX(x) {
    if (track.width <= 0) return root.minimum
    var fraction = Math.max(0, Math.min(1, (x - track.x) / track.width))
    var raw = root.minimum + fraction * root.range
    if (root.integer) raw = Math.round(raw)
    return Math.max(root.minimum, Math.min(root.maximum, raw))
  }

  Rectangle {
    id: track
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: root.knobSize / 2
    anchors.rightMargin: root.knobSize / 2
    height: root.trackHeight
    radius: height / 2
    color: root.trackColor
  }

  Rectangle {
    id: fill
    anchors.verticalCenter: track.verticalCenter
    anchors.left: track.left
    height: track.height
    radius: track.radius
    color: root.fillColor
    width: track.width * root.progress

    Behavior on width {
      enabled: !root.dragging
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }
  }

  Rectangle {
    id: knob
    width: root.knobSize
    height: root.knobSize
    radius: width / 2
    color: root.knobColor
    border.width: Math.max(1, Style.space(2))
    border.color: root.borderColor
    anchors.verticalCenter: track.verticalCenter
    x: track.x + track.width * root.progress - width / 2
    scale: root.hot ? 1.15 : 1.0

    Behavior on x {
      enabled: !root.dragging
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }

    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
    }
  }

  HoverHandler {
    id: hover
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton
    // No onWheel on purpose: the wheel belongs to the popup's Flickable.

    onPressed: function (m) {
      root.dragging = true
      var next = root.valueFromX(m.x)
      root.liveValue = next
      root.moved(next)
    }
    onPositionChanged: function (m) {
      if (!root.dragging) return
      var next = root.valueFromX(m.x)
      root.liveValue = next
      root.moved(next)
    }
    onReleased: function () {
      if (!root.dragging) return
      root.dragging = false
      root.released(root.liveValue)
      root.liveValue = root.value
    }
  }
}
