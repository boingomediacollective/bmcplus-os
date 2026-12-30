import QtQuick
import BMC.System
// The dock itself. Its window (or the setup preview) decides where it sits.
Glass {
    id: dock
    property bool preview: false
    property string pointed             // the name to show, and the middle of its icon along the dock
    property real pointedAt: 0
    property int hot: -1                // the cell under the pointer
    readonly property bool tall: Shell.dockLeft
    readonly property real unit: Shell.dockSize / 100
    // Kept apps in your own order, then whatever else is open, then files and folders you keep here.
    readonly property var shown: {
        const out = [], now = openCount
        const gap = () => { if (out.length && !out[out.length - 1].gap) out.push({ id: "|", gap: true }) }
        for (const id of Shell.docked) {
            if (id === "|") { gap(); continue }
            const a = Shell.app(id)
            if (a && (preview || !Pref.dockAlone || Shell.isOpen(id))) out.push(a)
        }
        const more = Shell.apps.filter(a => a.id !== "trash" && !Shell.docked.includes(a.id) && Shell.isOpen(a.id))
        if (more.length) { gap(); out.push(...more) }
        if (!preview && Shell.pins.length) { gap(); for (const p of Shell.pins) out.push({ id: "", pin: p, name: p.split("/").pop(), kind: Files.kindAt(p) || "other" }) }
        if (out.length && out[out.length - 1].gap) out.pop()
        return out
    }
    property var openCount: [Shell.openApps.count, Programs.open]
    readonly property int icon: Math.round(50 * unit)
    radius: 20 * unit
    bare: !Pref.dockGlass
    live: !preview
    width: tall ? 70 * unit : flow.implicitWidth + 20 * unit
    height: tall ? flow.implicitHeight + 20 * unit : 70 * unit
    // A file dropped on an app that can show it opens there. Anywhere else, the dock keeps it.
    readonly property var takes: ({ pdf: ["pdf"], calendar: ["calendar"], fonts: ["font"], photos: ["picture"], player: ["video", "sound"], text: ["text"], brave: ["pdf", "picture", "text"] })
    function dropped(id, files) {
        const paths = Files.locals(files)
        const fits = paths.length > 0 && paths.every(p => (takes[id] ?? []).includes(Files.kindAt(p)))
        if (!fits) Shell.pin(paths)
        else if (id === "brave") { if (Programs.has("brave")) Programs.start("brave", paths.map(p => Desk.fileUrl(p))) }
        else for (const p of id === "text" ? paths : [paths[0]]) Shell.openWith(id, p)
    }

    // Moving an icon: it lifts off, a line shows where it lands, and far from the dock means taking it out.
    property var carried: null
    property int landing: -1
    property bool away: false
    readonly property bool canLeave: carried !== null && (carried.pin !== undefined || Shell.docked.includes(carried.id))
    readonly property bool dragging: whole.containsDrag || overCell > 0 || carried !== null || menu.visible
    property int overCell: 0
    function middle(i) { const c = icons.itemAt(i); return c ? (tall ? c.y + c.height / 2 : c.x + c.width / 2) : 0 }
    function carry(i, at) {
        const p = tall ? at.y - flow.y : at.x - flow.x
        away = tall ? at.x > width + 70 : at.y < -70
        const alike = j => !!shown[j]?.pin === !!carried.pin
        let to = 0
        while (to < shown.length && middle(to) < p) to++
        while (to > 0 && !alike(to - 1) && !alike(to)) to--      // pins stay with pins, apps with apps
        landing = away || !canLeave ? -1 : to
        ghost.x = Math.max(0, Math.min(width - ghost.width, at.x - ghost.width / 2)); ghost.y = tall ? at.y - ghost.height / 2 : Math.max(-40, at.y - ghost.height / 2)
    }
    function settle(i) {
        const c = carried, to = landing, out = away && canLeave
        carried = null; landing = -1; away = false
        if (!c) return
        if (out) { c.pin ? Shell.unpin(c.pin) : Shell.undock(c.id); return }
        if (to < 0 || to === i || to === i + 1) return
        const next = shown[to]
        if (c.pin) { const l = Shell.pins.filter(p => p !== c.pin); const at = next?.pin ? l.indexOf(next.pin) : l.length; l.splice(at, 0, c.pin); Shell.pins = l; return }
        // The list may hold apps that aren't here right now, so place it by its new neighbour, not by number.
        const l = Shell.docked.filter(x => x !== c.id)
        const before = shown.slice(0, to).filter(x => x.id !== c.id).pop()
        let at = 0
        if (before?.gap) { let gaps = shown.slice(0, to).filter(x => x.gap).length; at = 0; while (at < l.length && gaps > 0) if (l[at++] === "|") gaps-- }
        else if (before) at = l.indexOf(before.id) + 1
        l.splice(at, 0, c.id)
        Shell.docked = l
    }

    Spot { id: whole; enabled: !dock.preview; radius: dock.radius; act: files => dock.dropped("", files) }
    Pop { id: menu }
    TapHandler {
        enabled: !dock.preview; acceptedButtons: Qt.RightButton
        onTapped: if (dock.hot < 0) menu.show([{ name: "Slide away for windows", on: Shell.dockHides, icon: "dock", go: () => Shell.dockHides = !Shell.dockHides },
            { name: Shell.dockLeft ? "Move to the bottom" : "Move to the left", icon: "desktop", go: () => Shell.dockLeft = !Shell.dockLeft }, { line: true },
            { name: "Dock settings", icon: "sliders", go: () => Shell.open("settings", "dock") }], dock.beside(dock.tall ? point.position.y : point.position.x))
    }
    function beside(at) { return tall ? { beside: width + 10, y: at } : { x: at, above: -10 } }
    function choices(d) {
        if (d.pin) return [{ name: "Open", icon: "files", go: () => Shell.openPin(d.pin) }, { name: "Show in Files", icon: "search", go: () => Shell.reveal(d.pin) }, { line: true }, { name: "Remove from the dock", icon: "close", go: () => Shell.unpin(d.pin) }]
        const open = Shell.isOpen(d.id), more = ["files", "text", "brave", "terminal"].includes(d.id) || Programs.has(d.id)
        return [{ name: open ? "Show" : "Open", icon: "up", go: () => Shell.open(d.id) },
            more && open ? { name: "New window", icon: "window", go: () => Shell.another(d.id) } : null,
            d.id === "recorder" ? null : { line: true },
            Shell.docked.includes(d.id) ? { name: "Remove from the dock", icon: "close", go: () => Shell.undock(d.id) } : { name: "Keep in the dock", icon: "dock", go: () => Shell.dockIn(d.id) },
            open ? { name: "Quit", icon: "power", go: () => Shell.quit(d.id) } : null]
    }

    Grid {
        id: flow
        anchors.centerIn: parent
        rows: dock.tall ? 99 : 1; columns: dock.tall ? 1 : 99
        spacing: Pref.dockGap * dock.unit
        horizontalItemAlignment: Grid.AlignHCenter; verticalItemAlignment: Grid.AlignVCenter
        Repeater {
            id: icons
            model: (dock.openCount, dock.shown)
            Item {
                id: cell
                required property var modelData
                required property int index
                readonly property bool gap: modelData.gap === true
                width: gap && !dock.tall ? 13 * dock.unit : dock.icon + 8 * dock.unit
                height: gap && dock.tall ? 13 * dock.unit : dock.icon + 8 * dock.unit
                opacity: dock.carried && dock.carried === modelData ? .3 : 1
                Rectangle { visible: cell.gap; anchors.centerIn: parent; width: dock.tall ? 42 * dock.unit : 1; height: dock.tall ? 1 : 42 * dock.unit; color: Theme.fill2 }
                Press {
                    id: b
                    anchors.fill: parent; visible: !cell.gap; enabled: !dock.preview; activeFocusOnTab: !dock.preview
                    radius: 13; ringInside: true
                    label: cell.modelData.name ?? ""
                    onClicked: cell.modelData.pin ? Shell.openPin(cell.modelData.pin) : Shell.open(cell.modelData.id)
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: menu.show(dock.choices(cell.modelData), dock.beside(dock.pointedAt)) }
                    TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: if (!cell.modelData.pin) Shell.another(cell.modelData.id) }
                    DragHandler {
                        id: pull; target: null
                        onActiveChanged: { if (active) { dock.carried = cell.modelData; dock.pointed = "" } else dock.settle(cell.index) }
                        onCentroidChanged: if (active && dock.carried) dock.carry(cell.index, cell.mapToItem(dock, centroid.position.x, centroid.position.y))
                    }
                    Spot {
                        enabled: !dock.preview && (cell.modelData.kind === "folder" || cell.modelData.id in dock.takes); radius: 13
                        to: cell.modelData.pin ?? ""; act: cell.modelData.pin ? undefined : files => dock.dropped(cell.modelData.id, files)
                        onContainsDragChanged: dock.overCell += containsDrag ? 1 : -1
                        Component.onDestruction: if (containsDrag) dock.overCell--
                    }
                    onHoveredChanged: {
                        if (hovered && !dock.carried) { const c = cell.mapToItem(dock, cell.width / 2, cell.height / 2); dock.pointedAt = dock.tall ? c.y : c.x; dock.pointed = label; dock.hot = cell.index }
                        else if (dock.hot === cell.index) { dock.pointed = ""; dock.hot = -1 }
                    }
                    Item {
                        id: face
                        width: dock.icon; height: dock.icon; anchors.centerIn: parent
                        transformOrigin: dock.tall ? Item.Left : Item.Bottom
                        scale: b.down ? .94 : !Shell.dockGrows ? 1 : dock.hot === cell.index ? Pref.dockGrow / 100 : Theme.full && dock.hot >= 0 && Math.abs(dock.hot - cell.index) === 1 ? 1 + (Pref.dockGrow - 100) / 280 : 1
                        Behavior on scale { NumberAnimation { duration: Math.min(130, Theme.quick); easing.type: Easing.OutCubic } }
                        FileFace { visible: !!cell.modelData.pin; kind: cell.modelData.kind ?? ""; path: cell.modelData.pin ?? ""; name: cell.modelData.name ?? ""; size: dock.icon * .86; anchors.centerIn: parent }
                        AppIcon { visible: !cell.modelData.pin; app: cell.modelData.id && !cell.gap ? cell.modelData.id : ""; size: dock.icon; anchors.centerIn: parent }
                        // Hops while the app is on its way.
                        transform: Translate { id: hop }
                        SequentialAnimation {
                            running: Shell.starting === cell.modelData.id && !cell.gap && !!cell.modelData.id; loops: Animation.Infinite
                            NumberAnimation { target: hop; property: dock.tall ? "x" : "y"; to: dock.tall ? 12 : -12; duration: 260; easing.type: Easing.OutQuad }
                            NumberAnimation { target: hop; property: dock.tall ? "x" : "y"; to: 0; duration: 260; easing.type: Easing.InQuad }
                            onRunningChanged: if (!running) { hop.x = 0; hop.y = 0 }
                        }
                    }
                    Rectangle {
                        visible: Pref.dockDots && (dock.openCount, !cell.gap && Shell.isOpen(cell.modelData.id ?? ""))
                        width: 4; height: 4; radius: 2; color: Theme.ink
                        x: dock.tall ? -3 : (parent.width - 4) / 2; y: dock.tall ? (parent.height - 4) / 2 : parent.height + 1
                    }
                }
            }
        }
    }
    Rectangle {
        visible: dock.landing >= 0; color: Theme.on; radius: 2
        readonly property real at: dock.landing < dock.shown.length ? (dock.tall ? icons.itemAt(dock.landing)?.y ?? 0 : icons.itemAt(dock.landing)?.x ?? 0) - 2 * dock.unit : (dock.tall ? flow.height : flow.width) + 2 * dock.unit
        width: dock.tall ? dock.icon : 3; height: dock.tall ? 3 : dock.icon
        x: dock.tall ? (dock.width - width) / 2 : flow.x + at - 1.5; y: dock.tall ? flow.y + at - 1.5 : (dock.height - height) / 2
    }
    Item {
        id: ghost
        visible: dock.carried !== null; width: dock.icon; height: dock.icon; z: 9; opacity: dock.away && dock.canLeave ? .45 : .92; scale: 1.1
        AppIcon { visible: !dock.carried?.pin; app: dock.carried?.id ?? ""; size: dock.icon }
        FileFace { visible: !!dock.carried?.pin; kind: dock.carried?.kind ?? ""; path: dock.carried?.pin ?? ""; name: dock.carried?.name ?? ""; size: dock.icon * .86; anchors.centerIn: parent }
    }
}
