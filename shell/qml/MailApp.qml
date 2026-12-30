import QtQuick
import QtQuick.Controls.Basic
import BMC.System
// Mail: the inboxes a person adds, read safely. Nothing in a message loads from the internet or runs.
FocusScope {
    id: a
    property var seen: null             // the open message
    property real want: 0               // the one being opened
    property bool writing: false
    property bool adding: false
    property var gone: null             // waiting for a yes before it is deleted for good
    property bool leaving: false        // asked what to do with an unfinished message
    property bool closing: false
    property string say
    property string saved
    readonly property bool setup: adding || box.accounts.length === 0
    readonly property bool narrow: width < 900
    readonly property var here: box.folders.find(f => f.path === box.folder)
    readonly property string role: here?.role ?? ""
    readonly property string mine: box.accounts.find(x => x.id === box.account)?.address ?? ""
    readonly property string title: writing ? "New message" : setup || !here ? "Mail" : here.name + (here.unread && role !== "drafts" ? " (" + here.unread + ")" : "")
    signal done()
    focus: true
    MailBox {
        id: box
        watching: a.Window.visibility !== Window.Minimized && a.Window.visibility !== Window.Hidden
        onOpened: m => {
            if (m.uid !== a.want) return
            if (a.role === "drafts") { a.want = 0; w.start({ to: m.toAll, cc: m.cc, subject: m.subject, text: box.plain(m.html), draft: m.uid, lost: m.files.length }); return }
            a.seen = m; fl.contentY = 0; box.mark(m.uid, "seen", true)
        }
        onFailed: why => { a.closing = false; if (!a.seen || a.seen.uid !== a.want) a.want = a.seen?.uid ?? 0; a.tell(why) }
        onSent: { w.over(); a.tell("Sent."); Audio.play("finished"); if (a.closing) a.done() }
        onDrafted: { w.over(); a.tell("Saved in Drafts."); if (a.closing) a.done() }
        onSaved: path => { a.saved = path; a.tell(path.split("/").pop() + " is in Downloads.") }
        onArrived: n => Audio.play("notify")
        onAdded: why => { form.busy = false; form.problem = why; if (!why) { a.adding = false; form.reset(); a.close(); a.tell("Your mailbox is ready.") } }
        onFolderChanged: a.close()
        onAccountChanged: a.close()
    }
    function tell(s) { say = s; hush.restart() }
    Timer { id: hush; interval: 6000; onTriggered: { a.say = ""; a.saved = "" } }
    function close() { seen = null; want = 0 }
    function look(uid) { want = uid; list.currentIndex = box.list.findIndex(m => m.uid === uid); box.open(uid) }
    function show(address) { if (!/^[^\s@<>]+@[^\s@<>]+$/.test(address)) return; if (setup) return; begin({ to: address }) }
    function begin(m) { if (writing && w.dirty) { tell("Finish the message you’re writing first."); return } w.start(m) }
    function answer(how) { if (seen) begin(box.answer(seen, how)) }
    function away(uid, to) {
        if (to === "trash" && (role === "trash" || !box.folders.some(f => f.role === "trash"))) { gone = uid; return }
        put(uid, to)
    }
    function put(uid, to) {
        const i = box.list.findIndex(m => m.uid === uid), next = box.list[i + 1] ?? box.list[i - 1], was = want === uid
        box.move(uid, to)
        if (was && box.state === "on") { close(); if (!narrow && next && role !== "drafts") look(next.uid) }
        if (to === "trash") Audio.play("trash")
    }
    function web(link) {
        if (/^mailto:/i.test(link)) { let to = ""; try { to = decodeURIComponent(link.slice(7).split("?")[0]) } catch (e) {} begin({ to: to }); return }
        if (!/^https?:\/\//i.test(link)) return
        if (Programs.has("brave")) Programs.start("brave", [link]); else tell("Brave isn’t installed, so the link can’t open.")
    }
    function when(at) {
        if (!at) return ""
        const d = new Date(at), n = new Date(), days = Math.round((new Date(n.getFullYear(), n.getMonth(), n.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5)
        return days === 0 ? Qt.formatTime(d, Shell.clock24 ? "HH:mm" : "h:mm AP") : days === 1 ? "Yesterday" : days > 0 && days < 7 ? Qt.formatDate(d, "ddd") : Qt.formatDate(d, d.getFullYear() === n.getFullYear() ? "MMM d" : "MMM d, yyyy")
    }
    function size(n) { return n < 1000 ? n + " bytes" : n < 1e6 ? Math.round(n / 1000) + " KB" : (n / 1e6).toFixed(1) + " MB" }
    function icon(role) { return ({ inbox: "inbox", star: "star", drafts: "edit", sent: "send", archive: "archive", junk: "shield", trash: "trash" })[role] ?? "files" }
    function step(n) { const i = box.list.findIndex(m => m.uid === want), m = box.list[i < 0 ? 0 : i + n]; if (m && role !== "drafts") { look(m.uid); list.positionViewAtIndex(i < 0 ? 0 : i + n, ListView.Contain) } }
    function keepOpen() { if (box.sending) { closing = true; tell("Sending. This window closes when it’s gone."); return true } if (!writing || !w.dirty) return false; closing = leaving = true; return true }

    readonly property bool quick: !writing && !setup && gone === null && !find.activeFocus
    Shortcut { sequence: "Ctrl+N"; enabled: !a.setup; onActivated: a.begin({}) }
    Shortcut { sequence: "Ctrl+F"; enabled: a.quick; onActivated: find.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+R"; enabled: a.quick && a.seen !== null; onActivated: a.answer("reply") }
    Shortcut { sequence: "F5"; enabled: a.quick; onActivated: box.refresh() }
    Shortcut { sequence: "Delete"; enabled: a.quick && a.want > 0; onActivated: a.away(a.want, "trash") }
    Shortcut { sequence: "Ctrl+Return"; enabled: a.writing; onActivated: w.send() }
    Shortcut { sequence: "Escape"; enabled: a.quick && a.narrow && a.seen !== null; onActivated: a.close() }
    Pop { id: menu }

    // Mailboxes and folders
    SidePane {
        id: side
        visible: !a.setup; width: a.narrow ? 172 : 196
        Btn { id: fresh; label: "New message"; icon: "edit"; main: true; width: parent.width; implicitHeight: 36; onClicked: a.begin({}) }
        ListView {
            anchors { fill: parent; topMargin: 48; bottomMargin: 46 } clip: true; spacing: 2; boundsBehavior: Flickable.StopAtBounds
            model: box.folders.length
            delegate: SideTab {
                required property int index
                readonly property var f: box.folders[index]
                width: ListView.view.width; label: f?.name ?? ""; icon: a.icon(f?.role); side: f?.unread ? f.unread : ""; on: box.folder === f?.path
                onClicked: { find.text = ""; box.folder = f.path }
            }
        }
        Press {
            id: who
            width: parent.width; height: 38; anchors.bottom: parent.bottom; ringInside: true; label: "Mailboxes, now " + a.mine
            onClicked: menu.show(box.accounts.map(x => ({ name: x.address, icon: "mail", on: x.id === box.account, go: () => box.account = x.id })).concat([{ line: true }, { name: "Add a mailbox", icon: "plus", go: () => { form.reset(); a.adding = true } }, { name: "Remove this mailbox", icon: "minus", go: () => drop.shown = true }]))
            Rectangle { anchors.fill: parent; radius: 8; color: who.hovered ? Theme.fill2 : "transparent" }
            T { x: 10; width: parent.width - 34; text: a.mine; font.pixelSize: 13; elide: Text.ElideMiddle; anchors.verticalCenter: parent.verticalCenter }
            Glyph { name: "rise"; size: 14; color: Theme.quiet; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } }
        }
    }

    // The messages
    Item {
        id: middle
        visible: !a.setup && !(a.narrow && a.seen !== null)
        anchors { left: side.right; top: parent.top; bottom: parent.bottom } width: a.narrow ? a.width - side.width : Math.min(350, a.width * .32)
        SearchBox { id: find; x: 10; y: 10; width: parent.width - 58; hint: "Search " + (a.here?.name ?? "mail"); onAccepted: box.search(text); onEdited: t => { if (!t) box.search("") } }
        IconBtn { icon: "restart"; label: "Check for mail (F5)"; y: 11; anchors { right: parent.right; rightMargin: 8 } onClicked: box.refresh() }
        Rectangle {
            id: bad
            visible: box.problem !== ""; x: 10; y: 52; width: parent.width - 20; height: visible ? col.implicitHeight + 20 : 0; radius: 9; color: Theme.fill2
            Column {
                id: col
                x: 12; y: 10; width: parent.width - 24; spacing: 8
                T { text: box.problem; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 13 }
                Btn { visible: box.state === "refused"; label: "Sign in again"; onClicked: { form.reset(); a.adding = true; form.again(box.accounts.find(x => x.id === box.account)) } }
            }
        }
        ListView {
            id: list
            anchors { fill: parent; topMargin: 52 + (bad.visible ? bad.height + 8 : 0); leftMargin: 8; rightMargin: 8; bottomMargin: 6 }
            clip: true; spacing: 2; boundsBehavior: Flickable.StopAtBounds; reuseItems: true
            model: box.list.length; activeFocusOnTab: true
            Keys.onDownPressed: a.step(1)
            Keys.onUpPressed: a.step(-1)
            ScrollBar.vertical: ScrollBar { visible: size < 1; contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Theme.fill2 } }
            onAtYEndChanged: if (atYEnd && contentHeight > height) box.loadMore()
            delegate: Press {
                id: r
                required property int index
                readonly property var m: box.list[index] ?? ({})
                readonly property bool on: m.uid !== undefined && a.want === m.uid
                readonly property bool out: a.role === "sent" || a.role === "drafts"
                readonly property string who: (out ? m.to : m.from) || (out ? "No one yet" : "Unknown")
                width: ListView.view.width; height: 58; ringInside: true; label: (m.seen === false ? "Unread. " : "") + who + ". " + (m.subject || "No subject")
                activeFocusOnTab: false
                Accessible.role: Accessible.ListItem; Accessible.selected: on
                onClicked: { list.forceActiveFocus(); a.look(m.uid) }
                Rectangle { anchors.fill: parent; radius: 8; color: r.on ? Theme.on : r.hovered ? Theme.fill2 : "transparent" }
                Rectangle { visible: r.m.seen === false; width: 8; height: 8; radius: 4; x: 7; y: 15; color: r.on ? Theme.pickInk : Theme.on }
                T { x: 22; y: 9; width: parent.width - 34 - at.width; text: r.who; elide: Text.ElideRight; font.weight: r.m.seen === false ? Font.Bold : Font.Medium; color: r.on ? Theme.pickInk : Theme.ink }
                T { id: at; y: 10; anchors { right: parent.right; rightMargin: 10 } text: a.when(r.m.at); font.pixelSize: 12; color: r.on ? Theme.pickInk : Theme.quiet }
                T { x: 22; y: 31; width: parent.width - 34 - (st.visible ? 20 : 0); text: r.m.subject || "No subject"; elide: Text.ElideRight; font.pixelSize: 13; color: r.on ? Theme.pickInk : r.m.seen === false ? Theme.ink : Theme.quiet }
                Glyph { id: st; visible: r.m.star === true; name: "star"; size: 14; color: r.on ? Theme.pickInk : "#e0a82e"; y: 32; anchors { right: parent.right; rightMargin: 10 } }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: { const u = r.m.uid, s = r.m.seen, f = r.m.star; menu.show([{ name: s ? "Mark as unread" : "Mark as read", icon: "mail", go: () => box.mark(u, "seen", !s) }, { name: f ? "Remove the star" : "Star it", icon: "star", go: () => box.mark(u, "star", !f) }, a.role !== "archive" && { name: "Archive", icon: "archive", go: () => a.put(u, "archive") }, a.role === "junk" || a.role === "trash" ? { name: "Move to the inbox", icon: "inbox", go: () => a.put(u, "inbox") } : { name: "Move to junk", icon: "shield", go: () => a.put(u, "junk") }, { line: true }, { name: a.role === "trash" ? "Delete for good" : "Delete", icon: "trash", go: () => a.away(u, "trash") }]) }
                }
            }
            footer: T { width: list.width; horizontalAlignment: Text.AlignHCenter; height: visible ? 40 : 0; verticalAlignment: Text.AlignVCenter; visible: box.loading && list.count > 0; text: "Loading…"; quiet: true }
        }
        T { visible: list.count === 0; anchors.centerIn: list; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; quiet: true; text: box.loading || box.state === "joining" ? "Getting your mail…" : box.query ? "Nothing found." : box.state === "on" ? "Nothing here." : "" }
        Rectangle { visible: !a.narrow; width: 1; height: parent.height; anchors.right: parent.right; color: Theme.fill2 }
    }

    // The open message
    Item {
        visible: !a.setup && (!a.narrow || a.seen !== null)
        anchors { left: a.narrow ? side.right : middle.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        T { visible: a.seen === null; anchors.centerIn: parent; quiet: true; text: a.want ? "Opening…" : "Pick a message to read." }
        Item {
            visible: a.seen !== null; anchors.fill: parent
            Row {
                x: 14; y: 10; spacing: 4
                IconBtn { visible: a.narrow; icon: "back"; label: "Back to the list"; onClicked: a.close() }
                IconBtn { icon: "reply"; label: "Reply (Ctrl+R)"; onClicked: a.answer("reply") }
                IconBtn { icon: "people"; label: "Reply to everyone"; onClicked: a.answer("all") }
                IconBtn { icon: "send"; label: "Forward"; onClicked: { a.answer("forward"); if (a.seen?.files.length) a.tell("Attached files don’t go along. Save them first to add them.") } }
            }
            Row {
                y: 10; spacing: 4; anchors { right: parent.right; rightMargin: 14 }
                IconBtn { icon: "star"; readonly property bool s: box.list.find(m => m.uid === a.seen?.uid)?.star ?? false; on: s; label: s ? "Remove the star" : "Star it"; onClicked: box.mark(a.seen.uid, "star", !s) }
                IconBtn { visible: a.role !== "archive"; icon: "archive"; label: "Archive"; onClicked: a.put(a.seen.uid, "archive") }
                IconBtn { icon: "trash"; label: a.role === "trash" ? "Delete for good" : "Delete"; onClicked: a.away(a.seen.uid, "trash") }
            }
            Flickable {
                id: fl
                anchors { fill: parent; topMargin: 52 } clip: true; contentWidth: width; contentHeight: inside.implicitHeight + 30; boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { visible: size < 1; contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Theme.fill2 } }
                Column {
                    id: inside
                    x: 24; width: parent.width - 48; spacing: 6
                    T { text: a.seen?.subject || "No subject"; width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 21; font.weight: Font.DemiBold; bottomPadding: 6 }
                    Item {
                        width: parent.width; height: 24
                        T { id: sender; text: a.seen?.from ?? ""; font.weight: Font.DemiBold; width: Math.min(implicitWidth, parent.width - date.width - 20); elide: Text.ElideRight }
                        T { visible: a.seen?.from !== a.seen?.address; anchors { left: sender.right; leftMargin: 8; right: date.left; rightMargin: 10 } text: a.seen?.address ?? ""; quiet: true; elide: Text.ElideMiddle }
                        T { id: date; anchors.right: parent.right; quiet: true; font.pixelSize: 13; text: a.seen?.at ? Qt.formatDate(new Date(a.seen.at), "MMM d, yyyy") + ", " + Qt.formatTime(new Date(a.seen.at), Shell.clock24 ? "HH:mm" : "h:mm AP") : "" }
                    }
                    T { visible: text !== ""; text: a.seen?.toAll ? "To " + a.seen.toAll + (a.seen.cc ? ", copy to " + a.seen.cc : "") : ""; quiet: true; width: parent.width; font.pixelSize: 13; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight }
                    Rectangle {
                        visible: a.seen?.pictures ?? false; width: parent.width; height: Math.max(44, note.implicitHeight + 16); radius: 9; color: Theme.fill
                        T { id: note; x: 14; width: parent.width - whole.width - 36; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 13; quiet: true; wrapMode: Text.WordWrap; text: "Pictures are left out, so the sender can’t tell you read this." }
                        Btn { id: whole; label: "Show it all in Brave"; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } onClicked: { if (!Programs.has("brave")) { a.tell("Brave isn’t installed."); return } const p = box.original(); if (p) Programs.start("brave", [Desk.fileUrl(p)]); else a.tell("It couldn’t be opened.") } }
                    }
                    Flow {
                        visible: (a.seen?.files.length ?? 0) > 0; width: parent.width; spacing: 8; topPadding: 4
                        Repeater {
                            model: a.seen?.files ?? []
                            Press {
                                id: file
                                required property var modelData
                                width: Math.min(260, inside.width); height: 46; label: "Save " + modelData.name; radius: 9
                                onClicked: box.saveFile(modelData.index)
                                Rectangle { anchors.fill: parent; radius: 9; color: file.hovered ? Theme.fill2 : Theme.fill }
                                Glyph { name: "attach"; size: 17; x: 12; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
                                T { x: 38; y: 5; width: parent.width - 72; text: file.modelData.name; elide: Text.ElideMiddle; font.pixelSize: 13; font.weight: Font.Medium }
                                T { x: 38; y: 24; text: a.size(file.modelData.bytes); quiet: true; font.pixelSize: 12 }
                                Glyph { name: "save"; size: 16; color: Theme.quiet; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
                            }
                        }
                    }
                    Item { width: 1; height: 6 }
                    TextEdit {
                        id: body
                        width: parent.width; readOnly: true; selectByMouse: true; textFormat: TextEdit.RichText; wrapMode: TextEdit.Wrap
                        text: a.seen ? "<style>a{color:" + (Theme.light ? "#1557c0" : "#8cc0ff") + "}</style>" + a.seen.html : ""
                        color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; selectionColor: "#2168eb"; selectedTextColor: "white"
                        Accessible.name: "Message"; activeFocusOnTab: true
                        onLinkActivated: link => a.web(link)
                        HoverHandler { cursorShape: body.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor }
                    }
                }
            }
            Rectangle {     // where a link really goes
                visible: body.hoveredLink !== ""; color: Theme.solid; border.color: Theme.ring; radius: 6; width: Math.min(parent.width - 20, ln.implicitWidth + 20); height: 28
                anchors { left: parent.left; leftMargin: 10; bottom: parent.bottom; bottomMargin: 10 }
                T { id: ln; x: 10; width: Math.min(implicitWidth, parent.parent.width - 40); text: body.hoveredLink; textFormat: Text.PlainText; font.pixelSize: 12; elide: Text.ElideMiddle; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }

    // Writing
    Rectangle {
        id: w
        property var from: ({})
        property var files: []
        property bool more: false
        property string first
        readonly property bool dirty: a.writing && JSON.stringify([to.text, cc.text, bcc.text, subject.text, words.text, files]) !== first
        function start(m) {
            from = m; files = []; more = !!m.cc
            to.text = m.to ?? ""; cc.text = m.cc ?? ""; bcc.text = ""; subject.text = m.subject ?? ""; words.text = m.text ?? ""
            first = JSON.stringify([to.text, cc.text, bcc.text, subject.text, words.text, files])
            a.writing = true; a.leaving = false; paper.contentY = 0
            if (m.lost) a.tell("The files of this draft don’t come along. Add them again.")
            if (to.text) { words.cursorPosition = 0; words.forceActiveFocus() } else to.forceActiveFocus()
        }
        function over() { a.writing = a.leaving = false; files = []; from = {}; words.text = "" }
        function mail() { return { to: to.text, cc: cc.text, bcc: bcc.text, subject: subject.text, text: words.text, files: files, answers: from.answers ?? "", refs: from.refs ?? [], draft: from.draft ?? 0 } }
        function send() { if (box.sending) return; const no = box.check(mail()); if (no) a.tell(no); else box.send(mail()) }
        function attach(paths) { files = files.concat(paths.filter(p => !files.includes(p) && Files.kindAt(p) !== "folder")) }
        visible: a.writing && !a.setup; anchors { fill: parent; leftMargin: side.width } color: Theme.solid; z: 20
        MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: e => e.accepted = true }
        Spot { quietly: true; act: f => w.attach(Files.locals(f)) }
        component Entry: FocusScope {
            id: en
            property alias text: ti.text
            property string label
            property bool who: false
            readonly property var fits: who && ti.activeFocus && ti.text !== chosen ? box.people(ti.text) : []
            property string chosen
            function take(p) { const i = ti.text.lastIndexOf(","); ti.text = chosen = (i < 0 ? "" : ti.text.slice(0, i + 1) + " ") + p; ti.cursorPosition = ti.text.length }
            width: parent.width; height: 40; z: ti.activeFocus ? 5 : 0
            T { text: en.label; quiet: true; x: 2; anchors.verticalCenter: parent.verticalCenter }
            TextInput {
                id: ti
                x: 72; width: parent.width - 72 - (en.who ? 120 : 0); height: parent.height; verticalAlignment: TextInput.AlignVCenter; clip: true; focus: true; activeFocusOnTab: true; selectByMouse: true
                color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; selectionColor: "#2168eb"; selectedTextColor: "white"; maximumLength: en.who ? 4000 : 500
                Accessible.name: en.label
                Keys.onTabPressed: e => { if (en.fits.length) en.take(en.fits[0]); else e.accepted = false }
                Keys.onReturnPressed: e => { if (en.fits.length) en.take(en.fits[0]); else nextItemInFocusChain().forceActiveFocus() }
            }
            Rectangle { width: parent.width; height: 1; color: Theme.fill2; anchors.bottom: parent.bottom }
            Glass {
                visible: en.fits.length > 0; tint: Theme.solid; radius: 9; x: 64; y: 40; width: Math.min(420, parent.width - 64); height: en.fits.length * 34 + 8
                Column { x: 4; y: 4; width: parent.width - 8; Repeater { model: en.fits; SideTab { required property string modelData; label: modelData; activeFocusOnTab: false; onClicked: en.take(modelData) } } }
            }
        }
        Column {
            id: heads
            x: 24; y: 12; width: parent.width - 48; z: 2
            Item {
                width: parent.width; height: 44
                T { text: w.from.answers ? "Reply" : "New message"; font.pixelSize: 18; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                Row {
                    spacing: 8; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    IconBtn { icon: "attach"; label: "Add files"; onClicked: pick.open(Desk.home + "/Documents") }
                    Btn { label: "Close"; onClicked: { a.closing = false; w.dirty ? a.leaving = true : w.over() } }
                    Btn { label: box.sending ? "Sending…" : "Send"; icon: "send"; main: true; enabled: !box.sending; onClicked: w.send() }
                }
            }
            Entry { id: to; label: "To"; who: true; Press { visible: !w.more; width: 110; height: 28; label: "Copy to others"; anchors { right: parent.right; verticalCenter: parent.verticalCenter } onClicked: w.more = true; T { text: "Copy to others"; quiet: true; font.pixelSize: 13; anchors.centerIn: parent } } }
            Entry { id: cc; label: "Copy"; who: true; visible: w.more }
            Entry { id: bcc; label: "Hidden"; who: true; visible: w.more; T { text: "Others don’t see these"; quiet: true; font.pixelSize: 12; anchors { right: parent.right; verticalCenter: parent.verticalCenter } } }
            Entry { id: subject; label: "Subject" }
            Flow {
                visible: w.files.length > 0; width: parent.width; spacing: 6; topPadding: 10
                Repeater {
                    model: w.files
                    Rectangle {
                        id: chip
                        required property string modelData
                        height: 30; width: nm.width + 62; radius: 8; color: Theme.fill2
                        Glyph { name: "attach"; size: 14; x: 9; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter }
                        T { id: nm; x: 28; text: chip.modelData.split("/").pop(); width: Math.min(implicitWidth, 220); elide: Text.ElideMiddle; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                        IconBtn { icon: "close"; size: 24; label: "Leave it out"; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter } onClicked: w.files = w.files.filter(f => f !== chip.modelData) }
                    }
                }
            }
        }
        Flickable {
            id: paper
            anchors { left: parent.left; right: parent.right; top: heads.bottom; bottom: parent.bottom; topMargin: 6 } clip: true; contentWidth: width; contentHeight: Math.max(height, words.implicitHeight); boundsBehavior: Flickable.StopAtBounds
            function follow(r) { if (contentY > r.y - 20) contentY = Math.max(0, r.y - 20); else if (contentY + height < r.y + r.height + 20) contentY = r.y + r.height + 20 - height }
            TextEdit {
                id: words
                cursorVisible: activeFocus
                width: paper.width; height: Math.max(implicitHeight, paper.height); leftPadding: 26; rightPadding: 26; topPadding: 8; bottomPadding: 40; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
                color: Theme.ink; font.family: "Geist"; font.pixelSize: 15; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"; activeFocusOnTab: true
                Accessible.name: "Message"
                onCursorRectangleChanged: paper.follow(cursorRectangle)
                T { visible: words.text === ""; text: "Write your message"; quiet: true; font.pixelSize: 15; x: 26; y: 8 }
            }
        }
    }

    // Adding a mailbox
    Flickable {
        id: form
        property string address
        property var known: ({})
        property string by: "own"           // who runs an address of its own: own or google
        property bool bridge: false
        property bool servers: false
        property bool busy: false
        property var old: null              // signing in again: what was used before
        property string problem
        readonly property bool google: known.kind === "other" && by === "google"
        readonly property string how: google ? "app-password" : bridge ? "password" : known.how ?? ""
        readonly property string page: google ? "https://myaccount.google.com/apppasswords" : known.page ?? ""
        readonly property string brand: google ? "Google" : known.title ?? ""
        function reset() { address = ""; known = {}; old = null; by = "own"; bridge = servers = busy = false; problem = ""; ad.text = Session.email ?? ""; pw.text = us.text = ""; ad.forceActiveFocus() }
        function begin(x) {
            const t = x.trim(), k = box.guess(t)
            if (!/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(t) || !k.kind) { problem = "Type your whole email address."; return }
            problem = ""; address = t; known = k; nm.text = Session.name || (Account.trial ? "" : Account.displayName)
            ih.text = k.imap?.host ?? ""; ip.text = k.imap?.port ?? ""; sh.text = k.smtp?.host ?? ""; sp.text = k.smtp?.port ?? ""
            Qt.callLater(() => pw.visible && pw.forceActiveFocus())
        }
        function again(x) {
            begin(x.address); old = x; nm.text = x.name; us.text = x.user === x.address ? "" : x.user
            by = known.kind === "other" && x.imap.host === "imap.gmail.com" ? "google" : "own"; bridge = known.kind === "proton"
            ih.text = x.imap.host; ip.text = x.imap.port; sh.text = x.smtp.host; sp.text = x.smtp.port
        }
        function join() {
            if (busy) return
            const tls = (port, ssl) => old && old.imap.host === ih.text && old.smtp.host === sh.text && port === String(ssl === 993 ? old.imap.port : old.smtp.port) ? (ssl === 993 ? old.imap : old.smtp).tls : bridge ? "start" : Number(port) === ssl ? "tls" : "start"
            busy = true; problem = ""
            box.add({ address: address, name: nm.text.trim(), password: pw.text, user: us.text.trim(),
                imap: google ? { host: "imap.gmail.com", port: 993, tls: "tls" } : { host: ih.text.trim(), port: Number(ip.text), tls: tls(ip.text, 993) },
                smtp: google ? { host: "smtp.gmail.com", port: 465, tls: "tls" } : { host: sh.text.trim(), port: Number(sp.text), tls: tls(sp.text, 465) } })
        }
        Component.onCompleted: reset()
        visible: a.setup; anchors.fill: parent; clip: true; contentWidth: width; contentHeight: Math.max(height, sheet.implicitHeight + 60); boundsBehavior: Flickable.StopAtBounds
        Column {
            id: sheet
            width: Math.min(440, form.width - 40); anchors.centerIn: parent; spacing: 12
            AppIcon { app: "mail"; size: 64; anchors.horizontalCenter: parent.horizontalCenter }
            T { text: form.address ? form.address : "Add your email"; width: parent.width; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 22; font.weight: Font.DemiBold; elide: Text.ElideMiddle }
            // First the address
            Column {
                visible: !form.address; width: parent.width; spacing: 12
                T { text: "Sign in once and your inbox stays here. Your password is locked away on this laptop."; quiet: true; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
                Field { id: ad; label: "Email address"; hint: "you@example.com"; width: parent.width; onAccepted: form.begin(text) }
                Btn { label: "Continue"; main: true; big: true; width: parent.width; onClicked: form.begin(ad.text) }
            }
            // An address of their own can be run by anyone
            Column {
                visible: form.known.kind === "other"; width: parent.width; spacing: 6
                T { text: "Who runs this address?"; font.weight: Font.Medium }
                Chips { options: [{ id: "own", name: "Its own mail server" }, { id: "google", name: "Google" }]; value: form.by; onPicked: id => { form.by = id; form.problem = "" } }
            }
            // Only through the website
            Column {
                visible: form.how === "website"; width: parent.width; spacing: 12
                T { width: parent.width; wrapMode: Text.WordWrap; text: form.known.kind === "proton" ? "Proton only lets other apps in through its own Bridge app, which needs a paid plan. Its website works for everyone." : "Outlook no longer lets other apps sign in with a password. Its website works." }
                Btn { label: "Open " + form.brand + " in Brave"; main: true; big: true; width: parent.width; onClicked: a.web(form.known.site) }
                Btn { visible: form.known.kind === "proton"; label: "I have Proton Mail Bridge"; width: parent.width; onClicked: form.bridge = true }
            }
            // An app password
            Rectangle {
                visible: form.how === "app-password"; width: parent.width; height: steps.implicitHeight + 28; radius: 11; color: Theme.fill
                Column {
                    id: steps
                    x: 16; y: 14; width: parent.width - 32; spacing: 8
                    T { text: form.brand + " needs an app password"; font.weight: Font.DemiBold }
                    T { width: parent.width; wrapMode: Text.WordWrap; quiet: true; text: "It’s a password made only for this app. Turn on two-step sign-in for your account first, or the page won’t offer it." }
                    Btn { label: "Make one in Brave"; icon: "globe"; onClicked: a.web(form.page) }
                }
            }
            T { visible: form.bridge; width: parent.width; wrapMode: Text.WordWrap; quiet: true; text: "Open Bridge and copy the password it shows for this address." }
            Column {
                visible: form.how === "app-password" || form.how === "password"; width: parent.width; spacing: 10
                Field { id: pw; secret: true; label: form.how === "app-password" ? "App password" : "Password"; hint: label; width: parent.width; onAccepted: form.join() }
                Field { id: nm; label: "Your name"; hint: "Your name, as others see it"; width: parent.width; onAccepted: form.join() }
                Press {
                    visible: form.how === "password"; width: parent.width; height: 26; label: "Servers"; onClicked: form.servers = !form.servers
                    Row { spacing: 6; anchors.verticalCenter: parent.verticalCenter; Glyph { name: form.servers ? "less" : "next"; size: 14; color: Theme.quiet; anchors.verticalCenter: parent.verticalCenter } T { text: "Servers"; quiet: true } }
                }
                Column {
                    visible: form.servers && form.how === "password"; width: parent.width; spacing: 10
                    T { text: "Your email provider’s help pages list these."; quiet: true; font.pixelSize: 13 }
                    Row { width: parent.width; spacing: 8; Field { id: ih; label: "Incoming server"; hint: "imap.example.com"; big: 15; width: parent.width - 98 } Field { id: ip; label: "Incoming port"; hint: "993"; numbers: true; big: 15; width: 90 } }
                    Row { width: parent.width; spacing: 8; Field { id: sh; label: "Outgoing server"; hint: "smtp.example.com"; big: 15; width: parent.width - 98 } Field { id: sp; label: "Outgoing port"; hint: "465"; numbers: true; big: 15; width: 90 } }
                    Field { id: us; label: "User name"; hint: "User name, if it isn’t the address"; big: 15; width: parent.width }
                }
                Btn { label: form.busy ? "Signing in…" : "Sign in"; main: true; big: true; width: parent.width; enabled: !form.busy; onClicked: form.join() }
                Btn { visible: !!form.known.site; label: "Use the website instead"; width: parent.width; onClicked: a.web(form.known.site) }
            }
            T { visible: form.problem !== ""; text: form.problem; color: Theme.error; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
            Btn { visible: form.address !== "" || a.adding; enabled: !form.busy; label: form.address ? "Use another address" : "Cancel"; anchors.horizontalCenter: parent.horizontalCenter; onClicked: { if (form.address) form.reset(); else a.adding = false } }
        }
    }

    // What just happened
    Rectangle {
        visible: a.say !== ""; z: 90; radius: 10; color: Theme.solid; border.color: Theme.ring; width: Math.min(a.width - 40, sy.implicitWidth + 32 + (go.visible ? go.width + 10 : 0)); height: Math.max(40, sy.height + 18)
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
        T { id: sy; x: 16; width: Math.min(implicitWidth, a.width - 80 - (go.visible ? go.width : 0)); text: a.say; wrapMode: Text.WordWrap; anchors.verticalCenter: parent.verticalCenter; Accessible.role: Accessible.AlertMessage }
        Btn { id: go; visible: a.saved !== ""; label: "Show"; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } onClicked: Shell.reveal(a.saved) }
    }
    PicChooser { id: pick; many: true; ends: [""]; title: "Add files"; onPicked: p => w.attach(p) }
    Sheet {
        shown: a.leaving; title: "Keep this message?"; onGone: a.leaving = a.closing = false
        T { text: "You haven’t sent it. Drafts keeps it in your mailbox" + (w.files.length ? ", with its files." : "."); width: parent.width; wrapMode: Text.WordWrap }
        buttons: [
            Btn { label: "Throw away"; onClicked: { const c = a.closing; w.over(); if (c) a.done() } },
            Btn { label: "Go back"; onClicked: a.leaving = a.closing = false },
            Btn { label: "Save draft"; main: true; onClicked: { a.leaving = false; box.saveDraft(w.mail()) } }
        ]
    }
    Sheet {
        shown: a.gone !== null; title: "Delete it for good?"; onGone: a.gone = null
        T { text: "This message can’t be brought back."; width: parent.width; wrapMode: Text.WordWrap }
        buttons: [ Btn { label: "Cancel"; onClicked: a.gone = null }, Btn { label: "Delete"; danger: true; onClicked: { const u = a.gone; a.gone = null; a.put(u, "trash") } } ]
    }
    Sheet {
        id: drop
        title: "Remove this mailbox?"; onGone: shown = false
        T { text: a.mine + " and its password leave this laptop. Your mail stays with your email provider."; width: parent.width; wrapMode: Text.WordWrap }
        buttons: [ Btn { label: "Cancel"; onClicked: drop.shown = false }, Btn { label: "Remove"; danger: true; onClicked: { drop.shown = false; a.close(); box.remove(box.account) } } ]
    }
}
