import QtQuick
Item {
    id: c
    property bool big: false
    property date now: new Date()
    Timer { interval: 1000; repeat: true; running: c.visible; triggeredOnStart: true; onTriggered: c.now = new Date() }
    Column {
        anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter } width: parent.width - 28
        T { text: Qt.formatTime(c.now, Shell.clock24 ? "HH:mm" : "h:mm AP"); font.pixelSize: c.big ? 30 : 20; font.weight: Font.DemiBold; font.letterSpacing: -.5; width: parent.width; elide: Text.ElideRight }
        T { text: Qt.formatDate(c.now, c.big ? "dddd,\nMMMM d" : "ddd, MMM d"); quiet: true; font.pixelSize: c.big ? 14 : 12 }
    }
}
