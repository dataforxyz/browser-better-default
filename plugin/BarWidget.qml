import QtQuick
import qs.Commons
import qs.Ui
import "preferences"

BarWidget {
  id: root
  moduleName: "browser-better-default"
  visible: BarPreferences.showBarIcon
  implicitWidth: BarPreferences.showBarIcon ? button.implicitWidth : 0
  implicitHeight: BarPreferences.showBarIcon ? button.implicitHeight : 0

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "↗"
    tooltipText: strings.t("title")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton && root.bar)
        root.bar.run("omarchy-shell shell toggle browser-better-default '{}'")
    }
  }
}
