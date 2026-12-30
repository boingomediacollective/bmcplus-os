import QtQuick
import BMC.System
import "catalog.js" as Catalog
Column {
    id: p
    property var box
    Component.onCompleted: Share.watching = true
    Component.onDestruction: Share.watching = false

    Item {
        width: parent.width; height: 36
        T { text: "Power"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; anchors.verticalCenter: parent.verticalCenter }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 18
            component Read: Row { property string name; property string text; spacing: 6; T { text: parent.name; quiet: true } T { text: parent.text; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) } }
            Read { name: "Processor"; text: Math.round(Sys.cpu * 100) + "%" }
            Read { visible: Sys.speed > 0; name: "Speed"; text: Sys.speed.toFixed(1) + " GHz" }
            Read { visible: Sys.heat > 0; name: "Heat"; text: Sys.heat + "°C" }
        }
    }
    Item { width: 1; height: 14 }
    Chips { options: [{ id: "auto", name: "Automatic" }, { id: "edit", name: "Edit" }, { id: "render", name: "Render" }, { id: "live", name: "Live" }, { id: "quiet", name: "Quiet" }]; value: Sys.mode; onPicked: id => Sys.mode = id }
    T { topPadding: 8; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: Shell.powerWords[Sys.mode] }

    Item {
        width: parent.width; height: 58
        T { text: "Where it goes"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors { bottom: parent.bottom; bottomMargin: 8 } }
        Btn { visible: Share.changedByHand; label: "Even them out"; anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 4 } onClicked: Share.reset() }
    }
    Rectangle {
        width: parent.width; height: 306; radius: 12; color: Theme.fill; clip: true
        Column {
            visible: Share.apps.length === 0; anchors.centerIn: parent; spacing: 6; width: Math.min(380, parent.width - 40)
            T { text: "No apps open"; font.pixelSize: 16; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter }
            T { quiet: true; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; text: "Open Brave or an app you installed and it gets its own fader here." }
        }
        Flickable {
            anchors { fill: parent; leftMargin: 8; rightMargin: 8 } contentWidth: strips.width; boundsBehavior: Flickable.StopAtBounds; flickableDirection: Flickable.HorizontalFlick
            Row {
                id: strips
                height: parent.height
                Repeater {
                    // The faders stay while the numbers change, so a drag is never cut off.
                    model: Share.apps.length
                    Item {
                        id: s
                        required property int index
                        readonly property var a: Share.apps[index] ?? ({ id: "", level: .5, part: 0, use: 0, memory: 0, held: false })
                        readonly property string name: Shell.app(a.id)?.name ?? a.id
                        width: 128; height: strips.height
                        Rectangle { visible: s.index > 0; width: 1; height: parent.height - 32; y: 16; color: Theme.fill2 }
                        T { y: 14; anchors.horizontalCenter: parent.horizontalCenter; text: s.a.held ? Math.round(s.a.part * 100) + "%" : "–"; font.pixelSize: 22; font.weight: Font.DemiBold; font.letterSpacing: -.4 }
                        Fader {
                            y: 48; x: (parent.width - width) / 2 + 2; enabled: s.a.held; opacity: enabled ? 1 : .4
                            label: s.name + ", " + Math.round(s.a.part * 100) + "% when everything is busy"
                            level: s.a.level; use: s.a.use
                            onMoved: v => Share.setLevel(s.a.id, v)
                        }
                        Row {
                            y: 236; spacing: 7; anchors.horizontalCenter: parent.horizontalCenter
                            AppIcon { app: s.a.id; size: 20; anchors.verticalCenter: parent.verticalCenter }
                            T { text: s.name; font.weight: Font.Medium; width: Math.min(implicitWidth, 88); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                        }
                        T { y: 264; anchors.horizontalCenter: parent.horizontalCenter; quiet: true; font.pixelSize: 13; text: s.a.memory > 0 ? Catalog.size(s.a.memory) + " memory" : "" }
                    }
                }
            }
        }
    }
    T { topPadding: 10; bottomPadding: 4; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap; text: "Raise one app and the others make room. The numbers count when apps compete; an app working alone still gets everything. The blue lights show what each one uses now." }
    Line { title: "Help the app in front"; info: "Whatever you’re looking at counts three times."; Switch { label: "Help the app in front"; on: Share.frontFirst; onFlipped: v => Share.frontFirst = v } }

    Line { title: "Boost editing apps"; info: "Video, photo and audio apps get more power by themselves while you use them or they export."; Switch { label: "Boost editing apps"; on: Care.boost; onFlipped: v => Care.boost = v } }
    Line {
        title: "Pause idle apps when memory runs low"
        info: Care.paused.length ? "Paused now: " + Care.paused.map(id => Shell.app(id)?.name ?? id).join(", ") + ". Click one to go on with it." : "They go on when you click them. Exports and lives are never paused."
        Switch { label: "Pause idle apps when memory runs low"; on: Care.pauses; onFlipped: v => Care.pauses = v }
    }

    T { topPadding: 22; bottomPadding: 2; text: "When you close the lid"; font.pixelSize: 16; font.weight: Font.DemiBold }
    Chips { topPadding: 8; options: [{ id: "busy", name: "Finish work, then sleep" }, { id: "sleep", name: "Sleep" }, { id: "stay", name: "Stay on" }]; value: Care.lid; onPicked: id => Care.lid = id }
    T {
        topPadding: 8; quiet: true; width: parent.width; wrapMode: Text.WordWrap
        text: ({ busy: "While plugged in, exports, uploads and lives finish first. On battery it sleeps right away.", sleep: "It sleeps right away, even during an export.", stay: "It keeps running, even on battery. Don’t put it in a bag like this." })[Care.lid]
    }

    T { topPadding: 22; bottomPadding: 2; text: "Limits"; font.pixelSize: 16; font.weight: Font.DemiBold }
    T { visible: !Sys.hasLimit; topPadding: 6; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "This computer doesn’t let bmcOS change the processor’s speed." }
    Line {
        visible: Sys.hasLimit; first: true; title: "Top speed"
        info: (Sys.limit === 100 ? "No limit" : "Up to " + Sys.limit + "%" + (Sys.topSpeed > 0 ? ", about " + (Sys.topSpeed * Sys.limit / 100).toFixed(1) + " GHz" : "")) + ". Lower runs cooler and quieter."
        Slide { label: "Top speed"; width: 220; value: (Sys.limit - 40) / 60; onMoved: v => Sys.limit = 40 + Math.round(v * 12) * 5 }
    }
    Line { visible: Sys.hasBurst; title: "Short bursts"; info: "Lets the processor go faster for a moment, like when an app opens."; Switch { label: "Short bursts"; on: Sys.burst; onFlipped: v => Sys.burst = v } }
}
