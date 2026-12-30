import QtQuick
import BMC.System
// A second screen was plugged in. Asks what it's for, each time unless told to remember.
Glass {
    id: s
    tint: Theme.panel; radius: 20; width: 620; height: c.implicitHeight + 56
    property bool keep: false
    readonly property var ways: [
        { id: "extend", name: "More room", info: "Windows can move over to it." },
        { id: "mirror", name: "Same picture", info: "Both show the same, for presenting." },
        { id: "only", name: "Only the new one", info: "The laptop’s own screen goes dark." }]
    function choose(how) { if (keep) Pref.newScreen = how; Shell.pane = ""; Shell.useScreen(how) }
    MouseArea { anchors.fill: parent }
    Column {
        id: c
        x: 28; y: 28; width: parent.width - 56; spacing: 8
        T { text: "How do you want to use this screen?"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.6; Accessible.role: Accessible.Heading; Accessible.name: text }
        T { text: (Shell.newScreen?.title || "A new screen") + " is connected."; quiet: true; bottomPadding: 12 }
        Row {
            spacing: 12
            Repeater {
                model: s.ways
                Press {
                    id: w
                    required property var modelData
                    required property int index
                    width: (c.width - 24) / 3; height: 172; radius: 14; label: modelData.name + ". " + modelData.info
                    Component.onCompleted: if (index === 0) forceActiveFocus()
                    onClicked: s.choose(modelData.id)
                    Rectangle { anchors.fill: parent; radius: 14; color: w.hovered ? Theme.fill2 : Theme.fill }
                    Item {      // the laptop, and the new screen beside it
                        x: 16; y: 18; width: parent.width - 32; height: 58
                        component Pic: Rectangle { property bool lit: true; radius: 4; border.width: 2; border.color: Theme.quiet; color: lit ? "transparent" : Theme.fill2; clip: true; opacity: lit ? 1 : .45 }
                        Pic { id: lap; lit: w.modelData.id !== "only"; width: 48; height: 32; y: 24; Rectangle { visible: parent.lit; x: 7; y: 7; width: 20; height: 13; radius: 2; color: Theme.main } }
                        Pic { x: 58; width: 84; height: 56; Rectangle { visible: w.modelData.id !== "extend"; x: 12; y: 12; width: 35; height: 23; radius: 2; color: Theme.main } Rectangle { visible: w.modelData.id === "extend"; x: 28; y: 18; width: 40; height: 24; radius: 2; color: Theme.quiet } }
                    }
                    T { x: 16; y: 92; text: w.modelData.name; font.weight: Font.DemiBold }
                    T { x: 16; y: 113; width: parent.width - 28; text: w.modelData.info; quiet: true; font.pixelSize: 13; wrapMode: Text.WordWrap }
                }
            }
        }
        Item {
            width: parent.width; height: 44
            T { text: "Do this every time"; anchors.verticalCenter: parent.verticalCenter }
            Switch { label: "Do this every time"; on: s.keep; onFlipped: v => s.keep = v; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
        }
    }
}
