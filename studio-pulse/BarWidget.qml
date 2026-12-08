import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Studio Pulse: what Unsloth Studio is doing right now.
//
// The bar shows a ring (or a slim bar, or plain text) with how full the model's
// context is and the live generation speed. Left click opens a card with the
// numbers, GPU, sparklines, model switching and a few switches; right click
// cycles the look, middle click opens Studio.
//
// shell.json entry: { "id": "io.github.amiradelevich.studio-pulse",
//                     "look": "ring" | "bar" | "text",
//                     "speed": true, "context": true, "interval": 1..5 }
BarWidget {
  id: root
  moduleName: "io.github.amiradelevich.studio-pulse"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var cfg: normalize(root.settings)

  function normalize(s) {
    s = s || {}
    return {
      look: ["ring", "bar", "text"].indexOf(s.look) >= 0 ? s.look : "ring",
      speed: s.speed !== false,
      context: s.context !== false,
      interval: Math.max(1, Math.min(5, Number(s.interval) || 2)),
      theme: ["auto", "green", "amber", "cyan", "purple", "red", "mono"].indexOf(s.theme) >= 0 ? s.theme : "auto"
    }
  }

  // ---- Live state, filled by studio-stats.py.

  property bool online: false
  property string phase: "offline"
  property string modelName: ""
  property string activeModelId: ""
  property real ctxUsed: 0
  property real ctxTotal: 0
  property int activeRequests: 0
  property int queuedRequests: 0
  property int queueCapacity: 0
  property real lastTps: 0
  property real lastPp: 0
  property real ttftMs: 0
  property real predTotal: -1
  property real predSec: -1
  property real ppTotal: -1
  property real ppSec: -1
  property real prevPredTotal: -1
  property real prevPredSec: -1
  property real liveTps: 0
  property real avgTps: 0
  property real avgPp: 0
  property int fails: 0
  property var history: []
  property var ctxHistory: []
  property var gpu: null
  property real draftTotal: 0
  property real draftAccepted: 0
  property real remainTokens: -1
  property var prefill: null
  property bool compacting: false
  property int compactions: -1
  property var models: []

  property bool controlBusy: false
  property string controlMessage: ""

  readonly property real ctxPct: ctxTotal > 0 ? Math.min(1, Math.max(0, ctxUsed / ctxTotal)) : 0
  readonly property bool generating: phase === "generating"
  readonly property bool loaded: online && phase !== "offline" && phase !== "unloaded"
  readonly property bool hotCtx: ctxPct >= 0.9
  readonly property real freeTokens: Math.max(0, ctxTotal - ctxUsed)

  readonly property color fg: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  // ---- Цветовые темы: свой акцент поверх темы Omarchy.
  readonly property var themeNames: ["auto", "green", "amber", "cyan", "purple", "red", "mono"]
  readonly property var themePalette: ({
    auto: "",
    green: "#7ee787",
    amber: "#f0b429",
    cyan: "#5fd7ff",
    purple: "#d386f7",
    red: "#ff6b6b",
    mono: ""
  })

  function themeColor(name) {
    if (name === "mono") return fg
    var hex = themePalette[name]
    return hex && hex !== "" ? hex : Commons.Color.accent
  }

  readonly property color accent: themeColor(root.cfg.theme)
  readonly property color tone: !online ? fg : hotCtx ? urgent : generating ? accent : fg

  readonly property real speed: liveTps > 0 ? liveTps : (lastTps > 0 ? lastTps : avgTps)
  readonly property real mtpPct: draftTotal > 0 ? draftAccepted / draftTotal : 0
  readonly property real etaSeconds: remainTokens > 0 && speed > 0 ? remainTokens / speed : -1

  property bool ctxWarned: false
  property bool queueWarned: false

  function num(value, decimals) {
    var d = decimals === undefined ? 0 : decimals
    return Commons.I18n.formatNumber(value, d)
  }

  function compact(value) {
    if (!Number.isFinite(value)) return "—"
    return value >= 1000 ? num(value / 1000, 1) + "k" : num(value, 0)
  }

  function stateWord() {
    if (!online) return strings.t("state.offline")
    if (compacting) return strings.t("state.compacting")
    if (phase === "generating") return strings.t("state.generating")
    if (phase === "unloaded") return strings.t("state.unloaded")
    return strings.t("state.idle")
  }

  function slugFor(id) {
    var base = String(id || "")
    var variant = ""
    var i = base.indexOf(":")
    if (i >= 0) {
      variant = base.slice(i + 1)
      base = base.slice(0, i)
    }
    base = base.split("/").pop().replace(/-GGUF$/i, "").replace(/[^0-9A-Za-z]+/g, "-").replace(/^-+|-+$/g, "").toLowerCase()
    if (variant !== "") {
      var v = variant.replace(/[^0-9A-Za-z]+/g, "-").replace(/^-+|-+$/g, "").toLowerCase()
      if (v !== "") base = base + "-" + v
    }
    return base || "local"
  }

  function notify(title, body) {
    if (!root.bar || !root.bar.run) return
    var text = body && body !== "" ? title + ": " + body : title
    text = String(text).replace(/'/g, "").replace(/[\r\n]+/g, " ")
    root.bar.run("omarchy-notification-send 'Unsloth Studio' '" + text + "'")
  }

  function apply(d) {
    if (!d || d.ok !== true) {
      fails++
      if (fails >= 2) {
        if (online) notify(strings.t("notify.offline"), "")
        online = false
        phase = "offline"
        liveTps = 0
        activeRequests = 0
      }
      return
    }
    if (!online) notify(strings.t("notify.online"), "")
    fails = 0
    online = true
    phase = d.state || "idle"
    modelName = d.model || ""
    activeModelId = d.active_model || ""
    ctxUsed = Number(d.ctx_used || 0)
    ctxTotal = Number(d.ctx_total || 0)
    activeRequests = Number(d.active || 0)
    queuedRequests = Number(d.queued || 0)
    queueCapacity = Number(d.queue_capacity || 0)
    lastTps = Number(d.last_tps || 0)
    lastPp = Number(d.last_pp || 0)
    ttftMs = Number(d.ttft_ms || 0)
    gpu = d.gpu || null
    prefill = d.prefill || null
    compacting = d.compacting === true
    compactions = d.compactions && d.compactions.count !== undefined ? Number(d.compactions.count) : -1
    draftTotal = Number(d.draft_total || 0)
    draftAccepted = Number(d.draft_accepted || 0)
    remainTokens = (d.remain === null || d.remain === undefined) ? -1 : Number(d.remain)
    models = Array.isArray(d.models) ? d.models : []

    if (d.pred_total !== null && d.pred_sec !== null) {
      var pt = Number(d.pred_total)
      var ps = Number(d.pred_sec)
      if (prevPredTotal >= 0 && ps > prevPredSec + 0.0001) {
        var next = Math.max(0, (pt - prevPredTotal) / (ps - prevPredSec))
        // Сглаживаем: один сэмпл сразу после prefill даёт провал в пару токенов.
        liveTps = next <= 0.05 ? 0 : (liveTps > 0 ? liveTps * 0.4 + next * 0.6 : next)
      } else if (phase !== "generating") {
        liveTps = 0
      }
      prevPredTotal = pt
      prevPredSec = ps
      avgTps = ps > 0 ? pt / ps : 0
    }
    if (d.pp_total !== null && d.pp_sec !== null && Number(d.pp_sec) > 0) {
      avgPp = Number(d.pp_total) / Number(d.pp_sec)
    }

    var h = history.slice()
    h.push(phase === "generating" ? speed : 0)
    if (h.length > 300) h.shift()
    history = h

    var c = ctxHistory.slice()
    c.push(ctxPct)
    if (c.length > 300) c.shift()
    ctxHistory = c

    if (hotCtx && !ctxWarned) {
      ctxWarned = true
      notify(strings.t("notify.ctx").arg(num(Math.round(ctxPct * 100), 0)), "")
    } else if (!hotCtx && ctxWarned && ctxPct < 0.8) {
      ctxWarned = false
    }
    if (queuedRequests > 0 && !queueWarned) {
      queueWarned = true
      notify(strings.t("notify.queue"), "")
    } else if (queuedRequests === 0 && queueWarned) {
      queueWarned = false
    }
  }

  Process {
    id: poll
    command: ["python3", Qt.resolvedUrl("studio-stats.py").toString().replace(/^file:\/\//, "")]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.apply(JSON.parse(text))
        } catch (e) {
          root.apply(null)
        }
      }
    }
  }

  Timer {
    interval: root.cfg.interval * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!poll.running) poll.running = true
  }

  // ---- Model actions: load, unload, reload.

  Process {
    id: control
    command: ["true"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.controlBusy = false
        try {
          var d = JSON.parse(text)
          root.controlMessage = d.ok === true ? "" : String(d.error || "")
        } catch (e) {
          root.controlMessage = ""
        }
        if (!poll.running) poll.running = true
      }
    }
  }

  function runControl(action, model) {
    if (root.controlBusy) return
    root.controlBusy = true
    root.controlMessage = ""
    control.command = ["python3", Qt.resolvedUrl("studio-control.py").toString().replace(/^file:\/\//, ""),
                       action, model]
    control.running = true
  }

  function unloadModel() {
    if (activeModelId === "") return
    runControl("unload", activeModelId)
  }

  function reloadModel() {
    if (activeModelId === "") return
    runControl("reload", activeModelId)
  }

  function loadModel(id) {
    if (id === "") return
    runControl("load", id)
  }

  function openLogs() {
    if (root.bar) root.bar.run("xdg-open $HOME/.unsloth/studio/logs")
  }

  function copyModelAlias() {
    var alias = activeModelId !== "" ? slugFor(activeModelId) : "local"
    if (root.bar) root.bar.run("printf '%s' '/model " + alias + "' | wl-copy")
  }

  // ---- Settings, written the way the bar's own widgets do.

  property var localSettings: null
  property real holdUntil: 0

  function saveSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]
    root.localSettings = entry
    root.holdUntil = Date.now() + 2000
    root.settings = entry
    persistTimer.restart()
  }

  Timer {
    id: persistTimer
    interval: 350
    onTriggered: {
      root.holdUntil = Date.now() + 1500
      if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
        root.bar.shell.updateEntryInline(root.moduleName, root.localSettings)
    }
  }

  onSettingsChanged: {
    if (root.localSettings && Date.now() < root.holdUntil
        && JSON.stringify(root.settings) !== JSON.stringify(root.localSettings)) {
      Qt.callLater(function() { root.settings = root.localSettings })
    }
  }

  function nextLook() {
    var order = ["ring", "bar", "text"]
    var i = order.indexOf(root.cfg.look)
    saveSettings({ look: order[(i + 1) % order.length] })
  }

  function nextInterval() {
    var order = [1, 2, 5]
    var i = order.indexOf(root.cfg.interval)
    saveSettings({ interval: order[(i + 1) % order.length] })
  }

  function openStudio() {
    if (root.bar) root.bar.run("xdg-open http://127.0.0.1:8888")
  }

  // ---- The bar face.

  readonly property string speedLabel: speed >= 10 ? num(Math.round(speed), 0) : num(speed, 1)
  readonly property string ctxLabel: ctxTotal > 0 ? num(Math.round(ctxPct * 100), 0) + "%" : "—"
  readonly property string barText: {
    var parts = []
    if (root.cfg.speed) parts.push(root.loaded ? root.speedLabel + " t/s" : "— t/s")
    if (root.cfg.context) parts.push(root.ctxLabel)
    return parts.join(" · ")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    hasVisualContent: true
    fixedWidth: Math.round(content.width + Style.space(16))
    tooltipText: root.popupOpen ? "" : tooltip

    onPressed: function(b) {
      if (b === Qt.RightButton) root.nextLook()
      else if (b === Qt.MiddleButton) root.openStudio()
      else root.popupOpen = !root.popupOpen
    }

    Item {
      id: content
      x: Math.round((button.width - width) / 2)
      y: Math.round((button.height - height) / 2)
      width: face.implicitWidth
      height: face.implicitHeight
      scale: button.pressScale

      Row {
        id: face
        spacing: Style.space(6)

        Ring {
          visible: root.cfg.look === "ring"
          width: Math.round(root.barSize * 0.62)
          height: width
          anchors.verticalCenter: parent.verticalCenter
          value: root.ctxPct
          track: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
          fill: root.tone
          thickness: Math.max(1.5, width * 0.16)
        }

        Rectangle {
          visible: root.cfg.look === "bar"
          width: Style.space(30)
          height: Math.max(3, Math.round(root.barSize * 0.16))
          radius: height / 2
          anchors.verticalCenter: parent.verticalCenter
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)

          Rectangle {
            width: Math.round(parent.width * root.ctxPct)
            height: parent.height
            radius: parent.height / 2
            color: root.tone
          }
        }

        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          text: root.barText
          color: root.tone
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          opacity: root.online ? 1 : 0.55
        }
      }
    }
  }

  readonly property string tooltip: {
    if (!root.online) return strings.t("tip.offline")
    var lines = []
    if (root.modelName !== "") lines.push(root.modelName)
    lines.push(strings.t("tip.state").arg(root.stateWord()))
    if (root.ctxTotal > 0)
      lines.push(strings.t("tip.ctx").arg(root.compact(root.ctxUsed)).arg(root.compact(root.ctxTotal))
                 .arg(root.num(Math.round(root.ctxPct * 100), 0)))
    if (root.loaded) lines.push(strings.t("tip.speed").arg(root.num(root.speed, 1)))
    if (root.loaded && root.avgTps > 0) lines.push(strings.t("tip.avg").arg(root.num(root.avgTps, 1)))
    if (root.lastPp > 0 || root.avgPp > 0)
      lines.push(strings.t("tip.pp").arg(root.num(root.lastPp > 0 ? root.lastPp : root.avgPp, 0)))
    if (root.ttftMs > 0) lines.push(strings.t("tip.ttft").arg(root.num(root.ttftMs / 1000, 2)))
    return lines.join("\n")
  }

  ShellIpc {
    target: root.moduleName
    function open(): void { root.popupOpen = true }
    function close(): void { root.popupOpen = false }
    function toggle(): void { root.popupOpen = !root.popupOpen }
    function look(name: string): void {
      if (["ring", "bar", "text"].indexOf(name) >= 0) root.saveSettings({ look: name })
    }
    function interval(seconds: int): void {
      root.saveSettings({ interval: Math.max(1, Math.min(5, seconds)) })
    }
  }

  // ---- The popup.

  property bool popupOpen: false
  function close() { popupOpen = false }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(9)

      Row {
        width: parent.width
        spacing: Style.space(12)

        Item {
          width: Style.space(54)
          height: width

          Ring {
            anchors.fill: parent
            value: root.ctxPct
            track: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.16)
            fill: root.tone
            thickness: Style.space(5)
          }

          PlainText {
            anchors.centerIn: parent
            text: root.ctxTotal > 0 ? root.num(Math.round(root.ctxPct * 100), 0) + "%" : "—"
            color: popupText
            font.family: popupFont
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
        }

        Column {
          width: Math.max(0, parent.width - Style.space(54) - parent.spacing)
          spacing: Style.space(2)

          PlainText {
            text: strings.t("popup.title")
            color: popupText
            font.family: popupFont
            font.pixelSize: Style.font.caption
            opacity: 0.75
          }
          PlainText {
            width: parent.width
            text: root.online && root.modelName !== "" ? root.modelName : strings.t("popup.noModel")
            color: popupText
            font.family: popupFont
            font.pixelSize: Style.font.body
            font.bold: true
            elide: Text.ElideRight
          }
          PlainText {
            text: root.stateWord() + (root.activeRequests > 0 ? " · " + strings.t("popup.requests").arg(root.activeRequests) : "")
            color: root.generating ? root.accent : popupText
            font.family: popupFont
            font.pixelSize: Style.font.caption
            opacity: root.generating ? 1 : 0.75
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.12)
      }

      Grid {
        width: parent.width
        columns: 2
        columnSpacing: Style.space(12)
        rowSpacing: Style.space(6)

        PlainText { text: strings.t("popup.ctx"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.compact(root.ctxUsed) + " / " + root.compact(root.ctxTotal); color: popupText; font.family: popupFont; font.pixelSize: Style.font.caption }

        PlainText { text: strings.t("popup.free"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.compact(root.freeTokens); color: popupText; font.family: popupFont; font.pixelSize: Style.font.caption }

        PlainText { text: strings.t("popup.compactions"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.compactions >= 0 ? root.num(root.compactions, 0) : "—"; color: popupText; font.family: popupFont; font.pixelSize: Style.font.caption }

        PlainText { text: strings.t("popup.now"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.num(root.speed, 1) + " t/s"; color: root.generating ? root.accent : popupText; font.family: popupFont; font.pixelSize: Style.font.caption }

        PlainText { text: strings.t("popup.avg"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.num(root.avgTps, 1) + " t/s"; color: popupText; font.family: popupFont; font.pixelSize: Style.font.caption }

        PlainText { text: strings.t("popup.pp"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.num(root.lastPp > 0 ? root.lastPp : root.avgPp, 0) + " t/s"; color: popupText; font.family: popupFont; font.pixelSize: Style.font.caption }

        PlainText { text: strings.t("popup.ttft"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.ttftMs > 0 ? root.num(root.ttftMs / 1000, 2) + " c" : "—"; color: popupText; font.family: popupFont; font.pixelSize: Style.font.caption }

        PlainText { text: strings.t("popup.mtp"); color: popupText; opacity: 0.7; font.family: popupFont; font.pixelSize: Style.font.caption }
        PlainText { text: root.draftTotal > 0 ? root.num(root.mtpPct * 100, 0) + "%" : "—"; color: popupText; font.family: popupFont; font.pixelSize: Style.font.caption }
      }

      PlainText {
        width: parent.width
        visible: root.gpu !== null
        color: popupText
        opacity: 0.8
        font.family: popupFont
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        text: root.gpu === null ? "" :
          "GPU " + root.num(root.gpu.util, 0) + "% · " +
          root.num(root.gpu.used / 1024, 1) + "/" + root.num(root.gpu.total / 1024, 1) + " ГБ · " +
          root.num(root.gpu.temp, 0) + "° · " +
          root.num(root.gpu.watts, 0) + " Вт · " +
          root.num(root.gpu.clock, 0) + " МГц"
      }

      Column {
        width: parent.width
        spacing: Style.space(3)
        visible: root.prefill !== null && root.prefill.percent !== null
                 && root.prefill.percent !== undefined && root.prefill.percent < 100

        PlainText {
          text: strings.t("popup.prefill").arg(root.num(root.prefill ? root.prefill.percent : 0, 0))
          color: popupText
          opacity: 0.75
          font.family: popupFont
          font.pixelSize: Style.font.caption
        }

        Rectangle {
          width: parent.width
          height: 3
          radius: 2
          color: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.15)

          Rectangle {
            width: Math.round(parent.width * Math.min(1, (root.prefill ? root.prefill.percent : 0) / 100))
            height: parent.height
            radius: 2
            color: root.accent
          }
        }
      }

      Spark {
        width: parent.width
        height: Style.space(34)
        color: root.accent
        values: root.history
        visible: root.history.length > 2
      }

      Spark {
        width: parent.width
        height: Style.space(18)
        color: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.55)
        values: root.ctxHistory
        maxValue: 1
        visible: root.ctxHistory.length > 2
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.12)
      }

      PlainText {
        text: strings.t("popup.models")
        color: popupText
        opacity: 0.7
        font.family: popupFont
        font.pixelSize: Style.font.caption
      }

      Repeater {
        model: root.models.slice(0, 6)

        Item {
          width: column.width
          height: Style.space(22)

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Style.space(28)
            text: (modelData.loaded ? "● " : "○ ") + modelData.short
            color: modelData.loaded ? root.accent : popupText
            font.family: popupFont
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          PlainText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: modelData.loaded ? strings.t("popup.loaded") : ""
            color: popupText
            opacity: 0.5
            font.family: popupFont
            font.pixelSize: Style.font.caption
          }

          MouseArea {
            anchors.fill: parent
            enabled: !root.controlBusy && !modelData.loaded
            cursorShape: Qt.PointingHandCursor
            onClicked: root.loadModel(modelData.id)
          }
        }
      }

      PlainText {
        width: parent.width
        visible: root.controlBusy || root.controlMessage !== ""
        text: root.controlBusy ? strings.t("popup.loading") : root.controlMessage
        color: root.controlMessage !== "" ? root.urgent : popupText
        opacity: 0.85
        wrapMode: Text.WordWrap
        font.family: popupFont
        font.pixelSize: Style.font.caption
      }

      Row {
        width: parent.width
        spacing: Style.space(6)

        Button {
          text: strings.t("popup.unload")
          enabled: root.activeModelId !== "" && !root.controlBusy
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.unloadModel()
        }

        Button {
          text: strings.t("popup.reload")
          enabled: root.activeModelId !== "" && !root.controlBusy
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.reloadModel()
        }

        Button {
          text: strings.t("popup.logs")
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.openLogs()
        }

        Button {
          text: "/model"
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.copyModelAlias()
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.12)
      }

      Row {
        width: parent.width
        height: Style.space(22)
        spacing: Style.space(8)

        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          text: strings.t("popup.theme")
          color: popupText
          opacity: 0.7
          font.family: popupFont
          font.pixelSize: Style.font.caption
        }

        Repeater {
          model: root.themeNames

          Item {
            width: Style.space(20)
            height: width
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
              anchors.fill: parent
              radius: width / 2
              color: "transparent"
              border.width: root.cfg.theme === modelData ? 2 : 1
              border.color: root.cfg.theme === modelData
                            ? popupText
                            : Qt.rgba(popupText.r, popupText.g, popupText.b, 0.25)
            }

            Rectangle {
              anchors.centerIn: parent
              width: parent.width - Style.space(7)
              height: width
              radius: width / 2
              color: root.themeColor(modelData)
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.saveSettings({ theme: modelData })
            }
          }
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(6)

        Button {
          text: strings.t("popup.look." + root.cfg.look)
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.nextLook()
        }

        Button {
          text: strings.t("popup.speed") + (root.cfg.speed ? " ✓" : "")
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.saveSettings({ speed: !root.cfg.speed })
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(6)

        Button {
          text: strings.t("popup.context") + (root.cfg.context ? " ✓" : "")
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.saveSettings({ context: !root.cfg.context })
        }

        Button {
          text: strings.t("popup.interval").arg(root.cfg.interval)
          fontSize: Style.font.caption
          foreground: popupText
          fontFamily: popupFont
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          bordered: true
          onClicked: root.nextInterval()
        }
      }

      Button {
        width: parent.width
        text: strings.t("popup.open")
        fontSize: Style.font.caption
        foreground: popupText
        fontFamily: popupFont
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        bordered: true
        onClicked: { root.close(); root.openStudio() }
      }
    }
  }

  readonly property color popupText: Commons.Color.popups.text
  readonly property string popupFont: Style.font.family

  // Текст без rich-text: данные приходят с сервера, AutoText их разметку не должен есть.
  component PlainText: Text {
    textFormat: Text.PlainText
  }
}
