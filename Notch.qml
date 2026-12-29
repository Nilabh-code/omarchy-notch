import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Notch v2 — top-center prompt pill summoned with a hotkey.
//  • Enter delivers the prompt to a chosen OpenCode session (Tab cycles sessions)
//  • "hey <agent> <prompt>" routes to another AI: hey hermes / hey claude /
//    hey codex / hey opencode / any Hermes profile (hey orchestrator,
//    hey design 3d bot, …). A bare "hey <agent>" pins it (sticky); the pill
//    label shows the active router. Routing runs via ~/.local/bin/notch-agent.
//  • ↑/↓ recall previous prompts (history kept in history.jsonl)
//  • Ctrl+S opens theme/size settings (persisted in settings.json)
//  • Multi-line output bubbles (rich mode) with a copy button; one-liners
//    still auto-hide. Escape closes anything.
Item {
  id: root

  // State lives outside the plugin dir: the shell hot-reloads plugins when
  // files inside them change, which would reset the notch mid-use.
  property string stateDir: Quickshell.env("HOME") + "/.config/omarchy/notch-state"
  property string cfgPath: stateDir + "/settings.json"

  // ---- settings (persisted) ----
  property string accentHex: "#2dd4a7"
  property color accent: accentHex
  property real widthScale: 1.0
  property int topMargin: 44
  property real surfaceOpacity: 0.94
  property bool settingsOpen: false

  // ---- pill state ----
  property bool opened: false
  property string prompt: ""
  property string statusText: ""
  property bool sending: false

  // ---- sessions ----
  property var sessions: []
  property int sessionIdx: 0

  // ---- agent router (hey <target> …) ----
  property string agentTarget: ""           // sticky target, "" = OpenCode flow
  property string agentOut: ""
  readonly property string agentScript: Quickshell.env("HOME") + "/.local/bin/notch-agent"

  // ---- output bubble ----
  property bool outputMode: false
  property bool richOutput: false
  property string outputText: ""
  property bool copiedFlash: false

  // ---- live progress / ask buttons / history / voice ----
  property bool progressMode: false
  property var askButtons: []
  property bool historyOpen: false
  property var historyEntries: []
  property bool dictating: false
  readonly property string histPath: stateDir + "/history.jsonl"

  Timer {
    id: hideTimer
    interval: 5000
    onTriggered: root.close()
  }
  Timer {
    id: richTimer
    interval: 30000
    onTriggered: root.close()
  }

  readonly property color background: Commons.Color.menu.background
  readonly property color foreground: Commons.Color.menu.text
  readonly property color border: Commons.Color.menu.border
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  readonly property int cornerRadius: Style.cornerRadius

  function shQuote(s) {
    return "'" + String(s).replace(/'/g, "'\\''") + "'"
  }

  // ---- persistence ----
  Process {
    id: cfgLoadProc
    command: ["sh", "-c", "cat '" + root.cfgPath + "' 2>/dev/null"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          if (d && d.accent) root.accentHex = d.accent
          if (d && d.width) root.widthScale = d.width
          if (d && d.top) root.topMargin = d.top
          if (d && d.opacity) root.surfaceOpacity = d.opacity
        } catch (e) {}
      }
    }
  }

  Process {
    id: writeProc
    property string cmd: ""
    command: ["sh", "-c", cmd]
  }

  function saveSettings() {
    var obj = { accent: root.accentHex, width: root.widthScale, top: root.topMargin, opacity: root.surfaceOpacity }
    writeProc.cmd = "mkdir -p " + root.shQuote(root.stateDir) + " && printf '%s' " + root.shQuote(JSON.stringify(obj)) + " > " + root.shQuote(root.cfgPath)
    writeProc.running = true
  }

  // ---- lifecycle ----
  function open(payloadJson) {
    root.prompt = ""
    root.statusText = ""
    root.sending = false
    root.outputMode = false
    root.richOutput = false
    root.settingsOpen = false
    root.historyOpen = false
    root.progressMode = false
    root.askButtons = []
    root.sessionIdx = 0
    hideTimer.stop()
    richTimer.stop()
    root.opened = true
    listProc.running = true
    Qt.callLater(function() { input.forceActiveFocus() })
  }

  function show(text, noLog) {
    root.outputText = String(text || "")
    var rich = root.outputText.indexOf("\n") !== -1 || root.outputText.length > 70
    root.richOutput = rich
    root.progressMode = false
    root.askButtons = []
    root.historyOpen = false
    root.outputMode = true
    root.statusText = ""
    root.opened = true
    if (!noLog) root.logHistory(root.outputText)
    if (rich) richTimer.restart()
    else hideTimer.restart()
  }

  // ---- live progress bubble (stays open until done()) ----
  function progress(msg) {
    root.outputText = String(msg || "")
    root.richOutput = true
    root.progressMode = true
    root.askButtons = []
    root.historyOpen = false
    root.outputMode = true
    root.statusText = ""
    root.opened = true
    hideTimer.stop()
    richTimer.stop()
  }

  function done(msg) {
    root.progressMode = false
    root.show(String(msg || ""))
  }

  // ---- question card with clickable action buttons ----
  function ask(msg, buttonsJson) {
    root.outputText = String(msg || "")
    root.richOutput = true
    root.progressMode = false
    root.historyOpen = false
    try {
      var arr = JSON.parse(buttonsJson || "[]")
      root.askButtons = Array.isArray(arr) ? arr.slice(0, 3) : []
    } catch (e) {
      root.askButtons = []
    }
    root.outputMode = true
    root.statusText = ""
    root.opened = true
    root.logHistory(root.outputText)
    richTimer.restart()
  }

  function runAction(cmd) {
    writeProc.cmd = String(cmd)
    writeProc.running = true
    root.close()
  }

  // ---- bubble history ----
  function logHistory(text) {
    var rec = JSON.stringify({ t: Math.floor(Date.now() / 1000), text: String(text) })
    writeProc.cmd = "printf '%s\\n' " + root.shQuote(rec) + " >> " + root.shQuote(root.histPath)
    writeProc.running = true
  }

  function openHistory() {
    root.historyEntries = []
    root.historyOpen = true
    root.outputMode = false
    root.settingsOpen = false
    root.opened = true
    hideTimer.stop()
    richTimer.stop()
    histLoadProc.running = true
  }

  // ---- voice dictation (superwhisper auto-commits into the focused input) ----
  function toggleDictation() {
    if (root.dictating) {
      root.dictating = false
      root.statusText = ""
      dictStopProc.running = true
    } else {
      root.dictating = true
      root.statusText = "🎤 listening… speak, then click ⏹"
      dictStartProc.running = true
    }
  }

  function hide() {
    hideTimer.stop()
    richTimer.stop()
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
    var raw = root.prompt.trim()
    if (!raw) {
      root.close()
      return
    }
    // "hey <agent> …" — hand the whole line to the router script
    if (/^hey[\s,]+/i.test(raw)) {
      root.sending = true
      root.statusText = "routing…"
      root.agentOut = ""
      agentProc.prompt = raw
      agentProc.explicitTarget = ""
      agentProc.running = true
      return
    }
    // sticky agent target pinned with a bare "hey <agent>"
    if (root.agentTarget !== "" && root.agentTarget !== "opencode") {
      root.sending = true
      root.statusText = "hey " + root.agentTarget + " is working…"
      root.agentOut = ""
      agentProc.prompt = raw
      agentProc.explicitTarget = root.agentTarget
      agentProc.running = true
      return
    }
    root.sending = true
    root.statusText = ""
    if (root.sessions.length > 0) {
      var s = root.sessions[Math.min(root.sessionIdx, root.sessions.length - 1)]
      submitTo(s.id)
    } else {
      resolveProc.running = true
    }
  }

  // ---- agent router delivery ----
  Process {
    id: agentProc
    property string prompt: ""
    property string explicitTarget: ""
    command: agentProc.explicitTarget !== ""
      ? [root.agentScript, "--target", agentProc.explicitTarget, agentProc.prompt]
      : [root.agentScript, agentProc.prompt]
    stdout: StdioCollector {
      onStreamFinished: root.agentOut = text
    }
    onExited: function(code) {
      if (code === 3) {
        // OpenCode handoff: stdout carries the extracted prompt
        root.agentTarget = ""
        root.sending = false
        root.statusText = ""
        if (root.agentOut.trim() === "") {
          root.fail("router lost the prompt — try again")
          return
        }
        root.prompt = root.agentOut
        if (root.sessions.length > 0) {
          var s = root.sessions[Math.min(root.sessionIdx, root.sessions.length - 1)]
          submitTo(s.id)
        } else {
          resolveProc.running = true
        }
        return
      }
      root.sending = false
      root.statusText = ""
      var out = root.agentOut.trim()
      if (code === 0 && out !== "") {
        root.show(out)
        stickyLoadProc.running = true // refresh sticky label from router state
      } else if (code === 0) {
        root.fail("empty response from agent")
      } else {
        root.fail(out !== "" ? out.slice(0, 140) : "agent failed (exit " + code + ")")
      }
      root.agentOut = ""
    }
  }

  Process {
    id: stickyLoadProc
    command: ["cat", root.stateDir + "/last-target"]
    stdout: StdioCollector {
      onStreamFinished: {
        var t = text.trim()
        if (t !== "") root.agentTarget = t
      }
    }
  }

  function submitTo(sid) {
    submitProc.sid = sid
    submitProc.payload = JSON.stringify({ text: root.prompt })
    submitProc.running = true
  }

  // ---- delivery ----
  Process {
    id: listProc
    command: ["opencode", "api", "get", "/api/session"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var list = JSON.parse(text)
          if (!Array.isArray(list)) list = list.data || []
          var home = Quickshell.env("HOME")
          var out = []
          for (var i = 0; i < list.length; i++) {
            var s = list[i]
            if (!s || !s.location) continue
            var t = (s.time && s.time.updated) ? s.time.updated : 0
            out.push({ id: s.id, dir: s.location.directory === home ? "home" : s.location.directory, t: t })
          }
          out.sort(function(a, b) { return b.t - a.t })
          root.sessions = out.slice(0, 8)
        } catch (e) {
          root.sessions = []
        }
      }
    }
  }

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
          root.submitTo(best.id)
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
    function show(msg: string): void { root.show(msg) }
    function hide(): void { root.hide() }
    function progress(msg: string): void { root.progress(msg) }
    function done(msg: string): void { root.done(msg) }
    function ask(msg: string, buttons: string): void { root.ask(msg, buttons) }
    function history(): void { root.openHistory() }
  }

  Process {
    id: histLoadProc
    command: ["sh", "-c", "tail -n 30 '" + root.histPath + "' 2>/dev/null"]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = text.split("\n")
        var out = []
        for (var i = lines.length - 1; i >= 0; i--) {
          try {
            var d = JSON.parse(lines[i])
            if (d && d.text) out.push(d)
          } catch (e) {}
        }
        root.historyEntries = out
      }
    }
  }

  Process {
    id: dictStartProc
    command: ["superwhisper", "start"]
  }

  Process {
    id: dictStopProc
    command: ["superwhisper", "stop"]
  }

  Component.onCompleted: {
    cfgLoadProc.running = true
  }

  function sessionLabel(): string {
    if (root.agentTarget !== "" && root.agentTarget !== "opencode")
      return "hey " + root.agentTarget
    if (root.sessions.length === 0) return "latest"
    var s = root.sessions[Math.min(root.sessionIdx, root.sessions.length - 1)]
    return s.dir.length > 14 ? "…" + s.dir.slice(-13) : s.dir
  }

  OverlayWindow {
    id: overlay
    shown: root.opened
    shownKeyboardFocus: root.outputMode ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "nilabh-notch"

    MouseArea {
      anchors.fill: parent
      enabled: !root.outputMode && !root.settingsOpen
      onClicked: root.close()
    }

    ColumnLayout {
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.topMargin: Style.space(root.topMargin)
      opacity: root.outputMode ? 1.0 : root.surfaceOpacity
      spacing: Style.space(8)
      width: Math.min(Style.space(820), parent.width - Style.space(40)) * root.widthScale

      // ---- the pill ----
      Item {
        id: pill
        Layout.fillWidth: true
        Layout.preferredHeight: Style.space(54)
        visible: !root.outputMode && !root.historyOpen

        BorderSurface {
          anchors.fill: parent
          radius: height / 2
          color: root.background
          borderSpec: root.borderSpec

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(20)
            anchors.rightMargin: Style.space(20)
            spacing: Style.space(12)

            Text {
              textFormat: Text.PlainText
              text: "\ue900"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.title
            }

            Item {
              Layout.fillWidth: true
              Layout.fillHeight: true
              Layout.topMargin: Style.space(6)
              Layout.bottomMargin: Style.space(6)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: input.text === ""
                textFormat: Text.PlainText
                text: root.sending ? "sending…" : "Ask anything — Enter sends · 🎤 dictates · 'hey frost …' instant · Esc closes"
                color: Util.alpha(root.foreground, 0.4)
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
              }

              TextInput {
                id: input
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                color: root.foreground
                selectionColor: root.accent
                selectedTextColor: Commons.Color.menu.text
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
                selectByMouse: true
                clip: true
                text: root.prompt
                onTextChanged: root.prompt = text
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
                Keys.onTabPressed: function(event) {
                  root.sessionIdx = (root.sessionIdx + 1) % Math.max(1, root.sessions.length)
                  root.statusText = ""
                  event.accepted = true
                }
                Keys.onShortcutOverride: function(event) {
                  if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_S || event.key === Qt.Key_s)) {
                    root.settingsOpen = true
                    event.accepted = true
                  } else if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_H || event.key === Qt.Key_h)) {
                    root.openHistory()
                    event.accepted = true
                  }
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              text: "◈ " + root.sessionLabel()
              color: Util.alpha(root.accent, 0.8)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              textFormat: Text.PlainText
              text: root.dictating ? "⏹" : "🎤"
              color: root.dictating ? Commons.Color.urgent : Util.alpha(root.accent, 0.8)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              MouseArea {
                anchors.fill: parent
                onClicked: root.toggleDictation()
              }
            }
          }
        }
      }

      // ---- settings card ----
      BorderSurface {
        Layout.fillWidth: true
        Layout.preferredHeight: settingsCol.implicitHeight + Style.space(24)
        visible: root.settingsOpen && !root.outputMode
        radius: root.cornerRadius
        color: root.background
        borderSpec: root.borderSpec

        ColumnLayout {
          id: settingsCol
          anchors.fill: parent
          anchors.margins: Style.space(12)
          spacing: Style.space(10)

          Text {
            textFormat: Text.PlainText
            text: "notch settings"
            color: root.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          RowLayout {
            spacing: Style.space(10)
            Text {
              textFormat: Text.PlainText
              text: "accent"
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Repeater {
              model: ["#2dd4a7", "#60a5fa", "#f472b6", "#f59e0b"]
              delegate: Rectangle {
                width: 18
                height: 18
                radius: 9
                color: modelData
                border.width: root.accentHex === modelData ? 2 : 0
                border.color: Commons.Color.menu.text
                MouseArea {
                  anchors.fill: parent
                  onClicked: {
                    root.accentHex = modelData
                    root.saveSettings()
                  }
                }
              }
            }
            Item { Layout.fillWidth: true }
            Text {
              textFormat: Text.PlainText
              text: "width"
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: "−"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  root.widthScale = Math.max(0.7, root.widthScale - 0.1)
                  root.saveSettings()
                }
              }
            }
            Text {
              textFormat: Text.PlainText
              text: "+"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  root.widthScale = Math.min(1.6, root.widthScale + 0.1)
                  root.saveSettings()
                }
              }
            }
          }

          RowLayout {
            spacing: Style.space(10)
            Text {
              textFormat: Text.PlainText
              text: "top"
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: "−"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  root.topMargin = Math.max(8, root.topMargin - 8)
                  root.saveSettings()
                }
              }
            }
            Text {
              textFormat: Text.PlainText
              text: "+"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  root.topMargin = Math.min(200, root.topMargin + 8)
                  root.saveSettings()
                }
              }
            }
            Item { Layout.fillWidth: true }
            Text {
              textFormat: Text.PlainText
              text: "opacity"
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: "−"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  root.surfaceOpacity = Math.max(0.5, root.surfaceOpacity - 0.05)
                  root.saveSettings()
                }
              }
            }
            Text {
              textFormat: Text.PlainText
              text: "+"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  root.surfaceOpacity = Math.min(1.0, root.surfaceOpacity + 0.05)
                  root.saveSettings()
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            text: "Tab cycles session · 'hey <agent> …' routes · saved automatically"
            color: Util.alpha(root.foreground, 0.5)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
      }

      // ---- one-line output bubble ----
      BorderSurface {
        Layout.fillWidth: true
        Layout.preferredHeight: Style.space(54)
        visible: root.outputMode && !root.richOutput
        radius: height / 2
        color: root.background
        borderSpec: root.borderSpec

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: Style.space(20)
          anchors.rightMargin: Style.space(20)
          spacing: Style.space(12)

          Text {
            textFormat: Text.PlainText
            text: "⚡"
            color: root.accent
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

      // ---- rich output card ----
      BorderSurface {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(480, richText.implicitHeight + Style.space(56))
        visible: root.outputMode && root.richOutput
        radius: root.cornerRadius
        color: root.background
        borderSpec: root.borderSpec

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.space(14)
          spacing: Style.space(8)

          RowLayout {
            Layout.fillWidth: true
            Text {
              textFormat: Text.PlainText
              text: root.progressMode ? "⏳ working…" : "⚡ answer"
              color: root.progressMode ? Commons.Color.urgent : root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            Item { Layout.fillWidth: true }
            Text {
              textFormat: Text.PlainText
              text: root.copiedFlash ? "copied ✓" : "⧉ copy"
              color: root.copiedFlash ? root.accent : Util.alpha(root.foreground, 0.7)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              MouseArea {
                anchors.fill: parent
                onClicked: {
                  Quickshell.clipboardText = root.outputText
                  root.copiedFlash = true
                  copyFlashTimer.restart()
                }
              }
            }
            Text {
              textFormat: Text.PlainText
              text: "✕"
              color: Util.alpha(root.foreground, 0.7)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              MouseArea {
                anchors.fill: parent
                onClicked: root.close()
              }
            }
          }

          Flickable {
            id: richFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: richText.implicitHeight
            clip: true

            Text {
              id: richText
              width: richFlick.width
              textFormat: Text.PlainText
              text: root.outputText
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              wrapMode: Text.Wrap
            }
          }

          RowLayout {
            Layout.fillWidth: true
            visible: root.askButtons.length > 0
            spacing: Style.space(8)
            Item { Layout.fillWidth: true }
            Repeater {
              model: root.askButtons
              delegate: BorderSurface {
                Layout.preferredHeight: Style.space(32)
                Layout.preferredWidth: askBtnText.implicitWidth + Style.space(28)
                radius: root.cornerRadius
                color: root.background
                borderSpec: root.borderSpec

                Text {
                  id: askBtnText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: root.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
                MouseArea {
                  anchors.fill: parent
                  onClicked: root.runAction(modelData.cmd)
                }
              }
            }
          }
        }
      }
      // ---- bubble history card ----
      BorderSurface {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(480, histCol.implicitHeight + Style.space(24))
        visible: root.historyOpen
        radius: root.cornerRadius
        color: root.background
        borderSpec: root.borderSpec

        ColumnLayout {
          id: histCol
          anchors.fill: parent
          anchors.margins: Style.space(12)
          spacing: Style.space(6)

          RowLayout {
            Layout.fillWidth: true
            Text {
              textFormat: Text.PlainText
              text: "bubble history — last 30"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            Item { Layout.fillWidth: true }
            Text {
              textFormat: Text.PlainText
              text: "✕"
              color: Util.alpha(root.foreground, 0.7)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              MouseArea {
                anchors.fill: parent
                onClicked: root.close()
              }
            }
          }

          Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: histList.implicitHeight
            clip: true

            ColumnLayout {
              id: histList
              width: parent.width
              spacing: Style.space(4)

              Text {
                visible: root.historyEntries.length === 0
                textFormat: Text.PlainText
                text: "nothing logged yet — bubbles you receive get recorded here"
                color: Util.alpha(root.foreground, 0.5)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }

              Repeater {
                model: root.historyEntries
                delegate: RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(8)

                  Text {
                    textFormat: Text.PlainText
                    text: Qt.formatDateTime(new Date(modelData.t * 1000), "MMM d hh:mm")
                    color: Util.alpha(root.foreground, 0.5)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: modelData.text.length > 90 ? modelData.text.slice(0, 90) + "…" : modelData.text
                    elide: Text.ElideRight
                    color: root.foreground
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    MouseArea {
                      anchors.fill: parent
                      onClicked: {
                        root.historyOpen = false
                        root.show(modelData.text, true)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    // ---- status line under the stack ----
    Text {
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.topMargin: Style.space(root.topMargin) + Style.space(64)
      visible: root.statusText !== ""
      textFormat: Text.PlainText
      text: root.statusText
      color: Commons.Color.urgent
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  Timer {
    id: copyFlashTimer
    interval: 1500
    onTriggered: root.copiedFlash = false
  }
}