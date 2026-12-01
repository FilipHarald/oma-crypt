import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "filipharald.oma-crypt"

  readonly property string helper:
    Qt.resolvedUrl("unread_count.py").toString().replace(/^file:\/\//, "")
  readonly property string mailIcon: "\uF0E0"
  readonly property color stateColor: unreadCount > 0
    ? (bar ? bar.urgent : Color.urgent)
    : Color.muted
  readonly property string countText: capped ? "99+" : String(unreadCount)
  // Bigger than a stock bar icon so the count reads at a glance.
  readonly property int iconPx: Math.round(Style.bar.iconFont * 1.4)
  readonly property int badgePx: Math.round(Style.bar.iconFont * 1.15)
  readonly property int badgeOverlap: Math.round(iconPx * 0.35)
  readonly property int contentSize: glyphs.width + Style.space(10)
  readonly property string launcher: Quickshell.env("HOME") + "/.local/bin/crypt-launch"
  readonly property string unreadLink: "inbox://search?q=is%3Aunread"

  property int unreadCount: 0
  property bool capped: false
  property bool reachable: true
  property bool running: true
  property bool syncing: false
  property string output: ""
  property int outputBytes: 0
  property bool failed: false
  property bool active: false

  implicitWidth: bar && bar.vertical ? bar.barSize : contentSize + Style.space(8)
  implicitHeight: bar && bar.vertical ? contentSize + Style.space(8)
                                      : (bar ? bar.barSize : Style.bar.sizeHorizontal)

  function refresh() {
    if (pollProcess.running) return
    output = ""
    outputBytes = 0
    failed = false
    active = true
    pollProcess.running = true
    watchdog.restart()
  }

  function acceptChunk(data) {
    if (failed) return
    var bytes = 0
    for (var i = 0; i < data.length; i++) {
      var code = data.charCodeAt(i)
      if (code < 128) bytes++
      else if (code < 2048) bytes += 2
      else if (code >= 0xd800 && code <= 0xdbff && i + 1 < data.length
               && data.charCodeAt(i + 1) >= 0xdc00 && data.charCodeAt(i + 1) <= 0xdfff) {
        bytes += 4
        i++
      } else bytes += 3
    }
    if (outputBytes + bytes > 256) {
      failed = true
      pollProcess.signal(15)
      return
    }
    outputBytes += bytes
    output += data
  }

  function applyResult() {
    if (failed) {
      reachable = false
      return
    }
    try {
      var result = JSON.parse(output)
      if (!result || !Number.isInteger(result.count) || result.count < 0
          || result.count > 100 || typeof result.capped !== "boolean"
          || typeof result.syncing !== "boolean") throw new Error("invalid result")
      unreadCount = result.count
      capped = result.capped
      syncing = result.syncing
      reachable = true
    } catch (error) {
      reachable = false
    }
  }

  function finish(exitCode) {
    if (!active) return
    active = false
    watchdog.stop()
    escalation.stop()
    running = exitCode !== 3
    if (exitCode !== 0) failed = true
    applyResult()
    output = ""
  }

  readonly property var processEnvironment: {
    var env = {
      PATH: "/usr/bin:/bin",
      LANG: "C.UTF-8",
      LC_ALL: "C.UTF-8"
    }
    for (var key of ["HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"]) {
      var value = Quickshell.env(key)
      if (value && value.length <= 4096 && value[0] === "/"
          && !/[\u0000-\u001f\u007f]/.test(value)) env[key] = value
    }
    var runtimeDir = Quickshell.env("XDG_RUNTIME_DIR")
    if (runtimeDir && /^\/run\/user\/[0-9]+$/.test(runtimeDir)) {
      env.XDG_RUNTIME_DIR = runtimeDir
      var bus = Quickshell.env("DBUS_SESSION_BUS_ADDRESS")
      if (bus === "unix:path=" + runtimeDir + "/bus") env.DBUS_SESSION_BUS_ADDRESS = bus
    }
    return env
  }

  Process {
    id: pollProcess
    command: ["/usr/bin/python3", "-I", "-S", root.helper]
    clearEnvironment: true
    environment: root.processEnvironment
    stdout: SplitParser {
      splitMarker: ""
      onRead: data => root.acceptChunk(data)
    }
    stderr: SplitParser { splitMarker: "" }
    onExited: function(exitCode) { root.finish(exitCode) }
    onRunningChanged: if (!running && root.active) Qt.callLater(function() {
      if (!pollProcess.running && root.active) root.finish(1)
    })
  }

  Timer {
    id: watchdog
    interval: 20000
    onTriggered: {
      root.failed = true
      if (pollProcess.running) {
        pollProcess.signal(15)
        escalation.restart()
      } else root.finish(1)
    }
  }

  Timer {
    id: escalation
    interval: 1000
    onTriggered: if (pollProcess.running) pollProcess.signal(9)
  }

  Timer {
    // The helper reads crypt's local database only, so polling is cheap.
    interval: 30000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // The bar scales a BarIconButton's iconComponent down to its 12 px icon box,
  // so the button keeps only hover, press and tooltip, and the icon and badge
  // are drawn above it at their own size.
  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    slotSize: root.contentSize
    text: " "
    tooltipText: !root.running
      ? "Inbox (crypt) is not running"
      : root.reachable
        ? (root.countText + (root.unreadCount === 1 ? " unread email" : " unread emails")
           + (root.syncing ? " (syncing)" : ""))
        : "Unread email count unavailable"

    // Click: open (or focus) Inbox on Search for "is:unread", and refresh the count.
    onPressed: {
      Util.execArgv([root.launcher, root.unreadLink])
      root.refresh()
    }
  }

  Item {
    id: glyphs
    width: icon.implicitWidth + badge.width - root.badgeOverlap
    height: Math.min(root.iconPx, root.height)
    x: Math.round((root.width - width) / 2)
    y: Math.round((root.height - height) / 2)
    scale: button.pressScale || 1
    opacity: root.reachable ? 1 : 0.45

    Text {
      id: icon
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: root.mailIcon
      textFormat: Text.PlainText
      color: root.stateColor
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: root.iconPx
      renderType: Text.NativeRendering
    }

    Rectangle {
      id: badge
      x: icon.implicitWidth - root.badgeOverlap
      anchors.verticalCenter: icon.verticalCenter
      anchors.verticalCenterOffset: -Math.round(root.iconPx * 0.25)
      height: root.badgePx
      width: Math.max(height, count.implicitWidth + Math.round(height * 0.5))
      radius: height / 2
      color: root.stateColor
      border.width: 1
      border.color: Color.bar.background

      Text {
        id: count
        anchors.centerIn: parent
        text: root.countText
        textFormat: Text.PlainText
        color: Color.background
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Math.round(badge.height * 0.8)
        font.bold: true
        renderType: Text.NativeRendering
      }
    }
  }

  Component.onDestruction: if (pollProcess.running) pollProcess.signal(15)
}
