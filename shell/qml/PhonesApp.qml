import QtQuick
import QtMultimedia
import BMC.System
import "catalog.js" as Catalog
import "phones.js" as Words
// Phones: put files on a phone, get them from one, or use one as the laptop's camera.
FocusScope {
    id: a
    readonly property string title: "Phones"
    readonly property string page: Shell.phonesPage
    readonly property var cam: Phones.camera
    readonly property var tray: Shell.phoneFiles
    property string words                    // a link or message, kept when the page changes
    readonly property string note: words.trim()
    readonly property bool ready: tray.length > 0 || note !== ""
    readonly property bool strange: Guard.answering && !!Guard.network.id && !Guard.home     // the firewall keeps phones out here
    readonly property bool inUse: (Window.window?.visible ?? false) && Window.window.visibility !== Window.Minimized
    focus: true
    onInUseChanged: Phones.look(inUse)
    Component.onCompleted: Phones.look(true)
    Component.onDestruction: Phones.look(false)
    function send(id, paths) {
        const l = paths ?? tray
        if (!l.length && !note) { choose.open(Desk.home + "/Pictures"); return }
        Phones.send(id, l, l.length ? "" : note)
        if (!paths) { l.length ? Shell.phoneFiles = [] : words = "" }
    }
    function add(paths) { if (paths.length) Shell.phoneFiles = tray.concat(paths.filter(p => !tray.includes(p))) }

    SidePane {
        id: side; width: 196
        Column { width: parent.width; spacing: 2
            SideTab { label: "Files"; icon: "up"; side: Phones.moving ? "…" : ""; on: a.page === "send"; onClicked: Shell.phonesPage = "send" }
            SideTab { label: "Phone camera"; icon: "camera"; side: a.cam.on ? "On" : ""; on: a.page === "camera"; onClicked: Shell.phonesPage = "camera" }
        }
        SideTab { label: "Phone settings"; icon: "gear"; anchors.bottom: parent.bottom; onClicked: Shell.open("settings", "phones") }
    }
    Flickable {
        id: view
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom } clip: true; contentHeight: col.implicitHeight + 48; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            x: 28; y: 24; width: parent.width - 56; spacing: 14

            // Said once, above both pages, because neither works without it.
            Rectangle {
                visible: a.strange || Phones.problem === "offline"; width: parent.width; height: sw.implicitHeight + 32; radius: Theme.r(12); color: Theme.fill2
                Glyph { id: sg; name: a.strange ? "shield" : "wifi"; size: 22; x: 18; anchors.verticalCenter: parent.verticalCenter }
                T { id: sw; x: 54; width: parent.width - x - (home.visible ? home.width + 30 : 18); wrapMode: Text.WordWrap; anchors.verticalCenter: parent.verticalCenter
                    text: !a.strange ? "You’re offline. Join the Wi-Fi your phone is on."
                        : Guard.network.open ? Guard.network.name + " has no password, so the firewall keeps phones out. Use Wi-Fi with a password, or your phone’s hotspot."
                        : "The firewall keeps phones out on " + Guard.network.name + ", because it isn’t marked as your home network." }
                Btn { id: home; visible: a.strange && !Guard.network.open; main: true; label: "This is home"; onClicked: Guard.setHome(true); anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter } }
            }
            Loader { width: parent.width; sourceComponent: a.page === "camera" ? camera : files }
        }
    }
    PicChooser { id: choose; many: true; kinds: ["picture", "video", "sound", "pdf", "text", "zip", "file", "program", "font", "calendar"]; title: "Choose files"; yes: "Add"; onPicked: l => a.add(l) }

    Component {
        id: files
        Column {
            spacing: 14
            T { text: "Send to a phone"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5 }

            // What is going
            Rectangle {
                id: box
                width: parent.width; height: 122; radius: Theme.r(14); color: Theme.fill
                border.width: 1; border.color: Theme.ring
                Row {
                    id: faces; visible: a.tray.length > 0; x: 24; spacing: 6; anchors.verticalCenter: parent.verticalCenter
                    Repeater { model: a.tray.slice(0, 3); FileFace { required property string modelData; required property int index; size: 62; kind: Files.kindAt(modelData); path: modelData; name: modelData.split("/").pop(); rotation: [-4, 3, -2][index] } }
                }
                Column {
                    visible: a.tray.length > 0; x: faces.x + faces.width + 20; width: parent.width - x - 60; spacing: 3; anchors.verticalCenter: parent.verticalCenter
                    T { text: a.tray.length === 1 ? a.tray[0].split("/").pop() : a.tray.length + " things to send"; font.pixelSize: 17; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideMiddle }
                    T { text: Phones.near.length ? "Now pick a phone below." : "Waiting for a phone to show up."; quiet: true; width: parent.width; elide: Text.ElideRight }
                }
                IconBtn { visible: a.tray.length > 0; icon: "close"; label: "Take them off"; onClicked: Shell.phoneFiles = []; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } }
                Column {
                    visible: a.tray.length === 0; anchors.centerIn: parent; width: parent.width - 40; spacing: 10
                    T { text: "Drop files or folders here"; font.pixelSize: 17; font.weight: Font.Medium; anchors.horizontalCenter: parent.horizontalCenter }
                    Row { spacing: 8; anchors.horizontalCenter: parent.horizontalCenter
                        Btn { label: "Choose files"; height: 36; anchors.verticalCenter: parent.verticalCenter; onClicked: choose.open(Desk.home + "/Pictures") }
                        T { text: "or"; quiet: true; anchors.verticalCenter: parent.verticalCenter }
                        Field { width: 250; height: 36; big: 14; label: "A link or message to send"; hint: "Type a link or message"; input.maximumLength: 4000; id: wf; Component.onCompleted: text = a.words; onTextChanged: a.words = text; Connections { target: a; function onWordsChanged() { if (!a.words) wf.text = "" } } } }
                }
                Spot { radius: box.radius; act: f => a.add(Files.locals(f)) }
            }

            // Where to
            Item { width: parent.width; height: 32
                T { text: "Phones nearby"; quiet: true; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                Btn { visible: Phones.near.length > 0 || Phones.knocking; enabled: !Phones.knocking; label: Phones.knocking ? "Looking…" : "Look again"; onClicked: Phones.knock(); anchors { right: parent.right; verticalCenter: parent.verticalCenter } } }
            Flow {
                visible: Phones.near.length > 0; width: parent.width; spacing: 12
                Repeater {
                    model: Phones.near
                    Press {
                        id: ph
                        required property var modelData
                        readonly property var busy: Phones.moves.find(m => m.out && m.who === modelData.name && (m.state === "asking" || m.state === "going")) ?? null
                        width: 176; height: 132; radius: Theme.r(14); label: (a.ready ? "Send to " : "Choose files for ") + modelData.name; solid: true
                        onClicked: a.send(modelData.id)
                        Rectangle { anchors.fill: parent; radius: ph.radius; color: ph.hovered ? Theme.fill2 : Theme.fill; border.width: a.ready ? 2 : 0; border.color: Theme.on }
                        Rectangle { x: 16; y: 16; width: 42; height: 42; radius: 21; color: a.ready ? Theme.on : Theme.fill2; Glyph { name: ph.modelData.kind === "mobile" || !ph.modelData.kind ? "phone" : "laptop"; size: 22; color: a.ready ? Theme.pickInk : Theme.ink; anchors.centerIn: parent } }
                        Column { x: 16; width: parent.width - 32; spacing: 1; anchors { bottom: parent.bottom; bottomMargin: 14 }
                            T { text: ph.modelData.name; font.pixelSize: 15; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                            T { text: ph.busy ? (ph.busy.state === "asking" ? "Waiting for a yes" : "Sending…") : ph.modelData.model || "Phone"; quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
                        Spot { radius: ph.radius; act: f => { const l = Files.locals(f); if (l.length) a.send(ph.modelData.id, l) } }
                    }
                }
            }
            Rectangle {
                visible: Phones.near.length === 0; width: parent.width; height: how.implicitHeight + 40; radius: Theme.r(14); color: Theme.fill
                Column { id: how; x: 20; y: 20; width: parent.width - 40; spacing: 10
                    T { text: "On your phone"; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Repeater { model: ["Get the free LocalSend app from the App Store or Google Play.", "Join the Wi-Fi this laptop is on.", "Open LocalSend and keep it open. The phone shows up here."]
                        Row { id: st; required property string modelData; required property int index; width: how.width; spacing: 12
                            Rectangle { width: 24; height: 24; radius: 12; color: Theme.fill2; T { text: st.index + 1; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.centerIn: parent } }
                            T { text: st.modelData; width: parent.width - 36; wrapMode: Text.WordWrap; anchors.verticalCenter: parent.verticalCenter } } }
                    Row { spacing: 12; topPadding: 4
                        Btn { label: Phones.knocking ? "Looking…" : "It’s open, but not here"; enabled: !Phones.knocking && !a.strange; onClicked: Phones.knock() }
                        T { text: Phones.knocking ? "Asking every device on this Wi-Fi. This takes a few seconds." : ""; quiet: true; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter } }
                }
            }
            T { visible: Phones.problem === "busy"; width: parent.width; wrapMode: Text.WordWrap; color: Theme.error; text: "Another program is using LocalSend’s connection, so phones can’t find this laptop. If the LocalSend app is open here, close it." }

            // What moved
            T { visible: Phones.moves.length > 0; text: "Recent"; quiet: true; font.weight: Font.Medium; topPadding: 8 }
            Column {
                width: parent.width; spacing: 6
                Repeater {
                    model: Phones.moves
                    Rectangle {
                        id: mv
                        required property var modelData
                        readonly property bool going: modelData.state === "going" || modelData.state === "asking"
                        width: parent.width; height: 62; radius: Theme.r(10); color: Theme.fill
                        Glyph { name: mv.modelData.out ? "up" : "down"; size: 18; x: 18; anchors.verticalCenter: parent.verticalCenter }
                        Column { x: 52; width: parent.width - x - keys.width - 26; spacing: 3; anchors.verticalCenter: parent.verticalCenter
                            T { text: (mv.modelData.out ? "To " : "From ") + (mv.modelData.who || "a phone"); font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                            T { text: Words.state(mv.modelData); quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideMiddle; color: mv.modelData.state === "failed" ? Theme.error : Theme.quiet }
                            Rectangle { visible: mv.modelData.state === "going"; width: parent.width; height: 4; radius: 2; color: Theme.fill2
                                Rectangle { height: 4; radius: 2; color: Theme.on; width: parent.width * Math.min(1, mv.modelData.done / Math.max(1, mv.modelData.total)); Behavior on width { NumberAnimation { duration: Theme.quick } } } } }
                        Row { id: keys; spacing: 8; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            T { visible: mv.modelData.state === "going"; text: Catalog.size(mv.modelData.done) + " of " + Catalog.size(mv.modelData.total); quiet: true; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                            Btn { visible: mv.going; label: "Stop"; onClicked: Phones.stop(mv.modelData.id) }
                            Btn { visible: !mv.going && (mv.modelData.paths ?? []).length > 0; label: "Show"; onClicked: Shell.reveal(mv.modelData.paths[0]) }
                            IconBtn { visible: !mv.going; icon: "close"; label: "Take off the list"; onClicked: Phones.forget(mv.modelData.id) } }
                    }
                }
            }
        }
    }

    Component {
        id: camera
        Column {
            id: cm
            readonly property bool live: !!a.cam.phone
            spacing: 14
            Item { width: parent.width; height: Math.max(ct.implicitHeight, 32)
                Column { id: ct; width: parent.width - 70; spacing: 4
                    T { text: "Phone camera"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5 }
                    T { width: parent.width; wrapMode: Text.WordWrap; quiet: true; text: cm.live ? "Your " + (a.cam.phone === "Phone" ? "phone" : a.cam.phone) + " is on, " + a.cam.fps + " pictures a second." : "Use your phone’s camera in calls, OBS, Brave and the Camera app. The picture stays on your Wi-Fi." } }
                Switch { label: "Phone camera"; on: a.cam.on === true; onFlipped: v => Phones.useCamera(v); anchors { right: parent.right; top: parent.top; topMargin: 6 } }
            }
            T { visible: text !== ""; text: Words.camera(a.cam.problem ?? ""); color: Theme.error; width: parent.width; wrapMode: Text.WordWrap; Accessible.role: Accessible.AlertMessage }

            // The way in: scan, wave the warning through, start.
            Row {
                visible: a.cam.on === true && !cm.live; width: parent.width; spacing: 28; topPadding: 8
                Rectangle {
                    id: card
                    readonly property var rows: a.cam.square ?? []
                    width: 236; height: 236; radius: Theme.r(14); color: "white"
                    Accessible.role: Accessible.Graphic; Accessible.name: "Square code to scan with your phone"
                    Canvas {
                        id: sq
                        anchors.fill: parent
                        Connections { target: card; function onRowsChanged() { sq.requestPaint() } }
                        onPaint: {
                            const c = getContext("2d"), n = card.rows.length
                            c.reset(); c.fillStyle = "#050a18"
                            if (!n) return
                            const s = Math.floor(width / (n + 6) * 2) / 2, o = (width - s * n) / 2
                            for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (card.rows[y][x] === "1") c.fillRect(o + x * s, o + y * s, s, s)
                        }
                    }
                }
                Column { width: parent.width - 264; spacing: 12
                    Repeater { model: [["Scan the code", "Point your phone’s camera at it and open the link. The phone has to be on this Wi-Fi."],
                                       ["Let the warning through", "Your phone doesn’t know this laptop, so it says the connection isn’t private. That’s expected here. On iPhone press Show Details, then visit this website. On Android press Advanced, then Proceed."],
                                       ["Press Start camera", "Allow the camera if your phone asks."]]
                        Row { id: cs; required property var modelData; required property int index; width: parent.width; spacing: 12
                            Rectangle { width: 26; height: 26; radius: 13; color: Theme.fill2; T { text: cs.index + 1; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.centerIn: parent } }
                            Column { width: parent.width - 38; spacing: 1; T { text: cs.modelData[0]; font.pixelSize: 15; font.weight: Font.DemiBold } T { text: cs.modelData[1]; quiet: true; width: parent.width; wrapMode: Text.WordWrap } } } }
                }
            }
            // What other apps get to see
            Rectangle {
                visible: cm.live; width: parent.width; height: width * 9 / 16; radius: Theme.r(12); color: "#050a18"; clip: true
                MediaDevices { id: all }
                CaptureSession { camera: Camera { active: cm.live && a.inUse && cameraDevice.description === "Phone camera"; cameraDevice: all.videoInputs.find(c => c.description === "Phone camera") ?? all.defaultVideoInput } videoOutput: pic }
                VideoOutput { id: pic; anchors.fill: parent }
            }
            Card { visible: a.cam.on === true; title: "Where to find it"
                Fact { title: "Calls and Brave"; info: "When a page asks for a camera, pick this one."; value: "Phone camera" }
                Fact { title: "OBS"; info: "Add a source, choose Video Capture Device, and pick it under Device."; value: "Phone camera" }
                Fact { title: "Sound"; value: "From this laptop’s microphone" }
            }
        }
    }
}
