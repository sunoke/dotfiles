// ─────────────────────────────────────────────────────────────────────────────
// quickshell recreating the waybar bar (niri), migrated from ~/.config/waybar
//
//   left   ┊ niri workspaces (1–5), memory, temperature
//   center ┊ clock
//   right  ┊ Voxtype, volume, battery, backlight, network, bluetooth, tray
//
// Styling is a port of ~/.config/waybar/style.css (Catppuccin Mocha, Lilex NF):
// transparent bar, rounded pill modules (12px radius), 1px surface0 border.
// All icon glyphs are the same unicode codepoints used in the waybar config,
// so they render identically with Lilex Nerd Font.
//
// NOTE: all periodic data uses long-lived `sh while`-loop processes emitting
// one line per tick (like the niri event socket). FileView is avoided because
// it only re-loads when the file watcher notices a change, and /sys files
// keep a boot-time mtime, so their values would freeze forever.
// ─────────────────────────────────────────────────────────────────────────────

import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import Quickshell.Bluetooth
import Quickshell.Networking
import QtQuick
import QtQuick.Layouts

Scope {
    id: root

    // Pipewire node data (audio volumes etc.) only populates for tracked nodes.
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    // ─── Theme (Catppuccin Mocha) ────────────────────────────────────────────
    readonly property color cRosewater: "#f5e0dc"
    readonly property color cPink: "#f5c2e7"
    readonly property color cMauve: "#cba6f7"
    readonly property color cRed: "#f38ba8"
    readonly property color cPeach: "#fab387"
    readonly property color cGreen: "#a6e3a1"
    readonly property color cBlue: "#89b4fa"
    readonly property color cText: "#cdd6f4"
    readonly property color cSubtext0: "#a6adc8"
    readonly property color cOverlay0: "#6c7086"
    readonly property color cSurface0: "#313244"
    readonly property color cMantle: "#181825"
    readonly property color cCrust: "#11111b"
    readonly property color cModuleBg: "#eb181825" // rgba(24, 24, 37, 0.92)

    readonly property string fontFamily: "Lilex Nerd Font"
    readonly property int fontSize: 16

    // Bar geometry.
    readonly property int barHeight: 38
    readonly property int moduleVertMargin: 6
    readonly property int pillHeight: barHeight - moduleVertMargin * 2
    readonly property int pillPadH: 14
    readonly property int pillRadius: 12
    readonly property int wsButtonRadius: 10
    readonly property int pillGap: 8
    // cap for the media (mpris) pill; longer titles are elided with "…"
    // (the full title stays readable via the pill's hover tooltip), so one
    // long video title can't push the right-hand modules out of the bar
    readonly property int mprisMaxWidth: 480
    // number of always-visible (persistent) workspace dots; backed by
    // `workspace "N"` declarations in the niri config so they always exist
    readonly property int nWorkspaces: 5

    // ─── Icon glyphs (exact codepoints from the waybar config) ──────────────
    readonly property string wsGlyphActive: String.fromCodePoint(0xf444)
    readonly property string wsGlyphIdle: String.fromCodePoint(0xf4c3)
    readonly property string gVolume: String.fromCodePoint(0xf057e)
    readonly property string gMic: String.fromCodePoint(0xf036c)
    readonly property string gMicOff: String.fromCodePoint(0xf036d)
    readonly property string gBrightness: String.fromCodePoint(0xf00df)
    readonly property string gMemory: String.fromCodePoint(0xf4bc)
    readonly property string gTemp: String.fromCodePoint(0xf2c9)
    readonly property string gEthernet: String.fromCodePoint(0xf0c9d)
    readonly property string gWifiOff: String.fromCodePoint(0xf0c9c)
    readonly property string gBt: String.fromCodePoint(0xf00af)
    readonly property string gBtDisabled: String.fromCodePoint(0xf00b2)
    readonly property string gBtConnected: String.fromCodePoint(0xf00b1)
    readonly property var batIcons: [0xf244, 0xf243, 0xf242, 0xf241, 0xf240].map(cp => String.fromCodePoint(cp)) // empty → full
    readonly property var wifiIcons: [0xf092f, 0xf091f, 0xf0922, 0xf0925, 0xf0928].map(cp => String.fromCodePoint(cp)) // weak → strong

    // ─── Niri IPC (line-delimited JSON on $XDG_RUNTIME_DIR/niri.*.sock) ─────
    // An event stream for live updates plus "Workspaces" snapshots.
    property string niriIpcPath: ""
    property var wsList: [] // [{idx, id, name, output, is_focused, is_active, is_urgent}]

    function niriSend(msg) {
        // NOTE: niri's EventStream connections ignore everything after the
        // subscribe (and any other connection type is unreliable), so focus
        // actions are sent through the official CLI instead. This socket is
        // only for the event stream subscription.
        niriSock.write(JSON.stringify(msg) + "\n")
        niriSock.flush()
    }

    function wsSwitch(idx) {
        // waybar `on-click: activate` — the CLI maps an out-of-bounds index to
        // the bottommost workspace, same as niri's Mod+N keybinds
        Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(idx)])
    }

    function onNiriMsg(line) {
        let msg
        try {
            msg = JSON.parse(line)
        } catch (e) {
            return
        }
        if (msg === null || typeof msg !== "object")
            return

        // Replies: the EventStream subscribe ack is "Handled"; ignore.
        if ("Ok" in msg)
            return
        if ("Err" in msg)
            return

        for (const key in msg) {
            // WorkspacesChanged carries the complete workspace list.
            if (key === "WorkspacesChanged") {
                root.wsList = msg[key].workspaces ?? []
                return
            }
            // WorkspaceActivated { id, focused }: workspace <id> became the
            // active workspace of its output (and focused if focused).
            if (key === "WorkspaceActivated") {
                const ev = msg[key]
                const activated = root.wsList.find(w => w.id === ev.id)
                if (activated?.output) {
                    root.wsList = root.wsList.map(w => {
                        if (w.output !== activated.output)
                            return w
                        return Object.assign({}, w, { "is_focused": w.id === ev.id })
                    })
                }
                return
            }
            // WorkspaceUrgencyChanged { id, urgency }
            if (key === "WorkspaceUrgencyChanged") {
                const ev = msg[key]
                root.wsList = root.wsList.map(w =>
                    w.id === ev.id ? Object.assign({}, w, { "is_urgent": ev.urgency }) : w)
                return
            }
            // WorkspacesCleared / structural reshapes (config reload etc.):
            // rare — the next WorkspacesChanged heals the list.
            if (key === "WorkspacesCleared") {
                root.wsList = []
                return
            }
        }
    }

    // Discover the niri IPC socket: $XDG_RUNTIME_DIR/niri.<display>.<pid>.sock
    readonly property string niriSocketCmd: "ls \"$XDG_RUNTIME_DIR\"/niri.*.sock 2>/dev/null | sort | head -n1"

    Process {
        id: niriProbe
        command: ["sh", "-c", root.niriSocketCmd]
        stdout: StdioCollector {
            onStreamFinished: root.niriIpcPath = String(text || "").trim()
        }
    }

    Timer {
        id: ipcRetry
        interval: 3000
        repeat: true
        running: true
        onTriggered: {
            // while disconnected (niri not up yet, or restarted with a new pid),
            // keep rediscovering the IPC socket path
            if (!niriSock.connected)
                niriProbe.exec(["sh", "-c", root.niriSocketCmd])
        }
    }

    Socket {
        id: niriSock
        path: root.niriIpcPath
        connected: true // quickshell keeps retrying while niri is reachable
        parser: SplitParser {
            onRead: data => root.onNiriMsg(data)
        }
        onConnectedChanged: {
            if (connected)
                niriSend("EventStream")
        }
    }

    // ─── Memory: (MemTotal - MemAvailable) in GB, refreshed every 30s ────────
    property string memUsed: "0.0"

    Process {
        id: memPoller
        stdout: SplitParser {
            onRead: data => {
                const parts = String(data).trim().split(/\s+/)
                const total = parseInt(parts[0])
                const avail = parseInt(parts[1])
                if (!isNaN(total) && !isNaN(avail))
                    root.memUsed = ((total - avail) / 1024 / 1024).toFixed(1)
            }
        }
    }

    // ─── Temperature: thermal_zone0, °C, every 10s (waybar default zone) ────
    property int tempC: 0

    Process {
        id: tempPoller
        stdout: SplitParser {
            onRead: data => {
                const v = parseInt(String(data).trim())
                if (!isNaN(v))
                    root.tempC = Math.round(v / 1000)
            }
        }
    }

    // ─── Backlight: brightness + max_brightness via one poller (every 3s) ───
    property int blPct: 0
    property string blDeviceDir: ""
    property bool blPollStarted: false

    // coalesce rapid wheel events into a single brightnessctl call
    property int blWheelDelta: 0
    Timer {
        id: blWheelTimer
        interval: 150
        onTriggered: {
            if (root.blWheelDelta === 0)
                return
            const amount = (root.blWheelDelta > 0 ? "+" : "-") + Math.abs(root.blWheelDelta) + "%"
            Quickshell.execDetached(["brightnessctl", "set", amount])
            root.blWheelDelta = 0
        }
    }

    function changeBrightness(dir) {
        root.blWheelDelta = Math.max(-25, Math.min(25, root.blWheelDelta + dir))
        blWheelTimer.restart()
    }

    Process {
        id: blProbe
        stdout: StdioCollector {
            onStreamFinished: root.blDeviceDir = String(text || "").trim()
        }
    }

    onBlDeviceDirChanged: {
        // start the single backlight poller once, with the discovered device dir
        if (!blDeviceDir || blPollStarted)
            return
        blPollStarted = true
        blPoller.exec(["sh", "-c", "while true; do printf '%s\\n' \"$(cat " + blDeviceDir + "/brightness 2>/dev/null) $(cat " + blDeviceDir + "/max_brightness 2>/dev/null)\"; sleep 3; done"])
    }

    Process {
        id: blPoller
        stdout: SplitParser {
            onRead: data => {
                const parts = String(data).trim().split(/\s+/)
                const cur = parseInt(parts[0])
                const max = parseInt(parts[1])
                if (!isNaN(cur) && !isNaN(max) && max > 0)
                    root.blPct = Math.floor((cur * 100) / max) // same rounding as waybar
            }
        }
    }

    // ─── Voxtype: native JSON status stream (reconnects if the daemon restarts) ───
    property string whsprText: gMicOff
    property string whsprClass: "inactive"
    property string whsprTip: "Voxtype is not running"

    function updateWhspr(raw) {
        let o = null
        try {
            o = JSON.parse(String(raw ?? ""))
        } catch (e) {}
        if (o && typeof o === "object" && o.text !== undefined) {
            root.whsprClass = String(o["class"] ?? o.alt ?? "inactive")
            root.whsprText = root.whsprClass === "recording" ? root.gMic : root.whsprClass === "transcribing" ? "…" : root.gMicOff
            root.whsprTip = String(o.tooltip ?? "")
        }
        // parse failure → keep last known state (starts as the fallback)
    }

    Process {
        id: whsprPoller
        stdout: SplitParser {
            onRead: data => root.updateWhspr(data)
        }
    }

    // ─── Static poller commands, started once on shell load ──────────────────
    function startStaticPollers() {
        memPoller.exec(["sh", "-c", "while true; do awk '/^MemTotal:/ { t=$2 } /^MemAvailable:/ { a=$2 } END { print t, a }' /proc/meminfo; sleep 30; done"])
        tempPoller.exec(["sh", "-c", "while true; do cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null; sleep 10; done"])
        whsprPoller.exec(["sh", "-c", "while true; do voxtype status --follow --format json --icon-theme nerd-font; sleep 1; done"])
    }

    // ─── Audio (wireplumber equivalent) ──────────────────────────────────────
    // waybar defaults kept: click toggles mute, scroll ±5%, max 100%
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property int volPct: Math.round((sink?.audio?.volume ?? 1) * 100)
    readonly property string sinkName: sink?.nickname ?? sink?.description ?? sink?.name ?? "audio"

    function changeVolume(delta) {
        const a = sink?.audio
        if (a)
            a.volume = Math.max(0, Math.min(1, a.volume + delta))
    }

    function toggleMute() {
        const a = sink?.audio
        if (a)
            a.muted = !a.muted
    }

    // ─── Media / Mpris ───────────────────────────────────────────────────
    // playing player wins over paused ones; hidden entirely when nothing plays
    readonly property var mprisPlayer: {
        const ps = Mpris.players?.values ?? []
        for (const p of ps)
            if (p.playbackState === MprisPlaybackState.Playing)
                return p
        for (const p of ps)
            if (p.playbackState !== MprisPlaybackState.Stopped)
                return p
        return null
    }
    readonly property string mprisGlyph: mprisPlayer?.isPlaying ? String.fromCodePoint(0xf04c) : String.fromCodePoint(0xf04b) // pause / play
    readonly property string mprisLabel: mprisPlayer ? ((mprisPlayer.trackArtist || mprisPlayer.trackTitle) ? `${mprisPlayer.trackArtist} — ${mprisPlayer.trackTitle}` : mprisPlayer.trackTitle || mprisPlayer.identity) : ""

    // ─── time / date helpers ───────────────────────────────────────────────
    function fmtTime(secs) {
        if (secs === undefined || secs === null || secs < 0 || !isFinite(secs))
            return ""
        const h = Math.floor(secs / 3600)
        const m = Math.round((secs % 3600) / 60)
        if (h > 0)
            return `${h}:${String(m).padStart(2, "0")}`
        return `${m} min`
    }

    function isoWeek(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
        const dayNum = t.getUTCDay() || 7
        t.setUTCDate(t.getUTCDate() + 4 - dayNum)
        const yearStart = new Date(Date.UTC(t.getUTCFullYear(), 0, 1))
        return Math.ceil((((t.getTime() - yearStart.getTime()) / 86400000) + 1) / 7)
    }

    // ─── Battery (BAT1 via UPower) ───────────────────────────────────────────
    readonly property var batDevice: {
        const devs = UPower.devices?.values ?? []
        for (const d of devs)
            if (String(d.nativePath ?? "").indexOf("BAT1") >= 0)
                return d
        const dd = UPower.displayDevice
        return dd && dd.isLaptopBattery ? dd : null
    }
    readonly property int batPct: Math.floor((batDevice?.percentage ?? 0) * 100) // 0–1 fraction

    function batIcon() {
        const cap = Math.max(0, Math.min(100, batPct))
        const idx = Math.min(batIcons.length - 1, Math.floor((cap / 100) * (batIcons.length - 1)))
        return batIcons[idx]
    }

    function batColor() {
        const b = batDevice
        if (!b)
            return cText
        if (b.state === UPowerDeviceState.Charging || b.state === UPowerDeviceState.FullyCharged)
            return cGreen // .charging
        if (batPct <= 30)
            return cRed // .warning (30) / .critical (15) are both red
        return cText
    }

    // ─── Network ─────────────────────────────────────────────────────────────
    // ethernet wins if it is up (matches waybar on a dock), else the connected
    // wifi access point with its signal strength.
    readonly property var netWifi: {
        const dv = Networking.devices?.values ?? []
        for (const d of dv) {
            if (d.type === DeviceType.Wifi && d.connected) {
                const net = (d.networks?.values ?? []).find(n => n.connected)
                return {
                    "essid": net?.name ?? "",
                    "signal": Math.round((net?.signalStrength ?? 0) * 100), // 0–1 → %
                    "ifname": d.name ?? ""
                }
            }
        }
        return null
    }
    readonly property var netEth: {
        const dv = Networking.devices?.values ?? []
        for (const d of dv)
            if (d.type === DeviceType.Wired && d.connected)
                return { "ifname": d.name ?? "" }
        return null
    }
    readonly property string netGlyph: {
        if (netEth !== null)
            return gEthernet
        if (netWifi !== null)
            return wifiIcons[Math.min(wifiIcons.length - 1, Math.floor((netWifi.signal / 100) * wifiIcons.length))]
        return gWifiOff
    }
    readonly property color netColor: (netEth === null && netWifi === null) ? cRed : cSubtext0 // .disconnected
    readonly property string netTip: {
        if (netEth !== null)
            return netEth.ifname
        if (netWifi !== null)
            return `${netWifi.essid} (${netWifi.signal}%)`
        return "Disconnected"
    }

    // ─── Bluetooth ───────────────────────────────────────────────────────────
    readonly property var btInfo: {
        const a = Bluetooth.defaultAdapter
        if (a === null)
            return { "enabled": false, "connected": [], "alias": "" }
        return {
            "enabled": a.enabled,
            "connected": (a.devices?.values ?? []).filter(d => d.state === BluetoothDeviceState.Connected),
            "alias": a.name ?? ""
        }
    }
    readonly property string btGlyph: !btInfo.enabled ? gBtDisabled : (btInfo.connected.length > 0 ? gBtConnected : gBt)
    readonly property color btColor: !btInfo.enabled ? cRed : cSubtext0 // .disabled → red

    function btTip() {
        const info = btInfo
        if (!info.enabled)
            return "Bluetooth off"
        let t = info.alias
        if (info.connected.length > 0) {
            t += "\n\n"
            for (const d of info.connected)
                t += `${d.name}\t${d.address}\n`
        }
        return t.trim()
    }

    function trayTip(item) {
        if (item === null)
            return ""
        const t = [item.tooltipTitle, item.tooltipDescription].filter(x => !!x).join("\n")
        return t
    }

    // ─── Bar (one per screen, like waybar) ──────────────────────────────────
    Variants {
        model: Quickshell.screens
        Bar {}
    }

    component Bar: PanelWindow {
        id: barWin

        // injected by Variants (ShellScreen)
        property var modelData
        screen: modelData

        anchors {
            top: true
            left: true
            right: true
        }
        implicitHeight: root.barHeight
        color: "transparent" // bar background is transparent; pills draw their own
        focusable: false

        // shared hover tooltip
        property Item tipAnchor
        property string tipLabel
        function showTip(item, txt) {
            barWin.tipAnchor = item
            barWin.tipLabel = txt
            tip.visible = txt.length > 0
        }
        function hideTip() {
            tip.visible = false
        }

        PopupWindow {
            id: tip
            color: "transparent"
            implicitWidth: tipText.implicitWidth + 20
            implicitHeight: tipText.implicitHeight + 14
            visible: false
            grabFocus: false

            anchor {
                item: barWin.tipAnchor
                edges: Edges.Bottom
                gravity: Edges.Bottom
                adjustment: PopupAdjustment.Flip
                margins {
                    top: 6
                    bottom: 6
                    left: 6
                    right: 6
                }
                window: barWin
            }

            Rectangle {
                id: tipBox
                anchors.fill: parent
                color: root.cMantle
                radius: 8
                border.width: 1
                border.color: root.cSurface0

                Text {
                    id: tipText
                    anchors.centerIn: parent
                    text: barWin.tipLabel
                    color: root.cText
                    font.family: root.fontFamily
                    font.pixelSize: 13
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.topMargin: root.moduleVertMargin
            anchors.bottomMargin: root.moduleVertMargin
            anchors.leftMargin: 8 // #workspaces margin-left 8
            anchors.rightMargin: 8 // last module margin-right 8
            spacing: root.pillGap

            // ══ left ══
            // ── niri workspaces (persistent 1–5, dot glyphs, click to focus) ──
            Pill {
                implicitWidth: wsRow.implicitWidth + 12 // padding 0 6

                Row {
                    id: wsRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 6
                    spacing: 6 // buttons margin 4 3 → 6px gaps

                    Repeater {
                        model: root.nWorkspaces
                        WsButton {}
                    }
                }
            }

            // ── memory ──
            Pill {
                implicitWidth: memText.implicitWidth + root.pillPadH * 2
                Text {
                    id: memText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: root.gMemory + "  " + root.memUsed + "G"
                    color: root.cGreen
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }
            }

            // ── temperature ──
            Pill {
                implicitWidth: tempText.implicitWidth + root.pillPadH * 2
                Text {
                    id: tempText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: root.gTemp + "  " + root.tempC + "°C"
                    color: root.cPeach
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }
            }

            // ── media (mpris, hidden when nothing is playing) ──
            Pill {
                id: mprisPill
                visible: root.mprisPlayer !== null && root.mprisPlayer.playbackState !== MprisPlaybackState.Stopped
                opacity: root.mprisPlayer?.isPlaying === false ? 0.65 : 1
                implicitWidth: mprisText.implicitWidth + root.pillPadH * 2
                Layout.maximumWidth: root.mprisMaxWidth // elide long titles

                Text {
                    id: mprisText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                        right: parent.right
                        rightMargin: root.pillPadH
                    }
                    // caps the pill: with an explicit width, the overflowing
                    // tail is replaced by an ellipsis instead of drawing past
                    // the pill background
                    elide: Text.ElideRight
                    text: root.mprisGlyph + "  " + root.mprisLabel
                    color: root.cText
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        const p = root.mprisPlayer
                        if (p?.canTogglePlaying)
                            p.togglePlaying()
                        else if (p?.isPlaying && p?.canPause)
                            p.pause()
                        else if (p?.canPlay)
                            p.play()
                    }
                }
                HoverHandler {
                    onActiveChanged: {
                        const p = root.mprisPlayer
                        if (!active) {
                            barWin.hideTip()
                        } else if (p) {
                            const album = p.trackAlbum ? ` · ${p.trackAlbum}` : ""
                            barWin.showTip(mprisPill, `${p.trackTitle}\n${p.trackArtist}${album}\n${p.identity}`)
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
            }

            // ── clock: {:%d.%m.%Y | %H:%M} ──
            Pill {
                id: clockPill
                implicitWidth: clockText.implicitWidth + root.pillPadH * 2
                SystemClock {
                    id: clock
                    precision: SystemClock.Minutes
                }
                Text {
                    id: clockText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: Qt.formatDateTime(clock.date, "dd.MM.yyyy | HH:mm")
                    color: root.cRosewater
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                HoverHandler {
                    onActiveChanged: active ? barWin.showTip(clockPill, `${Qt.formatDate(clock.date, "dddd, d MMMM yyyy")}\ncalendar week ${root.isoWeek(clock.date)}`) : barWin.hideTip()
                }
            }

            Item {
                Layout.fillWidth: true
            }

            // ══ right ══

            // ── Voxtype (voice dictation status) ──
            Pill {
                id: whsprPill
                implicitWidth: whsprInnerText.implicitWidth + root.pillPadH * 2 + 16
                opacity: root.whsprClass === "inactive" || root.whsprClass === "idle" ? 0.5 : 1

                Text {
                    id: whsprInnerText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH + 8
                    }
                    text: root.whsprText
                    // Voxtype/Waybar states: recording→green,
                    // transcribing→yellow+pulse, error→red, else mauve
                    color: root.whsprClass === "active" || root.whsprClass === "recording" ? root.cGreen : root.whsprClass === "processing" || root.whsprClass === "transcribing" ? "#f9e2af" : root.whsprClass === "error" ? root.cRed : root.cMauve
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize

                    // .processing { animation: pulse 1s infinite }
                    SequentialAnimation on opacity {
                        running: root.whsprClass === "processing" || root.whsprClass === "transcribing"
                        loops: Animation.Infinite
                        NumberAnimation {
                            to: 0.4
                            duration: 500
                            easing.type: Easing.InOutQuad
                        }
                        NumberAnimation {
                            to: 1
                            duration: 500
                            easing.type: Easing.InOutQuad
                        }
                    }
                }

                HoverHandler {
                    onActiveChanged: active ? barWin.showTip(whsprPill, root.whsprTip) : barWin.hideTip()
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: Quickshell.execDetached(["voxtype", "record", "toggle", "--profile", "code"])
                }
            }

            // ── volume / wireplumber ──
            Pill {
                id: volPill
                implicitWidth: volText.implicitWidth + root.pillPadH * 2
                Text {
                    id: volText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: root.gVolume + "  " + root.volPct + "%"
                    color: root.cSubtext0
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    // waybar wireplumber defaults: click toggles mute, scroll ±5%
                    onClicked: root.toggleMute()
                    onWheel: wheel => {
                        if (wheel.angleDelta.y > 0)
                            root.changeVolume(0.05)
                        else
                            root.changeVolume(-0.05)
                    }
                }
                HoverHandler {
                    onActiveChanged: active ? barWin.showTip(volPill, root.sinkName) : barWin.hideTip()
                }
            }

            // ── battery ──
            Pill {
                id: batPill
                visible: root.batDevice !== null && root.batDevice.isPresent
                implicitWidth: batText.implicitWidth + root.pillPadH * 2
                Text {
                    id: batText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: root.batIcon() + "  " + root.batPct + "%"
                    color: root.batColor()
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                HoverHandler {
                    onActiveChanged: {
                        if (!active) {
                            barWin.hideTip()
                            return
                        }
                        const b = root.batDevice
                        if (!b) {
                            barWin.hideTip()
                            return
                        }
                        let t = root.batPct + "%"
                        if (b.state === UPowerDeviceState.Charging)
                            t += ` · ${root.fmtTime(b.timeToFull)} to full`
                        else if (b.state === UPowerDeviceState.Discharging)
                            t += ` · ${root.fmtTime(b.timeToEmpty)} left`
                        else if (b.state === UPowerDeviceState.FullyCharged)
                            t += " · charged"
                        barWin.showTip(batPill, t)
                    }
                }
            }

            // ── backlight ──
            Pill {
                id: blPill
                visible: root.blPollStarted
                implicitWidth: blText.implicitWidth + root.pillPadH * 2

                Text {
                    id: blText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: root.gBrightness + "  " + root.blPct + "%"
                    color: root.cSubtext0
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    // ±5% per wheel notch (coalesced in root)
                    onWheel: wheel => root.changeBrightness(wheel.angleDelta.y > 0 ? 5 : -5)
                }
            }

            // ── network ──
            Pill {
                id: netPill
                implicitWidth: netText.implicitWidth + root.pillPadH * 2
                Text {
                    id: netText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: root.netGlyph
                    color: root.netColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }
                HoverHandler {
                    onActiveChanged: active ? barWin.showTip(netPill, root.netTip) : barWin.hideTip()
                }
            }

            // ── bluetooth ──
            Pill {
                id: btPill
                implicitWidth: btText.implicitWidth + root.pillPadH * 2
                Text {
                    id: btText
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        leftMargin: root.pillPadH
                    }
                    text: root.btGlyph
                    color: root.btColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }
                HoverHandler {
                    onActiveChanged: active ? barWin.showTip(btPill, root.btTip()) : barWin.hideTip()
                }
            }

            // ── tray (16px icons, 16px spacing, waybar default clicks) ──
            // hidden entirely when there are no tray items (as waybar does)
            Pill {
                visible: (SystemTray.items?.values ?? []).length > 0
                implicitWidth: trayRow.implicitWidth + root.pillPadH * 2

                Row {
                    id: trayRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: root.pillPadH
                    spacing: 16

                    Repeater {
                        model: SystemTray.items
                        Image {
                            id: trayIcon
                            property var trayItem: modelData
                            source: trayItem?.icon ?? ""
                            sourceSize {
                                width: 16
                                height: 16
                            }
                            fillMode: Image.PreserveAspectFit

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton || trayItem.onlyMenu) {
                                        if (trayItem.hasMenu)
                                            trayMenu.open()
                                    } else {
                                        trayItem.activate()
                                    }
                                }
                            }

                            HoverHandler {
                                onActiveChanged: root.trayTip(trayItem) === "" ? undefined : (active ? barWin.showTip(trayIcon, root.trayTip(trayItem)) : barWin.hideTip())
                            }

                            QsMenuAnchor {
                                id: trayMenu
                                menu: trayItem?.hasMenu ? trayItem.menu : null
                                anchor {
                                    window: barWin
                                    item: trayIcon
                                    edges: Edges.Bottom
                                    gravity: Edges.Bottom
                                    adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ─── Shared module building blocks ───────────────────────────────────────

    // one waybar "module": rounded pill w/ module bg + 1px surface0 border
    component Pill: Rectangle {
        color: root.cModuleBg
        radius: root.pillRadius
        border.width: 1
        border.color: root.cSurface0
        implicitHeight: root.pillHeight
    }

    // a niri workspace dot: \uf444 active (blue bg, crust text) / \uf4c3 idle
    component WsButton: Rectangle {
        readonly property int wsIdx: (index ?? 0) + 1
        readonly property var ws: root.wsList.find(w => w.idx === wsIdx)
        readonly property bool active: ws?.is_focused ?? false
        readonly property bool urgent: ws?.is_urgent ?? false

        width: wsGlyph.implicitWidth + 20 // padding 0 10
        height: root.pillHeight - 8 // button margin 4
        radius: root.wsButtonRadius
        color: active ? root.cBlue : (hover.containsMouse ? root.cSurface0 : "transparent")

        Text {
            id: wsGlyph
            anchors.centerIn: parent
            text: parent.active || parent.urgent ? root.wsGlyphActive : root.wsGlyphIdle
            color: parent.active ? root.cCrust : parent.urgent ? root.cRed : (hover.containsMouse ? root.cText : root.cOverlay0)
            font.family: root.fontFamily
            font.pixelSize: 18 // `<span size='larger'>`
        }

        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.wsSwitch(parent.wsIdx)
        }
    }

    Component.onCompleted: {
        startStaticPollers()
        niriProbe.exec(["sh", "-c", root.niriSocketCmd])
        blProbe.exec(["sh", "-c", "for d in /sys/class/backlight/*; do [ -d \"$d\" ] && echo \"$d\" && break; done"])
    }
}