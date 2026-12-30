import QtQuick
import BMC.System
// Any color: ready ones, sliders for hue and depth, or its code.
Column {
    id: r
    property string title
    property string info
    property string value: "#2168eb"
    property var ready: ["#2168eb", "#0e9fc7", "#14a37f", "#5aa02c", "#d59b1d", "#e0702a", "#d1344b", "#c2408f", "#8257d9", "#7d8aa3"]
    property bool open: false
    signal picked(string color)
    width: parent ? parent.width : 0
    readonly property color c: value
    Line {
        title: r.title; info: r.info
        Press {
            label: r.title + ", " + r.value; width: 60; height: 28; solid: true; onClicked: r.open = !r.open
            Rectangle { anchors.fill: parent; radius: 7; color: r.value; border.width: 1; border.color: Theme.light ? "#6b7f9f" : "#aab6ca" }
        }
    }
    Column {
        visible: r.open; width: parent.width; spacing: 12; bottomPadding: 16
        Row {
            spacing: 8
            Repeater {
                model: r.ready
                Press {
                    required property string modelData
                    width: 28; height: 28; radius: 14; solid: true; label: "Color " + modelData; onClicked: r.picked(modelData)
                    Accessible.role: Accessible.RadioButton; Accessible.checked: r.value === modelData
                    Rectangle { anchors.fill: parent; radius: 14; color: modelData; border.width: r.value === modelData ? 3 : 0; border.color: Theme.ink }
                }
            }
        }
        component Range: Item {
            id: g
            property string label
            property real at
            property var stops: []
            signal moved(real v)
            width: Math.min(420, parent.width); height: 28
            Rectangle {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter } height: 12; radius: 6
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: g.stops[0] } GradientStop { position: .17; color: g.stops[1] } GradientStop { position: .33; color: g.stops[2] } GradientStop { position: .5; color: g.stops[3] } GradientStop { position: .67; color: g.stops[4] } GradientStop { position: .83; color: g.stops[5] } GradientStop { position: 1; color: g.stops[6] } }
            }
            Slide { anchors.fill: parent; label: g.label; bare: true; wheels: false; step: .02; value: g.at; onMoved: v => g.moved(v) }
        }
        Range { label: "Hue"; at: Math.max(0, r.c.hslHue); stops: [0, .17, .33, .5, .67, .83, 1].map(h => Qt.hsla(h, .8, .5, 1)); onMoved: v => r.picked("" + Qt.hsla(v, Math.max(.35, r.c.hslSaturation), r.c.hslLightness, 1)) }
        Range { label: "Strength"; at: r.c.hslSaturation; stops: [0, .17, .33, .5, .67, .83, 1].map(h => Qt.hsla(Math.max(0, r.c.hslHue), h, r.c.hslLightness, 1)); onMoved: v => r.picked("" + Qt.hsla(Math.max(0, r.c.hslHue), v, r.c.hslLightness, 1)) }
        Range { label: "Lightness"; at: r.c.hslLightness; stops: [0, .17, .33, .5, .67, .83, 1].map(h => Qt.hsla(Math.max(0, r.c.hslHue), r.c.hslSaturation, h, 1)); onMoved: v => r.picked("" + Qt.hsla(Math.max(0, r.c.hslHue), r.c.hslSaturation, Math.max(.04, Math.min(.96, v)), 1)) }
        Row {
            spacing: 8
            Field { id: code; width: 130; height: 34; big: 14; label: "Color code"; hint: "#2168eb"; onAccepted: if (/^#?[0-9a-fA-F]{6}$/.test(text.trim())) { r.picked("#" + text.trim().replace("#", "").toLowerCase()); text = "" } }
            T { text: "Now " + r.value; quiet: true; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
