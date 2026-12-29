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
        for (const a of Shell.apps) {
            const open = Shell.isOpen(a.id)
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
                    onClicked: Shell.open(cell.modelData.id)
                    onHoveredChanged: dock.pointed = hovered ? label : dock.pointed === label ? "" : dock.pointed
                    AppIcon {
                        app: cell.modelData.id ?? ""; size: dock.icon; anchors.centerIn: parent
                        transformOrigin: dock.tall ? Item.Left : Item.Bottom
                        scale: b.down ? 1 : b.hovered ? 1.16 : 1
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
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
