import QtQuick
import BMC.System
// The recovery code, large enough for a phone photo.
Rectangle {
    id: c
    property string code
    height: 118; radius: 14; color: Theme.inputFill; border.color: Theme.ring
    Accessible.role: Accessible.StaticText
    Accessible.name: "Recovery code " + code
    Column {
        anchors.centerIn: parent; spacing: 6
        T { anchors.horizontalCenter: parent.horizontalCenter; text: c.code.slice(0, 17); font.family: "Noto Sans Mono"; font.pixelSize: 28; font.weight: Font.DemiBold; font.letterSpacing: 1 }
        T { anchors.horizontalCenter: parent.horizontalCenter; text: c.code.slice(18); font.family: "Noto Sans Mono"; font.pixelSize: 28; font.weight: Font.DemiBold; font.letterSpacing: 1 }
    }
}
