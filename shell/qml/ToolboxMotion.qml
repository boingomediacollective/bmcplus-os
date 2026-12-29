import QtQuick
import BMC.System
Column {
    id: m
    property var box
    T { text: "Motion"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; bottomPadding: 14 }
    // A small desktop that opens a window the way the real one will.
    Rectangle {
        id: stage
        width: parent.width; height: 230; clip: true; color: "#04070f"
        Image { anchors.fill: parent; source: Theme.pic("walls/" + Shell.wall + "-small.jpg"); fillMode: Image.PreserveAspectCrop; smooth: true }
        Rectangle {
            id: mini
            property real t: 1
            width: 300; height: 142; radius: 9; color: Theme.solid; border.width: 1; border.color: Theme.ring; clip: true
            x: (stage.width - width) / 2; y: 20 + (1 - t) * 70; opacity: t; scale: .72 + .28 * t; transformOrigin: Item.Bottom
            Row { x: 12; y: 9; spacing: 8; AppIcon { app: "toolbox"; size: 18 } T { text: "BMC+ Toolbox"; font.pixelSize: 12; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter } }
            Rectangle { y: 34; width: parent.width; height: 1; color: Theme.fill2 }
            Column { x: 14; y: 48; spacing: 10; Repeater { model: [190, 250, 160, 220]; Rectangle { required property int modelData; width: modelData; height: 9; radius: 4; color: Theme.fill2 } } }
        }
        Glass {
            radius: 12; height: 42; width: icons.width + 14; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 12 }
            Row { id: icons; spacing: 5; anchors.centerIn: parent; Repeater { model: ["hub", "files", "toolbox", "settings", "brave"]; AppIcon { required property string modelData; app: modelData; size: 30 } } }
        }
        SequentialAnimation {
            id: show
            NumberAnimation { target: mini; property: "t"; to: 0; duration: Theme.quick; easing.type: Easing.InCubic }
            PauseAnimation { duration: 350 }
            NumberAnimation { target: mini; property: "t"; to: 1; duration: Theme.slow; easing.type: Easing.OutCubic }
        }
        Rectangle { anchors { fill: parent; margins: -8 } radius: 20; color: "transparent"; border.width: 8; border.color: Theme.solid }   // rounds the corners
        Btn { label: "Play"; icon: "play"; main: true; anchors { right: parent.right; bottom: parent.bottom; margins: 14 } onClicked: show.restart() }
    }
    Item { width: 1; height: 10 }
    MotionPicker { width: parent.width; onChanged: Qt.callLater(show.restart) }
    Line { title: "Dock icons grow"; info: "When you point at them."; Switch { label: "Dock icons grow"; on: Shell.dockGrows; onFlipped: v => Shell.dockGrows = v } }
}
