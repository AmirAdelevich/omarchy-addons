import QtQuick

// Tiny sparkline of the last samples, newest on the right. Normalises to the
// series maximum so a quiet idle line stays flat instead of vanishing.
Item {
  id: root

  property var values: []
  property color color: "white"
  property real maxValue: 0

  onValuesChanged: canvas.requestPaint()
  onColorChanged: canvas.requestPaint()
  onWidthChanged: canvas.requestPaint()
  onHeightChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var vals = root.values || []
      if (vals.length < 2 || width < 4 || height < 4) return
      var peak = root.maxValue
      if (peak <= 0) {
        peak = 0
        for (var i = 0; i < vals.length; i++) peak = Math.max(peak, vals[i])
      }
      if (peak <= 0) peak = 1
      var step = width / (vals.length - 1)
      ctx.lineWidth = Math.max(1, Math.round(height * 0.12))
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.strokeStyle = root.color
      ctx.beginPath()
      for (var j = 0; j < vals.length; j++) {
        var x = j * step
        var y = height - Math.max(1, (vals[j] / peak) * (height - ctx.lineWidth))
        if (j === 0) ctx.moveTo(x, y)
        else ctx.lineTo(x, y)
      }
      ctx.stroke()
    }
  }
}
