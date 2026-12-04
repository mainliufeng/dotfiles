import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "liufeng.layout"

  readonly property var monitor: {
    var window = root.QsWindow.window
    return window && window.screen ? Hyprland.monitorFor(window.screen) : Hyprland.focusedMonitor
  }
  readonly property int workspaceId: root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  readonly property var labels: ({ master: "Master", cascade: "Cascade", scrolling: "Scrolling", floating: "Floating", dwindle: "Dwindle", monocle: "Monocle" })
  property string label: ""
  property int generation: 0

  function refresh() {
    generation++
    if (workspaceId < 1) label = ""
    readCurrent()
  }

  function readCurrent() {
    if (probe.running || workspaceId < 1) return
    probe.generation = root.generation
    probe.command = ["hyprctl", "repl", "return DotfilesCurrentLayout(" + String(workspaceId) + ")"]
    probe.running = true
  }

  onWorkspaceIdChanged: refresh()
  Component.onCompleted: refresh()

  ShellIpc {
    target: "liufeng.layout"
    function refresh(): void { root.broadcast("refresh") }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && (event.name === "configreloaded" || event.name === "focusedmon" || event.name === "moveworkspacev2"))
        root.refresh()
    }
  }

  Process {
    id: probe
    property int generation: -1
    stdout: StdioCollector {
      onStreamFinished: {
        if (probe.generation !== root.generation) return
        var mode = text.trim()
        root.label = Object.prototype.hasOwnProperty.call(root.labels, mode) ? root.labels[mode] : ""
      }
    }
    onExited: if (probe.generation !== root.generation) Qt.callLater(root.readCurrent)
  }

  implicitWidth: chip.implicitWidth
  implicitHeight: chip.implicitHeight

  WidgetButton {
    id: chip
    anchors.fill: parent
    bar: root.bar
    text: root.label
    interactive: false
    horizontalMargin: 10
  }
}
