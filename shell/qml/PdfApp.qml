import QtQuick
import QtQuick.Pdf
import BMC.System
// PDF reader: scroll, zoom, search, copy text and jump by page or chapter. It only ever reads the file.
FocusScope {
    id: a
    property string path
    property string secret
    property bool side: Desk.load("pdfSide", true)
    onSideChanged: Desk.save("pdfSide", side)
    property string tab: "pages"
    readonly property string title: path ? path.split("/").pop() : ""
    readonly property bool ready: doc.status === PdfDocument.Ready
    focus: true
    function show(file) { path = file; pw.text = ""; doc.password = ""; find.text = ""; doc.source = Desk.fileUrl(file); recent = [file].concat(recent.filter(p => p !== file)).slice(0, 12); Desk.save("pdfRecent", recent); view.forceActiveFocus() }
    property var recent: Desk.load("pdfRecent", [])
    function zoom(by) { view.renderScale = Math.max(.25, Math.min(6, view.renderScale * by)) }
    Keys.onPressed: e => {
        const c = e.modifiers & Qt.ControlModifier; e.accepted = true
        if (c && e.key === Qt.Key_F) find.forceActiveFocus()
        else if (c && (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal)) zoom(1.2)
        else if (c && e.key === Qt.Key_Minus) zoom(1 / 1.2)
        else if (c && e.key === Qt.Key_0) wide()
        else if (c && e.key === Qt.Key_C) view.copySelectionToClipboard()
        else if (c && e.key === Qt.Key_A) view.selectAll()
        else if (e.key === Qt.Key_PageDown || e.key === Qt.Key_Space || e.key === Qt.Key_Right) view.goToPage(Math.min(doc.pageCount - 1, view.currentPage + 1))
        else if (e.key === Qt.Key_PageUp || e.key === Qt.Key_Left) view.goToPage(Math.max(0, view.currentPage - 1))
        else if (e.key === Qt.Key_Home) view.goToPage(0)
        else if (e.key === Qt.Key_End) view.goToPage(doc.pageCount - 1)
        else e.accepted = false
    }
    function wide() { view.scaleToWidth(view.width - 24, view.height) }
    PdfDocument {
        id: doc
        onStatusChanged: if (status === PdfDocument.Ready) fit.restart()
        onPasswordRequired: { ask.shown = true; pw.forceActiveFocus() }
    }
    Timer { id: fit; interval: 60; onTriggered: a.wide() }

    // Top line
    Item {
        id: top
        visible: a.ready; width: parent.width; height: 52; z: 3
        Row { x: 10; spacing: 4; anchors.verticalCenter: parent.verticalCenter
            IconBtn { icon: "side"; label: "Pages and chapters"; on: a.side; onClicked: a.side = !a.side }
            IconBtn { icon: "rise"; label: "Page before"; enabled: view.currentPage > 0; onClicked: view.goToPage(view.currentPage - 1) }
            IconBtn { icon: "less"; label: "Next page"; enabled: view.currentPage < doc.pageCount - 1; onClicked: view.goToPage(view.currentPage + 1) }
            Rectangle { width: 46; height: 30; radius: 7; color: Theme.fill; border.width: num.activeFocus ? 2 : 0; border.color: Theme.focus; anchors.verticalCenter: parent.verticalCenter
                TextInput { id: num; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter; color: Theme.ink; font.family: "Geist"; font.pixelSize: 14; selectByMouse: true; selectionColor: "#2168eb"; selectedTextColor: "white"; inputMethodHints: Qt.ImhDigitsOnly; Accessible.name: "Page"; maximumLength: 6
                    readonly property string real: "" + (view.currentPage + 1)
                    onRealChanged: if (!activeFocus) text = real
                    onActiveFocusChanged: activeFocus ? selectAll() : text = real
                    onAccepted: { const n = Number(text); if (n >= 1 && n <= doc.pageCount) view.goToPage(n - 1); view.forceActiveFocus() } } }
            T { text: "of " + doc.pageCount; quiet: true; leftPadding: 4; anchors.verticalCenter: parent.verticalCenter }
        }
        Row { anchors.centerIn: parent; spacing: 2; visible: parent.width > 720
            IconBtn { icon: "minimize"; label: "Smaller"; onClicked: a.zoom(1 / 1.2) }
            Press { width: 58; height: 32; label: "Fit the window"; onClicked: a.wide(); T { text: Math.round(view.renderScale * 100) + "%"; anchors.centerIn: parent } }
            IconBtn { icon: "plus"; label: "Bigger"; onClicked: a.zoom(1.2) }
            IconBtn { icon: "restart"; label: "Turn the page"; onClicked: view.pageRotation = (view.pageRotation + 90) % 360 }
        }
        Row { spacing: 4; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            T { visible: find.text !== ""; text: view.searchModel.count ? (view.searchModel.currentResult + 1) + " of " + view.searchModel.count : "Not found"; quiet: true; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
            IconBtn { visible: find.text !== ""; icon: "rise"; label: "Match before"; onClicked: view.searchBack() }
            IconBtn { visible: find.text !== ""; icon: "less"; label: "Next match"; onClicked: view.searchForward() }
            SearchBox { id: find; width: Math.min(190, top.width * .24); hint: "Find"; onAccepted: view.searchForward() }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.fill2; anchors.bottom: parent.bottom }
    }

    // Pages and chapters
    SidePane {
        id: strip
        visible: a.ready && a.side; width: 170; height: parent.height - 52; y: 52
        Chips { id: tabs; options: [{ id: "pages", name: "Pages" }, { id: "marks", name: "Chapters" }]; value: a.tab; onPicked: id => a.tab = id }
        ListView {
            id: thumbs
            visible: a.tab === "pages"; anchors { fill: parent; topMargin: 40 } clip: true; spacing: 10; model: a.ready && visible ? doc.pageCount : 0; currentIndex: view.currentPage; boundsBehavior: Flickable.StopAtBounds
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Press {
                id: th
                required property int index
                readonly property size s: doc.pagePointSize(index)
                readonly property bool on: index === view.currentPage
                width: 140; height: Math.min(190, 124 * s.height / Math.max(1, s.width)) + 24; label: "Page " + (index + 1); ringInside: true; onClicked: view.goToPage(index)
                Rectangle { x: 6; y: 2; width: 128; height: parent.height - 22; radius: 5; color: th.on ? Theme.on : "transparent"
                    PdfPageImage { anchors { fill: parent; margins: 3 } document: doc; currentFrame: th.index; asynchronous: true; fillMode: Image.PreserveAspectFit; sourceSize.width: 244 } }
                T { text: th.index + 1; font.pixelSize: 12; quiet: !th.on; anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } }
            }
        }
        TreeView {
            visible: a.tab === "marks"; anchors { fill: parent; topMargin: 40 } clip: true; boundsBehavior: Flickable.StopAtBounds
            model: PdfBookmarkModel { document: doc }     // Qt crashes when this is null, even for a moment
            columnWidthProvider: () => width
            delegate: Press {
                id: mk
                required property int depth
                required property bool hasChildren
                required property bool expanded
                required property int row
                required property string title
                required property int page
                required property point location
                required property real zoom
                required property TreeView treeView
                implicitHeight: 30; label: title; ringInside: true; onClicked: { if (hasChildren) treeView.toggleExpanded(row); view.goToLocation(page, location, view.renderScale) }
                Rectangle { anchors.fill: parent; radius: 6; color: mk.hovered ? Theme.fill2 : "transparent" }
                Glyph { visible: mk.hasChildren; name: mk.expanded ? "less" : "next"; size: 11; x: 2 + mk.depth * 10; anchors.verticalCenter: parent.verticalCenter }
                T { text: mk.title; x: 17 + mk.depth * 10; width: parent.width - x - 4; elide: Text.ElideRight; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
            }
            T { visible: parent.rows === 0; text: "This PDF has no chapters."; quiet: true; font.pixelSize: 13; width: parent.width - 8; wrapMode: Text.WordWrap }
        }
    }
    Rectangle { visible: a.ready; anchors { left: strip.visible ? strip.right : parent.left; right: parent.right; top: top.bottom; bottom: parent.bottom } color: Theme.light ? "#dfe6f0" : "#07090e" }
    PdfMultiPageView {
        id: view
        visible: a.ready; clip: true
        anchors { left: strip.visible ? strip.right : parent.left; right: parent.right; top: top.bottom; bottom: parent.bottom }
        document: doc; searchString: find.text
        onWidthChanged: if (a.ready && !fit.running) keep.restart()
        Timer { id: keep; interval: 200; onTriggered: if (view.renderScale * (doc.maxPageWidth || 1) > view.width) a.wide() }
    }

    Column {
        visible: !a.ready; anchors.centerIn: parent; spacing: 12; width: Math.min(420, parent.width - 60)
        AppIcon { app: "pdf"; size: 84; anchors.horizontalCenter: parent.horizontalCenter }
        T { text: doc.status === PdfDocument.Error && !ask.shown ? "This PDF couldn’t be opened. It may be damaged." : doc.status === PdfDocument.Loading ? "Opening…" : "Open a PDF from Files, or drop one here."; quiet: true; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
        Repeater { model: a.path ? [] : a.recent.filter(p => Files.kindAt(p) === "pdf").slice(0, 6); MenuLine { required property string modelData; label: modelData.split("/").pop(); icon: "lines"; onClicked: a.show(modelData) } }
        Btn { label: "Open Files"; main: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: Shell.open("files") }
    }
    Sheet {
        id: ask
        title: "This PDF is locked"; onGone: { shown = false; a.path = "" }
        T { text: pw.tried ? "That password didn’t open it." : "Type its password to read it."; color: pw.tried ? Theme.error : Theme.quiet }
        Field { id: pw; property bool tried: false; secret: true; label: "Password"; width: parent.width; onAccepted: ok.clicked() }
        buttons: [Btn { label: "Cancel"; onClicked: ask.gone() }, Btn { id: ok; label: "Open"; main: true; onClicked: { ask.shown = false; pw.tried = true; doc.password = pw.text; pw.text = "" } }]
    }
}
