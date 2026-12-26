import QtQuick
import qs.Commons
import qs.Ui
import "preferences"

BarWidget {
  id: root
  moduleName: "browser-better-default"
  visible: BarPreferences.showBarIcon || needsRepair
  readonly property bool needsRepair: check.warning !== ""
  BridgeCheck { id: check; running: true }
  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: check.running = true
  }
  implicitWidth: BarPreferences.showBarIcon || needsRepair ? button.implicitWidth : 0
  implicitHeight: BarPreferences.showBarIcon || needsRepair ? button.implicitHeight : 0

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.needsRepair
    text: root.needsRepair ? "" : "↗"
    hasVisualContent: true
    slotSize: root.needsRepair ? Style.space(38) : Style.bar.iconSlot
    Rectangle {
      anchors.centerIn: parent
      visible: root.needsRepair
      width: parent.width - 3
      height: parent.height - 5
      radius: 5
      color: "#ffad27"
      scale: button.pressScale
      Text {
        anchors.fill: parent
        anchors.margins: 1
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.family: "DejaVu Sans"
        font.bold: true
        font.pixelSize: Style.space(14)
        fontSizeMode: Text.Fit
        minimumPixelSize: 8
        color: "#211400"
        text: check.failed ? "! ?" : "! " + check.count
      }
    }
    tooltipText: strings.t("title") + (root.needsRepair ? " · " + check.warning + ". Click to review fixes." : "")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton && root.bar)
        root.bar.run(root.needsRepair
          ? "omarchy-shell shell summon browser-better-default '{\"extensionRepair\":true}'"
          : "omarchy-shell shell toggle browser-better-default '{}'")
    }
  }
}
