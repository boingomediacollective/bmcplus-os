import QtQuick
import QtMultimedia
import BMC.System
// Choosing what to capture: a picture or a recording, of an area, one window or the whole screen.
// Pictures are taken from the screen held still; recordings are chosen over the live screen.
FocusScope {
    id: p
    property string picture             // the screen as it was, for pictures
    property var windows: []            // from Programs.windows(), front first, in this screen's own place
    readonly property bool video: Shell.snipVideo
    readonly property string shape: Shell.snipShape
    signal gone()                       // closed without taking anything
    signal took(var what)               // { screen } plus x y w h in parts of 1, or { window }
    focus: true
    MediaDevices { id: gear }

    // The area, with corners to pull.
    property rect box: Qt.rect(0, 0, 0, 0)
    readonly property bool any: shape === "area" && box.width > 0
    property string ratio: "free"
    readonly property real tie: ({ wide: 16 / 9, tall: 9 / 16, square: 1 })[ratio] ?? 0
    property var over: null             // the window under the pointer
    readonly property rect lit: shape === "area" ? box : shape === "window" ? (over ? Qt.rect(over.x, over.y, over.width, over.height) : Qt.rect(0, 0, 0, 0)) : Qt.rect(0, 0, width, height)
    onShapeChanged: { box = Qt.rect(0, 0, 0, 0); over = null }
    onTieChanged: if (any && tie) box = fit(box.x, box.y, box.width, box.width / tie)

    function hold(v, a, b) { return Math.max(a, Math.min(b, v)) }
    function fit(x, y, w, h) {
        w = Math.min(w, p.width); h = Math.min(h, p.height)
        if (tie) { if (w / h > tie) w = h * tie; else h = w / tie }
        return Qt.rect(hold(x, 0, p.width - w), hold(y, 0, p.height - h), w, h)
    }
    function part() { return { x: box.x / width, y: box.y / height, w: box.width / width, h: box.height / height } }
    function take() {
        if (shape === "window") { if (over) took({ window: over.id }); return }
        if (shape === "area" && any) { took(part()); return }
        took({})
    }

    Keys.onEscapePressed: gone()
    Keys.onReturnPressed: take()
    Keys.onEnterPressed: take()
    Keys.onPressed: e => {
        const by = { [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1] }[e.key]
        if (!by) return
        e.accepted = true
        if (shape === "window" && windows.length) { const i = windows.indexOf(over); over = windows[(i + (by[0] + by[1] > 0 ? 1 : windows.length - 1) + (i < 0 && by[0] + by[1] < 0 ? 1 : 0)) % windows.length] }
        else if (any) { const n = e.modifiers & Qt.ShiftModifier ? 1 : 10; box = fit(box.x + by[0] * n, box.y + by[1] * n, box.width, box.height) }
        else if (shape === "area") box = fit(width / 4, height / 4, width / 2, height / 2)
    }

    Image { visible: !p.video; anchors.fill: parent; source: p.picture ? Desk.fileUrl(p.picture) : ""; cache: false; smooth: false }
    component Shade: Rectangle { color: Qt.rgba(.01, .02, .04, .55) }
    Shade { width: parent.width; height: p.lit.width ? p.lit.y : parent.height }
    Shade { y: p.lit.y + p.lit.height; width: parent.width; height: p.lit.width ? parent.height - y : 0 }
    Shade { y: p.lit.y; height: p.lit.height; width: p.lit.x }
    Shade { y: p.lit.y; height: p.lit.height; x: p.lit.x + p.lit.width; width: parent.width - x }
    Rectangle { visible: p.lit.width > 0; x: p.lit.x - 1; y: p.lit.y - 1; width: p.lit.width + 2; height: p.lit.height + 2; color: "transparent"; border.width: 2; border.color: p.video ? "#ff5566" : "#dfe5ef" }

    MouseArea {
        id: m
        anchors.fill: parent; hoverEnabled: true
        property string grip          // new, move, or the sides being pulled: l r t b
        property point from
        property rect was
        cursorShape: p.shape !== "area" ? Qt.PointingHandCursor : ({ move: Qt.SizeAllCursor, l: Qt.SizeHorCursor, r: Qt.SizeHorCursor, t: Qt.SizeVerCursor, b: Qt.SizeVerCursor, lt: Qt.SizeFDiagCursor, rb: Qt.SizeFDiagCursor, rt: Qt.SizeBDiagCursor, lb: Qt.SizeBDiagCursor })[pressed ? grip : near(mouseX, mouseY)] ?? Qt.CrossCursor
        function near(x, y) {
            const b = p.box, d = 12
            if (!p.any || x < b.x - d || x > b.x + b.width + d || y < b.y - d || y > b.y + b.height + d) return "new"
            const g = (Math.abs(x - b.x) < d ? "l" : Math.abs(x - b.x - b.width) < d ? "r" : "") + (Math.abs(y - b.y) < d ? "t" : Math.abs(y - b.y - b.height) < d ? "b" : "")
            return g || "move"
        }
        onPressed: e => { p.forceActiveFocus(); grip = near(e.x, e.y); from = Qt.point(e.x, e.y); was = p.box }
        onPositionChanged: e => {
            if (p.shape === "window") p.over = p.windows.find(w => e.x >= w.x && e.y >= w.y && e.x < w.x + w.width && e.y < w.y + w.height) ?? null
            if (!pressed || p.shape !== "area") return
            const x = p.hold(e.x, 0, p.width), y = p.hold(e.y, 0, p.height), dx = x - from.x, dy = y - from.y
            if (grip === "move") { p.box = p.fit(was.x + dx, was.y + dy, was.width, was.height); return }
            let l = was.x, t = was.y, r = was.x + was.width, b = was.y + was.height
            if (grip === "new") { l = from.x; t = from.y; r = x; b = y }
            else { if (grip.includes("l")) l = x; if (grip.includes("r")) r = x; if (grip.includes("t")) t = y; if (grip.includes("b")) b = y }
            let w = Math.abs(r - l), h = Math.abs(b - t)
            if (p.tie) { if (grip === "t" || grip === "b") w = h * p.tie; else h = w / p.tie; if (h > p.height) { h = p.height; w = h * p.tie } }
            p.box = Qt.rect(p.hold(r < l ? l - w : l, 0, p.width - w), p.hold(b < t || (p.tie && grip.includes("t")) ? (grip === "new" ? from.y : was.y + was.height) - h : t, 0, p.height - h), w, h)
        }
        onReleased: e => {
            if (p.shape === "screen") { p.take(); return }
            if (p.shape === "window") { if (p.over) p.take(); return }
            if (p.box.width < 8 || p.box.height < 8) p.box = Qt.rect(0, 0, 0, 0)
            else if (!p.video && grip === "new") p.take()
        }
    }

    // Corners you can pull.
    Repeater {
        model: p.any && p.video ? [[0, 0], [.5, 0], [1, 0], [0, .5], [1, .5], [0, 1], [.5, 1], [1, 1]] : []
        Rectangle { required property var modelData; width: 12; height: 12; radius: 6; color: "#ffffff"; border.width: 2; border.color: "#ff5566"; x: p.box.x + p.box.width * modelData[0] - 6; y: p.box.y + p.box.height * modelData[1] - 6 }
    }
    Rectangle {
        visible: p.lit.width > 0 && (p.shape === "window" || p.any); radius: 7; color: "#10141f"; width: size.implicitWidth + 20; height: 28
        x: p.hold(p.lit.x, 8, p.width - width - 8); y: p.lit.y > 130 ? p.lit.y - 36 : Math.max(p.lit.y + 10, tools.low ? 0 : 130)
        T { id: size; color: "#f1f4f9"; anchors.centerIn: parent; font.pixelSize: 13; font.weight: Font.Medium; text: p.shape === "window" ? p.over?.name || "Window" : Math.round(p.box.width * Screen.devicePixelRatio) + " × " + Math.round(p.box.height * Screen.devicePixelRatio) }
    }

    // What to do next, for a recording.
    Btn {
        id: go
        visible: p.video && (p.any || p.shape === "screen") && !m.pressed; big: true; icon: "record"
        label: p.shape === "screen" ? "Record the whole screen" : "Start recording"; onClicked: p.take()
        x: p.shape === "screen" ? (p.width - width) / 2 : p.hold(p.box.x + (p.box.width - width) / 2, 8, p.width - width - 8)
        y: p.shape === "screen" ? (p.height - height) / 2 : p.box.y + p.box.height + 60 < p.height ? p.box.y + p.box.height + 16 : p.box.y + p.box.height - 60
        main: true
    }
    Rectangle {
        visible: !p.any && !go.visible && !(p.shape === "window" && p.over); radius: 10; color: "#10141f"; border.color: Qt.rgba(1, 1, 1, .13); width: tx.implicitWidth + 36; height: 44; anchors.centerIn: parent
        T { id: tx; color: "#f1f4f9"; anchors.centerIn: parent; text: p.shape === "area" ? "Drag over the part you want." : p.shape === "screen" ? "Click anywhere to take the picture." : p.windows.length ? "Point at a window and click it." : "No windows are open." }
    }

    // The tools.
    component Tool: Press {
        id: t
        property string icon
        property bool on: false
        property bool wide: true
        width: row.implicitWidth + 24; height: 40; radius: 9
        Accessible.checkable: true; Accessible.checked: on
        Rectangle { anchors.fill: parent; radius: 9; color: t.on ? Theme.on : t.hovered ? Qt.rgba(1, 1, 1, .11) : "transparent" }
        Row {
            id: row; anchors.centerIn: parent; spacing: 8
            Glyph { name: t.icon; size: 18; color: t.on ? Theme.pickInk : "#f1f4f9"; anchors.verticalCenter: parent.verticalCenter }
            T { visible: t.wide; text: t.label; font.weight: Font.Medium; color: t.on ? Theme.pickInk : "#f1f4f9"; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    component Split: Rectangle { width: 1; height: 24; color: Qt.rgba(1, 1, 1, .13); anchors.verticalCenter: parent.verticalCenter }
    Rectangle {
        id: tools
        // Out of the way when the area is dragged under it.
        readonly property bool low: p.any && p.box.y < 90 && p.box.y + p.box.height < p.height - 90
        anchors.horizontalCenter: parent.horizontalCenter
        y: low ? p.height - height - 24 : 20
        opacity: m.pressed && p.shape === "area" ? .25 : 1
        width: line.implicitWidth + 16; height: 56 + (more.visible ? 46 : 0); radius: 16; color: "#10141f"; border.color: Qt.rgba(1, 1, 1, .13)
        Behavior on opacity { NumberAnimation { duration: Theme.quick } }
        NumberAnimation on scale { from: .96; to: 1; duration: Theme.quick; easing.type: Easing.OutCubic }
        MouseArea { anchors.fill: parent }
        Row {
            id: line; x: 8; y: 8; spacing: 4
            Tool { icon: "camera"; label: "Picture"; on: !p.video; onClicked: Shell.snipVideo = false }
            Tool { icon: "video"; label: "Video"; on: p.video; onClicked: Shell.snipVideo = true }
            Split {}
            Tool { icon: "crop"; label: "Area"; on: p.shape === "area"; onClicked: Shell.snipShape = "area" }
            Tool { icon: "window"; label: "Window"; on: p.shape === "window"; onClicked: Shell.snipShape = "window" }
            Tool { icon: "desktop"; label: "Whole screen"; on: p.shape === "screen"; onClicked: Shell.snipShape = "screen" }
            Split {}
            Tool {
                readonly property int n: p.video ? Shell.snipCount : Shell.snipWait
                icon: "clock"; label: n ? n + " s" : "No wait"; Accessible.name: "Wait before it starts: " + (n ? n + " seconds" : "none"); Accessible.checkable: false
                onClicked: { const next = ({ 0: 3, 3: 5, 5: 10, 10: 0 })[n] ?? 0; if (p.video) Shell.snipCount = next; else Shell.snipWait = next }
            }
            Tool { icon: "close"; label: "Close"; wide: false; Accessible.checkable: false; onClicked: p.gone() }
        }
        Row {
            id: more; visible: p.video; x: 8; y: 54; spacing: 4
            Tool { icon: Shell.recSound ? "sound" : "mute"; label: Shell.recSound ? "Computer sound on" : "Computer sound off"; onClicked: Shell.recSound = !Shell.recSound }
            Tool {
                visible: gear.audioInputs.length > 0
                // Off, then each microphone in turn.
                readonly property var ids: [""].concat(gear.audioInputs.map(d => "" + d.id))
                readonly property int at: Shell.recMic === "default" ? 1 + Math.max(0, gear.audioInputs.findIndex(d => d.isDefault)) : Math.max(0, ids.indexOf(Shell.recMic))
                icon: "mic"; label: at && gear.audioInputs.length ? gear.audioInputs[at - 1].description.slice(0, 26) : "Microphone off"; onClicked: Shell.recMic = ids[(at + 1) % ids.length]
            }
            Split { visible: p.shape === "area" }
            Repeater {
                model: p.shape === "area" ? [["free", "Any shape"], ["wide", "16:9"], ["tall", "9:16"], ["square", "1:1"]] : []
                Tool { required property var modelData; width: 20 + name.implicitWidth; label: modelData[1]; on: p.ratio === modelData[0]; wide: false; onClicked: p.ratio = modelData[0]; T { id: name; text: parent.label; font.weight: Font.Medium; color: parent.on ? Theme.pickInk : "#f1f4f9"; anchors.centerIn: parent } }
            }
        }
    }
}
