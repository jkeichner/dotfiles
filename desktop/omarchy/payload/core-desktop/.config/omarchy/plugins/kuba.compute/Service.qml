import QtQuick
import Quickshell
import Quickshell.Io

Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string helperPath: Qt.resolvedUrl("compute-widget-helper").toString().replace(/^file:\/\//, "")

  property var snapshot: null
  property string mode: "unknown" // "unknown" | "online" | "local_fallback" | "offline"
  property string lastWarning: ""
  property string lastError: ""
  property double lastUpdatedMs: 0
  property bool refreshing: refreshWorker.running

  // Per-resource pending action state:
  // "" | "taking" | "forcing" | "giving" | "confirming_on" | "confirming_off"
  property string pendingGpu: ""
  property string pendingCpu: ""
  property double gpuTakeStartedMs: 0
  property double cpuTakeStartedMs: 0
  property double gpuConfirmDeadlineMs: 0
  property double cpuConfirmDeadlineMs: 0
  property double forceStartedMs: 0

  // Transient feedback in the fixed DND status strip (clears after 5s, never shifts layout).
  property string stripNotice: ""
  property bool stripNoticeIsError: false

  // Track the job stopped by take for in-panel status text only (never fires OS notify-send).
  property string _stoppedTitleGpu: ""
  property string _stoppedTitleCpu: ""
  property bool _wasForcedGpu: false
  property bool _wasForcedCpu: false

  // Event-driven OS notifications: only new Omarchy queue jobs and finished jobs.
  property bool _notifSeeded: false
  property var _seenOmarchyJobs: ({})
  property var _seenFinishedJobs: ({})
  property var _notifyQueue: []
  property bool _refreshQueued: false

  property string _refreshStdout: ""
  property string _refreshStderr: ""
  property string _gpuStdout: ""
  property string _gpuStderr: ""
  property string _cpuStdout: ""
  property string _cpuStderr: ""
  property string _forceStdout: ""
  property string _forceStderr: ""
  property string _forceTarget: ""

  readonly property bool hasSnapshot: snapshot !== null
  readonly property var summary: snapshot && snapshot.summary ? snapshot.summary : ({})
  readonly property var resources: snapshot && Array.isArray(snapshot.resources) ? snapshot.resources : []
  readonly property var jobs: snapshot && Array.isArray(snapshot.jobs) ? snapshot.jobs : []
  readonly property var alarms: snapshot && Array.isArray(snapshot.alarms) ? snapshot.alarms : []
  readonly property string colabStatus: snapshot && snapshot.colab_status ? String(snapshot.colab_status) : "unavailable"
  readonly property bool colabEnabled: colabStatus === "enabled"
  readonly property var balance: snapshot && snapshot.balance !== undefined ? snapshot.balance : null

  readonly property int runningCount: Number(summary.running_count || 0)
  readonly property int queuedCount: Number(summary.queued_count || 0)
  readonly property int choosingCount: Number(summary.choosing_count || 0)
  readonly property int alarmCount: Number(summary.alarm_count || 0)

  readonly property bool gpuReserved: !!summary.gpu_reserved
  readonly property bool cpuReserved: !!summary.cpu_reserved
  readonly property bool gpuBusy: !!summary.gpu_busy
  readonly property bool cpuBusy: !!summary.cpu_busy
  readonly property bool gpuTakingServer: !!summary.gpu_taking
  readonly property bool cpuTakingServer: !!summary.cpu_taking
  readonly property bool anyReserved: gpuReserved || cpuReserved
  readonly property bool allReserved: gpuReserved && cpuReserved
  readonly property bool gpuReleasing: pendingGpu === "taking" || pendingGpu === "forcing" || gpuTakingServer
  readonly property bool cpuReleasing: pendingCpu === "taking" || pendingCpu === "forcing" || cpuTakingServer
  readonly property bool gpuTransitioning: pendingGpu !== "" || gpuTakingServer
  readonly property bool cpuTransitioning: pendingCpu !== "" || cpuTakingServer
  readonly property bool anyReleasing: gpuReleasing || cpuReleasing
  readonly property bool anyTransitioning: gpuTransitioning || cpuTransitioning
  readonly property bool anyForcing: pendingGpu === "forcing" || pendingCpu === "forcing"

  onAnyTransitioningChanged: {
    if (anyTransitioning) refreshTimer.restart()
  }

  function _barEntry() {
    if (!shell || !shell.shellConfig || !shell.shellConfig.bar || !shell.shellConfig.bar.layout)
      return null
    var layout = shell.shellConfig.bar.layout
    for (var section in layout) {
      var entries = layout[section]
      if (!Array.isArray(entries)) continue
      for (var i = 0; i < entries.length; i++) {
        if (entries[i] && entries[i].id === "kuba.compute") return entries[i]
      }
    }
    return null
  }

  function refreshIntervalSec() {
    var entry = _barEntry()
    var configured = entry && entry.refreshIntervalSec !== undefined ? Number(entry.refreshIntervalSec) : 15
    if (!isFinite(configured)) configured = 15
    return Math.max(5, Math.min(300, configured))
  }

  function dashboardUrl() {
    var entry = _barEntry()
    var url = entry && entry.dashboardUrl ? String(entry.dashboardUrl) : ""
    return url
  }

  function resourceByName(name) {
    for (var i = 0; i < resources.length; i++) {
      if (resources[i] && resources[i].name === name) return resources[i]
    }
    return null
  }

  function jobById(jobId) {
    if (!jobId) return null
    for (var i = 0; i < jobs.length; i++) {
      if (jobs[i] && jobs[i].id === jobId) return jobs[i]
    }
    return null
  }

  function activeJobTitleFor(resourceName) {
    var res = resourceByName(resourceName)
    if (!res || !res.current_job) return ""
    var job = jobById(res.current_job)
    return job && job.title ? String(job.title) : String(res.current_job)
  }

  function queuedJobsFor(resourceName) {
    var out = []
    for (var i = 0; i < jobs.length; i++) {
      if (jobs[i] && jobs[i].resource === resourceName && jobs[i].state === "queued")
        out.push(jobs[i])
    }
    return out
  }

  function refresh(reason) {
    if (refreshWorker.running) {
      _refreshQueued = true
      return
    }
    _refreshQueued = false
    _refreshStdout = ""
    _refreshStderr = ""
    refreshWorker.command = [helperPath, "snapshot"]
    refreshWorker.running = true
  }

  function _resourceLabel(name) {
    if (name === "omarchy-gpu") return "Omarchy GPU"
    if (name === "omarchy-cpu") return "Omarchy CPU"
    if (name === "colab-gpu") return "Colab GPU"
    if (name === "colab-cpu") return "Colab CPU"
    return String(name || "Compute")
  }

  function _formatDurShort(seconds) {
    var s = Math.max(0, Math.floor(Number(seconds) || 0))
    if (s < 60) return s + "s"
    var mins = Math.floor(s / 60)
    if (mins < 60) {
      var remS = s % 60
      return remS > 0 ? mins + "m " + remS + "s" : mins + "m"
    }
    var hrs = Math.floor(mins / 60)
    var remM = mins % 60
    return remM > 0 ? hrs + "h " + remM + "m" : hrs + "h"
  }

  function _processNotifications(payload) {
    if (!payload || payload.mode !== "online") return
    var liveJobs = Array.isArray(payload.jobs) ? payload.jobs : []
    var finishedJobs = Array.isArray(payload.recent_finished) ? payload.recent_finished : []

    if (!_notifSeeded) {
      var initOmarchy = {}
      for (var i = 0; i < liveJobs.length; i++) {
        var lj = liveJobs[i]
        if (lj && lj.id && (lj.resource === "omarchy-gpu" || lj.resource === "omarchy-cpu"))
          initOmarchy[String(lj.id)] = true
      }
      var initFinished = {}
      for (var j = 0; j < finishedJobs.length; j++) {
        var fj = finishedJobs[j]
        if (fj && fj.id) initFinished[String(fj.id)] = true
      }
      _seenOmarchyJobs = initOmarchy
      _seenFinishedJobs = initFinished
      _notifSeeded = true
      return
    }

    var seenOmarchy = _seenOmarchyJobs || {}
    for (var k = 0; k < liveJobs.length; k++) {
      var cur = liveJobs[k]
      if (!cur || !cur.id) continue
      if (cur.resource !== "omarchy-gpu" && cur.resource !== "omarchy-cpu") continue
      var cid = String(cur.id)
      if (!seenOmarchy[cid]) {
        seenOmarchy[cid] = true
        var titleText = cur.title ? String(cur.title) : cid
        var stateText = cur.state === "running" ? "running" : "queued"
        _sendNotify(
          "New job on " + _resourceLabel(cur.resource),
          titleText + " (" + stateText + ")"
        )
      }
    }
    _seenOmarchyJobs = seenOmarchy

    var seenFinished = _seenFinishedJobs || {}
    for (var m = 0; m < finishedJobs.length; m++) {
      var done = finishedJobs[m]
      if (!done || !done.id) continue
      var did = String(done.id)
      if (seenFinished[did]) continue
      seenFinished[did] = true
      var st = String(done.state || "")
      // Never notify for cancelled / stopped jobs — only jobs that finished computing.
      if (st === "cancelled") continue
      var doneTitle = done.title ? String(done.title) : did
      var resName = _resourceLabel(done.resource)
      var dur = done.run_seconds !== undefined && done.run_seconds !== null
        ? _formatDurShort(done.run_seconds)
        : ""
      var head = st === "succeeded"
        ? "Job finished (" + resName + ")"
        : "Job " + st + " (" + resName + ")"
      var body = dur !== "" ? doneTitle + " · " + dur : doneTitle
      _sendNotify(head, body)
    }
    _seenFinishedJobs = seenFinished
  }

  function _reconcileConfirmations() {
    var now = Date.now()
    if (pendingGpu === "confirming_on" && (gpuReserved || now >= gpuConfirmDeadlineMs)) {
      pendingGpu = ""
      gpuConfirmDeadlineMs = 0
    } else if (pendingGpu === "confirming_off" && (!gpuReserved || now >= gpuConfirmDeadlineMs)) {
      pendingGpu = ""
      gpuConfirmDeadlineMs = 0
    }
    if (pendingCpu === "confirming_on" && (cpuReserved || now >= cpuConfirmDeadlineMs)) {
      pendingCpu = ""
      cpuConfirmDeadlineMs = 0
    } else if (pendingCpu === "confirming_off" && (!cpuReserved || now >= cpuConfirmDeadlineMs)) {
      pendingCpu = ""
      cpuConfirmDeadlineMs = 0
    }
  }

  function _parseJson(text) {
    try {
      return JSON.parse(String(text || ""))
    } catch (e) {
      return null
    }
  }

  function _setStripNotice(text, isError) {
    stripNotice = String(text || "")
    stripNoticeIsError = isError === true
    if (stripNotice !== "" && !stripNoticeIsError) noticeClearTimer.restart()
    else noticeClearTimer.stop()
  }

  function _applySnapshot(exitCode, stdout, stderr) {
    var payload = _parseJson(stdout)
    if (!payload || payload.contractVersion !== 1) {
      mode = "offline"
      lastError = "Helper returned an invalid response."
      return
    }
    mode = String(payload.mode || (payload.ok ? "online" : "offline"))
    if (payload.ok) {
      snapshot = payload
      lastUpdatedMs = Date.now()
      lastWarning = payload.warning ? String(payload.warning) : ""
      lastError = ""
      if (stripNoticeIsError) _setStripNotice("", false)
      _reconcileConfirmations()
      _processNotifications(payload)
    } else {
      lastError = payload.error && payload.error.message
        ? String(payload.error.message)
        : "Queue unreachable."
      _reconcileConfirmations()
    }
  }

  function _sendNotify(title, body) {
    var q = (_notifyQueue || []).slice()
    q.push({ title: String(title || ""), body: String(body || "") })
    _notifyQueue = q
    _drainNotifyQueue()
  }

  function _drainNotifyQueue() {
    if (notifyWorker.running) return
    if (!_notifyQueue || _notifyQueue.length === 0) return
    var q = _notifyQueue.slice()
    var next = q.shift()
    _notifyQueue = q
    notifyWorker.command = [helperPath, "notify", next.title, next.body]
    notifyWorker.running = true
  }

  function openDashboard() {
    var url = dashboardUrl()
    if (!/^https?:\/\/\S+$/.test(url)) {
      _setStripNotice("Invalid dashboard URL.", true)
      return false
    }
    Quickshell.execDetached(["omarchy-launch-browser", url])
    return true
  }

  function toggleResource(target) {
    if (mode === "offline") return
    if (target === "gpu") {
      if (gpuTransitioning) return
      if (gpuReserved) _runGive("gpu")
      else _runTake("gpu")
    } else if (target === "cpu") {
      if (cpuTransitioning) return
      if (cpuReserved) _runGive("cpu")
      else _runTake("cpu")
    }
  }

  function forceReleasingNow() {
    if (forceWorker.running) return
    var target = (gpuReleasing && cpuReleasing) ? "all" : (gpuReleasing ? "gpu" : (cpuReleasing ? "cpu" : ""))
    if (target === "") return
    _forceTarget = target
    forceStartedMs = Date.now()
    if (target === "gpu" || target === "all") {
      pendingGpu = "forcing"
      _wasForcedGpu = true
    }
    if (target === "cpu" || target === "all") {
      pendingCpu = "forcing"
      _wasForcedCpu = true
    }
    _forceStdout = ""
    _forceStderr = ""
    forceWorker.command = [helperPath, "take", target, "--now"]
    forceWorker.running = true
  }

  function _runTake(target) {
    _setStripNotice("", false)
    if (target === "gpu") {
      _stoppedTitleGpu = activeJobTitleFor("omarchy-gpu")
      _wasForcedGpu = false
      gpuTakeStartedMs = Date.now()
      pendingGpu = "taking"
      _gpuStdout = ""
      _gpuStderr = ""
      gpuWorker.command = [helperPath, "take", "gpu"]
      gpuWorker.running = true
    } else {
      _stoppedTitleCpu = activeJobTitleFor("omarchy-cpu")
      _wasForcedCpu = false
      cpuTakeStartedMs = Date.now()
      pendingCpu = "taking"
      _cpuStdout = ""
      _cpuStderr = ""
      cpuWorker.command = [helperPath, "take", "cpu"]
      cpuWorker.running = true
    }
  }

  function _runGive(target) {
    _setStripNotice("", false)
    if (target === "gpu") {
      pendingGpu = "giving"
      _gpuStdout = ""
      _gpuStderr = ""
      gpuWorker.command = [helperPath, "give", "gpu"]
      gpuWorker.running = true
    } else {
      pendingCpu = "giving"
      _cpuStdout = ""
      _cpuStderr = ""
      cpuWorker.command = [helperPath, "give", "cpu"]
      cpuWorker.running = true
    }
  }

  function _finishAction(target, wasGive, exitCode, stdout, stderr) {
    var payload = _parseJson(stdout)
    var ok = payload ? !!payload.ok : (exitCode === 0)
    var stoppedTitle = target === "gpu" ? _stoppedTitleGpu : _stoppedTitleCpu
    var wasForced = target === "gpu" ? _wasForcedGpu : _wasForcedCpu
    var label = target === "gpu" ? "GPU" : "CPU"

    if (target === "gpu") {
      gpuTakeStartedMs = 0
      _stoppedTitleGpu = ""
      _wasForcedGpu = false
      if (ok) {
        pendingGpu = wasGive ? "confirming_off" : "confirming_on"
        gpuConfirmDeadlineMs = Date.now() + 8000
      } else {
        pendingGpu = ""
        gpuConfirmDeadlineMs = 0
      }
    } else {
      cpuTakeStartedMs = 0
      _stoppedTitleCpu = ""
      _wasForcedCpu = false
      if (ok) {
        pendingCpu = wasGive ? "confirming_off" : "confirming_on"
        cpuConfirmDeadlineMs = Date.now() + 8000
      } else {
        pendingCpu = ""
        cpuConfirmDeadlineMs = 0
      }
    }

    if (ok) {
      if (wasGive) {
        _setStripNotice("Omarchy " + label + " returned to queue.", false)
      } else if (stoppedTitle !== "") {
        var detail = wasForced
          ? stoppedTitle + " was force-stopped."
          : stoppedTitle + " checkpointed and stopped."
        _setStripNotice(label + " is yours — " + detail, false)
      }
    } else {
      var errMsg = (payload && payload.error && payload.error.message)
        ? String(payload.error.message)
        : "Action failed."
      _setStripNotice(label + " action failed: " + errMsg, true)
    }
    refresh("action-done")
  }

  Timer {
    id: refreshTimer
    interval: root.anyTransitioning ? 750 : root.refreshIntervalSec() * 1000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refresh("timer")
  }

  Timer {
    id: noticeClearTimer
    interval: 5000
    repeat: false
    onTriggered: root._setStripNotice("", false)
  }

  Process {
    id: refreshWorker
    running: false
    command: []
    stdout: StdioCollector {
      id: refreshOut
      waitForEnd: true
      onStreamFinished: root._refreshStdout = text
    }
    stderr: StdioCollector {
      id: refreshErr
      waitForEnd: true
      onStreamFinished: root._refreshStderr = text
    }
    onExited: function(exitCode) {
      root._applySnapshot(
        exitCode,
        String(refreshOut.text || root._refreshStdout || ""),
        String(refreshErr.text || root._refreshStderr || "")
      )
      if (root._refreshQueued) {
        root._refreshQueued = false
        Qt.callLater(function() { root.refresh("queued") })
      }
    }
  }

  Process {
    id: gpuWorker
    running: false
    command: []
    stdout: StdioCollector {
      id: gpuOut
      waitForEnd: true
      onStreamFinished: root._gpuStdout = text
    }
    stderr: StdioCollector {
      id: gpuErr
      waitForEnd: true
      onStreamFinished: root._gpuStderr = text
    }
    onExited: function(exitCode) {
      root._finishAction(
        "gpu", root.pendingGpu === "giving", exitCode,
        String(gpuOut.text || root._gpuStdout || ""),
        String(gpuErr.text || root._gpuStderr || "")
      )
    }
  }

  Process {
    id: cpuWorker
    running: false
    command: []
    stdout: StdioCollector {
      id: cpuOut
      waitForEnd: true
      onStreamFinished: root._cpuStdout = text
    }
    stderr: StdioCollector {
      id: cpuErr
      waitForEnd: true
      onStreamFinished: root._cpuStderr = text
    }
    onExited: function(exitCode) {
      root._finishAction(
        "cpu", root.pendingCpu === "giving", exitCode,
        String(cpuOut.text || root._cpuStdout || ""),
        String(cpuErr.text || root._cpuStderr || "")
      )
    }
  }

  Process {
    id: forceWorker
    running: false
    command: []
    stdout: StdioCollector {
      id: forceOut
      waitForEnd: true
      onStreamFinished: root._forceStdout = text
    }
    stderr: StdioCollector {
      id: forceErr
      waitForEnd: true
      onStreamFinished: root._forceStderr = text
    }
    onExited: function(exitCode) {
      var target = root._forceTarget || "gpu"
      root._forceTarget = ""
      root.forceStartedMs = 0
      var payload = root._parseJson(String(forceOut.text || root._forceStdout || ""))
      var ok = payload ? !!payload.ok : (exitCode === 0)
      // Hold loading spinner until snapshot confirms reserved state (no flash back to OFF).
      if ((target === "gpu" || target === "all") && !gpuWorker.running) {
        root.pendingGpu = ok ? "confirming_on" : ""
        root.gpuConfirmDeadlineMs = ok ? Date.now() + 8000 : 0
      }
      if ((target === "cpu" || target === "all") && !cpuWorker.running) {
        root.pendingCpu = ok ? "confirming_on" : ""
        root.cpuConfirmDeadlineMs = ok ? Date.now() + 8000 : 0
      }
      if (!ok) {
        var msg = (payload && payload.error && payload.error.message)
          ? String(payload.error.message)
          : "Force stop failed."
        root._setStripNotice(msg, true)
      } else if (!gpuWorker.running && !cpuWorker.running) {
        var label = target === "all" ? "GPU & CPU" : target.toUpperCase()
        root._setStripNotice(label + " force-released.", false)
      }
      root.refresh("force-done")
    }
  }

  Process {
    id: notifyWorker
    running: false
    command: []
    onExited: root._drainNotifyQueue()
  }
}
