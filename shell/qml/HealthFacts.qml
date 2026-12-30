import QtQuick
import "health.js" as Words
// How a laptop is doing, a line for each part. `facts` is what the laptop said.
Column {
    id: h
    property var facts
    width: parent ? parent.width : 0
    Repeater {
        model: Words.checks(h.facts)
        Line { required property var modelData; title: modelData.name; info: modelData.about; Accessible.role: Accessible.StaticText; Accessible.name: title + ": " + dot.text
            HubDot { id: dot; tone: modelData.tone; text: modelData.value; width: Math.min(implicitWidth, h.width * .66) } }
    }
}
