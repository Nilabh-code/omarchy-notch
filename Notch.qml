import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Notch — a top-center prompt pill summoned with a hotkey. Type a prompt,
// press Enter, and it is delivered to the most recent OpenCode session in
// this directory through `opencode api`, without changing windows.
// Escape (or a click outside) closes it.
Item {
  id: root

  property bool opened: false
  property string prompt: ""
  property string statusText: ""
  property bool sending: false

  // Read-only output-bubble mode: a one-liner pops up top-center and hides
  // itself. Never steals the keyboard, never blocks clicks.
  property bool outputMode: false
  property string outputText: ""

  Timer {
    id: hideTimer
    interval: 5000
    onTriggered: root.close()
  }

  // ---- menu palette tokens, like the other overlays ----
  readonly property color background: Commons.Color.menu.background
  readonly property color foreground: Commons.Color.menu.text
  readonly property color border: Commons.Color.menu.border
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  readonly property int cornerRadius: Style.cornerRadius

  function open(payloadJson) {
    root.prompt = ""
    root.statusText = ""
    root.sending = false
    root.outputMode = false
    hideTimer.stop()
    root.opened = true
    Qt.callLater(function() { input.forceActiveFocus() })
  }

  // Pop a one-line bubble showing `text`; hides after a few seconds.
  function show(text) {
    root.outputText = String(text || "")
    root.outputMode = true
    root.statusText = ""
    root.opened = true
    hideTimer.restart()
  }

  function hide() {
    hideTimer.stop()
    root.close()
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  function fail(msg) {
    root.sending = false
    root.statusText = msg
  }

  function submit() {
    if (root.sending) return
    if (!root.prompt.trim()) {
      root.close()
      return
    }
    root.sending = true
    root.statusText = ""
    resolveProc.running = true
  }

  // ---- delivery: latest session in $HOME, then POST the prompt ----
  Process {
    id: resolveProc
    command: ["opencode", "api", "get", "/api/session"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var list = JSON.parse(text)
          if (!Array.isArray(list)) list = list.data || []
          var home = Quickshell.env("HOME")
          var best = null
          for (var i = 0; i < list.length; i++) {
            var s = list[i]
            if (!s || !s.location || s.location.directory !== home) continue
            var t = (s.time && s.time.updated) ? s.time.updated : 0
            if (!best || t > best.t) best = { id: s.id, t: t }
          }
          if (!best) {
            root.fail("no OpenCode session found")
            return
          }
          submitProc.sid = best.id
          submitProc.payload = JSON.stringify({ text: root.prompt })
          submitProc.running = true
        } catch (e) {
          root.fail("could not read OpenCode sessions")
        }
      }
    }
  }

  Process {
    id: submitProc
    property string sid: ""
    property string payload: ""
    command: ["opencode", "api", "post", "/api/session/" + sid + "/prompt", "--data", payload]
    onExited: function(code) {
      if (code === 0) root.close()
      else root.fail("send failed (exit " + code + ")")
    }
  }

  ShellIpc {
    target: "notch"
    function toggle(): void { root.toggle() }
    function open(): void { root.open("{}") }
    function close(): void { root.close() }
    function show(text): void { root.show(text) }
    function hide(): void { root.hide() }
  }

  OverlayWindow {
    id: overlay
    shown: root.opened
    shownKeyboardFocus: root.outputMode ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "nilabh-notch"

    // In input mode, clicking outside the pill closes it. In output mode
    // the surface must let clicks and keys through to whatever is below.
    MouseArea {
      anchors.fill: parent
      enabled: !root.outputMode
      onClicked: root.close()
    }

    // ---- the pill ----
    Item {
      id: pill
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.topMargin: Style.space(44)
      width: Math.min(Style.space(780), parent.width - Style.space(40))
      height: Style.space(54)

      BorderSurface {
        anchors.fill: parent
        radius: height / 2
        color: root.background
        borderSpec: root.borderSpec

        RowLayout {
          visible: !root.outputMode
          anchors.fill: parent
          anchors.leftMargin: Style.space(20)
          anchors.rightMargin: Style.space(20)
          spacing: Style.space(12)

          Text {
            textFormat: Text.PlainText
            text: "\ue900"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.title
          }

          Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: Style.space(6)
            Layout.bottomMargin: Style.space(6)

            // Placeholder drawn by hand: this Qt's TextInput has none.
            Text {
              anchors.verticalCenter: parent.verticalCenter
              visible: input.text === ""
              textFormat: Text.PlainText
              text: root.sending ? "sending…" : "Ask anything — Enter sends, Esc closes"
              color: Util.alpha(root.foreground, 0.4)
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
            }

            TextInput {
              id: input
              anchors.fill: parent
              verticalAlignment: TextInput.AlignVCenter
              color: root.foreground
              selectionColor: Commons.Color.accent
              selectedTextColor: Commons.Color.menu.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              selectByMouse: true
              clip: true
              text: root.prompt
              onTextChanged: root.prompt = text
              // Plain Enter submits, Shift+Enter stays a newline, Escape closes.
              Keys.onReturnPressed: function(event) {
                if (!(event.modifiers & Qt.ShiftModifier)) {
                  root.submit()
                  event.accepted = true
                }
              }
              Keys.onEnterPressed: function(event) {
                if (!(event.modifiers & Qt.ShiftModifier)) {
                  root.submit()
                  event.accepted = true
                }
              }
              Keys.onEscapePressed: function(event) {
                root.close()
                event.accepted = true
              }
            }
          }
        }

        // Output bubble: same pill, read-only one-liner.
        RowLayout {
          visible: root.outputMode
          anchors.fill: parent
          anchors.leftMargin: Style.space(20)
          anchors.rightMargin: Style.space(20)
          spacing: Style.space(12)

          Text {
            textFormat: Text.PlainText
            text: "⚡"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.title
          }

          Text {
            textFormat: Text.PlainText
            text: root.outputText
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
            Layout.fillWidth: true
          }
        }
      }
    }

    // ---- status line under the pill ----
    Text {
      anchors.top: pill.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.topMargin: Style.space(8)
      visible: root.statusText !== ""
      textFormat: Text.PlainText
      text: root.statusText
      color: Commons.Color.urgent
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }
}