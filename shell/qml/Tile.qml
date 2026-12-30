import QtQuick
import BMC.System
// One control, in any of its sizes. In the editor it only shows itself.
Item {
    id: t
    property string app
    property string size: "s"
    property bool still: false       // in the editor, or the gallery
    signal more()
    readonly property var it: Tiles.find(app)
    readonly property bool works: Tiles.works(it)
    readonly property bool lit: works && !!it.on && it.on()
    readonly property string state_: !it ? "" : !works ? "Not on this laptop" : it.state ? it.state() : ""
    readonly property bool slides: !!it?.slide && size !== "s"
    readonly property bool own: !!it?.face && it.sizes.includes(size)
    opacity: works ? 1 : .5
    function press() { if (!t.still && t.works && t.it.tap) t.it.tap() }

    Rectangle {
        anchors.fill: parent; radius: 18; border.width: 1; border.color: Theme.ring
        color: t.lit && t.size === "s" ? Theme.on : whole.hovered && !t.still ? Theme.fill2 : Theme.fill
        Behavior on color { ColorAnimation { duration: Theme.quick } }
    }
    Press {
        id: whole
        anchors.fill: parent; radius: 18; enabled: !t.still && !t.slides && !t.own; activeFocusOnTab: enabled; solid: true
        label: (t.it?.name ?? "") + (t.state_ ? ", " + t.state_ : "")
        Accessible.checkable: !!t.it?.on; Accessible.checked: t.lit
        onClicked: t.size !== "s" && t.it.page ? t.more() : t.press()
    }
    // Small: a picture with its name under it.
    Column {
        visible: t.size === "s" && !!t.it; anchors.centerIn: parent; spacing: 5; width: parent.width - 6
        Face { side: 24; plain: true; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: t.it?.name ?? ""; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; wrapMode: Text.WordWrap; maximumLineCount: 2; lineHeight: .95; font.pixelSize: 11; font.weight: Font.Medium; color: t.lit ? Theme.pickInk : Theme.ink }
    }
    // Wide: the picture is the switch, the rest opens more.
    Item {
        visible: t.size !== "s" && !t.slides && !!t.it && !t.own; anchors.fill: parent
        Press {
            id: knob
            x: 10; width: 40; height: 40; radius: 20; anchors.verticalCenter: parent.verticalCenter; solid: true
            enabled: !t.still && !!t.it?.page; activeFocusOnTab: enabled; label: "Turn " + (t.it?.name ?? "") + (t.lit ? " off" : " on")
            onClicked: t.press()
            Rectangle { visible: !t.it?.app; anchors.fill: parent; radius: 20; color: t.lit ? Theme.on : Theme.fill2; scale: knob.down ? .94 : 1; Behavior on color { ColorAnimation { duration: Theme.quick } } }
            Face { side: t.it?.app ? 38 : 20; anchors.centerIn: parent }
        }
        Column {
            x: 57; width: parent.width - 63; anchors.verticalCenter: parent.verticalCenter; spacing: 1
            T { text: t.it?.name ?? ""; width: parent.width; elide: Text.ElideRight; font.weight: Font.DemiBold; font.pixelSize: 13 }
            T { visible: text !== ""; text: t.state_; quiet: true; width: parent.width; elide: Text.ElideRight; font.pixelSize: 12 }
        }
    }
    Item {
        visible: t.slides; anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
        T { y: 11; text: t.it?.name ?? ""; font.weight: Font.DemiBold; font.pixelSize: 13 }
        T { y: 11; visible: t.size === "l"; text: t.state_; quiet: true; font.pixelSize: 12; anchors.right: next.visible ? next.left : parent.right; anchors.rightMargin: next.visible ? 8 : 0 }
        Press { id: next; visible: !!t.it?.page; enabled: !t.still; activeFocusOnTab: enabled; label: "More for " + (t.it?.name ?? ""); width: 22; height: 22; y: 8; anchors.right: parent.right; onClicked: t.more(); Glyph { name: "next"; size: 14; anchors.centerIn: parent } }
        Press { id: quickOff; y: 34; width: 26; height: 28; enabled: !t.still && !!t.it?.tap; activeFocusOnTab: enabled; label: t.lit ? "Mute" : "Sound on"; onClicked: t.press(); Face { side: 18; anchors.centerIn: parent; plain: true; ink: Theme.ink } }
        Slide { x: 34; y: 34; width: parent.width - 34; enabled: !t.still; label: t.it?.name ?? ""; value: t.works && t.it.level ? t.it.level() : 0; onMoved: v => t.it.slide(v) }
    }
    Loader {
        anchors.fill: parent; active: t.own; source: t.it?.face ?? ""
        onLoaded: { item.big = Qt.binding(() => t.size === "b"); item.enabled = Qt.binding(() => !t.still) }
    }
    component Face: Item {
        property int side: 20
        property bool plain: false
        property color ink: t.lit ? Theme.pickInk : Theme.ink
        width: side; height: side
        AppIcon { visible: !!t.it?.app; app: t.it?.app ?? ""; size: parent.side; anchors.centerIn: parent }
        Glyph { visible: !t.it?.app; name: t.it && !t.it.app ? Tiles.icon(t.it) : ""; size: parent.side; color: parent.ink; anchors.centerIn: parent }
    }
}
