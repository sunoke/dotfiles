//@ pragma UseQApplication
// ─────────────────────────────────────────────────────────────────────────────
// Niri top bar, desktop rim and slide-out dashboard in Catppuccin Mocha.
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
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Scope {
    id: root

    // Pipewire node data (audio volumes etc.) only populates for tracked nodes.
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    // ─── Catppuccin Mocha theme ───────────────────────────────────────────────
    readonly property color cBlue: "#89b4fa"
    readonly property color cMauve: "#cba6f7"
    readonly property color cLavender: "#b4befe"
    readonly property color cRed: "#f38ba8"
    readonly property color cPeach: "#fab387"
    readonly property color cYellow: "#f9e2af"
    readonly property color cGreen: "#a6e3a1"
    readonly property color cSky: "#89dceb"
    readonly property color cText: "#cdd6f4"
    readonly property color cSubtext0: "#a6adc8"
    readonly property color cOverlay0: "#7f849c"
    readonly property color cSurface0: "#313244"
    readonly property color cMantle: "#181825"
    readonly property color cCrust: "#11111b"
    readonly property color cBlueBg: "#29324b"
    readonly property color cMauveBg: "#352e46"
    readonly property color cHover: "#45475a"
    readonly property color cPanel: "#ef181825"
    readonly property color cRim: "#70b4befe"
    readonly property int panelRadius: 24
    readonly property int barHeight: 26
    readonly property int railWidth: 48

    readonly property string fontFamily: "Lilex Nerd Font"
    readonly property string barTextFamily: "Noto Sans"
    readonly property int fontSize: 20

    // number of always-visible (persistent) workspace dots; backed by
    // `workspace "N"` declarations in the niri config so they always exist
    readonly property int nWorkspaces: 5

    // ─── Icon glyphs (exact codepoints from the waybar config) ──────────────

    readonly property string gVolume: String.fromCodePoint(0xf057e)
    readonly property string gBrightness: String.fromCodePoint(0xf00df)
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

    property var windowsById: ({})
    property var focusedId: null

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
            const event = msg[key]
            if (key === "WindowsChanged") {
                const windows = {}
                for (const w of event.windows)
                    windows[w.id] = w
                root.windowsById = windows
                root.focusedId = event.windows.find(w => w.is_focused)?.id ?? null
                return
            }
            if (key === "WindowOpenedOrChanged") {
                const w = event.window
                const updated = Object.assign({}, root.windowsById)
                updated[w.id] = w
                root.windowsById = updated
                if (w.is_focused)
                    root.focusedId = w.id
                return
            }
            if (key === "WindowFocusChanged") {
                root.focusedId = event.id
                return
            }
            if (key === "WindowClosed") {
                const remaining = Object.assign({}, root.windowsById)
                delete remaining[event.id]
                root.windowsById = remaining
                return
            }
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
                        return Object.assign({}, w, {
                            is_active: w.output === activated.output ? w.id === ev.id : w.is_active,
                            is_focused: ev.focused ? w.id === ev.id : w.is_focused
                        })
                    })
                }
                return
            }
            if (key === "WorkspaceActiveWindowChanged") {
                root.wsList = root.wsList.map(w => w.id === event.workspace_id
                    ? Object.assign({}, w, { active_window_id: event.active_window_id }) : w)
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
            else
                root.focusedId = null
        }
    }

    // Backlight level for Control Center.
    property int blPct: -1
    property string blDeviceDir: ""
    property bool blPollStarted: false

    function setBrightness(percent) {
        Quickshell.execDetached(["brightnessctl", "--class=backlight", "set", percent + "%"])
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
        blPoller.exec(["sh", "-c", `
            read -r max < "$1/max_brightness" || exit
            while read -r cur < "$1/brightness"; do
                if [ "$cur" != "$prev" ]; then
                    echo "$cur $max"
                    prev=$cur
                fi
                sleep 0.3
            done
        `, "backlight", blDeviceDir])
    }

    Process {
        id: blPoller
        stdout: SplitParser {
            onRead: data => {
                const parts = String(data).trim().split(/\s+/)
                const cur = parseInt(parts[0])
                const max = parseInt(parts[1])
                if (!isNaN(cur) && max > 0) {
                    root.blPct = Math.round(cur * 100 / max)
                }
            }
        }
    }

    // ─── Voxtype status (replaces the daemon's floating OSD) ─────────────────
    readonly property var voxtypeUnavailable: ({
        text: String.fromCodePoint(0xf036d), alt: "stopped", tooltip: "Voxtype is not running"
    })
    property var voxtypeStatus: voxtypeUnavailable

    Process {
        id: voxtypeStatusProcess
        command: ["voxtype", "status", "--follow", "--format", "json", "--icon-theme", "nerd-font"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    const status = JSON.parse(line)
                    if (typeof status?.alt === "string" && typeof status.text === "string")
                        root.voxtypeStatus = status
                } catch (e) {}
            }
        }
        onExited: {
            root.voxtypeStatus = root.voxtypeUnavailable
            voxtypeRetry.start()
        }
    }

    Timer {
        id: voxtypeRetry
        interval: 2000
        onTriggered: voxtypeStatusProcess.running = true
    }

    // ─── Audio (wireplumber equivalent) ──────────────────────────────────────
    // waybar defaults kept: click toggles mute, scroll ±5%, max 100%
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property int volPct: Math.round((sink?.audio?.volume ?? 1) * 100)
    readonly property string sinkName: sink?.nickname ?? sink?.description ?? sink?.name ?? "audio"

    Timer {
        id: volumeFeedback
        interval: 3000
    }
    Connections {
        target: root.sink?.audio ?? null
        function onVolumeChanged() { volumeFeedback.restart() }
        function onMutedChanged() { volumeFeedback.restart() }
    }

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

    // T3's local run projection: read aggregate counts only, never prompts.
    property var t3Counts: null
    Process {
        id: t3Probe
        command: ["python3", "-c", `
import json, sqlite3
from pathlib import Path
path = Path.home() / '.t3/userdata/statev2.sqlite'
try:
    db = sqlite3.connect(path.as_uri() + '?mode=ro', uri=True, timeout=0.2)
    counts = dict(db.execute('''
        SELECT status, count(*) FROM orchestration_v2_projection_runs
        WHERE status IN ('running', 'queued', 'preparing')
           OR date(completed_at, 'localtime') = date('now', 'localtime')
        GROUP BY status
    '''))
    print(json.dumps(counts))
except sqlite3.Error:
    print('null')
`]
        stdout: StdioCollector {
            onStreamFinished: root.t3Counts = JSON.parse(text.trim() || "null")
        }
    }
    Timer {
        interval: 15000
        running: true
        triggeredOnStart: true
        repeat: true
        onTriggered: t3Probe.running = true
    }

    signal toggleControls(string output, bool launcher)
    readonly property string focusedOutput: wsList.find(w => w.is_focused)?.output ?? Quickshell.screens[0]?.name ?? ""
    IpcHandler {
        target: "controls"
        function toggle(): void {
            root.toggleControls(root.focusedOutput, false)
        }
        function launcher(): void {
            root.toggleControls(root.focusedOutput, true)
        }
    }

    // ─── Notifications (focused niri output, with a startup fallback) ──────
    Notifications {
        barHeight: root.barHeight
        focusedOutput: root.wsList.find(w => w.is_focused)?.output ?? ""
    }

    // ─── Bar (one per screen, like waybar) ──────────────────────────────────
    Variants {
        model: Quickshell.screens
        Bar {}
    }

    component Bar: PanelWindow {
        id: barWin
        color: root.cMantle
        focusable: false
        WlrLayershell.layer: WlrLayer.Overlay
        Scope {
            id: edge
            readonly property bool vertical: tipAnchor?.QsWindow.window === rail
            readonly property var host: vertical ? rail : barWin

            property Item tipAnchor
            property string tipLabel
            function showTip(item, txt) {
                edge.tipAnchor = item
                edge.tipLabel = txt
                tip.visible = txt.length > 0
            }
            function hideTip() {
                tip.visible = false
            }

            PopupWindow {
                id: tip
                color: "transparent"
                implicitWidth: Math.min(420, tipText.implicitWidth + 20)
                implicitHeight: tipText.implicitHeight + 14
                visible: false
                grabFocus: false

                anchor {
                    item: edge.tipAnchor
                    edges: edge.vertical ? Edges.Right : Edges.Bottom
                    gravity: edge.vertical ? Edges.Right : Edges.Bottom
                    adjustment: PopupAdjustment.Flip
                    margins {
                        top: 6
                        bottom: 6
                        left: 6
                        right: 6
                    }
                    window: edge.host
                }

                Rectangle {
                    id: tipBox
                    anchors.fill: parent
                    color: root.cMantle
                    radius: 8
                    border.width: 1
                    border.color: root.cBlue

                    Text {
                        id: tipText
                        anchors.centerIn: parent
                        width: parent.width - 20
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: edge.tipLabel
                        color: root.cText
                        font.family: root.fontFamily
                        font.pixelSize: 13
                    }
                }
            }
        }

        // injected by Variants (ShellScreen)
        property var modelData
        screen: modelData

        anchors { top: true; left: true; right: true }
        implicitHeight: root.barHeight

        // The dashboard draws the desktop rim and its expanding top edge.
        ControlCenter {
            id: controls
            margins.top: barWin.height
            margins.left: root.railWidth
            shell: root
            screen: barWin.screen
            Connections {
                target: root
                function onToggleControls(output, launcher) {
                    if (barWin.screen.name === output || Quickshell.screens.length === 1)
                        controls.toggle(launcher)
                    else
                        controls.opened = false
                }
            }
        }

        PanelWindow {
            id: rail
            color: root.cMantle
            focusable: false
            WlrLayershell.layer: WlrLayer.Overlay
            screen: barWin.screen
            anchors { top: true; bottom: true; left: true }
            implicitWidth: root.railWidth
            WlrLayershell.namespace: "window-rail"

            ColumnLayout {
                anchors.fill: parent
                anchors.bottomMargin: 6
                spacing: 3

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ListView {
                        width: parent.width
                        height: Math.min(parent.height, Math.max(0, count * (root.railWidth - 4 + spacing) - spacing))
                        // Center on the rail, shifting up only to clear the bottom controls.
                        y: Math.min(parent.height - height, (rail.height - height) / 2)
                        clip: true
                        spacing: 2
                        model: {
                            const workspace = root.wsList.find(w => w.output === barWin.screen.name && w.is_active)
                            return workspace ? Object.values(root.windowsById).filter(w =>
                                w.workspace_id === workspace.id) : []
                        }
                        delegate: Rectangle {
                            id: task
                            required property var modelData
                            readonly property bool focused: modelData.id === root.focusedId
                            readonly property var app: modelData.app_id
                                ? DesktopEntries.heuristicLookup(modelData.app_id) : null
                            width: root.railWidth - 4
                            x: 2
                            height: width
                            radius: 11
                            color: focused ? root.cMauveBg : taskHover.hovered ? root.cSurface0 : "transparent"
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: 15
                                radius: 2
                                visible: task.focused || task.modelData.is_urgent
                                color: task.modelData.is_urgent ? root.cRed : root.cLavender
                            }
                            Image {
                                id: taskIcon
                                anchors.centerIn: parent
                                width: 28
                                height: 28
                                sourceSize.width: width
                                sourceSize.height: height
                                fillMode: Image.PreserveAspectFit
                                source: task.app?.icon ? Quickshell.iconPath(task.app.icon) : ""
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: taskIcon.status !== Image.Ready
                                text: (task.modelData.app_id || task.modelData.title || "?").split(".").pop().charAt(0).toUpperCase()
                                font.family: root.fontFamily
                                color: root.cLavender
                            }
                            HoverHandler {
                                id: taskHover
                                onHoveredChanged: hovered ? edge.showTip(task, task.modelData.title || task.modelData.app_id || "") : edge.hideTip()
                            }
                            TapHandler {
                                onTapped: {
                                    edge.hideTip()
                                    Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(task.modelData.id)])
                                }
                            }
                        }
                    }
                }
                // Keep the system tray at the foot of the rail, separate from tasks.
                Flickable {
                    visible: trayColumn.implicitHeight > 0
                    Layout.fillWidth: true
                    implicitHeight: Math.min(trayColumn.implicitHeight + 12, rail.height * 0.25)
                    contentHeight: trayColumn.implicitHeight + 12
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: trayColumn
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 6
                        spacing: 14

                        Repeater {
                            model: SystemTray.items
                            Image {
                                id: trayIcon
                                property var trayItem: modelData
                                source: trayItem?.icon ?? ""
                                width: 24
                                height: 24
                                sourceSize.width: width
                                sourceSize.height: height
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
                                    onHoveredChanged: hovered ? edge.showTip(trayIcon, root.trayTip(trayItem)) : edge.hideTip()
                                }

                                QsMenuAnchor {
                                    id: trayMenu
                                    menu: trayItem?.hasMenu ? trayItem.menu : null
                                    anchor {
                                        window: rail
                                        item: trayIcon
                                        edges: Edges.Right
                                        gravity: Edges.Right
                                        adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
                                    }
                                }
                            }
                        }
                    }
                }

                // ── bluetooth ──
                Pill {
                    id: btPill
                    implicitHeight: 30
                    visible: root.btInfo.connected.length > 0
                    Text {
                        id: btText
                        anchors.centerIn: parent
                        text: root.btGlyph
                        color: root.btColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize
                    }
                    HoverHandler {
                        onHoveredChanged: hovered ? edge.showTip(btPill, root.btTip()) : edge.hideTip()
                    }
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 0
            anchors.rightMargin: 8
            spacing: 4

            Item {
                implicitWidth: root.railWidth
                Layout.fillHeight: true
                Layout.rightMargin: 8
                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 2
                    text: ""
                    color: root.cLavender
                    font.family: root.fontFamily
                    font.pixelSize: 22
                }
                TapHandler { onTapped: controls.toggle() }
            }
            Pill {
                id: workspaces
                implicitWidth: wsRow.implicitWidth + 12
                color: root.cSurface0
                Row {
                    id: wsRow
                    anchors.centerIn: parent
                    Repeater {
                        model: root.nWorkspaces
                        WsButton {}
                    }
                }
            }

            Item {
                // Keep the clock centered while space permits.
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: Math.max(0, (parent.width - clockPill.implicitWidth) / 2
                    - workspaces.x - workspaces.width - 2 * parent.spacing)
                Layout.maximumWidth: Layout.preferredWidth
            }

            Pill {
                id: clockPill
                implicitWidth: 84
                color: "transparent"
                SystemClock { id: clock; precision: SystemClock.Minutes }
                Text {
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    text: Qt.formatTime(clock.date, "HH:mm")
                    color: root.cLavender
                    font.family: root.barTextFamily
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                }
                TapHandler { onTapped: { edge.hideTip(); controls.toggle() } }
                HoverHandler {
                    id: clockHover
                    onHoveredChanged: hovered ? edge.showTip(clockPill, Qt.formatDate(clock.date, "dddd, d MMMM yyyy")) : edge.hideTip()
                }
            }

            Item { Layout.fillWidth: true; Layout.preferredWidth: 0 }

            Pill {
                id: t3Pill
                readonly property var counts: root.t3Counts ?? ({})
                readonly property int active: (counts.running ?? 0) + (counts.preparing ?? 0)
                readonly property string info: `T3 · All local projects\nToday: ${counts.completed ?? 0} completed · ${counts.failed ?? 0} failed\nNow: ${active} active · ${counts.queued ?? 0} queued`
                visible: root.t3Counts !== null
                implicitWidth: t3Text.implicitWidth + 16
                onInfoChanged: if (edge.tipAnchor === t3Pill) edge.tipLabel = info
                Text {
                    id: t3Text
                    anchors.centerIn: parent
                    text: `T3  ✓ ${t3Pill.counts.completed ?? 0}` + (t3Pill.active ? `  ● ${t3Pill.active}` : "")
                    color: t3Pill.active ? root.cLavender : root.cSubtext0
                    font.family: root.fontFamily
                    font.pixelSize: 13
                }
                HoverHandler {
                    onHoveredChanged: hovered ? edge.showTip(t3Pill, t3Pill.info) : edge.hideTip()
                }
            }

            // ── Voxtype ──
            Pill {
                id: voxtypePill
                readonly property string stateName: root.voxtypeStatus.alt
                readonly property bool recording: stateName === "recording" || stateName === "streaming"
                visible: recording

                Text {
                    id: voxtypeText
                    anchors.centerIn: parent
                    text: "●"
                    textFormat: Text.PlainText
                    color: root.cGreen
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                HoverHandler {
                    onActiveChanged: active ? edge.showTip(voxtypePill, root.voxtypeStatus.tooltip) : edge.hideTip()
                }

                TapHandler {
                    onTapped: Quickshell.execDetached(["voxtype", "record", "toggle", "--profile", "code"])
                }
            }

            // ── volume / wireplumber ──
            Pill {
                id: volPill
                visible: !!root.sink?.audio
                readonly property string info: root.sinkName + (root.sink?.audio?.muted ? " · Muted" : " · " + root.volPct + "%")
                onInfoChanged: if (edge.tipAnchor === volPill) edge.tipLabel = info
                Text {
                    id: volText
                    anchors.centerIn: parent
                    text: volumeFeedback.running ? root.volPct + "%"
                        : root.sink?.audio?.muted ? String.fromCodePoint(0xf075f) : root.gVolume
                    color: root.sink?.audio?.muted ? root.cPeach : root.cSubtext0
                    font.family: root.fontFamily
                    font.pixelSize: volumeFeedback.running ? 12 : root.fontSize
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
                    onHoveredChanged: hovered ? edge.showTip(volPill, volPill.info) : edge.hideTip()
                }
            }

            // ── network ──
            Pill {
                id: netPill
                Text {
                    id: netText
                    anchors.centerIn: parent
                    text: root.netGlyph
                    color: root.netColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }
                HoverHandler {
                    onHoveredChanged: hovered ? edge.showTip(netPill, root.netTip) : edge.hideTip()
                }
            }

            // ── battery ──
            Pill {
                id: batPill
                visible: !!root.batDevice?.isPresent && root.batPct < 100
                Text {
                    id: batText
                    anchors.centerIn: parent
                    text: root.batIcon()
                    color: root.batColor()
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                HoverHandler {
                    onActiveChanged: {
                        if (!active) {
                            edge.hideTip()
                            return
                        }
                        const b = root.batDevice
                        if (!b) {
                            edge.hideTip()
                            return
                        }
                        let t = root.batPct + "%"
                        if (b.state === UPowerDeviceState.Charging)
                            t += ` · ${root.fmtTime(b.timeToFull)} to full`
                        else if (b.state === UPowerDeviceState.Discharging)
                            t += ` · ${root.fmtTime(b.timeToEmpty)} left`
                        else if (b.state === UPowerDeviceState.FullyCharged)
                            t += " · charged"
                        edge.showTip(batPill, t)
                    }
                }
            }


        }
    }

    // ─── Shared module building blocks ───────────────────────────────────────

    component Pill: Rectangle {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 36
        implicitHeight: 24
        radius: height / 2
        color: pillHover.hovered ? root.cSurface0 : "transparent"
        HoverHandler { id: pillHover }
        Behavior on color { ColorAnimation { duration: 140 } }
    }


    component WsButton: Rectangle {
        readonly property int wsIdx: (index ?? 0) + 1
        readonly property var ws: root.wsList.find(w => w.idx === wsIdx)
        readonly property bool active: ws?.is_focused ?? false
        readonly property bool urgent: ws?.is_urgent ?? false
        readonly property bool occupied: ws?.active_window_id != null

        width: 30
        height: 24
        color: "transparent"

        Rectangle {
            anchors.centerIn: parent
            width: parent.active ? 24 : hover.containsMouse ? 14 : height
            height: parent.occupied || parent.active || parent.urgent ? 9 : 6
            radius: height / 2
            color: parent.urgent ? root.cRed : parent.active ? root.cLavender
                : hover.containsMouse ? root.cText : parent.occupied ? root.cBlue : root.cOverlay0
            Behavior on width { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 130 } }
        }


        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.wsSwitch(parent.wsIdx)
        }
    }

    Component.onCompleted: {
        niriProbe.exec(["sh", "-c", root.niriSocketCmd])
        blProbe.exec(["sh", "-c", "for d in /sys/class/backlight/*; do [ -d \"$d\" ] && echo \"$d\" && break; done"])
    }
}