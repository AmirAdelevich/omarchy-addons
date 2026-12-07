import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

BarWidget {
    id: root
    moduleName: "io.github.amiradelevich.omarchy-addons"
    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    Commons.Translations {
        id: strings
        directory: Qt.resolvedUrl("i18n")
    }

    WidgetButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: "󰏗"
        tooltipText: strings.t("tooltip")
        onPressed: {
            const script = decodeURIComponent(Qt.resolvedUrl("addons-menu.sh").toString().replace(/^file:\/\//, ""));
            // Пункт 115 ставит окно; до этого и после удаления остаётся меню
            // в терминале. Кавычки — на случай пробелов в пути плагина.
            const quoted = "'" + script.replace(/'/g, "'\\''") + "'";
            Quickshell.execDetached([
                "sh", "-c",
                "if command -v omarchy-addons >/dev/null 2>&1; then exec omarchy-addons; " +
                "else exec omarchy launch terminal bash " + quoted + "; fi"
            ]);
        }
    }
}
