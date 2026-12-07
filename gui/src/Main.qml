import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Window

ApplicationWindow {
    id: win
    width: 860
    height: Math.max(420, Math.round(Screen.desktopAvailableHeight / 2))
    minimumWidth: 700
    minimumHeight: 420
    visible: true
    title: qsTr("Omarchy Add-ons")
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color muted: theme.colors.muted || theme.foreground
    readonly property color panel: theme.light ? Qt.darker(theme.background, 1.04) : Qt.lighter(theme.background, 1.22)

    property bool showLog: false
    property string passwordError: ""

    function askRemove(key, label) {
        removeDialog.pendingKeys = [key]
        removeDialog.pendingLabel = label
        removeDialog.open()
    }

    function askRemoveSelected() {
        removeDialog.pendingKeys = []
        removeDialog.pendingLabel = ""
        removeDialog.open()
    }

    Shortcut { sequence: "?"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Q"; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+R"; onActivated: backend.refresh() }

    Connections {
        target: backend
        function onPasswordRejected() {
            win.passwordError = qsTr("Wrong sudo password")
            passwordField.forceActiveFocus()
        }
        function onPasswordSavedChanged() {
            if (backend.passwordSaved) {
                win.passwordError = ""
                passwordField.text = ""
            }
        }
        // The list is rebuilt when installed state or updates arrive; keep the
        // reader where they were instead of jumping to the first section.
        function onRowsChanged() {
            const y = list.contentY
            Qt.callLater(function() {
                const limit = Math.max(0, list.contentHeight - list.height)
                list.contentY = Math.min(y, limit)
            })
        }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Заголовок: название, версия, обновление списка и установленного.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 58
                color: "transparent"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    Label {
                        text: qsTr("Omarchy Add-ons")
                        font.pixelSize: 20
                        font.bold: true
                    }
                    Label {
                        text: "v" + backend.version
                        color: win.muted
                        font.pixelSize: 12
                    }
                    Item { Layout.fillWidth: true }
                    Label {
                        visible: backend.busy
                        text: qsTr("Working…")
                        color: theme.accent
                    }
                    Button {
                        text: qsTr("Update installed")
                        enabled: !backend.busy && backend.passwordSaved
                        Material.roundedScale: theme.radius
                        onClicked: backend.updateAll()
                    }
                    Button {
                        objectName: "refreshButton"
                        text: qsTr("Refresh")
                        flat: true
                        enabled: !backend.busy
                        Material.roundedScale: theme.radius
                        onClicked: {
                            backend.refresh()
                            backend.checkUpdates(true)
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: theme.colors.selection
            }

            // Пароль sudo: один раз на окно, с явным «сохранён» и «Изменить».
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                color: win.panel

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    Label {
                        text: "sudo"
                        font.bold: true
                        color: theme.accent
                    }

                    TextField {
                        id: passwordField
                        objectName: "passwordField"
                        visible: !backend.passwordSaved
                        Layout.preferredWidth: 260
                        echoMode: TextInput.Password
                        placeholderText: qsTr("Sudo password")
                        enabled: !backend.busy
                        Material.roundedScale: theme.radius
                        onAccepted: {
                            if (text !== "")
                                backend.savePassword(text)
                        }
                    }
                    Button {
                        id: savePasswordButton
                        objectName: "savePasswordButton"
                        visible: !backend.passwordSaved
                        text: qsTr("Save")
                        enabled: passwordField.text !== "" && !backend.busy
                        Material.roundedScale: theme.radius
                        onClicked: backend.savePassword(passwordField.text)
                    }

                    Label {
                        visible: backend.passwordSaved
                        text: "✓ " + qsTr("sudo password saved")
                        color: theme.colors.green || theme.accent
                    }
                    Button {
                        visible: backend.passwordSaved
                        text: qsTr("Change")
                        flat: true
                        Material.roundedScale: theme.radius
                        onClicked: {
                            backend.clearPassword()
                            passwordField.forceActiveFocus()
                        }
                    }
                    Label {
                        visible: win.passwordError !== ""
                        text: win.passwordError
                        color: theme.colors.red || theme.foreground
                    }
                    Item { Layout.fillWidth: true }
                    Label {
                        Layout.maximumWidth: 330
                        text: qsTr("The password stays in this window's memory and is passed to installers.")
                        color: win.muted
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: theme.colors.selection
            }

            // Что нашлось при проверке: сам аддон и установленное отсюда.
            Rectangle {
                objectName: "updatesBanner"
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? 48 : 0
                visible: backend.checkingUpdates || backend.updateCount > 0
                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.12)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    Label {
                        Layout.fillWidth: true
                        text: backend.checkingUpdates && backend.updateCount === 0
                              ? qsTr("Checking for updates…")
                              : qsTr("Updates available: %Ln", "", backend.updateCount)
                        color: theme.accent
                        font.bold: true
                    }
                    Button {
                        objectName: "updatesButton"
                        visible: backend.updateCount > 0 && !backend.checkingUpdates
                        text: qsTr("Update now")
                        highlighted: true
                        enabled: !backend.busy && backend.passwordSaved
                        Material.roundedScale: theme.radius
                        onClicked: backend.updateAll()
                        contentItem: Label {
                            text: qsTr("Update now")
                            color: theme.accentForeground
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }

            ListView {
                id: list
                objectName: "list"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: backend.rows
                spacing: 0
                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AlwaysOn
                    width: 10
                }

                delegate: Item {
                    required property var modelData
                    width: ListView.view.width
                    height: modelData.type === "header" ? 38 : 64

                    Rectangle {
                        visible: modelData.type === "header"
                        anchors.fill: parent
                        color: "transparent"

                        Label {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            verticalAlignment: Text.AlignBottom
                            bottomPadding: 6
                            text: modelData.type === "header" ? modelData.name : ""
                            color: theme.accent
                            font.pixelSize: 12
                            font.bold: true
                            font.letterSpacing: 1
                        }
                    }

                    Rectangle {
                        visible: modelData.type === "item"
                        anchors.fill: parent
                        color: modelData.type === "item" && backend.selection[modelData.key] === true
                               ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.10)
                               : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            CheckBox {
                                id: rowCheck
                                objectName: "check-" + modelData.key
                                visible: modelData.type === "item" && modelData.installable && !modelData.terminal
                                enabled: !backend.busy
                                Material.roundedScale: theme.radius
                                onToggled: backend.toggle(modelData.key)
                                // A click breaks a direct `checked:` binding; the
                                // Binding element re-applies it when the selection
                                // changes, including "Clear selection".
                                Binding {
                                    target: rowCheck
                                    property: "checked"
                                    value: modelData.type === "item" && backend.selection[modelData.key] === true
                                    restoreMode: Binding.RestoreBindingOrValue
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Label {
                                    Layout.fillWidth: true
                                    text: modelData.type === "item" ? modelData.label : ""
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    font.pixelSize: 13
                                }
                                Label {
                                    visible: modelData.type === "item"
                                    text: modelData.type !== "item" ? ""
                                          : modelData.updateAvailable ? qsTr("Update available")
                                          : modelData.terminal ? qsTr("Opens in a terminal")
                                          : modelData.installed ? qsTr("Installed")
                                          : qsTr("Not installed")
                                    color: modelData.type === "item" && modelData.updateAvailable ? (theme.colors.yellow || theme.accent)
                                           : modelData.type === "item" && modelData.installed ? (theme.colors.green || theme.accent)
                                           : win.muted
                                    font.pixelSize: 11
                                }
                            }

                            Button {
                                visible: modelData.type === "item" && modelData.update
                                text: qsTr("Update")
                                enabled: !backend.busy && backend.passwordSaved
                                Material.roundedScale: theme.radius
                                onClicked: backend.updateAll()
                            }

                            Button {
                                visible: modelData.type === "item" && modelData.actionOnly && !modelData.update
                                text: qsTr("Run")
                                enabled: !backend.busy
                                Material.roundedScale: theme.radius
                                onClicked: backend.runItem(modelData.key)
                            }

                            Button {
                                visible: modelData.type === "item" && modelData.terminal
                                text: qsTr("In terminal")
                                enabled: !backend.busy
                                Material.roundedScale: theme.radius
                                onClicked: backend.runItem(modelData.key)
                            }

                            Button {
                                visible: modelData.type === "item" && modelData.updateAvailable
                                text: qsTr("Update")
                                flat: true
                                enabled: !backend.busy && backend.passwordSaved
                                Material.roundedScale: theme.radius
                                onClicked: backend.updateItem(modelData.key)
                            }

                            Button {
                                id: removeButton
                                visible: modelData.type === "item" && modelData.installed && modelData.removable
                                text: qsTr("Remove")
                                flat: true
                                enabled: !backend.busy
                                Material.roundedScale: theme.radius
                                contentItem: Label {
                                    text: qsTr("Remove")
                                    color: theme.colors.red || theme.foreground
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                onClicked: win.askRemove(modelData.key, modelData.label)
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: theme.colors.selection
            }

            // Журнал: что именно печатают установщики.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: win.showLog ? 170 : 0
                visible: win.showLog
                color: win.panel

                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true

                    TextArea {
                        id: logArea
                        objectName: "log"
                        readOnly: true
                        text: backend.log
                        wrapMode: TextArea.NoWrap
                        font.family: "monospace"
                        font.pixelSize: 12
                        color: theme.foreground
                        background: null
                        onTextChanged: cursorPosition = length
                    }
                }
            }

            // Нижняя строка: состояние и пакетные действия.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                color: win.panel

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 8

                    Label {
                        objectName: "statusLabel"
                        Layout.fillWidth: true
                        text: backend.status
                        elide: Text.ElideRight
                        color: win.muted
                        font.pixelSize: 12
                    }
                    Button {
                        text: qsTr("Log")
                        checkable: true
                        checked: win.showLog
                        Material.roundedScale: theme.radius
                        onToggled: win.showLog = checked
                    }
                    Button {
                        text: qsTr("Clear selection")
                        flat: true
                        visible: backend.selectedCount > 0
                        Material.roundedScale: theme.radius
                        onClicked: backend.selectNone()
                    }
                    Button {
                        text: qsTr("Remove selected (%Ln)", "", backend.selectedCount)
                        visible: backend.selectedCount > 0
                        flat: true
                        enabled: !backend.busy && backend.passwordSaved
                        Material.roundedScale: theme.radius
                        onClicked: win.askRemoveSelected()
                    }
                    Button {
                        objectName: "installButton"
                        text: qsTr("Install selected (%Ln)", "", backend.selectedCount)
                        highlighted: true
                        enabled: backend.selectedCount > 0 && !backend.busy && backend.passwordSaved
                        Material.roundedScale: theme.radius
                        onClicked: backend.installSelected()
                        contentItem: Label {
                            text: qsTr("Install selected (%Ln)", "", backend.selectedCount)
                            color: theme.accentForeground
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }
        }
    }

    Dialog {
        id: removeDialog
        objectName: "removeDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Remove")
        property var pendingKeys: []
        property string pendingLabel: ""
        standardButtons: Dialog.Cancel | Dialog.Ok
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }
        onAccepted: {
            if (pendingKeys.length === 1)
                backend.removeItem(pendingKeys[0])
            else
                backend.removeSelected()
        }

        Label {
            width: 380
            wrapMode: Text.Wrap
            text: removeDialog.pendingKeys.length === 1
                  ? qsTr("Remove %1?").arg(removeDialog.pendingLabel)
                  : qsTr("Remove these items?")
        }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Repeater {
                model: [
                    { keys: "Ctrl+R", action: qsTr("Refresh the list") },
                    { keys: "?", action: qsTr("Show or hide the shortcuts") },
                    { keys: "Q", action: qsTr("Quit") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 24

                    Label {
                        Layout.preferredWidth: 80
                        text: modelData.keys
                        color: theme.accent
                        font.bold: true
                    }
                    Label { text: modelData.action }
                }
            }
        }
    }
}
