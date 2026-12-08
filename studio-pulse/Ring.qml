import QtQuick

// A thin progress ring. Sweeps clockwise from the top; value is 0..1.
Item {
  id: root

  property real value: 0
  property color track: "#33ffffff"
  property color fill: "white"
  property real thickness: Math.max(1.5, Math.min(width, height) * 0.16)

  onValueChanged: canvas.requestPaint()
  onFillChanged: canvas.requestPaint()
  onTrackChanged: canvas.requestPaint()
  onThicknessChanged: canvas.requestPaint()
  onWidthChanged: canvas.requestPaint()
  onHeightChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var cx = width / 2, cy = height / 2
      var r = Math.max(1, Math.min(width, height) / 2 - root.thickness / 2)
      ctx.lineWidth = root.thickness
      ctx.lineCap = "round"
      ctx.strokeStyle = root.track
      ctx.beginPath()
      ctx.arc(cx, cy, r, 0, Math.PI * 2)
      ctx.stroke()
      var sweep = Math.max(0, Math.min(1, root.value))
      if (sweep > 0.001) {
        ctx.strokeStyle = root.fill
        ctx.beginPath()
        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * sweep)
        ctx.stroke()
      }
    }
  }
}
