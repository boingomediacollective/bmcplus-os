import QtQuick
import BMC.System
// The control center belongs to the desktop. This page only opens its editor.
Column {
    readonly property bool can: typeof Shell.editControls === "function"
    Card { title: "Control center"; info: "Open it from the Wi-Fi and sound icons at the top right."
        Line { visible: can; title: "Choose and arrange controls"; info: "Drag tiles, change their size, add new ones."; find: "edit customize quick settings"; Btn { label: "Edit"; main: true; onClicked: Shell.editControls() } }
        Line { visible: can; title: "Start over"; info: "Puts the controls back to how bmcOS came."; Btn { label: "Reset"; onClicked: Shell.resetControls() } }
        Line { title: "Open the control center"; Btn { label: "Open"; onClicked: Shell.pane = "quick" } }
    }
}
