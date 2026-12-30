import QtQuick
import BMC.System
// A short look around the desktop. Each step lights up the real thing and says what it does.
FocusScope {
    id: t
    focus: true
    property int at: 0
    readonly property var steps: [
        { title: "Search everything", body: "Apps, files and every setting. Press the Windows key and S from anywhere.", rect: Qt.rect(width / 2 - Math.min(420, width * .3) / 2 - 6, 4, Math.min(420, width * .3) + 12, 38), show: Pref.barSearch },
        { title: "Control center", body: "Wi-Fi, sound, brightness and more. You choose what is in it. The bell beside it keeps your notifications.", rect: Qt.rect(width - 330, 2, 314, 42), show: true },
        { title: "Your dock", body: "Drag apps, files and folders here to keep them close. Drag them off to remove them. It slides away when a window needs the room.", rect: Qt.rect(Shell.dockPlace.x - 6, Shell.dockPlace.y - 6, Shell.dockPlace.width + 12, Shell.dockPlace.height + 6), show: true },
        { title: "The desktop is yours", body: "Drop files anywhere, drag widgets around, and right-click for a new folder or another background.", rect: Qt.rect(0, 0, 0, 0), show: true },
        { title: "Handy keys", body: "Windows key opens the BMC+ menu. Windows key and Tab shows every window. Windows key, Shift and S takes a screenshot.", rect: Qt.rect(0, 0, 0, 0), show: true }].filter(s => s.show)
    readonly property var now: steps[at]
    readonly property rect hole: now.rect
    function go(n) { if (at + n >= steps.length) Shell.pane = ""
        else at = Math.max(0, at + n) }
    Component.onCompleted: { forceActiveFocus(); next.forceActiveFocus() }
    Keys.onRightPressed: go(1)
    Keys.onLeftPressed: go(-1)
    Keys.onEscapePressed: Shell.pane = ""
    MouseArea { anchors.fill: parent }       // a click beside the card doesn't end it
    component Dark: Rectangle { color: "#b302040a" }
    Dark { width: t.width; height: t.hole.width ? Math.max(0, t.hole.y) : t.height }
    Dark { visible: t.hole.width > 0; y: t.hole.y + t.hole.height; width: t.width; height: t.height - y }
    Dark { visible: t.hole.width > 0; y: t.hole.y; height: t.hole.height; width: Math.max(0, t.hole.x) }
    Dark { visible: t.hole.width > 0; x: t.hole.x + t.hole.width; y: t.hole.y; height: t.hole.height; width: t.width - x }
    Rectangle { visible: t.hole.width > 0; x: t.hole.x; y: t.hole.y; width: t.hole.width; height: t.hole.height; radius: 12; color: "transparent"; border.width: 2; border.color: Theme.on }
    Glass {
        tint: Theme.panel; radius: 18; width: 420; height: c.implicitHeight + 48
        readonly property bool low: t.hole.width > 0 && t.hole.y > t.height / 2
        readonly property bool beside: t.hole.width > 0 && t.hole.height > t.hole.width
        x: beside ? t.hole.x + t.hole.width + 24 : t.hole.width ? Math.max(20, Math.min(t.width - width - 20, t.hole.x + t.hole.width / 2 - width / 2)) : (t.width - width) / 2
        y: beside || !t.hole.width ? (t.height - height) / 2 : low ? t.hole.y - height - 24 : t.hole.y + t.hole.height + 20
        Column {
            id: c
            x: 26; y: 24; width: parent.width - 52; spacing: 8
            T { text: t.now.title; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.6; Accessible.role: Accessible.Heading; Accessible.name: text }
            T { text: t.now.body; quiet: true; font.pixelSize: 15; width: parent.width; wrapMode: Text.WordWrap; bottomPadding: 10 }
            Item {
                width: parent.width; height: 36
                T { text: (t.at + 1) + " of " + t.steps.length; quiet: true; anchors.verticalCenter: parent.verticalCenter }
                Row {
                    anchors.right: parent.right; spacing: 8
                    Btn { visible: t.at === 0; label: "Skip"; onClicked: Shell.pane = "" }
                    Btn { visible: t.at > 0; label: "Back"; onClicked: t.go(-1) }
                    Btn { id: next; main: true; label: t.at === t.steps.length - 1 ? "Done" : "Next"; onClicked: t.go(1) }
                }
            }
        }
    }
}
