import QtQuick
import "calc.js" as Calc
FocusScope {
    id: c
    property string line
    property string past
    property bool fresh: false
    readonly property string ans: Calc.solve(line) ?? ""
    focus: true
    function put(k) {
        if (k === "C") { line = ""; past = "" }
        else if (k === "erase") line = fresh ? "" : line.slice(0, -1)
        else if (k === "=") { if (ans !== "") { past = line + " ="; line = ans; fresh = true; return } }
        else { if (fresh && /[0-9.(]/.test(k)) line = ""; if (line.length < 60) line = Calc.add(line, k) }
        fresh = false
    }
    Keys.onPressed: e => {
        const k = ({ "*": "×", "/": "÷", "-": "−", ",": ".", "=": "=", "x": "×" })[e.text] ?? e.text
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) put("=")
        else if (e.key === Qt.Key_Backspace) put("erase")
        else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Delete) put("C")
        else if (k && "0123456789.+−×÷%()=".includes(k)) put(k)
        else { e.accepted = false; return }
        e.accepted = true
    }
    Column {
        anchors { left: parent.left; right: parent.right; bottom: keys.top; margins: 18 }
        T { text: c.past || " "; quiet: true; width: parent.width; horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft }
        T { text: c.line || "0"; font.pixelSize: 38; font.weight: Font.DemiBold; font.letterSpacing: -1; width: parent.width; horizontalAlignment: Text.AlignRight; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 18; elide: Text.ElideLeft; height: 50 }
        T { text: c.ans !== "" && c.ans !== c.line ? "= " + c.ans : " "; quiet: true; font.pixelSize: 17; width: parent.width; horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft }
    }
    Grid {
        id: keys
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14 }
        height: Math.min(parent.height * .68, 420); columns: 4; spacing: 8
        Repeater {
            model: ["C", "(", ")", "÷", "7", "8", "9", "×", "4", "5", "6", "−", "1", "2", "3", "+", "0", ".", "%", "="]
            Press {
                id: k
                required property string modelData
                width: (keys.width - 24) / 4; height: (keys.height - 32) / 5; radius: 12; label: modelData; activeFocusOnTab: false
                onClicked: { c.put(modelData); c.forceActiveFocus() }
                Rectangle { anchors.fill: parent; radius: 12; color: k.modelData === "=" ? Theme.main : "÷×−+".includes(k.modelData) ? Theme.fill2 : Theme.fill; opacity: k.down ? .6 : k.hovered ? .85 : 1 }
                T { text: k.modelData; font.pixelSize: 20; font.weight: Font.Medium; color: k.modelData === "=" ? Theme.mainInk : Theme.ink; anchors.centerIn: parent }
            }
        }
    }
}
