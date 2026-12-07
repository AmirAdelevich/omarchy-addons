import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 620
    height: 500
    minimumWidth: 520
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
                Layout.preferredHeight: 44
                color: "transparent"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Label {
                        text: qsTr("Omarchy Add-ons")
                        font.pixelSize: 16
                        font.bold: true
                    }
                    Label {
                        text: "v" + backend.version
                        color: win.muted
                        font.pixelSize: 10
                    }
                    Item { Layout.fillWidth: true }
                    Label {
                        visible: backend.busy
                        text: qsTr("Working…")
                        color: theme.accent
                        font.pixelSize: 10
                    }
                    Button {
                        objectName: "refreshButton"
                        text: qsTr("Refresh")
                        flat: true
                        font.pixelSize: 11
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
                Layout.preferredHeight: 46
                color: win.panel

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Label {
                        text: "sudo"
                        font.pixelSize: 11
                        font.bold: true
                        color: theme.accent
                    }

                    TextField {
                        id: passwordField
                        objectName: "passwordField"
                        visible: !backend.passwordSaved
                        Layout.preferredWidth: 220
                        font.pixelSize: 12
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
                        font.pixelSize: 11
                        enabled: passwordField.text !== "" && !backend.busy
                        Material.roundedScale: theme.radius
                        onClicked: backend.savePassword(passwordField.text)
                    }

                    Label {
                        visible: backend.passwordSaved
                        text: "✓ " + qsTr("sudo password saved")
                        font.pixelSize: 11
                        color: theme.colors.green || theme.accent
                    }
                    Button {
                        visible: backend.passwordSaved
                        text: qsTr("Change")
                        flat: true
                        font.pixelSize: 11
                        Material.roundedScale: theme.radius
                        onClicked: {
                            backend.clearPassword()
                            passwordField.forceActiveFocus()
                        }
                    }
                    Label {
                        visible: win.passwordError !== ""
                        text: win.passwordError
                        font.pixelSize: 10
                        color: theme.colors.red || theme.foreground
                    }
                    Item { Layout.fillWidth: true }
                    Label {
                        Layout.maximumWidth: 330
                        visible: win.width >= 780
                        text: qsTr("The password stays in this window's memory and is passed to installers.")
                        color: win.muted
                        font.pixelSize: 10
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
                Layout.preferredHeight: visible ? 36 : 0
                visible: backend.checkingUpdates || backend.updateCount > 0
                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.20)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Label {
                        Layout.fillWidth: true
                        text: backend.checkingUpdates && backend.updateCount === 0
                              ? qsTr("Checking for updates…")
                              : qsTr("Updates available: %Ln", "", backend.updateCount)
                        color: theme.accent
                        font.pixelSize: 11
                        font.bold: true
                    }
                    Button {
                        objectName: "updatesButton"
                        visible: backend.updateCount > 0 && !backend.checkingUpdates
                        text: qsTr("Update now")
                        font.pixelSize: 11
                        horizontalPadding: 10
                        enabled: !backend.busy && backend.passwordSaved
                        Material.roundedScale: theme.radius
                        onClicked: backend.updateAll()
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
                    width: 6
                }

                delegate: Item {
                    required property var modelData
                    width: ListView.view.width
                    height: modelData.type === "header" ? 28 : 54

                    Rectangle {
                        visible: modelData.type === "header"
                        anchors.fill: parent
                        color: "transparent"

                        Label {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: Text.AlignBottom
                            bottomPadding: 3
                            text: modelData.type === "header" ? modelData.name : ""
                            color: theme.accent
                            font.pixelSize: 10
                            font.bold: true
                            font.letterSpacing: 0.8
                        }
                    }

                    Rectangle {
                        visible: modelData.type === "item"
                        anchors.fill: parent
                        color: modelData.type === "item" && backend.selection[modelData.key] === true
                               ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.10)
                               : "transparent"

                        CheckBox {
                            id: rowCheck
                            objectName: "check-" + modelData.key
                            visible: modelData.type === "item" && modelData.installable && !modelData.terminal
                            width: visible ? implicitWidth : 0
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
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

                        // Anchored to the right edge, so the label narrows and
                        // the buttons never fall out of the row.
                        Row {
                            id: rowActions
                            objectName: "actions-" + modelData.key
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Button {
                                visible: modelData.type === "item" && modelData.update
                                text: qsTr("Update")
                                font.pixelSize: 11
                                horizontalPadding: 8
                                enabled: !backend.busy && backend.passwordSaved
                                Material.roundedScale: theme.radius
                                onClicked: backend.updateAll()
                            }

                            Button {
                                visible: modelData.type === "item" && modelData.actionOnly && !modelData.update
                                text: qsTr("Run")
                                font.pixelSize: 11
                                horizontalPadding: 8
                                enabled: !backend.busy
                                Material.roundedScale: theme.radius
                                onClicked: backend.runItem(modelData.key)
                            }

                            Button {
                                visible: modelData.type === "item" && modelData.terminal
                                text: qsTr("In terminal")
                                font.pixelSize: 11
                                horizontalPadding: 8
                                enabled: !backend.busy
                                Material.roundedScale: theme.radius
                                onClicked: backend.runItem(modelData.key)
                            }

                            Button {
                                visible: modelData.type === "item" && modelData.updateAvailable
                                text: qsTr("Update")
                                flat: true
                                font.pixelSize: 11
                                horizontalPadding: 8
                                enabled: !backend.busy && backend.passwordSaved
                                Material.roundedScale: theme.radius
                                onClicked: backend.updateItem(modelData.key)
                            }

                            Button {
                                id: removeButton
                                visible: modelData.type === "item" && modelData.installed && modelData.removable
                                text: qsTr("Remove")
                                flat: true
                                font.pixelSize: 11
                                horizontalPadding: 8
                                enabled: !backend.busy
                                Material.roundedScale: theme.radius
                                contentItem: Label {
                                    text: qsTr("Remove")
                                    font.pixelSize: 11
                                    color: theme.colors.red || theme.foreground
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                onClicked: win.askRemove(modelData.key, modelData.label)
                            }
                        }

                        Column {
                            anchors.left: rowCheck.right
                            anchors.leftMargin: 4
                            anchors.right: rowActions.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1

                            Label {
                                objectName: "label-" + modelData.key
                                width: parent.width
                                text: modelData.type === "item" ? modelData.label : ""
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                font.pixelSize: 12
                            }
                            Label {
                                width: parent.width
                                visible: modelData.type === "item"
                                elide: Text.ElideRight
                                text: modelData.type !== "item" ? ""
                                      : modelData.updateAvailable ? qsTr("Update available")
                                      : modelData.terminal ? qsTr("Opens in a terminal")
                                      : modelData.installed ? qsTr("Installed")
                                      : qsTr("Not installed")
                                color: modelData.type === "item" && modelData.updateAvailable ? (theme.colors.yellow || theme.accent)
                                       : modelData.type === "item" && modelData.installed ? (theme.colors.green || theme.accent)
                                       : win.muted
                                font.pixelSize: 10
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
                Layout.preferredHeight: win.showLog ? 110 : 0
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
                        font.pixelSize: 11
                        color: theme.foreground
                        background: null
                        onTextChanged: cursorPosition = length
                    }
                }
            }

            // Нижняя строка: состояние и пакетные действия.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                color: win.panel

                Row {
                    id: footerActions
                    objectName: "footerActions"
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Button {
                        text: qsTr("Log")
                        font.pixelSize: 11
                        horizontalPadding: 8
                        checkable: true
                        checked: win.showLog
                        Material.roundedScale: theme.radius
                        onToggled: win.showLog = checked
                    }
                    Button {
                        text: qsTr("Clear selection")
                        font.pixelSize: 11
                        horizontalPadding: 8
                        flat: true
                        visible: backend.selectedCount > 0 && win.width >= 560
                        Material.roundedScale: theme.radius
                        onClicked: backend.selectNone()
                    }
                    Button {
                        text: qsTr("Remove (%Ln)", "", backend.selectedCount)
                        font.pixelSize: 11
                        horizontalPadding: 8
                        visible: backend.selectedCount > 0
                        flat: true
                        enabled: !backend.busy && backend.passwordSaved
                        Material.roundedScale: theme.radius
                        onClicked: win.askRemoveSelected()
                    }
                    Button {
                        id: installButton
                        objectName: "installButton"
                        text: qsTr("Install (%Ln)", "", backend.selectedCount)
                        font.pixelSize: 11
                        horizontalPadding: 12
                        enabled: backend.selectedCount > 0 && !backend.busy && backend.passwordSaved
                        Material.roundedScale: theme.radius
                        onClicked: backend.installSelected()
                    }
                }

                Label {
                    objectName: "statusLabel"
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.right: footerActions.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: backend.status
                    elide: Text.ElideRight
                    color: win.muted
                    font.pixelSize: 10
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
            font.pixelSize: 12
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
        padding: 16
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 6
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
                    spacing: 16

                    Label {
                        Layout.preferredWidth: 64
                        text: modelData.keys
                        color: theme.accent
                        font.pixelSize: 11
                        font.bold: true
                    }
                    Label {
                        text: modelData.action
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
