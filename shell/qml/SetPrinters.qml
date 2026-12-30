import QtQuick
import BMC.System
Column {
    id: p
    property string sure
    Component.onCompleted: { Printers.refresh(); Printers.look() }
    Tell { visible: !Printers.available; text: "Printing isn’t part of this copy of bmcOS." }
    Card { visible: Printers.available; title: "Your printers"
        Tell { visible: Printers.list.length === 0; text: "None yet. Pick one below." }
        Repeater { model: Printers.list
            Line { id: r; required property var modelData; title: modelData.name; info: (modelData.now ? "Used first. " : "") + modelData.state + (modelData.jobs ? ", " + modelData.jobs + " waiting" : "")
                Row { spacing: 8
                    Btn { visible: !r.modelData.now; label: "Use first"; onClicked: Printers.use(r.modelData.id) }
                    Btn { visible: r.modelData.jobs > 0; label: "Cancel all"; onClicked: Printers.clear(r.modelData.id) }
                    Btn { label: "Test page"; onClicked: Printers.testPage(r.modelData.id) }
                    Btn { label: p.sure === r.modelData.id ? "Remove it?" : "Remove"; onClicked: { if (p.sure === r.modelData.id) { Printers.remove(r.modelData.id); p.sure = "" } else p.sure = r.modelData.id } } } } }
    }
    Card { visible: Printers.available; title: Printers.looking ? "Found nearby, still looking…" : "Found nearby"; info: "Printers on your Wi-Fi and on USB. Turn the printer on first."
        Tell { visible: Printers.nearby.length === 0; text: Printers.looking ? "Nothing found yet." : "Nothing found. Check that the printer is on the same Wi-Fi." }
        Repeater { model: Printers.nearby; Line { id: n; required property var modelData; title: modelData.name; Btn { label: "Add"; icon: "plus"; onClicked: Printers.add(n.modelData.uri, n.modelData.name) } } }
        Line { visible: !Printers.looking; title: "Look again"; Btn { label: "Look"; onClicked: Printers.look() } }
        Line { title: "Add by address"; info: "When it doesn’t show up. The printer’s own menu shows its address."; find: "ip"; Row { spacing: 8; Field { id: ad; label: "Printer address"; hint: "192.168.1.50"; width: 170; height: 34; big: 14; onAccepted: Printers.addAddress(text.trim()) } Btn { label: "Add"; height: 34; enabled: ad.text.trim() !== ""; onClicked: Printers.addAddress(ad.text.trim()) } } }
        Tell { visible: Printers.problem !== ""; text: Printers.problem; color: Theme.error }
    }
}
