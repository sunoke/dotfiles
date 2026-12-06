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

Scope {
    id: root

    // Focused niri output name, supplied by shell.qml. Empty during startup.
    property string focusedOutput: ""

    readonly property int notificationWidth: 380
    readonly property int maxVisible: 4
    readonly property int popupTimeoutMs: 5000

    // Cyberpunk neon palette shared conceptually with shell.qml.
    readonly property color cCyan: "#00f0ff"
    readonly property color cMagenta: "#ff2bd6"
    readonly property color cRed: "#ff3b81"
    readonly property color cText: "#e6f7ff"
    readonly property color cSubtext: "#9aaed0"
    readonly property color cOverlay: "#62779b"
    readonly property color cSurface: "#f210182a"
    readonly property color cCanvas: "#f2080b14"
    readonly property color cCriticalSurface: "#f2351328"
    readonly property color cMagentaBg: "#2b1030"
    readonly property color cHover: "#14364a"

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

            // Keep popups below the bar plus the old 18px outer margin.
            margins {
                top: 56
                right: 18
            }

            // Leave room around the cards for their translucent neon rims.
            implicitWidth: root.notificationWidth + 8
            implicitHeight: popupColumn.implicitHeight + 8
            color: "transparent"
            focusable: false
            exclusionMode: ExclusionMode.Ignore

            Column {
                id: popupColumn
                width: root.notificationWidth
                anchors {
                    top: parent.top
                    topMargin: 4
                    horizontalCenter: parent.horizontalCenter
                }
                spacing: 12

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
        color: urgency === NotificationUrgency.Critical ? root.cCriticalSurface : (urgency === NotificationUrgency.Low ? root.cCanvas : root.cSurface)
        border.width: 1
        border.color: urgency === NotificationUrgency.Critical ? root.cRed : (urgency === NotificationUrgency.Low ? root.cOverlay : root.cCyan)

        // A soft, unblurred neon rim that stays cheap to render on Wayland.
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: card.radius + 3
            color: "transparent"
            border.width: 2
            border.color: card.urgency === NotificationUrgency.Critical ? "#40ff3b81" : "#4000f0ff"
            z: -1
        }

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
                    color: root.cMagenta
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
                        linkColor: root.cCyan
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
                        color: actionMouse.containsMouse ? root.cHover : root.cMagentaBg
                        border.width: 1
                        border.color: root.cMagenta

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
