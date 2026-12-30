import QtQuick
import BMC.System
// A switch for one yes-or-no choice in Pref, or for anything with `on` and `flipped`.
Line {
    id: r
    property string key
    property bool on: key ? Pref[key] : false
    property bool can: true
    signal flipped(bool on)
    Switch { label: r.title; Accessible.description: r.info; on: r.on; enabled: r.can; opacity: r.can ? 1 : .45; onFlipped: v => { if (r.key) Pref[r.key] = v; r.flipped(v) } }
}
