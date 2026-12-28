import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Ui

// Virtual Cursors — one named, colored pointer per agent.
// The MCP desktop server drives this over IPC:
//   omarchy-shell cursors add <name> <color> <x> <y>
//   omarchy-shell cursors move <name> <x> <y>
//   omarchy-shell cursors remove <name>
//   omarchy-shell cursors clear
// The surface is purely visual: it never takes input, so clicks and keys
// always reach the apps below.
Item {
  id: root

  property var cursors: []

  function find(name) {
    for (var i = 0; i < root.cursors.length; i++) {
      if (root.cursors[i].name === name) return i
    }
    return -1
  }

  ShellIpc {
    target: "cursors"
    function add(name: string, color: string, x: int, y: int): void {
      var list = root.cursors.slice()
      var idx = root.find(name)
      var entry = { name: name, color: color, x: x, y: y }
      if (idx >= 0) list[idx] = entry
      else list.push(entry)
      root.cursors = list
    }
    function move(name: string, x: int, y: int): void {
      var idx = root.find(name)
      if (idx < 0) return
      var list = root.cursors.slice()
      var entry = Object.assign({}, list[idx], { x: x, y: y })
      list[idx] = entry
      root.cursors = list
    }
    function remove(name: string): void {
      root.cursors = root.cursors.filter(function(c) { return c.name !== name })
    }
    function clear(): void {
      root.cursors = []
    }
  }

  // Names that have already popped in once (so moving a cursor never
  // re-triggers the entrance animation).
  property var popDone: ({})

  OverlayWindow {
    id: overlay
    shown: root.cursors.length > 0
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "nilabh-cursors"

    // Never capture input: this layer is paint-only.
    Repeater {
      model: root.cursors
      delegate: Item {
        id: cur
        required property var modelData
        x: modelData.x
        y: modelData.y
        width: 200
        height: 60
        property real pop: root.popDone[modelData.name] ? 1 : 0
        scale: 0.2 + 0.8 * pop
        opacity: pop

        NumberAnimation {
          id: popIn
          target: cur
          property: "pop"
          from: 0
          to: 1
          duration: 260
          easing.type: Easing.OutBack
          easing.overshoot: 1.7
        }

        Component.onCompleted: {
          var done = Object.assign({}, root.popDone)
          done[modelData.name] = true
          root.popDone = done
          popIn.start()
        }

        // Pointer glyph, filled with the agent's color.
        Canvas {
          id: glyph
          width: 24
          height: 32
          onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.beginPath()
            ctx.moveTo(1, 1)
            ctx.lineTo(1, 21)
            ctx.lineTo(6.5, 16.5)
            ctx.lineTo(10, 24.5)
            ctx.lineTo(13.5, 23)
            ctx.lineTo(10, 15)
            ctx.lineTo(16.5, 15)
            ctx.closePath()
            ctx.fillStyle = modelData.color
            ctx.fill()
            ctx.strokeStyle = "#141414"
            ctx.lineWidth = 1.4
            ctx.stroke()
          }
          Component.onCompleted: requestPaint()
        }

        // Name tag in the agent's color.
        Rectangle {
          x: 18
          y: 22
          width: nameText.implicitWidth + 16
          height: 22
          radius: 6
          color: "#d9000000"
          border.width: 1
          border.color: modelData.color
          Text {
            id: nameText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: modelData.name
            color: modelData.color
            font.family: "JetBrains Mono"
            font.pixelSize: 12
          }
        }
      }
    }
  }
}