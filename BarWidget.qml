import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "StatusModel.js" as StatusModel

// dictarchy bar icon (the Arch wave mark, see ArchWave.qml).
//   red while recording or after an error, pulsing while transcribing,
//   dimmed while turned off or while setup is needed
//   left-click   start/stop dictation, or enter the API key while setup is needed
//   right-click  settings menu (API key, language, keys, output, test, log)
//   scroll       next/previous language
//
// State comes from `dictarchy status`, which the CLI also writes to
// $XDG_RUNTIME_DIR/dictarchy/status.json on every change. The widget watches
// that file for instant updates and polls the command every few seconds as a
// fallback (stale recordings, an API key added by hand, a missing file).
BarWidget {
  id: root
  moduleName: "io.github.vyrix44.dictarchy"

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
  // The CLI ships inside the plugin folder (omarchy plugin add clones the whole
  // repository there, and install.sh copies it there). shell.json may override
  // it: { "id": "io.github.vyrix44.dictarchy", "command": "/path/to/dictarchy" }
  readonly property string bundledCommand: home + "/.config/omarchy/plugins/" + moduleName + "/bin/dictarchy"
  readonly property string command: String(setting("command", bundledCommand))
  readonly property string statusPath: runtimeDir !== "" ? runtimeDir + "/dictarchy/status.json" : ""

  property string status: "idle"   // not "state": Item already has one
  property string language: ""
  property string ptt: ""
  property string toggle: ""
  property bool missing: false


  readonly property string label: {
    if (vertical) return ""
    if (status === "disabled") return ""   // the dimmed icon says enough
    if (status === "setup") return strings.t("label.setup")
    return language === "" ? "" : language.toUpperCase()
  }

  // Fills %1 only once the catalog has loaded; before that t() returns the
  // bare key, and QString::arg would warn about the missing placeholder.
  function fill(key, value) {
    var text = strings.t(key)
    return text.indexOf("%1") !== -1 ? text.arg(value) : text
  }

  readonly property string tooltip: {
    if (missing) return fill("state.missing", command)
    var lines = [strings.t("state." + status)]
    if (status === "disabled") {
      lines.push("", strings.t("hint.enable"), strings.t("hint.menu"))
      return lines.join("\n")
    }
    if (status === "setup") {
      lines.push("", strings.t("hint.setup"), strings.t("hint.menu"))
      return lines.join("\n")
    }
    lines.push(language === "auto" ? strings.t("info.languageAuto") : fill("info.language", language.toUpperCase()))
    lines.push(fill("info.ptt", ptt !== "" ? ptt : strings.t("info.off")))
    lines.push(fill("info.toggle", toggle !== "" ? toggle : strings.t("info.off")))
    lines.push("", strings.t("hint.toggle"), strings.t("hint.menu"), strings.t("hint.scroll"))
    return lines.join("\n")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function apply(raw) {
    var data = StatusModel.parse(raw)
    if (!data) return
    missing = false
    status = data.state
    language = data.language
    ptt = data.ptt
    toggle = data.toggle
  }

  function run(args) {
    if (bar) bar.run(Util.shellQuote(command) + " " + args)
  }

  FileView {
    id: statusFile
    path: root.statusPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.apply(text())
  }

  Process {
    id: poll
    command: [root.command, "status", "--write"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.apply(text)
        // The file may not have existed when the watch was set up.
        if (root.statusPath !== "") statusFile.reload()
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0) root.missing = true
    }
  }

  Timer {
    interval: 5000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!poll.running) poll.running = true
  }

  // A touchpad sends many small wheel events per gesture: one language step each.
  Timer {
    id: wheelGate
    interval: 250
  }

  TextMetrics {
    id: labelMetrics
    font.family: button.fontFamily
    font.pixelSize: button.fontSize
    text: root.label
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelText: root.label
    slotSize: root.label === "" ? Style.bar.iconSlot
      : Style.bar.iconSlot + labelMetrics.advanceWidth + Style.space(4)
    active: root.status === "recording" || root.status === "error"
    dimmed: root.status === "disabled" || root.status === "setup" || root.missing
    tooltipText: root.tooltip
    iconComponent: Component {
      Item {
        ArchWave {
          x: (parent.width - width) / 2
          y: (parent.height - height) / 2
          iconSize: button.iconSize
          color: button.active ? button.activeColor : button.foreground
          busy: root.status === "transcribing"
        }
      }
    }
    onPressed: function(b) {
      if (b === Qt.RightButton) root.run("menu")
      else if (b === Qt.LeftButton && root.status === "disabled") root.run("enable")
      else if (b === Qt.LeftButton) root.run(root.status === "setup" ? "setup" : "toggle")
    }
    onWheelMoved: function(delta) {
      if (root.status === "disabled" || root.status === "setup" || wheelGate.running) return
      wheelGate.start()
      root.run(delta > 0 ? "lang next" : "lang prev")
    }
  }
}
