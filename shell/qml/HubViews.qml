import QtQuick
import QtQuick.Shapes
import "hub.js" as Words
// Views on bmcplus.tv over the last 7 days. Days before the site started counting stay empty, not zero.
Item {
    id: v
    property var days: []
    readonly property var known: days.filter(d => d.views !== null)
    readonly property real roof: Words.roof(Math.max(0, ...known.map(d => d.views)))
    readonly property real step: (width - 2 * edge) / Math.max(1, days.length - 1)
    readonly property real edge: 26
    readonly property real floor: height - 32
    property int near: -1
    function dot(i) { return Qt.point(edge + i * step, floor - (days[i].views ?? 0) / roof * (floor - 30)) }
    readonly property var line: days.map((d, i) => d.views === null ? null : dot(i)).filter(p => p)
    readonly property int shown: near >= 0 && days[near]?.views !== null ? near : days.length - 1
    implicitHeight: 186
    Accessible.role: Accessible.Chart
    Accessible.name: "Views, last 7 days. " + known.map(d => d.name + ": " + d.views).join(", ")

    Repeater { model: 3; Rectangle { required property int index; x: v.edge; width: v.width - 2 * v.edge; height: 1; y: Math.round(30 + (v.floor - 30) * index / 2); color: Theme.fill2 } }
    Shape {
        anchors.fill: parent; visible: v.line.length > 1; preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: "transparent"; fillColor: Theme.fill2
            PathPolyline { path: v.line.length > 1 ? [Qt.point(v.line[0].x, v.floor), ...v.line, Qt.point(v.line[v.line.length - 1].x, v.floor), Qt.point(v.line[0].x, v.floor)] : [] } }
        ShapePath { strokeColor: Theme.main; strokeWidth: 2; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathPolyline { path: v.line } }
    }
    Repeater {
        model: v.days
        T { required property var modelData; required property int index
            text: modelData.name; quiet: index !== v.shown; opacity: modelData.views === null ? .55 : 1; font.pixelSize: 13
            x: v.edge + index * v.step - width / 2; y: v.height - 20 }
    }
    Item {
        visible: v.line.length > 0
        readonly property point at: visible ? v.dot(v.shown) : Qt.point(0, 0)
        x: at.x; y: at.y
        Rectangle { width: 10; height: 10; radius: 5; x: -5; y: -5; color: Theme.main }
        T { text: v.days[v.shown]?.views ?? ""; font.pixelSize: 15; font.weight: Font.DemiBold; x: -width / 2; y: -30 }
    }
    HoverHandler { onPointChanged: v.near = Math.max(0, Math.min(v.days.length - 1, Math.round((point.position.x - v.edge) / v.step))); onHoveredChanged: if (!hovered) v.near = -1 }
}
