import QtQuick
import QtQuick.Shapes
// The small moving line in the performance widget. points: numbers from 0 to 1.
Shape {
    id: s
    property var points: []
    property color color: Theme.main
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeColor: s.color; strokeWidth: 1.5; fillColor: "transparent"
        joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
        PathPolyline { path: s.points.map((v, i) => Qt.point(i * s.width / Math.max(1, s.points.length - 1), 1 + (1 - v) * (s.height - 2))) }
    }
}
