import QtQuick
import BMC.System
// Only settings that really change something in this version.
Item {
    id: s
    readonly property var pages: [["account", "Account", "person"], ["look", "Appearance", "paint"], ["dock", "Dock", "dock"], ["widgets", "Widgets", "grid"], ["sound", "Sound", "sound"], ["screen", "Screen and clock", "sun"],
        ["touch", "Touchpad", "touchpad"], ["wifi", "Wi-Fi", "wifi"], ["power", "Power and performance", "power"], ["lock", "Lock and PIN", "lock"], ["keys", "Keyboard shortcuts", "keyboard"], ["about", "About", "info"]].concat(Laptop.mode === "desk" ? [["updates", "Updates", "restart"], ["laptop", "This laptop", "laptop"]] : Laptop.mode !== "stick" ? [] : Laptop.kept ? [["updates", "Updates", "restart"], ["laptop", "This USB", "usb"]] : [["laptop", "This USB", "usb"]])
    Rectangle { id: side; width: 218; height: parent.height; color: Theme.fill; Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Theme.fill2 } }
    Column {
        x: 10; y: 12; width: side.width - 20; spacing: 2
        Repeater {
            model: s.pages
            Press {
                id: n
                required property var modelData
                readonly property bool on: Shell.settingsPage === modelData[0]
                width: parent.width; height: 34; label: modelData[1]; ringInside: true
                Accessible.role: Accessible.PageTab; Accessible.selected: on
                onClicked: Shell.settingsPage = modelData[0]
                Rectangle { anchors.fill: parent; radius: 7; color: n.on ? Theme.on : n.hovered ? Theme.fill2 : "transparent" }
                Row { x: 10; spacing: 11; anchors.verticalCenter: parent.verticalCenter
                    Glyph { name: n.modelData[2]; size: 17; color: n.on ? Theme.pickInk : Theme.ink; anchors.verticalCenter: parent.verticalCenter }
                    T { text: n.label; font.weight: n.on ? Font.DemiBold : Font.Normal; color: n.on ? Theme.pickInk : Theme.ink } }
            }
        }
    }
    Flickable {
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom } clip: true
        contentHeight: page.implicitHeight + 48; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: page
            x: 28; y: 22; width: Math.min(parent.width - 56, 640)
            T { text: s.pages.find(p => p[0] === Shell.settingsPage)[1]; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -.5; bottomPadding: 14 }
            Loader { width: parent.width; sourceComponent: ({ account: account, look: look, dock: dock, widgets: widgets, sound: sound, screen: screen, touch: touch, wifi: wifi, power: power, lock: lock, keys: keys, about: about, laptop: laptop, updates: updates })[Shell.settingsPage] }
        }
    }
    component Toggle: Line { id: tg; property bool on; signal flipped(bool on); Switch { label: tg.title; on: tg.on; onFlipped: v => tg.flipped(v) } }

    Component { id: account; Column {
        Line { first: true; title: "BMC+"; info: Session.signedIn ? "Signed in as " + Session.email : "Not signed in. BMC Hub and the shared drive need it."
            Btn { label: Session.signedIn ? "Sign out" : "Sign in"; onClicked: Session.signedIn ? Session.signOut() : Shell.signIn() } }
        Line { title: "Name on this laptop"; info: why; property string why: ""
            Field { id: un; label: "Name on this laptop"; width: 220; height: 38; text: Account.username; onAccepted: { parent.parent.why = Account.takeUsername(text); if (!parent.parent.why) Shell.notify("check", "Name changed", Account.displayName) } } }
        T { topPadding: 14; quiet: true; width: parent.width; wrapMode: Text.WordWrap; text: "Signing out keeps your files here, and your PIN or password still opens the laptop." } } }
    Component { id: laptop; LaptopPage {} }
    Component { id: updates; UpdatePage {} }
    Component { id: look; LookPicker {} }
    Component { id: dock; DockPicker {} }
    Component { id: widgets; Column { Repeater { model: [["perf", "Performance"], ["export", "Exports"], ["cal", "Calendar"], ["clock", "Clock"], ["notes", "Notes"]]
        Toggle { required property var modelData; required property int index; first: index === 0; title: modelData[1]; on: Shell.widgets.includes(modelData[0]); onFlipped: Shell.widgets = Shell.flip(Shell.widgets, modelData[0]) } }
        Line { title: "Positions"; info: "Drag a widget on the desktop to move it."; Btn { label: "Put them back"; onClicked: Shell.spots = ({}) } } } }
    Component { id: sound; Column {
        Line { first: true; title: "Volume"; info: Audio.available ? "" : "No speakers or headphones found."; Slide { visible: Audio.available; label: "Volume"; width: 220; value: Audio.muted ? 0 : Audio.volume; onMoved: v => Audio.volume = v } }
        Toggle { title: "BMC+ sounds"; info: "Soft sounds for locking, notifications and the trash."; on: Shell.sounds; onFlipped: v => Shell.sounds = v }
        Line { title: "Startup sound"; info: "Plays once when bmcOS starts."; Btn { label: "Listen"; onClicked: Audio.play("startup") } } } }
    Component { id: screen; Column {
        Line { first: true; title: "Brightness"; info: Sys.hasBrightness ? "" : "This screen can’t be dimmed from here."; Slide { visible: Sys.hasBrightness; label: "Brightness"; width: 220; value: Sys.brightness; onMoved: v => Sys.brightness = v } }
        Toggle { title: "24-hour clock"; on: Shell.clock24; onFlipped: v => Shell.clock24 = v } } }
    Component { id: touch; Column {
        id: tc
        readonly property bool found: Desk.hasTouchpad()
        T { visible: !tc.found; text: "No touchpad found."; quiet: true; bottomPadding: 10 }
        component Pad: Toggle { property string key; visible: tc.found; Component.onCompleted: on = Desk.touchpad(key) ?? false; onFlipped: v => { Desk.setTouchpad(key, v); on = v } }
        Pad { first: true; title: "Tap to click"; key: "tapToClick" }
        Pad { title: "Reverse scrolling"; info: "Content follows your fingers, like a phone."; key: "naturalScroll" }
        Pad { title: "Ignore the touchpad while typing"; key: "disableWhileTyping" }
        Line { visible: tc.found; title: "Pointer speed"; Slide { id: ps; label: "Pointer speed"; width: 220; Component.onCompleted: value = ((Desk.touchpad("pointerAcceleration") ?? 0) + 1) / 2; onMoved: v => { value = v; Desk.setTouchpad("pointerAcceleration", v * 2 - 1) } } }
        T { topPadding: 14; bottomPadding: 6; text: "Three fingers"; quiet: true }
        Repeater { model: [["Swipe up", "Show all windows"], ["Swipe down", "Show the desktop"], ["Swipe left or right", "Switch apps"]]; Line { required property var modelData; title: modelData[0]; T { text: parent.parent.modelData[1]; quiet: true } } } } }
    Component { id: wifi; Column {
        Toggle { first: true; visible: Net.available; title: "Wi-Fi"; info: Net.current ? "Connected to " + Net.current : Net.wired ? "Connected by cable" : "Not connected"; on: Net.on; onFlipped: v => Net.setOn(v) }
        T { visible: !Net.available; quiet: true; text: Net.wired ? "Connected by cable. No Wi-Fi adapter found." : "No Wi-Fi adapter found on this laptop."; bottomPadding: 12 }
        Btn { visible: Net.available; label: "Choose a network"; onClicked: Shell.pane = "quick" } } }
    Component { id: power; Column {
        MotionPicker { width: parent.width }
        Line { title: "Power"; info: Shell.powerWords[Sys.mode]; Chips { options: [{ id: "auto", name: "Automatic" }, { id: "edit", name: "Edit" }, { id: "render", name: "Render" }, { id: "live", name: "Live" }, { id: "quiet", name: "Quiet" }]; value: Sys.mode; onPicked: id => Sys.mode = id } }
        Line { title: "Choose where power goes"; info: "Between your open apps, with speed limits."; Btn { label: "Open Toolbox"; onClicked: Shell.open("toolbox", "power") } } } }
    Component { id: lock; Column {
        Line { first: true; title: "Lock after"; info: "When nobody touches the laptop."; Chips { options: [{ id: "5", name: "5 min" }, { id: "10", name: "10 min" }, { id: "30", name: "30 min" }, { id: "0", name: "Never" }]; value: "" + Shell.lockAfter; onPicked: id => Shell.lockAfter = parseInt(id) } }
        Line { title: "Lock now"; info: "Windows key and L"; Btn { label: "Lock"; icon: "lock"; onClicked: Shell.lock() } }
        Column {
            id: ch
            property string say
            property bool fine: false
            property bool asked: false
            width: parent.width; spacing: 8; topPadding: 22
            Connections { target: Account; function onAnswered(why) { if (!ch.asked) return; ch.asked = false; ch.fine = !why; ch.say = why || "Saved."; if (!why) { oldPin.text = ""; newPin.text = "" } } }
            T { text: Account.usesPin ? "Change your PIN" : "Unlock with a PIN"; font.pixelSize: 17; font.weight: Font.DemiBold }
            Field { id: oldPin; label: "Current PIN or password"; hint: Account.usesPin ? "Current PIN or password" : "Current password"; secret: true; width: 300; height: 42 }
            Field { id: newPin; label: "New PIN"; hint: "New PIN: 4, 6 or 8 numbers"; secret: true; numbers: true; width: 300; height: 42; onAccepted: save.clicked() }
            Row { spacing: 8
                Btn { id: save; label: "Save PIN"; main: true; enabled: !Account.busy && oldPin.text && newPin.text; onClicked: { ch.asked = true; ch.say = ""; Account.changePin(oldPin.text, newPin.text) } }
                Btn { visible: Account.usesPin && !Account.trial; label: "Use only my password"; enabled: !Account.busy && oldPin.text; onClicked: { ch.asked = true; ch.say = ""; Account.passwordOnly(oldPin.text) } } }
            T { visible: ch.say; text: ch.say; color: ch.fine ? Theme.good : Theme.error; font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap }
        } } }
    Component { id: keys; Column { Repeater {
        model: [["Windows key", "BMC+ menu"], ["Windows key + S", "Search"], ["Windows key + L", "Lock"], ["Windows key + I", "Settings"], ["Windows key + N", "Notifications"], ["Windows key + E", "Files"], ["Print Screen, or Windows key + Shift + S", "Screenshot of a part"], ["Windows key + Print Screen", "Screenshot of everything"], ["Windows key + Alt + R", "Start or stop recording"], ["Ctrl + Alt + T", "Terminal"], ["Windows key + D", "Show the desktop"], ["Windows key + Tab", "Show all windows"], ["Windows key + left or right arrow", "Snap a window to a side"], ["Windows key + up arrow", "Fill the screen, or go back"], ["Windows key + down arrow", "Minimize a window"], ["Alt + Tab", "Switch apps"], ["Alt + F4", "Close a window"]]
        Line { required property var modelData; required property int index; first: index === 0; title: modelData[1]; T { text: parent.parent.modelData[0]; quiet: true } } } } }
    Component { id: about; Column {
        Image { source: Theme.pic("logo/bmc-plus" + (Theme.light ? "-ink" : "") + ".png"); width: 130; height: width * 1526 / 4887; mipmap: true }
        Item { width: 1; height: 16 }
        Repeater {
            model: [["Version", "bmcOS " + Sys.version], ["Edition", "Founders"], ["Running from", Sys.fromUsb ? Sys.keeps ? "USB. What you save stays on it." : "USB. Nothing is saved when you turn it off." : "This laptop"], ["Laptop", Sys.hardware.laptop], ["Processor", Sys.hardware.processor], ["Graphics", Sys.hardware.graphics], ["Memory", Sys.hardware.memory + " GB"]]
            Line { required property var modelData; required property int index; first: index === 0; title: modelData[0]; T { text: parent.parent.modelData[1]; quiet: true } }
        } } }
}
