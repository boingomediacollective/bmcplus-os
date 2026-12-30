import QtQuick
import BMC.System
// A slider for a number. It changes things while it moves, and says the number beside it.
Line {
    id: r
    property string key
    property real from: 0
    property real to: 100
    property real step: 1
    property string unit: "%"
    property real value: key ? Pref[key] : from
    property var say: v => v + unit
    signal moved(real v)
    Row {
        spacing: 12
        Slide {
            width: 190; wheels: false; label: r.title; step: r.step / (r.to - r.from); value: (r.value - r.from) / (r.to - r.from)
            Accessible.description: r.say(r.value)
            onMoved: v => { const n = Math.round((r.from + v * (r.to - r.from)) / r.step) * r.step, x = Math.max(r.from, Math.min(r.to, n)); if (x === r.value) return; if (r.key) Pref[r.key] = x; r.moved(x) }
        }
        T { text: r.say(r.value); width: Math.max(48, implicitWidth); horizontalAlignment: Text.AlignRight; font.features: ({ "tnum": 1 }); anchors.verticalCenter: parent.verticalCenter }
    }
}
