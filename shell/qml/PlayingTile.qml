import QtQuick
import BMC.System
// What is playing now, with its picture when the app gives one.
Item {
    id: p
    property bool big: true
    component Key: Press {
        property string icon
        width: 34; height: 34; radius: 17; solid: true; opacity: enabled ? 1 : .35
        Rectangle { anchors.fill: parent; radius: 17; color: parent.hovered ? Theme.fill2 : "transparent" }
        Glyph { name: parent.icon; size: 18; anchors.centerIn: parent }
    }
    component Keys_: Row {
        spacing: 6
        Key { icon: "previous"; label: "Previous"; enabled: p.enabled && Playing.canPrevious; onClicked: Playing.previous() }
        Key { icon: Playing.going ? "pause" : "play"; label: Playing.going ? "Pause" : "Play"; enabled: p.enabled && Playing.any; onClicked: Playing.toggle() }
        Key { icon: "skip"; label: "Next"; enabled: p.enabled && Playing.canNext; onClicked: Playing.next() }
    }
    component Art: Rectangle {
        radius: 9; color: Theme.fill2; clip: true
        Image { id: art; anchors.fill: parent; source: Playing.art; sourceSize: Qt.size(160, 160); fillMode: Image.PreserveAspectCrop; asynchronous: true; visible: status === Image.Ready }
        Glyph { visible: !art.visible; name: "music"; size: 18; anchors.centerIn: parent }
    }
    Item {
        visible: p.big; anchors { fill: parent; margins: 14 }
        Art { width: 40; height: 40 }
        Column {
            y: 48; width: parent.width; spacing: 1
            T { text: Playing.title || "Nothing is playing"; width: parent.width; elide: Text.ElideRight; font.weight: Font.DemiBold; font.pixelSize: 13 }
            T { text: Playing.artist || Playing.app || "Music and videos show up here."; quiet: true; width: parent.width; elide: Text.ElideRight; font.pixelSize: 12 }
        }
        Keys_ { anchors { bottom: parent.bottom; bottomMargin: -6; horizontalCenter: parent.horizontalCenter } }
    }
    Item {
        visible: !p.big; anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
        Art { width: 44; height: 44; anchors.verticalCenter: parent.verticalCenter }
        Column {
            x: 56; width: parent.width - 56 - 120; anchors.verticalCenter: parent.verticalCenter; spacing: 1
            T { text: Playing.title || "Nothing is playing"; width: parent.width; elide: Text.ElideRight; font.weight: Font.DemiBold; font.pixelSize: 13 }
            T { visible: text !== ""; text: Playing.artist || Playing.app; quiet: true; width: parent.width; elide: Text.ElideRight; font.pixelSize: 12 }
        }
        Keys_ { anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
    }
}
