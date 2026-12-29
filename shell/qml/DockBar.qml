import QtQuick
import BMC.System
// The dock itself. Its window (or the setup preview) decides where it sits.
Glass {
    id: dock
    property bool preview: false
    property string pointed
    readonly property bool tall: Shell.dockLeft
    readonly property real unit: Shell.dockSize / 100
    readonly property var shown: {
        const out = []
        let last = -1
        const addPins = () => {
            if (dock.preview || !Shell.pins.length) return
            if (last >= 0) out.push({ gap: true })
            for (const p of Shell.pins) out.push({ id: "", pin: p, name: p.split("/").pop(), kind: Files.kindAt(p) || "other" })
            last = 2.5
        }
        for (const a of Shell.apps) {
            const open = Shell.isOpen(a.id)
            if (a.group === 3) addPins()
            if (a.id === "trash" || !(Shell.docked.includes(a.id) || open)) continue
            if (last >= 0 && a.group !== last) out.push({ gap: true })
            out.push(a); last = a.group
        }
        return out
    }
    property var openCount: [Shell.openApps.count, Programs.open]
    readonly property int icon: Math.round(50 * unit)
    radius: 20 * unit
    live: !preview
    width: tall ? 70 * unit : flow.implicitWidth + 20 * unit
    height: tall ? flow.implicitHeight + 20 * unit : 70 * unit
    // A file dropped on an app that can show it opens there. Anywhere else, the dock keeps it.
    readonly property var takes: ({ photos: ["picture"], player: ["video", "sound"], text: ["text"], brave: ["pdf", "picture", "text"] })
    function dropped(id, files) {
        const paths = Files.locals(files)
        const fits = paths.length > 0 && paths.every(p => (takes[id] ?? []).includes(Files.kindAt(p)))
        if (!fits) Shell.pin(paths)
        else if (id === "brave") { if (Programs.has("brave")) Programs.start("brave", paths.map(p => Desk.fileUrl(p))) }
        else for (const p of id === "text" ? paths : [paths[0]]) Shell.openWith(id, p)
    }
    Spot { id: whole; enabled: !dock.preview; radius: dock.radius; act: files => dock.dropped("", files) }
    readonly property bool dragging: whole.containsDrag || overCell > 0
    property int overCell: 0
    Grid {
        id: flow
        anchors.centerIn: parent
        rows: dock.tall ? 99 : 1; columns: dock.tall ? 1 : 99
        spacing: 4 * dock.unit
        horizontalItemAlignment: Grid.AlignHCenter; verticalItemAlignment: Grid.AlignVCenter
        Repeater {
            model: (dock.openCount, dock.shown)
            Item {
                id: cell
                required property var modelData
                readonly property bool gap: modelData.gap === true
                width: gap && !dock.tall ? 13 * dock.unit : dock.icon + 8 * dock.unit
                height: gap && dock.tall ? 13 * dock.unit : dock.icon + 8 * dock.unit
                Rectangle { visible: cell.gap; anchors.centerIn: parent; width: dock.tall ? 42 * dock.unit : 1; height: dock.tall ? 1 : 42 * dock.unit; color: Theme.fill2 }
                Press {
                    id: b
                    anchors.fill: parent; visible: !cell.gap; enabled: !dock.preview; activeFocusOnTab: !dock.preview
                    radius: 13; ringInside: true
                    label: cell.modelData.name ?? ""
                    onClicked: cell.modelData.pin ? Shell.openPin(cell.modelData.pin) : Shell.open(cell.modelData.id)
                    TapHandler { enabled: !!cell.modelData.pin; acceptedButtons: Qt.RightButton; onTapped: Shell.unpin(cell.modelData.pin) }
                    Spot {
                        enabled: !dock.preview && (cell.modelData.kind === "folder" || cell.modelData.id in dock.takes); radius: 13
                        to: cell.modelData.pin ?? ""; act: cell.modelData.pin ? undefined : files => dock.dropped(cell.modelData.id, files)
                        onContainsDragChanged: dock.overCell += containsDrag ? 1 : -1
                        Component.onDestruction: if (containsDrag) dock.overCell--
                    }
                    FileFace { visible: !!cell.modelData.pin; kind: cell.modelData.kind ?? ""; path: cell.modelData.pin ?? ""; name: cell.modelData.name ?? ""; size: dock.icon * .86; anchors.centerIn: parent }
                    onHoveredChanged: dock.pointed = hovered ? label : dock.pointed === label ? "" : dock.pointed
                    AppIcon {
                        app: cell.modelData.id ?? ""; size: dock.icon; anchors.centerIn: parent
                        transformOrigin: dock.tall ? Item.Left : Item.Bottom
                        scale: b.down ? 1 : b.hovered && Shell.dockGrows ? 1.16 : 1
                        Behavior on scale { NumberAnimation { duration: Math.min(140, Theme.quick); easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        visible: (dock.openCount, Shell.isOpen(cell.modelData.id ?? ""))
                        width: 4; height: 4; radius: 2; color: Theme.ink
                        x: dock.tall ? -3 : (parent.width - 4) / 2; y: dock.tall ? (parent.height - 4) / 2 : parent.height + 1
                    }
                }
            }
        }
    }
}
