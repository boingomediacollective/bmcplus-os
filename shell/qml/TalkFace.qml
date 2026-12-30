import QtQuick
import "talk.js" as Say
// A founder, as their initials on platinum. While they talk, a ring opens around it.
Item {
    id: f
    property string name
    property int size: 40
    property real level: 0
    property int on: -1                // -1 says nothing, 0 away, 1 here
    width: size; height: size
    Accessible.role: Accessible.Graphic; Accessible.name: name
    Rectangle {
        anchors.centerIn: parent; radius: width / 2; color: "transparent"; border.color: Theme.main; border.width: Math.max(2, f.size / 40)
        width: f.size + 6 + Math.min(1, f.level * 1.6) * f.size * .28; height: width; opacity: f.level > .04 ? .75 : 0
        Behavior on width { enabled: Theme.quick > 0; NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }
    Rectangle {
        anchors.fill: parent; radius: width / 2
        gradient: Gradient {
            GradientStop { position: 0; color: "#f4f6fa" } GradientStop { position: .55; color: "#c3cbd8" } GradientStop { position: 1; color: "#98a3b6" }
        }
        T { text: Say.initials(f.name); anchors.centerIn: parent; color: "#101828"; font.pixelSize: Math.round(f.size * .36); font.weight: Font.DemiBold; onGrowsChanged: {} }
    }
    Rectangle { visible: f.on >= 0; width: Math.max(10, f.size * .28); height: width; radius: width / 2; anchors { right: parent.right; bottom: parent.bottom } color: f.on ? Theme.good : Theme.quiet; border.width: 2; border.color: Theme.solid }
}
