import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Ui

// Draw — a fullscreen annotation layer over everything on the desktop.
// Super+Shift+D toggles draw mode. While capturing: left-drag draws,
// 1 pen / 2 arrow / 3 rect, V cycles color, C clears, Esc keeps the
// strokes on screen and releases the mouse so you can keep working.
Item {
  id: root

  property bool shown: false
  property bool capturing: false
  property bool drawing: false
  property int tool: 1
  property color drawColor: "#2dd4a7"
  property var colors: ["#2dd4a7", "#ffffff", "#ef4444", "#f59e0b", "#a78bfa"]
  property int colorIdx: 0
  property var strokes: []
  property var cur: null

  function toggle() {
    if (!root.shown) {
      root.shown = true
      root.capturing = true
      Qt.callLater(function() {
        keyCatcher.forceActiveFocus()
        canvas.requestPaint()
      })
    } else {
      // Hide the surface so nothing below is blocked. Strokes stay in memory
      // and reappear on the next toggle; C wipes them.
      root.shown = false
      root.capturing = false
    }
  }

  function clear() {
    root.strokes = []
    root.cur = null
    canvas.requestPaint()
  }

  function hide() {
    root.shown = false
    root.capturing = false
  }

  ShellIpc {
    target: "draw"
    function toggle(): void { root.toggle() }
    function clear(): void { root.clear() }
    function hide(): void { root.hide() }
  }

  OverlayWindow {
    id: overlay
    shown: root.shown
    shownKeyboardFocus: root.capturing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "nilabh-draw"

    Canvas {
      id: canvas
      anchors.fill: parent
      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        var all = root.strokes
        if (root.cur) all = root.strokes.concat([root.cur])
        for (var i = 0; i < all.length; i++) {
          var s = all[i]
          ctx.strokeStyle = s.color
          ctx.fillStyle = s.color
          ctx.lineWidth = 3
          ctx.lineCap = "round"
          ctx.lineJoin = "round"
          var pts = s.pts
          if (s.tool === 1) {
            ctx.beginPath()
            ctx.moveTo(pts[0][0], pts[0][1])
            for (var j = 1; j < pts.length; j++) ctx.lineTo(pts[j][0], pts[j][1])
            ctx.stroke()
          } else if (s.tool === 2) {
            var x0 = pts[0][0], y0 = pts[0][1]
            var x1 = pts[pts.length - 1][0], y1 = pts[pts.length - 1][1]
            var ang = Math.atan2(y1 - y0, x1 - x0)
            var hl = 16
            ctx.beginPath()
            ctx.moveTo(x0, y0)
            ctx.lineTo(x1, y1)
            ctx.moveTo(x1, y1)
            ctx.lineTo(x1 - hl * Math.cos(ang - Math.PI / 7), y1 - hl * Math.sin(ang - Math.PI / 7))
            ctx.moveTo(x1, y1)
            ctx.lineTo(x1 - hl * Math.cos(ang + Math.PI / 7), y1 - hl * Math.sin(ang + Math.PI / 7))
            ctx.stroke()
          } else {
            ctx.beginPath()
            ctx.rect(Math.min(x0, pts[pts.length - 1][0]), Math.min(y0, pts[pts.length - 1][1]),
                     Math.abs(pts[pts.length - 1][0] - x0), Math.abs(pts[pts.length - 1][1] - y0))
            ctx.stroke()
          }
        }
      }
    }

    MouseArea {
      id: drawArea
      anchors.fill: parent
      enabled: root.capturing
      onPressed: function(mouse) {
        root.drawing = true
        var pt = [[mouse.x, mouse.y]]
        if (root.tool === 2 || root.tool === 3) {
          root.cur = { tool: root.tool, color: root.drawColor, pts: pt.concat([[mouse.x, mouse.y]]) }
        } else {
          root.cur = { tool: 1, color: root.drawColor, pts: pt }
        }
        canvas.requestPaint()
      }
      onPositionChanged: function(mouse) {
        if (!root.drawing || !root.cur) return
        if (root.tool === 1) {
          root.cur.pts = root.cur.pts.concat([[mouse.x, mouse.y]])
        } else {
          root.cur.pts = [root.cur.pts[0], [mouse.x, mouse.y]]
        }
        canvas.requestPaint()
      }
      onReleased: function(mouse) {
        if (root.cur && root.cur.pts.length > 1) {
          root.strokes = root.strokes.concat([root.cur])
        } else if (root.cur && root.cur.tool === 1 && root.cur.pts.length === 1) {
          root.strokes = root.strokes.concat([root.cur])
        }
        root.cur = null
        root.drawing = false
        canvas.requestPaint()
      }
    }

    // keyboard while capturing
    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: root.capturing
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_1) { root.tool = 1; event.accepted = true }
        else if (event.key === Qt.Key_2) { root.tool = 2; event.accepted = true }
        else if (event.key === Qt.Key_3) { root.tool = 3; event.accepted = true }
        else if (event.key === Qt.Key_C) { root.clear(); event.accepted = true }
        else if (event.key === Qt.Key_V) {
          root.colorIdx = (root.colorIdx + 1) % root.colors.length
          root.drawColor = root.colors[root.colorIdx]
          event.accepted = true
        }
        else if (event.key === Qt.Key_Escape) {
          root.shown = false
          root.capturing = false
          event.accepted = true
        }
      }
    }

    // hint bar while capturing
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 16
      visible: root.capturing
      width: hintText.implicitWidth + 28
      height: 30
      radius: 15
      color: "#cc101010"
      border.width: 1
      border.color: root.drawColor
      Text {
        id: hintText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "1 pen · 2 arrow · 3 rect · V color · C clear · Esc hide (kept)"
        color: root.drawColor
        font.family: "JetBrains Mono"
        font.pixelSize: 13
      }
    }
  }
}