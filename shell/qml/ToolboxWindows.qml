import QtQuick
import BMC.System
// Windows installers waiting in Downloads or on the desktop. The Windows layer does the installing.
Column {
    id: w
    readonly property var windows: typeof Windows === "undefined" ? null : Windows
    visible: windows?.available ?? false
    readonly property var waiting: downs.items.concat(desk.items).filter(f => f.kind === "program")
    Browser { id: downs; Component.onCompleted: go(Desk.home + "/Downloads") }
    Browser { id: desk; Component.onCompleted: go(Desk.home + "/Desktop") }
    T { topPadding: 22; bottomPadding: 8; text: "Windows programs"; font.pixelSize: 16; font.weight: Font.DemiBold; font.letterSpacing: -.1 }
    Repeater {
        model: w.waiting.slice(0, 6)
        Line {
            id: l
            required property var modelData
            required property int index
            first: index === 0; title: modelData.name
            Btn { label: "Install"; Accessible.name: "Install " + l.title; onClicked: w.windows.run(l.modelData.path) }
        }
    }
    Rectangle {
        width: parent.width; height: 64; radius: 10; color: Theme.fill
        T { anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; quiet: true; text: w.waiting.length ? "Or drop another installer here." : "Download a program’s Windows installer and it shows up here, or drop one in this box." }
        Spot {
            act: files => {
                const p = Files.locals(files).find(f => Files.kindAt(f) === "program")
                if (p) w.windows.run(p); else Shell.notify("info", "BMC+ Toolbox", "That isn’t a Windows program.")
            }
        }
    }
}
