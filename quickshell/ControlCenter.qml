import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

PanelWindow {
    id: panel
    required property var shell
    readonly property var s: shell
    property bool opened: false
    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    // The frame stays mapped, but only the open dashboard takes input.
    Region { id: emptyInput }
    mask: opened ? null : emptyInput
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "control-center"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property bool launching: false
    function toggle(launcher = false) {
        if (opened && launching === launcher) {
            opened = false
            return
        }
        launching = launcher
        opened = true
        if (launcher) {
            query.clear()
            results.currentIndex = results.count ? 0 : -1
            results.positionViewAtBeginning()
            query.forceActiveFocus()
        } else {
            backdrop.forceActiveFocus()
            stats.running = true
        }
    }

    onOpenedChanged: if (!opened) pi.cancel()
    onLaunchingChanged: if (!launching) pi.cancel()

    Process {
        id: pi
        property string question: ""
        property string answer: ""
        command: ["timeout", "120", "pi", "--print", "--no-session", "--no-tools",
            "--no-extensions", "--no-skills", "--no-context-files", "--no-prompt-templates",
            "--append-system-prompt", "Answer briefly in plain text for a small desktop launcher."]
        stdout: StdioCollector { id: reply }
        stderr: StdioCollector { id: diagnostics }

        function ask(text) {
            if (running || !text.trim() || !panel.opened) return
            question = text.trim()
            answer = ""
            answerView.contentY = 0
            stdinEnabled = true
            running = true
        }
        function cancel() {
            question = ""
            answer = ""
            if (running) running = false
        }
        // Send literal text, not CLI options, file arguments or shell syntax.
        onStarted: {
            write(question + "\n")
            stdinEnabled = false
        }
        onExited: code => {
            if (!question) return
            if (code === 124) answer = "Pi timed out. Press Enter to retry."
            else if (code !== 0) answer = diagnostics.text.trim() || "Pi failed. Check your Pi login and try again."
            else answer = reply.text.trim() || "Pi returned no answer. Press Enter to retry."
        }
    }

    // Only sample the extra sensors while the panel is open.
    Timer {
        running: panel.opened && !panel.launching
        interval: 4000
        repeat: true
        onTriggered: stats.running = true
    }
    Process {
        id: stats
        property string memory: "—"
        property string temperature: "—"
        command: ["sh", "-c", `
            awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {printf "%.1f / %.0f GiB\\n", (t-$2)/1048576, t/1048576}' /proc/meminfo
            for dir in /sys/class/hwmon/hwmon*; do
                read -r name < "$dir/name" || continue
                case "$name" in k10temp|coretemp) cat "$dir/temp1_input" && exit ;; esac
            done
            cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n")
                stats.memory = lines[0] || "—"
                stats.temperature = lines[1] ? Math.round(Number(lines[1]) / 1000) + " °C" : "—"
            }
        }
    }

    component Label: Text {
        font.family: panel.s.fontFamily
        font.pixelSize: 14
        color: panel.s.cText
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component Detail: RowLayout {
        required property string title
        required property string value
        Layout.fillWidth: true
        spacing: 14
        Label { text: parent.title; color: panel.s.cSubtext0 }
        Label { text: parent.value; Layout.fillWidth: true; horizontalAlignment: Text.AlignRight }
    }
    component Level: Rectangle {
        id: level
        required property string title
        required property int percent
        required property color accent
        signal setLevel(int value)
        readonly property int shown: drag.pressed ? Math.round(Math.max(0, Math.min(1, drag.mouseX / width)) * 100) : percent
        Layout.fillWidth: true
        implicitHeight: 44
        radius: 12
        color: panel.s.cSurface0
        Rectangle {
            radius: parent.radius
            height: parent.height
            width: parent.width * Math.min(100, level.shown) / 100
            color: level.accent
            opacity: drag.pressed ? 0.45 : 0.26
        }
        RowLayout {
            anchors.fill: parent
            anchors.margins: 12
            Label { text: level.title; Layout.fillWidth: true }
            Label { text: level.shown + "%"; font.bold: true }
        }
        MouseArea {
            id: drag
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onReleased: event => level.setLevel(Math.round(Math.max(0, Math.min(1, event.x / width)) * 100))
            onWheel: event => level.setLevel(Math.max(0, Math.min(100, level.percent + (event.angleDelta.y > 0 ? 5 : -5))))
        }
    }

    // Cut the desktop out of the mantle. The two reverse curves at the
    // drawer's shoulders shrink with it, leaving a straight edge when shut.
    Shape {
        id: frame
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        readonly property real inset: 5
        readonly property real reach: card.height * panel.reveal
        readonly property real corner: Math.min(panel.s.panelRadius, width / 4, height / 4)
        readonly property real shoulder: Math.max(0, Math.min(corner, reach / 2,
            card.x - inset - corner, card.width / 2))

        ShapePath {
            fillRule: ShapePath.OddEvenFill
            fillColor: panel.s.cMantle
            strokeColor: panel.s.cRim
            strokeWidth: 1
            PathSvg {
                path: {
                    const w = frame.width, h = frame.height
                    const a = frame.inset, b = w - a, c = h - a
                    const r = frame.corner, s = frame.shoulder
                    const x = card.x, z = x + card.width, y = a + frame.reach
                    // Keep the outside stroke beyond the surface bounds.
                    return `M -2 -2 H ${w+2} V ${h+2} H -2 Z
                        M ${a+r} ${a}
                        H ${x-s} Q ${x} ${a} ${x} ${a+s}
                        V ${y-s} Q ${x} ${y} ${x+s} ${y}
                        H ${z-s} Q ${z} ${y} ${z} ${y-s}
                        V ${a+s} Q ${z} ${a} ${z+s} ${a}
                        H ${b-r} Q ${b} ${a} ${b} ${a+r}
                        V ${c-r} Q ${b} ${c} ${b-r} ${c}
                        H ${a+r} Q ${a} ${c} ${a} ${c-r}
                        V ${a+r} Q ${a} ${a} ${a+r} ${a} Z`
                }
            }
        }
    }

    MouseArea {
        id: backdrop
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: panel.opened = false
        onClicked: panel.opened = false
    }
    Item {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        y: frame.inset + frame.reach - height
        visible: panel.opened || panel.reveal > 0
        opacity: panel.reveal
        readonly property bool wide: parent.width >= 730
        width: Math.min(panel.launching ? 440 : wide ? 660 : 354, parent.width - 64)
        height: panel.launching ? Math.min(496, parent.height - 110)
            : Math.max(content.implicitHeight, wide ? calendar.implicitHeight : 0) + 52
        MouseArea { anchors.fill: parent }
        ColumnLayout {
            visible: panel.launching
            anchors.fill: parent
            anchors.margins: 22
            anchors.topMargin: 24
            spacing: 12

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 46
                radius: 16
                color: panel.s.cSurface0
                Label {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: ""
                    color: panel.s.cLavender
                    font.pixelSize: 18
                }
                TextInput {
                    id: query
                    anchors.fill: parent
                    anchors.leftMargin: 56
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    color: panel.s.cText
                    selectionColor: panel.s.cMauveBg
                    font.family: panel.s.fontFamily
                    font.pixelSize: 16
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !query.text.length
                        text: "Search apps or ask Pi a question…"
                        color: panel.s.cSubtext0
                    }
                    Keys.onEscapePressed: panel.opened = false
                    onTextChanged: pi.cancel()
                    Keys.onDownPressed: pi.question ? answerView.scroll(40) : results.incrementCurrentIndex()
                    Keys.onUpPressed: pi.question ? answerView.scroll(-40) : results.decrementCurrentIndex()
                    onAccepted: {
                        if (results.count) results.launch(results.currentIndex)
                        else pi.ask(text)
                    }
                }
            }
            Flickable {
                id: answerView
                visible: !!pi.question
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: answerText.implicitHeight + 44
                boundsBehavior: Flickable.StopAtBounds
                function scroll(delta) {
                    contentY = Math.max(0, Math.min(contentHeight - height, contentY + delta))
                }
                Label {
                    x: 10
                    text: pi.running ? "Asking Pi…" : "Pi"
                    color: panel.s.cLavender
                    font.bold: true
                }
                TextEdit {
                    id: answerText
                    x: 10
                    y: 30
                    width: parent.width - 20
                    text: pi.answer
                    textFormat: TextEdit.PlainText
                    readOnly: true
                    selectByMouse: true
                    activeFocusOnPress: false
                    wrapMode: TextEdit.Wrap
                    font.family: panel.s.fontFamily
                    font.pixelSize: 14
                    color: panel.s.cText
                    selectionColor: panel.s.cMauveBg
                }
            }
            ListView {
                id: results
                visible: !pi.question
                Layout.fillHeight: true
                Layout.fillWidth: true
                clip: true
                spacing: 4
                keyNavigationWraps: true
                highlightMoveDuration: 100
                readonly property string term: query.text.trim().toLowerCase()
                model: {
                    if (!panel.launching) return []
                    const entries = DesktopEntries.applications.values.filter(app => !app.noDisplay)
                    const words = term.split(/\s+/)
                    return entries.filter(app => {
                        const haystack = [app.name, app.genericName, app.id, ...app.keywords].join(" ").toLowerCase()
                        return words.every(word => haystack.includes(word))
                    }).sort((a, b) => Number(b.name.toLowerCase().startsWith(term))
                        - Number(a.name.toLowerCase().startsWith(term)) || a.name.localeCompare(b.name))
                }
                onModelChanged: {
                    currentIndex = model.length ? 0 : -1
                    positionViewAtBeginning()
                }
                function launch(index) {
                    const app = model[index]
                    if (!app || !panel.opened) return
                    panel.opened = false
                    app.execute()
                }
                Label {
                    anchors.centerIn: parent
                    visible: results.count === 0
                    text: results.term ? "No matching applications · Enter to ask Pi" : "No matching applications"
                    width: parent.width - 12
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: panel.s.cSubtext0
                }
                delegate: Rectangle {
                    id: entry
                    required property var modelData
                    required property int index
                    width: results.width
                    height: 46
                    radius: 14
                    color: ListView.isCurrentItem ? panel.s.cMauveBg : hover.hovered ? panel.s.cSurface0 : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Image {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        id: appIcon
                        width: 26
                        height: 26
                        fillMode: Image.PreserveAspectFit
                        sourceSize.width: width
                        sourceSize.height: height
                        source: Quickshell.iconPath(entry.modelData.icon, "application-x-executable")
                        asynchronous: true
                    }
                    Label {
                        anchors.left: appIcon.right
                        anchors.leftMargin: 18
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        text: entry.modelData.name
                        color: entry.ListView.isCurrentItem ? panel.s.cLavender : panel.s.cText
                    }
                    HoverHandler { id: hover }
                    TapHandler { onTapped: results.launch(entry.index) }
                }
            }
        }
        Column {
            id: calendar
            visible: !panel.launching && card.wide
            x: 22
            y: 26
            spacing: 10
            readonly property date first: new Date(clock.date.getFullYear(), clock.date.getMonth(), 1)
            readonly property int offset: (first.getDay() + 6) % 7
            Label {
                text: Qt.formatDate(clock.date, "MMMM yyyy")
                font.pixelSize: 22
                font.bold: true
                color: panel.s.cMauve
            }
            Grid {
                columns: 7
                spacing: 4
                Repeater {
                    model: 49
                    Rectangle {
                        required property int index
                        readonly property int day: index - 6 - calendar.offset
                        readonly property bool today: day === clock.date.getDate()
                        readonly property bool inMonth: day > 0 && day <= new Date(clock.date.getFullYear(), clock.date.getMonth() + 1, 0).getDate()
                        width: 36
                        height: 32
                        radius: 12
                        color: today ? panel.s.cLavender : "transparent"
                        Label {
                            anchors.centerIn: parent
                            text: parent.index < 7 ? ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"][parent.index]
                                : parent.inMonth ? String(parent.day) : ""
                            color: parent.today ? panel.s.cCrust : parent.index < 7 ? panel.s.cBlue : panel.s.cText
                            font.bold: parent.today
                        }
                    }
                }
            }
        }
        ColumnLayout {
            id: content
            visible: !panel.launching
            anchors.fill: parent
            anchors.margins: 18
            anchors.topMargin: 26
            anchors.bottomMargin: 26
            anchors.leftMargin: card.wide ? 324 : 18
            spacing: 12
            SystemClock { id: clock; precision: SystemClock.Minutes }
            Item {
                Layout.fillWidth: true
                implicitHeight: 32
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Qt.formatDate(clock.date, "dddd, d MMMM yyyy")
                    font.bold: true
                    color: panel.s.cLavender
                }
                Label { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: "×"; font.pixelSize: 22 }
                MouseArea {
                    anchors.fill: parent
                    property real startY
                    onPressed: event => startY = event.y
                    onReleased: event => { if (event.y < startY - 24 || event.x > width - 32) panel.opened = false }
                }
            }
            Detail { title: panel.s.netEth ? "Ethernet" : "Wi-Fi"; value: panel.s.netTip }
            Detail {
                title: "Bluetooth"
                value: !panel.s.btInfo.enabled ? "Off" : panel.s.btInfo.connected.map(d => d.name).join(", ") || "Not connected"
            }
            Level {
                visible: panel.s.blPollStarted
                title: panel.s.gBrightness + "  Brightness"
                percent: panel.s.blPct
                accent: panel.s.cYellow
                onSetLevel: value => panel.s.setBrightness(Math.max(1, value))
            }
            Level {
                visible: !!panel.s.sink?.audio
                title: panel.s.gVolume + (panel.s.sink?.audio?.muted ? "  Volume · muted" : "  Volume")
                percent: panel.s.volPct
                accent: panel.s.cBlue
                onSetLevel: value => { if (panel.s.sink?.audio) panel.s.sink.audio.volume = value / 100 }
            }
            Detail { title: "Memory"; value: stats.memory }
            Detail { title: "Temperature"; value: stats.temperature }
            Detail {
                visible: !!panel.s.batDevice?.isPresent
                title: "Battery"
                value: panel.s.batPct + "%" + (panel.s.batDevice?.state === UPowerDeviceState.Charging ? " · Charging" : "")
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 40
                radius: 12
                color: mic.containsMouse ? panel.s.cHover : panel.s.cMauveBg
                Label {
                    anchors.centerIn: parent
                    text: panel.s.voxtypeStatus.text + "  Voxtype · " + panel.s.voxtypeStatus.alt
                    color: panel.s.cMauve
                }
                MouseArea {
                    id: mic
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached(["voxtype", "record", "toggle", "--profile", "code"])
                }
            }
        }
    }
}
