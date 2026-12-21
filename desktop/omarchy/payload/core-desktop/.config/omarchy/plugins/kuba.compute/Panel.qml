import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "kuba.compute"
  ipcTarget: "kuba.compute"
  manageIpc: true

  property var service: null
  readonly property var svc: service || (bar && bar.shell ? bar.shell.serviceFor("kuba.compute") : null)
  readonly property color foreground: bar ? bar.barForeground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color warning: "#e5c07b"
  readonly property color dim: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.58)
  readonly property color subtleBorder: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.14)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool gpuReserved: svc ? svc.gpuReserved : false
  readonly property bool cpuReserved: svc ? svc.cpuReserved : false
  readonly property bool anyReserved: svc ? svc.anyReserved : false
  readonly property bool allReserved: svc ? svc.allReserved : false
  readonly property bool gpuReleasing: svc ? svc.gpuReleasing : false
  readonly property bool cpuReleasing: svc ? svc.cpuReleasing : false
  readonly property bool gpuTransitioning: svc ? svc.gpuTransitioning : false
  readonly property bool cpuTransitioning: svc ? svc.cpuTransitioning : false
  readonly property bool anyReleasing: svc ? svc.anyReleasing : false
  readonly property bool anyTransitioning: svc ? svc.anyTransitioning : false
  readonly property bool anyForcing: svc ? svc.anyForcing : false
  readonly property int runningCount: svc ? svc.runningCount : 0
  readonly property int queuedCount: svc ? svc.queuedCount : 0
  readonly property int choosingCount: svc ? svc.choosingCount : 0
  readonly property int alarmCount: svc ? svc.alarmCount : 0
  readonly property string mode: svc ? svc.mode : "unknown"
  readonly property string colabStatus: svc ? svc.colabStatus : "unavailable"
  readonly property bool hasProblem: alarmCount > 0 || mode === "offline"

  property double nowMs: Date.now()
  property bool pulseDim: false

  function formatDurationShort(seconds) {
    var s = Math.max(0, Math.floor(Number(seconds) || 0))
    if (s < 60) return s + "s"
    var mins = Math.floor(s / 60)
    if (mins < 60) return mins + "m"
    var hrs = Math.floor(mins / 60)
    var rem = mins % 60
    return rem > 0 ? hrs + "h " + rem + "m" : hrs + "h"
  }

  function formatElapsedMmSs(startMs) {
    if (!startMs || startMs <= 0) return "0:00"
    var s = Math.max(0, Math.floor((nowMs - startMs) / 1000))
    var m = Math.floor(s / 60)
    var rem = s % 60
    return m + ":" + String(rem).padStart(2, "0")
  }

  function formatHeldSince(sinceSec) {
    if (!sinceSec || !isFinite(Number(sinceSec))) return ""
    var elapsed = Math.max(0, Math.floor(nowMs / 1000 - Number(sinceSec)))
    if (elapsed < 60) return "just now"
    return formatDurationShort(elapsed)
  }

  function formatUpdatedAgo() {
    if (!svc || !svc.lastUpdatedMs) return ""
    var s = Math.max(0, Math.floor((nowMs - svc.lastUpdatedMs) / 1000))
    if (s < 60) return s + "s ago"
    return formatDurationShort(s) + " ago"
  }

  function alarmLabel(alarm) {
    if (!alarm) return ""
    var kind = String(alarm.kind || "")
    if (kind === "foreign_gpu_process") return "External compute process on GPU"
    if (kind === "stuck") return "Process did not exit"
    if (kind === "version_mismatch") return "Executor version mismatch"
    if (kind === "low_disk") return "Low disk space"
    if (kind === "offline") return "Omarchy executor offline"
    if (kind === "login_expired") return "Colab login expired"
    if (kind === "drive_credential") return "Drive credential expired"
    return alarm.detail ? String(alarm.detail) : kind
  }

  function stateWord(state) {
    if (state === "starting") return "starting"
    if (state === "uploading") return "uploading"
    if (state === "stopping") return "stopping"
    if (state === "frozen") return "frozen"
    if (state === "downloading") return "downloading"
    return ""
  }

  function barActive() {
    return hasProblem || anyReleasing || mode === "local_fallback" || anyReserved || choosingCount > 0 || runningCount > 0
  }

  function barActiveColor() {
    if (hasProblem) return urgent
    if (anyReleasing || mode === "local_fallback" || anyReserved || choosingCount > 0) return warning
    return accent
  }

  function headerSummary() {
    if (!svc || !svc.hasSnapshot) return "Connecting…"
    if (mode === "offline") {
      var ago = formatUpdatedAgo()
      return ago !== "" ? "Offline · updated " + ago : "Offline"
    }
    if (mode === "local_fallback") return "m93 unreachable — local mode"
    var parts = []
    if (runningCount > 0) parts.push(runningCount + " running")
    if (queuedCount > 0) parts.push(queuedCount + " queued")
    if (choosingCount > 0) parts.push(choosingCount + " awaiting placement")
    if (alarmCount > 0) parts.push(alarmCount + (alarmCount === 1 ? " alarm" : " alarms"))
    if (parts.length === 0) return anyReserved ? "Do Not Disturb active" : "Idle · m93"
    return parts.join(" · ")
  }

  function barTooltip() {
    if (!svc || !svc.hasSnapshot) return "Compute Queue — loading…"
    var parts = ["Compute Queue"]
    if (mode === "local_fallback") parts.push("Local mode (m93 unreachable)")
    else if (mode === "offline") parts.push("Offline")
    if (anyReleasing) parts.push("Releasing…")
    else if (allReserved) parts.push("DND: GPU & CPU")
    else if (gpuReserved) parts.push("DND: GPU")
    else if (cpuReserved) parts.push("DND: CPU")
    if (runningCount > 0) parts.push(runningCount + " running")
    if (queuedCount > 0) parts.push(queuedCount + " queued")
    if (choosingCount > 0) parts.push(choosingCount + " awaiting placement")
    if (alarmCount > 0) parts.push(alarmCount + (alarmCount === 1 ? " alarm" : " alarms"))
    if (svc.colabEnabled && svc.balance !== null) parts.push(Number(svc.balance).toFixed(1) + " CU")
    if (parts.length === 1) parts.push("Idle")
    return parts.join(" · ")
  }

  function tileSubline(target) {
    if (mode === "offline") return { text: "Unavailable", color: dim }
    var pending = target === "gpu" ? (svc ? svc.pendingGpu : "") : (svc ? svc.pendingCpu : "")
    var releasing = target === "gpu" ? gpuReleasing : cpuReleasing
    var reserved = target === "gpu" ? gpuReserved : cpuReserved
    var busy = target === "gpu" ? (svc && svc.gpuBusy) : (svc && svc.cpuBusy)
    var since = svc && svc.summary
      ? (target === "gpu" ? svc.summary.gpu_reserved_since : svc.summary.cpu_reserved_since)
      : null

    if (pending === "forcing") return { text: "Forcing stop…", color: urgent }
    if (pending === "confirming_on") return { text: "Enabling…", color: warning }
    if (releasing) return { text: busy ? "Releasing…" : "Enabling…", color: warning }
    if (pending === "giving" || pending === "confirming_off") return { text: "Disabling…", color: accent }
    if (reserved) {
      var held = formatHeldSince(since)
      return { text: held !== "" ? "Yours · " + held : "Yours", color: warning }
    }
    if (busy) return { text: "Running", color: accent }
    return { text: "Idle", color: dim }
  }

  function statusStripText() {
    if (!svc) return ""
    if (anyForcing) {
      var left = Math.max(0, 10 - Math.floor((nowMs - svc.forceStartedMs) / 1000))
      return "Forcing stop… " + left + "s"
    }
    if (anyReleasing) {
      var who = (gpuReleasing && cpuReleasing) ? "GPU & CPU" : (gpuReleasing ? "GPU" : "CPU")
      var isBusyRelease = (gpuReleasing && svc.gpuBusy) || (cpuReleasing && svc.cpuBusy)
      var startMs = gpuReleasing ? svc.gpuTakeStartedMs : svc.cpuTakeStartedMs
      var timer = startMs > 0 ? " · " + formatElapsedMmSs(startMs) : ""
      return isBusyRelease
        ? "Releasing " + who + "…\nwaiting for checkpoint" + timer
        : "Enabling Do Not Disturb for " + who + "…"
    }
    if (svc.pendingGpu === "confirming_on" || svc.pendingCpu === "confirming_on")
      return "Confirming Do Not Disturb…"
    if (svc.pendingGpu === "giving" || svc.pendingCpu === "giving" ||
        svc.pendingGpu === "confirming_off" || svc.pendingCpu === "confirming_off")
      return "Returning resource to queue…"
    if (svc.stripNotice !== "") return svc.stripNotice
    if (allReserved) return "On for GPU & CPU — queued Omarchy jobs wait."
    if (gpuReserved) return "On for GPU — queued GPU jobs wait."
    if (cpuReserved) return "On for CPU — queued CPU jobs wait."
    return "Off — the queue may use Omarchy GPU & CPU."
  }

  function statusStripColor() {
    if (anyForcing || (svc && svc.stripNoticeIsError)) return urgent
    if (anyReleasing || anyReserved) return warning
    return dim
  }

  function colabMetaText() {
    if (colabStatus === "unavailable") return "Unavailable"
    if (colabStatus === "disabled") return "Disabled"
    if (svc && svc.balance !== null) return Number(svc.balance).toFixed(1) + " CU"
    return "Balance N/A"
  }

  function colabMetaColor() {
    if (colabStatus === "unavailable") return warning
    if (colabStatus === "enabled" && svc && svc.balance !== null && Number(svc.balance) < 10) return warning
    return dim
  }

  function openDashboardAndClose() {
    if (svc && svc.openDashboard()) root.close()
  }

  function hostResources(prefix) {
    if (!svc) return []
    var out = []
    for (var i = 0; i < svc.resources.length; i++) {
      var r = svc.resources[i]
      if (r && String(r.name || "").indexOf(prefix) === 0) out.push(r)
    }
    return out
  }

  function hasColabActivity() {
    var list = hostResources("colab-")
    for (var i = 0; i < list.length; i++) {
      if (list[i].current_job || Number(list[i].queued || 0) > 0 || (list[i].alarms && list[i].alarms.length > 0))
        return true
    }
    return false
  }

  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  onOpenedChanged: if (opened) {
    nowMs = Date.now()
    if (svc) svc.refresh("panel-open")
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  Timer {
    interval: root.anyReleasing ? 1000 : 15000
    repeat: true
    running: root.opened || root.anyReleasing
    onTriggered: {
      root.nowMs = Date.now()
      if (root.anyReleasing) root.pulseDim = !root.pulseDim
      else root.pulseDim = false
    }
  }

  WidgetButton {
    id: barButton
    anchors.fill: parent
    bar: root.bar
    hasVisualContent: true
    fixedWidth: Style.bar.iconSlot
    fixedHeight: barButton.vertical ? Style.bar.iconSlot : -1

    // Dual-fan graphics card with a mounting bracket and PCIe contacts.
    Shape {
      anchors.centerIn: parent
      width: 15
      height: 10
      scale: barButton.pressScale * Style.bar.iconSize / 10
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeColor: "transparent"
        strokeWidth: -1
        fillColor: barButton.active ? barButton.activeColor : barButton.foreground
        fillRule: ShapePath.OddEvenFill
        PathSvg {
          path: "M0 0 H2 V1 H14 Q15 1 15 2 V7 Q15 8 14 8 H2 V10 H1 V1 H0 Z "
              + "M4 8.5 H6 V10 H4 Z M7 8.5 H12 V10 H7 Z "
              + "M3 4.5 a2.5 2.5 0 1 0 5 0 a2.5 2.5 0 1 0 -5 0 Z "
              + "M9 4.5 a2.5 2.5 0 1 0 5 0 a2.5 2.5 0 1 0 -5 0 Z "
              + "M4.5 4.5 a1 1 0 1 0 2 0 a1 1 0 1 0 -2 0 Z "
              + "M10.5 4.5 a1 1 0 1 0 2 0 a1 1 0 1 0 -2 0 Z"
        }
      }
    }

    active: root.barActive()
    activeColor: root.barActiveColor()
    dimmed: (root.svc && !root.svc.hasSnapshot) || (root.anyReleasing && root.pulseDim)
    tooltipText: root.barTooltip()
    pressFeedbackButtons: Qt.LeftButton
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(
      contentColumn.implicitHeight,
      Math.max(Style.space(240), Math.floor(panel.screenH * 0.65))
    )

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent

      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (text === "r" && root.svc) root.svc.refresh("keyboard")
        else if (text === "o") root.openDashboardAndClose()
        else if (text === "g" && root.svc) root.svc.toggleResource("gpu")
        else if (text === "c" && root.svc) root.svc.toggleResource("cpu")
      }

      Flickable {
        id: scroller
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        interactive: contentHeight > height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: contentColumn
          width: scroller.width
          spacing: Style.space(10)

          // Header (single Dashboard entry point)
          RowLayout {
            width: parent.width
            spacing: Style.spacing.sm

            Column {
              Layout.fillWidth: true
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                text: "󰍛 Compute Queue"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Text {
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.headerSummary()
                color: root.mode === "offline" ? root.urgent
                  : (root.mode === "local_fallback" ? root.warning : root.dim)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            PanelActionButton {
              iconText: "󰑐"
              tooltipText: "Refresh (r)"
              foreground: root.foreground
              fontFamily: root.fontFamily
              enabled: root.svc && !root.svc.refreshing
              onClicked: if (root.svc) root.svc.refresh("button")
            }

            Button {
              text: "Dashboard ↗"
              tooltipText: "Open web dashboard (o)"
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: root.openDashboardAndClose()
            }
          }

          // Connectivity error banner (errors only; never routine DND confirmations)
          BorderSurface {
            visible: root.svc && root.svc.lastError !== ""
            width: parent.width
            implicitHeight: errText.implicitHeight + Style.space(12)
            radius: Style.cornerRadius
            color: Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.14)

            Text {
              id: errText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.margins: Style.space(8)
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: root.svc ? root.svc.lastError : ""
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          PanelSeparator { width: parent.width; foreground: root.foreground }

          // Section 1: Single-row GPU & CPU Do Not Disturb controls
          RowLayout {
            width: parent.width
            PanelSectionHeader {
              Layout.fillWidth: true
              text: "Do Not Disturb"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }
            Text {
              textFormat: Text.PlainText
              text: "Omarchy"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            // GPU Tile
            BorderSurface {
              id: gpuTile
              readonly property var sub: root.tileSubline("gpu")
              readonly property bool tileBusy: root.gpuTransitioning
              readonly property bool tileTurningOn: root.svc
                ? (root.svc.pendingGpu === "taking" || root.svc.pendingGpu === "forcing" ||
                   root.svc.pendingGpu === "confirming_on" || root.svc.gpuTakingServer)
                : false
              readonly property bool tileChecked: tileBusy ? tileTurningOn : root.gpuReserved
              readonly property bool tileEnabled: root.mode !== "offline" && !tileBusy

              Layout.fillWidth: true
              Layout.preferredWidth: 1
              implicitHeight: Style.space(58)
              radius: Style.cornerRadius
              opacity: root.mode === "offline" ? 0.55 : 1.0
              color: tileChecked
                ? Qt.rgba(root.warning.r, root.warning.g, root.warning.b, gpuMouse.containsMouse ? 0.16 : 0.11)
                : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, gpuMouse.containsMouse ? 0.09 : 0.05)
              borderSpec: Border.controlSpec(
                gpuMouse.containsMouse && tileEnabled ? "hover-cursor" : "normal",
                tileChecked ? root.warning : root.foreground,
                root.warning
              )

              Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(3)

                RowLayout {
                  width: parent.width
                  Text {
                    textFormat: Text.PlainText
                    text: "GPU"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.subtitle
                    font.bold: true
                    Layout.fillWidth: true
                  }
                  Item {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 20

                    ToggleSwitch {
                      visible: !gpuTile.tileBusy
                      anchors.centerIn: parent
                      checked: root.gpuReserved
                      busy: false
                      interactive: false
                      trackHeight: 20
                      foreground: root.foreground
                      accent: root.warning
                    }

                    Text {
                      visible: gpuTile.tileBusy
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "󰑐"
                      color: gpuTile.tileTurningOn ? root.warning : root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.subtitle

                      RotationAnimator on rotation {
                        from: 0
                        to: 360
                        duration: 850
                        loops: Animation.Infinite
                        running: gpuTile.tileBusy
                      }
                    }
                  }
                }

                Text {
                  width: parent.width
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: gpuTile.sub.text
                  color: gpuTile.sub.color
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              MouseArea {
                id: gpuMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: gpuTile.tileEnabled
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (root.svc) root.svc.toggleResource("gpu")
              }
            }

            // CPU Tile
            BorderSurface {
              id: cpuTile
              readonly property var sub: root.tileSubline("cpu")
              readonly property bool tileBusy: root.cpuTransitioning
              readonly property bool tileTurningOn: root.svc
                ? (root.svc.pendingCpu === "taking" || root.svc.pendingCpu === "forcing" ||
                   root.svc.pendingCpu === "confirming_on" || root.svc.cpuTakingServer)
                : false
              readonly property bool tileChecked: tileBusy ? tileTurningOn : root.cpuReserved
              readonly property bool tileEnabled: root.mode !== "offline" && !tileBusy

              Layout.fillWidth: true
              Layout.preferredWidth: 1
              implicitHeight: Style.space(58)
              radius: Style.cornerRadius
              opacity: root.mode === "offline" ? 0.55 : 1.0
              color: tileChecked
                ? Qt.rgba(root.warning.r, root.warning.g, root.warning.b, cpuMouse.containsMouse ? 0.16 : 0.11)
                : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, cpuMouse.containsMouse ? 0.09 : 0.05)
              borderSpec: Border.controlSpec(
                cpuMouse.containsMouse && tileEnabled ? "hover-cursor" : "normal",
                tileChecked ? root.warning : root.foreground,
                root.warning
              )

              Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(3)

                RowLayout {
                  width: parent.width
                  Text {
                    textFormat: Text.PlainText
                    text: "CPU"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.subtitle
                    font.bold: true
                    Layout.fillWidth: true
                  }
                  Item {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 20

                    ToggleSwitch {
                      visible: !cpuTile.tileBusy
                      anchors.centerIn: parent
                      checked: root.cpuReserved
                      busy: false
                      interactive: false
                      trackHeight: 20
                      foreground: root.foreground
                      accent: root.warning
                    }

                    Text {
                      visible: cpuTile.tileBusy
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "󰑐"
                      color: cpuTile.tileTurningOn ? root.warning : root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.subtitle

                      RotationAnimator on rotation {
                        from: 0
                        to: 360
                        duration: 850
                        loops: Animation.Infinite
                        running: cpuTile.tileBusy
                      }
                    }
                  }
                }

                Text {
                  width: parent.width
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: cpuTile.sub.text
                  color: cpuTile.sub.color
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              MouseArea {
                id: cpuMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: cpuTile.tileEnabled
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (root.svc) root.svc.toggleResource("cpu")
              }
            }
          }

          // Fixed-height status & release strip (zero layout jitter when Force now appears)
          Item {
            width: parent.width
            implicitHeight: Style.space(34)

            RowLayout {
              anchors.fill: parent
              spacing: Style.space(8)

              Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.statusStripText()
                color: root.statusStripColor()
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              Button {
                visible: root.anyForcing
                  || (root.gpuReleasing && root.svc && root.svc.gpuBusy)
                  || (root.cpuReleasing && root.svc && root.svc.cpuBusy)
                Layout.alignment: Qt.AlignVCenter
                text: root.anyForcing ? "Forcing…" : "Force now (10s)"
                bordered: true
                foreground: root.urgent
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                enabled: !root.anyForcing
                onClicked: if (root.svc) root.svc.forceReleasingNow()
              }
            }
          }

          PanelSeparator { width: parent.width; foreground: root.foreground }

          // Section 2: Flat read-only Queues (Omarchy + Colab)
          PanelSectionHeader {
            width: parent.width
            text: "Queues"
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // Clickable choosing notice if any jobs await placement
          BorderSurface {
            visible: root.choosingCount > 0
            width: parent.width
            implicitHeight: choosingRow.implicitHeight + Style.space(10)
            radius: Style.cornerRadius
            color: Qt.rgba(root.warning.r, root.warning.g, root.warning.b, choosingMouse.containsMouse ? 0.18 : 0.11)

            RowLayout {
              id: choosingRow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.margins: Style.space(6)
              spacing: Style.space(6)

              Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: "󰋗 " + root.choosingCount + (root.choosingCount === 1 ? " job awaiting placement" : " jobs awaiting placement")
                color: root.warning
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              Text {
                textFormat: Text.PlainText
                text: "Open ↗"
                color: root.warning
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }

            MouseArea {
              id: choosingMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openDashboardAndClose()
            }
          }

          // Group 1: Omarchy
          Column {
            width: parent.width
            spacing: Style.space(6)

            RowLayout {
              width: parent.width
              Text {
                textFormat: Text.PlainText
                text: "Omarchy"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                Layout.fillWidth: true
              }
              Text {
                visible: root.svc && root.svc.hasSnapshot && !root.svc.snapshot.omarchy_online
                textFormat: Text.PlainText
                text: "Offline"
                color: root.urgent
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }

            Repeater {
              model: root.hostResources("omarchy-")

              Column {
                required property var modelData
                readonly property var activeJob: root.svc ? root.svc.jobById(modelData.current_job) : null
                readonly property var queuedList: root.svc ? root.svc.queuedJobsFor(modelData.name) : []
                readonly property bool isReleasing: (modelData.name === "omarchy-gpu" && root.gpuReleasing)
                  || (modelData.name === "omarchy-cpu" && root.cpuReleasing)
                readonly property bool hasAlarm: modelData.alarms && modelData.alarms.length > 0
                readonly property string shortLabel: modelData.name === "omarchy-gpu" ? "GPU" : "CPU"

                width: contentColumn.width
                spacing: Style.space(2)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: (hasAlarm || isReleasing || modelData.reserved || activeJob !== null) ? "●" : "○"
                    color: hasAlarm ? root.urgent
                      : ((isReleasing || modelData.reserved || modelData.queue_state === "paused") ? root.warning
                        : (activeJob !== null ? root.accent : root.dim))
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: shortLabel
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    Layout.preferredWidth: Style.space(30)
                  }

                  Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: activeJob ? activeJob.title : (modelData.reserved ? "Do Not Disturb" : "Idle")
                    color: activeJob ? root.foreground : (modelData.reserved ? root.warning : root.dim)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    visible: activeJob !== null
                    textFormat: Text.PlainText
                    text: {
                      if (!activeJob) return ""
                      var sw = root.stateWord(activeJob.state)
                      if (sw !== "") return sw
                      return activeJob.run_seconds > 0 ? root.formatDurationShort(activeJob.run_seconds) : ""
                    }
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    visible: queuedList.length > 0
                    textFormat: Text.PlainText
                    text: "+" + queuedList.length
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    visible: hasAlarm || isReleasing || modelData.reserved || modelData.queue_state === "paused"
                    textFormat: Text.PlainText
                    text: hasAlarm ? "ALARM" : (isReleasing ? "RELEASING" : (modelData.reserved ? "DND" : "PAUSED"))
                    color: hasAlarm ? root.urgent : root.warning
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                Text {
                  visible: queuedList.length > 0
                  width: parent.width
                  leftPadding: Style.space(48)
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: queuedList.length > 0
                    ? "next: " + queuedList[0].title + (queuedList.length > 1 ? " (+" + (queuedList.length - 1) + " more)" : "")
                    : ""
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Repeater {
                  model: modelData.alarms || []
                  Text {
                    required property var modelData
                    width: contentColumn.width
                    leftPadding: Style.space(48)
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: "󰀪 " + root.alarmLabel(modelData)
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }
          }

          // Group 2: Colab (always shown; muted when disabled or unavailable)
          Column {
            width: parent.width
            spacing: Style.space(6)
            opacity: (root.colabStatus === "enabled" || root.hasColabActivity()) ? 1.0 : 0.6

            RowLayout {
              width: parent.width
              Text {
                textFormat: Text.PlainText
                text: "Colab"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                Layout.fillWidth: true
              }
              Text {
                textFormat: Text.PlainText
                text: root.colabMetaText()
                color: root.colabMetaColor()
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            Repeater {
              model: root.hostResources("colab-")

              Column {
                required property var modelData
                readonly property var activeJob: root.svc ? root.svc.jobById(modelData.current_job) : null
                readonly property var queuedList: root.svc ? root.svc.queuedJobsFor(modelData.name) : []
                readonly property bool hasAlarm: modelData.alarms && modelData.alarms.length > 0
                readonly property string shortLabel: modelData.name === "colab-gpu" ? "GPU" : "CPU"

                width: contentColumn.width
                spacing: Style.space(2)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: (hasAlarm || activeJob !== null) ? "●" : "○"
                    color: hasAlarm ? root.urgent
                      : (activeJob !== null ? root.accent : root.dim)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: shortLabel
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    Layout.preferredWidth: Style.space(30)
                  }

                  Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: {
                      if (activeJob)
                        return activeJob.title + (activeJob.accel ? " · " + activeJob.accel : "")
                      if (root.colabStatus === "unavailable") return "Unavailable"
                      if (root.colabStatus === "disabled") return "Off"
                      return "Idle"
                    }
                    color: activeJob ? root.foreground : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    visible: activeJob !== null
                    textFormat: Text.PlainText
                    text: {
                      if (!activeJob) return ""
                      var sw = root.stateWord(activeJob.state)
                      if (sw !== "") return sw
                      return activeJob.run_seconds > 0 ? root.formatDurationShort(activeJob.run_seconds) : ""
                    }
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    visible: queuedList.length > 0
                    textFormat: Text.PlainText
                    text: "+" + queuedList.length
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    visible: hasAlarm || modelData.queue_state === "paused"
                    textFormat: Text.PlainText
                    text: hasAlarm ? "ALARM" : "PAUSED"
                    color: hasAlarm ? root.urgent : root.warning
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                Text {
                  visible: queuedList.length > 0
                  width: parent.width
                  leftPadding: Style.space(48)
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: queuedList.length > 0
                    ? "next: " + queuedList[0].title + (queuedList.length > 1 ? " (+" + (queuedList.length - 1) + " more)" : "")
                    : ""
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Repeater {
                  model: modelData.alarms || []
                  Text {
                    required property var modelData
                    width: contentColumn.width
                    leftPadding: Style.space(48)
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: "󰀪 " + root.alarmLabel(modelData)
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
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
