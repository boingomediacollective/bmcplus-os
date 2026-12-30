import QtQuick
import QtQuick.Controls.Basic
// Labelled day and time. `at` is milliseconds, or 0 for none.
Column {
    id: w
    property string label
    property string info
    property real at: 0
    property bool needed: true
    readonly property date day: at ? new Date(at) : new Date()
    signal picked()
    width: parent ? parent.width : 300; spacing: 6
    function set(f) { const d = new Date(at || Math.ceil((Date.now() + 3600000) / 1800000) * 1800000); f(d); at = d.getTime(); picked() }
    T { text: w.label; visible: text; font.pixelSize: 13; font.weight: Font.Medium }
    Flow {
        width: parent.width; spacing: 8
        Btn { id: dayBtn; height: 38; icon: "clock"; label: w.at ? Qt.formatDate(w.day, "ddd, MMM d, yyyy") : "Pick a day"; onClicked: { cal.month = new Date(w.day.getFullYear(), w.day.getMonth(), 1); cal.open() } }
        component Step: Row {
            property string text
            property string label
            signal go(int by)
            spacing: 2; visible: w.at > 0; height: 38
            Btn { label: "−"; height: 38; Accessible.name: parent.label + " earlier"; onClicked: parent.go(-1) }
            T { text: parent.text; width: 34; height: 38; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.pixelSize: 15; font.weight: Font.Medium }
            Btn { label: "+"; height: 38; Accessible.name: parent.label + " later"; onClicked: parent.go(1) }
        }
        Step { label: "Hour"; text: Shell.clock24 ? Qt.formatTime(w.day, "HH") : Qt.formatTime(w.day, "h AP").split(" ")[0]; onGo: by => w.set(d => d.setHours(d.getHours() + by)) }
        Step { label: "Minutes"; text: Qt.formatTime(w.day, "mm"); onGo: by => w.set(d => d.setMinutes(Math.floor(d.getMinutes() / 5 + (by > 0 ? 1 : d.getMinutes() % 5 ? 0 : -1)) * 5, 0, 0)) }
        Btn { visible: w.at > 0 && !Shell.clock24; height: 38; label: w.day.getHours() < 12 ? "AM" : "PM"; onClicked: w.set(d => d.setHours((d.getHours() + 12) % 24)) }
        Btn { visible: w.at > 0 && !w.needed; height: 38; label: ""; icon: "close"; Accessible.name: "Clear"; onClicked: { w.at = 0; w.picked() } }
    }
    T { visible: text; text: w.info; quiet: true; font.pixelSize: 13; width: parent.width; wrapMode: Text.WordWrap }
    Popup {
        id: cal
        property date month: new Date()
        readonly property int lead: month.getDay()
        readonly property int days: new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate()
        parent: dayBtn; y: 44; width: 266; padding: 12
        background: Rectangle { radius: 12; color: Theme.light ? "#ffffff" : "#1a2030"; border.color: Theme.ring }
        contentItem: Column {
            spacing: 6
            Item {
                width: parent.width; height: 32
                Btn { label: ""; icon: "back"; Accessible.name: "Month before"; onClicked: cal.month = new Date(cal.month.getFullYear(), cal.month.getMonth() - 1, 1) }
                T { text: Qt.formatDate(cal.month, "MMMM yyyy"); font.weight: Font.DemiBold; anchors.centerIn: parent }
                Btn { label: ""; icon: "next"; Accessible.name: "Month after"; anchors.right: parent.right; onClicked: cal.month = new Date(cal.month.getFullYear(), cal.month.getMonth() + 1, 1) }
            }
            Grid {
                columns: 7
                Repeater { model: ["S", "M", "T", "W", "T", "F", "S"]; T { required property string modelData; width: 34; height: 24; text: modelData; quiet: true; font.pixelSize: 13; horizontalAlignment: Text.AlignHCenter } }
                Repeater {
                    model: cal.lead + cal.days
                    Press {
                        id: b
                        required property int index
                        readonly property int day: index - cal.lead + 1
                        readonly property bool on: w.at > 0 && new Date(cal.month.getFullYear(), cal.month.getMonth(), day).toDateString() === w.day.toDateString()
                        solid: true; enabled: day > 0; activeFocusOnTab: day > 0; width: 34; height: 32; label: day > 0 ? Qt.formatDate(new Date(cal.month.getFullYear(), cal.month.getMonth(), day), "MMMM d") : ""
                        onClicked: { w.set(d => d.setFullYear(cal.month.getFullYear(), cal.month.getMonth(), day)); cal.close() }
                        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 7; color: b.on ? Theme.on : b.hovered && b.day > 0 ? Theme.fill2 : "transparent" }
                        T { text: b.day > 0 ? b.day : ""; anchors.centerIn: parent; color: b.on ? Theme.pickInk : Theme.ink }
                    }
                }
            }
        }
    }
}
