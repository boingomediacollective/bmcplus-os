import QtQuick
import BMC.System
// Disks: what is plugged in, and erasing, checking or renaming it. The laptop's own drive only shows.
FocusScope {
    id: a
    property string at              // the drive it shows
    property string problem
    property string news
    readonly property var d: k.list.find(x => x.id === at) ?? k.list[0] ?? null
    readonly property var colors: ["#5aa2ff", "#8f7bff", "#38c5b0", "#f0a34a", "#e8698c", "#8b9ab3"]
    readonly property var formats: ({ exfat: "exFAT", vfat: "FAT32", ntfs: "NTFS", ext4: "Linux", btrfs: "Linux", xfs: "Linux", squashfs: "Linux", crypto_LUKS: "Locked with a password", swap: "Swap", hfsplus: "Mac", apfs: "Mac", iso9660: "Disc image", BitLocker: "Locked by Windows" })
    focus: true
    Disks {
        id: k
        onDone: what => { a.problem = ""; a.news = what; Audio.play("finished") }
        onFailed: why => { a.news = ""; a.problem = why; Audio.play("error") }
    }
    function size(b) { return b >= 1e12 ? (b / 1e12).toFixed(b >= 1e13 ? 0 : 1) + " TB" : b >= 1e9 ? (b / 1e9).toFixed(b >= 1e10 ? 0 : 1) + " GB" : b >= 1e6 ? Math.round(b / 1e6) + " MB" : Math.round(b / 1e3) + " KB" }
    function kind(p) { return formats[p.format] ?? (p.format ? p.format : "Not set up") }
    function keepOpen() { if (!k.busy) return false; problem = "Wait until it’s done. Stopping now could break the drive."; return true }

    SidePane {
        id: side
        Column {
            width: parent.width; spacing: 2
            Repeater {
                model: k.list
                Press {
                    id: r
                    required property var modelData
                    readonly property bool on: a.d?.id === modelData.id
                    width: parent.width; height: 52; ringInside: true; label: modelData.name; enabled: !k.busy || on
                    Accessible.role: Accessible.PageTab; Accessible.selected: on
                    onClicked: { a.at = modelData.id; a.problem = a.news = "" }
                    Rectangle { anchors.fill: parent; radius: 8; color: r.on ? Theme.on : r.hovered ? Theme.fill2 : "transparent" }
                    Glyph { name: r.modelData.safe ? "usb" : "lock"; size: 18; x: 10; color: r.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                    Column { x: 38; width: parent.width - 46; anchors.verticalCenter: parent.verticalCenter
                        T { text: r.modelData.name; width: parent.width; elide: Text.ElideRight; font.weight: Font.Medium; color: r.on ? Theme.pickInk : Theme.ink }
                        T { text: a.size(r.modelData.bytes); font.pixelSize: 12; color: r.on ? Theme.pickInk : Theme.quiet } }
                }
            }
        }
        T { visible: !k.list.some(x => x.safe); text: "Plug in a USB drive or memory card and it shows up here."; quiet: true; font.pixelSize: 13; width: parent.width - 16; x: 8; wrapMode: Text.WordWrap; anchors { bottom: parent.bottom; bottomMargin: 6 } }
    }

    Flickable {
        visible: a.d !== null
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom } clip: true; contentHeight: col.implicitHeight + 48; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            x: 24; y: 22; width: parent.width - 48; spacing: 14
            Column { width: parent.width; spacing: 3
                T { text: a.d?.name ?? ""; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; width: parent.width; elide: Text.ElideRight }
                T { text: [a.size(a.d?.bytes ?? 0), a.d?.kind === "usb" ? "USB" : a.d?.kind === "card" ? "Memory card" : "Built in", a.d?.model !== a.d?.name ? a.d?.model : ""].filter(x => x).join("   "); quiet: true; width: parent.width; elide: Text.ElideRight } }

            // The drive from start to end
            Row {
                id: strip
                width: parent.width; height: 34; spacing: 3
                Repeater { model: a.d?.parts ?? []
                    Rectangle { required property var modelData; required property int index; width: Math.max(8, (strip.width - 3 * (a.d.parts.length - 1)) * modelData.bytes / a.d.bytes - 1); height: 34; radius: 6; color: Qt.alpha(a.colors[index % 6], .28); clip: true
                        Rectangle { visible: parent.modelData.free >= 0; height: parent.height; radius: 6; width: parent.width * (1 - parent.modelData.free / parent.modelData.bytes); color: a.colors[parent.index % 6] } } }
                Rectangle { visible: !(a.d?.parts.length); width: parent.width; height: 34; radius: 6; color: Theme.fill2; T { text: "Nothing on it"; quiet: true; font.pixelSize: 13; anchors.centerIn: parent } }
            }
            Column {
                width: parent.width; spacing: 2
                Repeater { model: a.d?.parts ?? []
                    Item { id: p; required property var modelData; required property int index; width: col.width; height: 48
                        Rectangle { width: 10; height: 10; radius: 3; color: a.colors[p.index % 6]; x: 2; anchors.verticalCenter: parent.verticalCenter }
                        Column { x: 24; width: parent.width - x - acts.width - 10; anchors.verticalCenter: parent.verticalCenter
                            T { text: p.modelData.name || (a.d.parts.length > 1 ? "Part " + (p.index + 1) : "No name"); font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                            T { text: a.kind(p.modelData) + ", " + a.size(p.modelData.bytes) + (p.modelData.free >= 0 ? ", " + a.size(p.modelData.free) + " free" : ""); quiet: true; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight } }
                        Row { id: acts; visible: !!a.d?.safe && !k.busy; spacing: 2; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            readonly property bool plain: ["exfat", "vfat", "ntfs"].includes(p.modelData.format)
                            IconBtn { visible: p.modelData.at !== "" || acts.plain; icon: "files"; label: "Open in Files"; onClicked: Drives.open(p.modelData.id) }
                            IconBtn { visible: acts.plain; icon: "edit"; label: "Rename"; onClicked: { a.problem = a.news = ""; naming.part = p.modelData; nn.text = p.modelData.name } }
                            IconBtn { visible: acts.plain; icon: "tick"; label: "Check and repair"; onClicked: { a.problem = a.news = ""; k.check(p.modelData.id) } } }
                    } }
            }

            Rectangle { visible: !a.d?.safe; width: parent.width; height: wt.implicitHeight + 28; radius: 12; color: Theme.fill
                Glyph { name: "lock"; size: 18; x: 14; anchors.verticalCenter: parent.verticalCenter }
                T { id: wt; text: a.d?.why ?? ""; quiet: true; x: 44; width: parent.width - 60; wrapMode: Text.WordWrap; anchors.verticalCenter: parent.verticalCenter } }
            Row { visible: k.busy !== ""; spacing: 12
                Glyph { name: "restart"; size: 20; anchors.verticalCenter: parent.verticalCenter; RotationAnimation on rotation { running: k.busy !== "" && Theme.quick > 0; from: 0; to: 360; duration: 1400; loops: Animation.Infinite } }
                Column { T { text: k.busy + "…"; font.weight: Font.Medium } T { text: "Don’t take the drive out."; quiet: true; font.pixelSize: 13 } } }
            T { visible: a.problem !== ""; text: a.problem; color: Theme.error; width: parent.width; wrapMode: Text.WordWrap; Accessible.role: Accessible.AlertMessage }
            T { visible: a.news !== ""; text: a.news; color: Theme.good; width: parent.width; wrapMode: Text.WordWrap; Accessible.role: Accessible.AlertMessage }
            Row { visible: !!a.d?.safe && !k.busy; spacing: 8
                Btn { label: "Erase…"; onClicked: { a.problem = a.news = ""; form.d = a.d; fn.text = a.d.parts[0]?.name.slice(0, 11) ?? ""; form.problem = "" } }
                Btn { visible: a.d?.parts.some(p => p.at) ?? false; label: "Eject"; icon: "eject"; onClicked: { for (const p of a.d.parts) if (p.at) Drives.eject(p.id) } } }
        }
    }
    Column { visible: a.d === null; anchors.centerIn: parent; anchors.horizontalCenterOffset: side.width / 2; spacing: 12; width: 300
        AppIcon { app: "disks"; size: 84; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: k.here ? "No drives are plugged in. Your laptop’s own drive is hidden while bmcOS runs from a USB, so it stays safe." : "Drives can’t be shown right now. Restart the laptop and try again."; quiet: true; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter } }
    Connections { target: Drives; function onFailed(why) { a.problem = why } function onOpened(path) { a.problem = "" } }

    Sheet {
        id: form
        property var d: null
        property string format: "exfat"
        shown: d !== null; title: "Erase " + (d?.name ?? "") + "?"; onGone: d = null
        onShownChanged: if (shown) fn.input.forceActiveFocus()
        T { text: "Everything on this " + a.size(form.d?.bytes ?? 0) + " drive is lost. You can’t undo this."; width: parent.width; wrapMode: Text.WordWrap }
        Field { id: fn; width: parent.width; label: "New name"; hint: "New name"; onTextChanged: form.problem = "" }
        Column { width: parent.width; spacing: 4
            Repeater { model: [["exfat", "exFAT", "Works with Windows, Mac and most cameras."], ["vfat", "FAT32", "For older TVs, cars and consoles. No file can be over 4 GB."], ["ntfs", "NTFS", "For drives used mostly with Windows."]]
                Press { id: f; required property var modelData; readonly property bool on: form.format === modelData[0]; width: parent.width; height: 54; label: modelData[1]; Accessible.role: Accessible.RadioButton; Accessible.checked: on; onClicked: form.format = modelData[0]
                    Rectangle { anchors.fill: parent; radius: 10; color: f.hovered ? Theme.fill2 : Theme.fill; border.width: f.on ? 2 : 0; border.color: Theme.on }
                    Column { x: 14; width: parent.width - 28; anchors.verticalCenter: parent.verticalCenter; T { text: f.modelData[1]; font.weight: Font.DemiBold } T { text: f.modelData[2]; quiet: true; font.pixelSize: 12; width: parent.width; elide: Text.ElideRight } } } } }
        buttons: [Btn { label: "Cancel"; onClicked: form.gone() },
            Btn { label: "Erase it"; danger: true; onClicked: { const n = k.nameProblem(form.format, fn.text.trim()); if (n) { form.problem = n; return } const d = form.d; form.d = null; k.erase(d.id, d.stamp, form.format, fn.text) } }]
    }
    Sheet {
        id: naming
        property var part: null
        shown: part !== null; title: "Rename"; onGone: part = null; wide: 360
        onShownChanged: if (shown) nn.input.forceActiveFocus()
        Field { id: nn; width: parent.width; label: "Name"; onTextChanged: naming.problem = ""; onAccepted: nb.clicked() }
        buttons: [Btn { label: "Cancel"; onClicked: naming.gone() },
            Btn { id: nb; label: "Rename"; main: true; enabled: nn.text.trim() !== ""; onClicked: { const n = k.nameProblem(naming.part.format, nn.text.trim()); if (n) { naming.problem = n; return } const p = naming.part.id; naming.part = null; k.rename(p, nn.text) } }]
    }
}
