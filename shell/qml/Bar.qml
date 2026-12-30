import QtQuick
import BMC.System
// The top bar, joined to the top of the screen.
Glass {
    id: bar
    property date now: new Date()
    live: true
    readonly property bool flat: Shell.filled || Pref.barShape === "full"
    readonly property bool floats: !flat && Pref.barShape === "floating"
    radius: flat ? 0 : Theme.r(14); topLeftRadius: floats ? radius : 0; topRightRadius: floats ? radius : 0
    Timer { interval: 1000; running: true; repeat: true; onTriggered: { const n = new Date(); if (Pref.barSeconds || n.getMinutes() !== bar.now.getMinutes()) bar.now = n } }
    component Tab: Press {
        property bool open: false
        height: 32; anchors.verticalCenter: parent.verticalCenter
        Rectangle { anchors.fill: parent; radius: 7; color: parent.hovered || parent.open ? Theme.fill2 : "transparent" }
    }
    Row {
        x: 6; height: parent.height; spacing: 10
        Tab {
            label: "BMC+ menu"; width: 76; open: Shell.pane === "menu"; onClicked: Shell.toggle("menu")
            Image { source: Theme.pic("logo/bmc-plus" + (Theme.light ? "-ink" : "") + ".png"); width: 56; height: width * 1526 / 4887; anchors.centerIn: parent; mipmap: true }
        }
        T { visible: Pref.barApp; text: Shell.frontName; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
    }
    Press {
        id: find
        visible: Pref.barSearch; label: "Search"; anchors.centerIn: parent; width: Math.min(420, bar.width * .3); height: 30; radius: 8
        onClicked: Shell.toggle("find")
        Rectangle { anchors.fill: parent; radius: 8; color: find.hovered ? Theme.fill2 : Theme.fill }
        Row { x: 14; spacing: 10; anchors.verticalCenter: parent.verticalCenter; Glyph { name: "search"; size: 16; anchors.verticalCenter: parent.verticalCenter } T { text: "Search"; quiet: true } }
    }
    Row {
        anchors { right: parent.right; rightMargin: 8 } height: parent.height; spacing: 4
        Tab {
            visible: Capture.recording || Capture.finishing
            label: Capture.finishing ? "Saving the recording" : "Stop recording"; width: rr.implicitWidth + 20; onClicked: if (Capture.recording) Capture.stopRecording()
            Row {
                id: rr; anchors.centerIn: parent; spacing: 8
                Rectangle { width: 10; height: 10; radius: Capture.recording ? 5 : 2; color: "#ff3448"; anchors.verticalCenter: parent.verticalCenter }
                T { text: Capture.finishing ? "Saving…" : Math.floor(Capture.seconds / 60) + ":" + ("0" + Capture.seconds % 60).slice(-2); font.weight: Font.Medium }
            }
        }
        Tab {
            id: pw
            visible: Pref.barPower
            readonly property var names: ({ auto: "Automatic", edit: "Edit", render: "Render", live: "Live", quiet: "Quiet" })
            label: "Power: " + names[Sys.mode]; width: pr.implicitWidth + 20; open: Shell.pane === "power"; onClicked: Shell.toggle("power")
            Row {
                id: pr; anchors.centerIn: parent; spacing: 10
                Row {
                    spacing: 4; anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: [Sys.cpu, Sys.gpu, Sys.memTotal ? Sys.memUsed / Sys.memTotal : 0]
                        Rectangle {
                            required property real modelData
                            width: 6; height: 22; radius: 3; color: Theme.fill2
                            Rectangle { width: 6; radius: 3; anchors.bottom: parent.bottom; height: Math.max(3, parent.modelData * 22); color: Theme.main; Behavior on height { NumberAnimation { duration: Theme.slow } } }
                        }
                    }
                }
                T { text: pw.names[Sys.mode]; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
            }
        }
        Repeater {   // controls the person put here
            model: Shell.barControls
            Tab {
                id: extra
                required property string modelData
                readonly property var it: Tiles.find(modelData)
                visible: Tiles.works(it); width: 34; label: (it?.name ?? "") + (it?.state && it.state() ? ", " + it.state() : "")
                onClicked: it.slide || !it.tap ? Shell.toggle("quick") : it.tap()
                Rectangle { visible: !!extra.it?.on && extra.it.on() && !extra.it.slide; anchors { bottom: parent.bottom; bottomMargin: 2; horizontalCenter: parent.horizontalCenter } width: 12; height: 3; radius: 2; color: Theme.on }
                AppIcon { visible: !!extra.it?.app; app: extra.it?.app ?? ""; size: 20; anchors.centerIn: parent }
                Glyph { visible: !extra.it?.app; name: extra.it && !extra.it.app ? Tiles.icon(extra.it) : ""; anchors.centerIn: parent }
            }
        }
        Tab {
            label: "Notifications"; width: 36; open: Shell.pane === "notes"; onClicked: Shell.toggle("notes")
            Glyph { name: "bell"; anchors.centerIn: parent }
            Rectangle { visible: Shell.unseen; width: 8; height: 8; radius: 4; color: "#ff6b7a"; x: 22; y: 5 }
        }
        Tab {
            label: "Control center"; width: st.implicitWidth + 18; open: Shell.pane === "quick"; onClicked: Shell.toggle("quick")
            Row {
                id: st; anchors.centerIn: parent; spacing: 10
                Glyph { name: Net.wired ? "cable" : Net.current ? "wifi" : "wifi-off"; anchors.verticalCenter: parent.verticalCenter; opacity: Net.online ? 1 : .6 }
                Glyph { name: Audio.muted || !Audio.available ? "mute" : "sound"; anchors.verticalCenter: parent.verticalCenter; opacity: Audio.available ? 1 : .6 }
                Row {
                    visible: Sys.hasBattery; spacing: 6; anchors.verticalCenter: parent.verticalCenter
                    Item {
                        width: 23; height: 12; anchors.verticalCenter: parent.verticalCenter
                        Rectangle { width: 20; height: 12; radius: 3; color: "transparent"; border.width: 1.5; border.color: Theme.ink }
                        Rectangle { x: 3; y: 3; height: 6; radius: 1; width: Math.max(1, 14 * Sys.battery / 100); color: Sys.charging ? Theme.good : Sys.battery <= Pref.lowAt ? "#ff6b7a" : Theme.ink }
                        Rectangle { x: 21; y: 4; width: 2; height: 4; radius: 1; color: Theme.ink }
                    }
                    T { visible: Pref.barPercent; text: Sys.battery + "%" }
                }
            }
        }
        T { text: ({ none: "", day: Qt.formatDate(bar.now, "ddd "), date: Qt.formatDate(bar.now, "ddd ") + Shell.day(bar.now, true) + "  " })[Pref.barDate] + Qt.formatTime(bar.now, (Shell.clock24 ? "HH:mm" : "h:mm") + (Pref.barSeconds ? ":ss" : "") + (Shell.clock24 ? "" : " AP")); font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter; rightPadding: 8; leftPadding: 4 }
    }
}
