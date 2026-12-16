// Notification daemon and popups, replacing mako.
//
// The NotificationServer owns org.freedesktop.Notifications. Notifications are
// tracked until they expire or are dismissed, survive Quickshell reloads, and
// appear on niri's focused output (or the first output until niri reports one).

import Quickshell
import Quickshell.Services.Notifications
import QtQml.Models
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell.Wayland

Scope {
    id: root

    // Focused niri output name, supplied by shell.qml. Empty during startup.
    required property int barHeight
    property string focusedOutput: ""

    readonly property int notificationWidth: 380
    readonly property int maxVisible: 4
    readonly property int popupTimeoutMs: 5000

    // Everforest Dark Medium palette shared conceptually with shell.qml.
    readonly property color cBlue: "#7fbbb3"
    readonly property color cPurple: "#d699b6"
    readonly property color cRed: "#e67e80"
    readonly property color cText: "#d3c6aa"
    readonly property color cSubtext: "#9da9a0"
    readonly property color cMantle: "#2d353b"
    readonly property color cRim: "#70a7c080"
    readonly property color cSurface: "#3d484d"
    readonly property color cCriticalSurface: "#514045"
    readonly property color cAccentBg: "#425047"
    readonly property color cHover: "#475258"

    function showsOn(screen) {
        if (focusedOutput !== "")
            return screen.name === focusedOutput

        const screens = Quickshell.screens
        return screens.length > 0 && screen === screens[0]
    }

    function invokeDefaultAction(notification) {
        if (!notification)
            return

        const actions = notification.actions ?? []
        for (const action of actions) {
            if (action.identifier === "default") {
                // invoke() also dismisses non-resident notifications.
                action.invoke()
                return
            }
        }

        // Match mako: activating a notification without a default action
        // dismisses it rather than leaving an inert popup behind.
        notification.dismiss()
    }

    NotificationServer {
        id: server

        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        actionsSupported: true
        imageSupported: true
        persistenceSupported: false

        onNotification: notification => {
            // Untracked notifications are discarded by the server immediately.
            notification.tracked = true
        }
    }

    // Expire each popup once, regardless of sender timeout, hover, or monitor.
    Instantiator {
        model: server.trackedNotifications

        delegate: Timer {
            required property var modelData

            interval: root.popupTimeoutMs
            running: true
            onTriggered: modelData.expire()
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: popupWindow

            // Injected by Variants (ShellScreen).
            property var modelData

            screen: modelData
            visible: root.showsOn(modelData) && server.trackedNotifications.values.length > 0

            anchors {
                top: true
                right: true
            }

            // Continue the desktop outline into a single top-right drawer.
            margins { top: root.barHeight; right: 36 }
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "notification-drawer"
            exclusionMode: ExclusionMode.Ignore
            implicitWidth: root.notificationWidth + 76
            implicitHeight: popupColumn.implicitHeight + 34
            color: "transparent"
            focusable: false
            property real reveal: visible ? 1 : 0
            Behavior on reveal { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: root.cMantle
                    strokeColor: root.cRim
                    strokeWidth: 1
                    PathSvg {
                        path: {
                            const w = popupWindow.width
                            const y = 5 + (popupWindow.height - 6) * popupWindow.reveal
                            const r = Math.min(24, (y - 5) / 2)
                            return `M -1 -2 V 5 H ${24-r} Q 24 5 24 ${5+r}
                                V ${y-r} Q 24 ${y} ${24+r} ${y}
                                H ${w-24-r} Q ${w-24} ${y} ${w-24} ${y-r}
                                V ${5+r} Q ${w-24} 5 ${w-24+r} 5 H ${w+1} V -2 Z`
                        }
                    }
                }
            }

            Column {
                id: popupColumn
                width: root.notificationWidth
                anchors.horizontalCenter: parent.horizontalCenter
                y: 18 - (popupWindow.height - 6) * (1 - popupWindow.reveal)
                opacity: popupWindow.reveal
                spacing: 8

                Repeater {
                    model: server.trackedNotifications

                    delegate: NotificationCard {
                        required property var modelData
                        required property int index

                        notification: modelData
                        visible: index < root.maxVisible
                        width: root.notificationWidth
                    }
                }
            }
        }
    }

    component NotificationCard: Rectangle {
        id: card

        property var notification
        readonly property int urgency: notification?.urgency ?? NotificationUrgency.Normal
        readonly property bool hasVisibleActions: {
            const actions = notification?.actions ?? []
            for (const action of actions)
                if (action.identifier !== "default")
                    return true
            return false
        }

        implicitHeight: content.implicitHeight + 28
        radius: 16
        color: urgency === NotificationUrgency.Critical ? root.cCriticalSurface
            : cardMouse.containsMouse ? root.cSurface : root.cAccentBg
        Behavior on color { ColorAnimation { duration: 120 } }

        // This is declared before the content so action and close buttons take
        // precedence over clicks on the card itself.
        MouseArea {
            id: cardMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onClicked: mouse => {
                if (mouse.button === Qt.RightButton)
                    card.notification?.dismiss()
                else
                    root.invokeDefaultAction(card.notification)
            }
        }

        ColumnLayout {
            id: content
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                margins: 14
            }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: card.notification?.appName || "Notification"
                    color: card.urgency === NotificationUrgency.Critical ? root.cRed : root.cPurple
                    font.bold: true
                    font.family: "Lilex Nerd Font"
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }

                Text {
                    text: "×"
                    color: closeMouse.containsMouse ? root.cRed : root.cSubtext
                    font.family: "Lilex Nerd Font"
                    font.pixelSize: 20

                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.notification?.dismiss()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Image {
                    readonly property string iconSource: card.notification?.image || card.notification?.appIcon || ""

                    visible: iconSource !== ""
                    source: iconSource
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: 48
                    sourceSize.height: 48
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    Layout.alignment: Qt.AlignTop
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Text {
                        Layout.fillWidth: true
                        text: card.notification?.summary ?? ""
                        color: root.cText
                        font.family: "Lilex Nerd Font"
                        font.pixelSize: 16
                        font.bold: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: card.notification?.body ?? ""
                        color: root.cText
                        linkColor: root.cBlue
                        font.family: "Lilex Nerd Font"
                        font.pixelSize: 14
                        textFormat: Text.StyledText
                        wrapMode: Text.Wrap
                        maximumLineCount: 8
                        elide: Text.ElideRight
                        onLinkActivated: link => Qt.openUrlExternally(link)
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                visible: card.hasVisibleActions
                spacing: 8

                Repeater {
                    model: card.notification?.actions ?? []

                    delegate: Rectangle {
                        required property var modelData

                        // The whole card invokes the default action; only show
                        // additional actions as separate buttons.
                        visible: modelData.identifier !== "default"
                        width: Math.min(actionLabel.implicitWidth + 20, 240)
                        height: 32
                        radius: 8
                        color: actionMouse.containsMouse ? root.cHover : root.cAccentBg
                        border.width: 0

                        Text {
                            id: actionLabel
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, 220)
                            text: modelData.text
                            color: root.cText
                            font.family: "Lilex Nerd Font"
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            id: actionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modelData.invoke()
                        }
                    }
                }
            }
        }
    }
}
