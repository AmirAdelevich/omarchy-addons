import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 540
    height: 420
    minimumWidth: 460
    minimumHeight: 360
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
    readonly property color hairline: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.10)
    readonly property int side: 12
    readonly property int radius: Math.max(3, theme.radius)

    property bool showLog: false
    property string passwordError: ""

    // Один компактный контрол на все кнопки окна: Material Button в этой
    // плотности разъезжается по отступам и рисует жирную рамку у выключенных.
    component Btn: Rectangle {
        id: btn
        property string text: ""
        property bool primary: false
        property bool danger: false
        property bool active: false
        property bool small: false
        signal clicked()

        implicitHeight: small ? 22 : 26
        implicitWidth: caption.implicitWidth + (small ? 14 : 20)
        radius: win.radius

        color: !enabled
               ? (theme.light ? Qt.darker(theme.background, 1.06) : Qt.lighter(theme.background, 1.10))
               : primary
                 ? theme.accent
                 : active
                   ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.16)
                   : hover.hovered
                     ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.07)
                     : "transparent"
        border.width: (!enabled || primary || active || hover.hovered) ? 0 : 1
        border.color: win.hairline

        Label {
            id: caption
            anchors.centerIn: parent
            text: btn.text
            font.pixelSize: btn.small ? 10 : 11
            color: !btn.enabled ? win.muted
                 : btn.primary ? theme.accentForeground
                 : btn.danger ? (theme.colors.red || theme.foreground)
                 : theme.foreground
        }

        HoverHandler {
            id: hover
            enabled: btn.enabled
        }

        TapHandler {
            onTapped: if (btn.enabled) btn.clicked()
        }
    }

    function askRemove(key, label) {
        removeDialog.pendingKeys = [key]
        removeDialog.pendingLabel = label
        removeDialog.open()
    }

    function askValue(key, label, secret, choices) {
        valueDialog.itemKey = key
        valueDialog.title = label
        valueDialog.secret = secret === true
        valueDialog.choices = choices || []
        valueField.text = ""
        valueDialog.open()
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
        // Список пересобирается, когда приходят установленные состояния и
        // обновления. Читателя надо оставить там, где он был, а не бросать на
        // первый блок. Позицию запоминаем ДО пересборки: сигнал rowsChanged
        // приходит уже после сброса модели, и contentY к этому моменту — 0.
        property real keptContentY: 0
        function onRowsAboutToChange() {
            keptContentY = list.contentY
        }
        function onRowsChanged() {
            const y = keptContentY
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

            // Заголовок: название, версия и обновление списка.
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 34

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: win.side
                    anchors.rightMargin: win.side
                    spacing: 8

                    Label {
                        text: qsTr("Omarchy Add-ons")
                        font.pixelSize: 15
                        font.bold: true
                        color: theme.foreground
                    }
                    Label {
                        text: "v" + backend.version
                        color: win.muted
                        font.pixelSize: 10
                        Layout.alignment: Qt.AlignVCenter
                    }
                    Item { Layout.fillWidth: true }
                    Label {
                        visible: backend.busy
                        text: qsTr("Working…")
                        color: theme.accent
                        font.pixelSize: 10
                    }
                    Btn {
                        objectName: "refreshButton"
                        text: qsTr("Refresh")
                        small: true
                        enabled: !backend.busy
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
                color: win.hairline
            }

            // Пароль sudo: один раз на окно.
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 36

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: win.side
                    anchors.rightMargin: win.side
                    spacing: 8

                    Label {
                        text: "sudo"
                        font.pixelSize: 10
                        font.bold: true
                        color: theme.accent
                        Layout.preferredWidth: 26
                    }

                    TextField {
                        id: passwordField
                        objectName: "passwordField"
                        visible: !backend.passwordSaved
                        Layout.fillWidth: true
                        implicitHeight: 26
                        font.pixelSize: 12
                        leftPadding: 8
                        rightPadding: 8
                        topPadding: 5
                        bottomPadding: 5
                        color: theme.foreground
                        echoMode: TextInput.Password
                        placeholderText: qsTr("Sudo password")
                        enabled: !backend.busy
                        background: Rectangle {
                            radius: win.radius
                            color: win.panel
                            border.width: 1
                            border.color: passwordField.activeFocus
                                          ? theme.accent
                                          : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.16)
                        }
                        onAccepted: {
                            if (text !== "")
                                backend.savePassword(text)
                        }
                    }
                    Btn {
                        id: savePasswordButton
                        objectName: "savePasswordButton"
                        visible: !backend.passwordSaved
                        text: qsTr("Save")
                        primary: true
                        small: true
                        enabled: passwordField.text !== "" && !backend.busy
                        onClicked: backend.savePassword(passwordField.text)
                    }

                    Label {
                        visible: backend.passwordSaved
                        text: "✓ " + qsTr("sudo password saved")
                        font.pixelSize: 10
                        color: theme.colors.green || theme.accent
                    }
                    Btn {
                        visible: backend.passwordSaved
                        text: qsTr("Change")
                        small: true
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
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: win.hairline
            }

            // Что нашлось при проверке: сам аддон и установленное отсюда.
            Rectangle {
                objectName: "updatesBanner"
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? 30 : 0
                visible: backend.checkingUpdates || backend.updateCount > 0
                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.18)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: win.side
                    anchors.rightMargin: win.side
                    spacing: 8

                    Label {
                        Layout.fillWidth: true
                        text: backend.checkingUpdates && backend.updateCount === 0
                              ? qsTr("Checking for updates…")
                              : qsTr("Updates available: %Ln", "", backend.updateCount)
                        color: theme.accent
                        font.pixelSize: 11
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Btn {
                        objectName: "updatesButton"
                        visible: backend.updateCount > 0 && !backend.checkingUpdates
                        text: qsTr("Update now")
                        primary: true
                        small: true
                        enabled: !backend.busy && backend.passwordSaved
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
                // Полоса прокрутки живёт в правом поле и не сдвигает строки:
                // кнопки в списке встают по той же линии, что в шапке и подвале.
                bottomMargin: 6
                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AlwaysOn
                    width: 6
                    padding: 1
                }

                delegate: Item {
                    required property var modelData
                    width: list.width
                    height: modelData.type === "header" ? 20 : 38

                    Rectangle {
                        visible: modelData.type === "header"
                        anchors.fill: parent
                        color: "transparent"

                        Label {
                            anchors.fill: parent
                            anchors.leftMargin: win.side
                            anchors.rightMargin: win.side
                            verticalAlignment: Text.AlignBottom
                            bottomPadding: 3
                            text: modelData.type === "header" ? modelData.name : ""
                            color: theme.accent
                            font.pixelSize: 10
                            font.bold: true
                            font.letterSpacing: 1.0
                        }
                    }

                    Rectangle {
                        id: rowBg
                        visible: modelData.type === "item"
                        anchors.fill: parent
                        color: modelData.type === "item" && backend.selection[modelData.key] === true
                               ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.10)
                               : rowHover.hovered
                                 ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
                                 : "transparent"

                        HoverHandler { id: rowHover }

                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: win.hairline
                        }

                        CheckBox {
                            id: rowCheck
                            objectName: "check-" + modelData.key
                            visible: modelData.type === "item" && modelData.installable && !modelData.terminal
                            anchors.left: parent.left
                            anchors.leftMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            width: visible ? 24 : 0
                            padding: 0
                            spacing: 0
                            indicator.width: 16
                            indicator.height: 16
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
                            anchors.rightMargin: win.side
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Btn {
                                visible: modelData.type === "item" && modelData.update
                                text: qsTr("Update")
                                small: true
                                primary: true
                                enabled: !backend.busy && backend.passwordSaved
                                onClicked: backend.updateAll()
                            }

                            Btn {
                                visible: modelData.type === "item" && modelData.actionOnly && !modelData.update
                                text: qsTr("Run")
                                small: true
                                enabled: !backend.busy
                                onClicked: modelData.valueLabel
                                           ? win.askValue(modelData.key, modelData.valueLabel,
                                                          modelData.valueSecret, modelData.valueChoices)
                                           : backend.runItem(modelData.key)
                            }

                            Btn {
                                visible: modelData.type === "item" && modelData.terminal
                                text: qsTr("In terminal")
                                small: true
                                enabled: !backend.busy
                                onClicked: modelData.valueLabel
                                           ? win.askValue(modelData.key, modelData.valueLabel,
                                                          modelData.valueSecret, modelData.valueChoices)
                                           : backend.runItem(modelData.key)
                            }

                            Btn {
                                visible: modelData.type === "item" && modelData.updateAvailable
                                text: qsTr("Update")
                                small: true
                                enabled: !backend.busy && backend.passwordSaved
                                onClicked: backend.updateItem(modelData.key)
                            }

                            Btn {
                                id: removeButton
                                visible: modelData.type === "item" && modelData.installed && modelData.removable
                                text: qsTr("Remove")
                                small: true
                                danger: true
                                enabled: !backend.busy
                                onClicked: win.askRemove(modelData.key, modelData.label)
                            }
                        }

                        Column {
                            anchors.left: rowCheck.right
                            anchors.leftMargin: 6
                            anchors.right: rowActions.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0

                            Label {
                                objectName: "label-" + modelData.key
                                width: parent.width
                                text: modelData.type === "item" ? modelData.label : ""
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                font.pixelSize: 12
                                color: theme.foreground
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
                color: win.hairline
            }

            // Журнал: что именно печатают установщики.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: win.showLog ? 96 : 0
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
                Layout.preferredHeight: 44
                color: win.panel

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: win.side
                    anchors.rightMargin: win.side
                    spacing: 10

                    Btn {
                        text: qsTr("Log")
                        small: true
                        active: win.showLog
                        onClicked: win.showLog = !win.showLog
                    }

                    Label {
                        objectName: "statusLabel"
                        Layout.fillWidth: true
                        text: backend.status !== "" ? backend.status : qsTr("Nothing selected")
                        elide: Text.ElideRight
                        color: win.muted
                        font.pixelSize: 10
                        verticalAlignment: Text.AlignVCenter
                    }

                    Row {
                        id: footerActions
                        objectName: "footerActions"
                        spacing: 6
                        Layout.alignment: Qt.AlignVCenter

                        Btn {
                            text: qsTr("Clear selection")
                            small: true
                            visible: backend.selectedCount > 0 && win.width >= 520
                            onClicked: backend.selectNone()
                        }
                        Btn {
                            text: qsTr("Remove (%Ln)", "", backend.selectedCount)
                            small: true
                            danger: true
                            visible: backend.selectedCount > 0
                            enabled: !backend.busy && backend.passwordSaved
                            onClicked: win.askRemoveSelected()
                        }
                        Btn {
                            id: installButton
                            objectName: "installButton"
                            text: qsTr("Install (%Ln)", "", backend.selectedCount)
                            primary: true
                            enabled: backend.selectedCount > 0 && !backend.busy && backend.passwordSaved
                            onClicked: backend.installSelected()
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
        width: 380
        modal: true
        title: qsTr("Remove")
        padding: 16
        property var pendingKeys: []
        property string pendingLabel: ""
        standardButtons: Dialog.Cancel | Dialog.Ok
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: win.hairline
            radius: win.radius
        }
        onAccepted: {
            if (pendingKeys.length === 1)
                backend.removeItem(pendingKeys[0])
            else
                backend.removeSelected()
        }

        Label {
            width: parent.width
            font.pixelSize: 12
            wrapMode: Text.Wrap
            color: theme.foreground
            text: removeDialog.pendingKeys.length === 1
                  ? qsTr("Remove %1?").arg(removeDialog.pendingLabel)
                  : qsTr("Remove these items?")
        }
    }


    // Пункты, которым нужен ответ (PIN принтера, on/off для TRIM): окно
    // спрашивает его само, чтобы не открывать терминал.
    Dialog {
        id: valueDialog
        objectName: "valueDialog"
        anchors.centerIn: Overlay.overlay
        width: 360
        modal: true
        padding: 16
        property string itemKey: ""
        property bool secret: false
        property var choices: []
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: win.hairline
            radius: win.radius
        }
        onClosed: valueField.text = ""

        function submit(text) {
            const v = (text === undefined || text === null) ? valueField.text : String(text)
            if (v === "")
                return
            backend.runItemValue(itemKey, v)
            close()
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 8

            TextField {
                id: valueField
                Layout.fillWidth: true
                visible: valueDialog.choices.length === 0
                echoMode: valueDialog.secret ? TextInput.Password : TextInput.Normal
                placeholderText: qsTr("Value")
                onAccepted: valueDialog.submit()
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: valueDialog.choices.length > 0
                Repeater {
                    model: valueDialog.choices
                    delegate: Btn {
                        text: modelData
                        small: true
                        primary: modelData === "on"
                        onClicked: valueDialog.submit(modelData)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Item { Layout.fillWidth: true }
                Btn {
                    text: qsTr("Cancel")
                    small: true
                    onClicked: valueDialog.close()
                }
                Btn {
                    text: qsTr("OK")
                    small: true
                    primary: true
                    visible: valueDialog.choices.length === 0
                    enabled: valueField.text !== ""
                    onClicked: valueDialog.submit()
                }
            }
        }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 14
        background: Rectangle {
            color: theme.background
            border.color: win.hairline
            radius: win.radius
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
                        Layout.preferredWidth: 56
                        text: modelData.keys
                        color: theme.accent
                        font.pixelSize: 11
                        font.bold: true
                    }
                    Label {
                        text: modelData.action
                        font.pixelSize: 11
                        color: theme.foreground
                    }
                }
            }
        }
    }
}
