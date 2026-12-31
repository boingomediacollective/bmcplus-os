import QtQuick
import BMC.System
Column {
    id: p
    readonly property var resets: ["look", "highlight", "accent", "autoLook", "lightFrom", "darkFrom", "glassDark", "round", "font", "textScale", "iconStyle", "iconTile", "iconRound", "folderColor", "effects", "motion"]
    readonly property var hours: Array.from({ length: 24 }, (_, i) => ({ id: i, name: Qt.formatTime(new Date(2026, 0, 1, i), Shell.clock24 ? "HH:mm" : "h AP") }))
    readonly property var whole: [
        { name: "BMC+ Platinum", wall: "dark", look: "dark", highlight: "blue", iconStyle: "platinum", iconTile: "dark" },
        { name: "Monolith", wall: "monolith", look: "dark", highlight: "platinum", iconStyle: "platinum", iconTile: "dark" },
        { name: "Midnight silk", wall: "silk", look: "dark", highlight: "sky", iconStyle: "blue", iconTile: "dark" },
        { name: "Black tie", wall: "eclipse", look: "dark", highlight: "platinum", iconStyle: "platinum", iconTile: "dark" },
        { name: "Deep glass", wall: "deep", look: "dark", highlight: "blue", iconStyle: "blue", iconTile: "dark" },
        { name: "Formation", wall: "formation", look: "dark", highlight: "blue", iconStyle: "platinum", iconTile: "dark" },
        { name: "Pearl", wall: "pearl", look: "light", highlight: "blue", iconStyle: "blue", iconTile: "light" },
        { name: "Daylight", wall: "ice", look: "light", highlight: "blue", iconStyle: "line", iconTile: "light" }]
    function wear(w) { Shell.wall = w.wall; Shell.look = w.look; Shell.highlight = w.highlight; Pref.iconStyle = w.iconStyle; Pref.iconTile = w.iconTile }
    T { text: "Whole looks"; quiet: true; font.weight: Font.Medium; leftPadding: 2; bottomPadding: 8 }
    Grid {
        id: g
        width: parent.width; columns: 4; spacing: 12
        Repeater {
            model: p.whole
            Press {
                id: w
                required property var modelData
                readonly property bool on: Shell.wall === modelData.wall && Shell.look === modelData.look && Shell.highlight === modelData.highlight && Pref.iconStyle === modelData.iconStyle
                width: (g.width - 36) / 4; height: width * .62 + 30; radius: 10; label: modelData.name + " look"
                Accessible.role: Accessible.RadioButton; Accessible.checked: on
                onClicked: p.wear(modelData)
                Rectangle { anchors.fill: parent; radius: 10; color: w.hovered ? Theme.fill2 : Theme.fill; border.width: w.on ? 2 : 0; border.color: Theme.on }
                Image { x: 5; y: 5; width: parent.width - 10; height: parent.height - 34; fillMode: Image.PreserveAspectCrop; source: Theme.pic("walls/" + w.modelData.wall + "-small.jpg") }
                T { text: w.modelData.name; font.pixelSize: 13; font.weight: Font.Medium; x: 8; width: parent.width - 14; elide: Text.ElideRight; anchors { bottom: parent.bottom; bottomMargin: 7 } }
            }
        }
    }
    Card { title: "Your own looks"; visible: true
        Repeater { model: Pref.looks
            Line { id: mine; required property var modelData; title: modelData.name; Row { spacing: 8; Btn { label: "Use"; onClicked: Pref.useLook(mine.title) } Btn { label: "Remove"; onClicked: Pref.dropLook(mine.title) } } } }
        Line { title: "Save this look"; info: "Colors, background, icons, glass, dock and top bar together."; find: "preset theme"
            Row { spacing: 8; Field { id: called; label: "Name for this look"; hint: "Name"; width: 150; height: 32; big: 14; onAccepted: keep.clicked() } Btn { id: keep; label: "Save"; enabled: called.text.trim() !== ""; onClicked: { Pref.saveLook(called.text); called.text = "" } } } }
    }
    Card { title: "Color"
        OptChips { title: "Mode"; find: "dark light theme"; options: [{ id: "dark", name: "Dark" }, { id: "light", name: "Light" }]; value: Shell.look; onPicked: id => { Pref.autoLook = "off"; Shell.look = id } }
        OptSwitch { title: "Light by day, dark by night"; find: "automatic schedule"; on: Pref.autoLook === "hours"; onFlipped: v => Pref.autoLook = v ? "hours" : "off" }
        Line { visible: Pref.autoLook === "hours"; title: "Light hours"; Row { spacing: 8; Pick { width: 110; label: "Light from"; options: p.hours; value: Pref.lightFrom; onPicked: id => Pref.lightFrom = id } T { text: "to"; quiet: true; anchors.verticalCenter: parent.verticalCenter } Pick { width: 110; label: "Dark from"; options: p.hours; value: Pref.darkFrom; onPicked: id => Pref.darkFrom = id } } }
        OptPick { title: "Accent color"; info: "Marks what is selected or on."; find: "highlight"; options: [{ id: "blue", name: "Platinum and blue" }, { id: "platinum", name: "Platinum" }, { id: "sky", name: "Sky" }, { id: "red", name: "Red" }, { id: "gold", name: "Gold" }, { id: "own", name: "Your own color" }]; value: Shell.highlight; onPicked: id => Shell.highlight = id }
        OptColor { title: "Your own accent"; info: "The words on it turn black or white by themselves, so they stay readable."; value: Pref.accent || "#2168eb"; onPicked: c => { Pref.accent = c; Shell.highlight = "own" } }
    }
    Card { title: "Icons"
        Item {
            width: parent.width; height: 84
            Row { anchors.centerIn: parent; spacing: 14; Repeater { model: ["hub", "files", "toolbox", "settings", "photos", "calc", "terminal"]; AppIcon { required property string modelData; app: modelData; size: 54 } } }
        }
        OptChips { title: "Icon style"; info: "For bmcOS apps. Apps you add keep their own icon."; key: "iconStyle"; options: [{ id: "platinum", name: "Platinum" }, { id: "blue", name: "Sapphire" }, { id: "line", name: "Fine line" }, { id: "color", name: "Full color" }] }
        OptChips { visible: Pref.iconStyle !== "color"; title: "Tile behind icons"; key: "iconTile"; options: [{ id: "dark", name: "Dark" }, { id: "light", name: "Light" }, { id: "accent", name: "Accent" }, { id: "none", name: "None" }] }
        OptSlide { title: "Icon corners"; info: "From square to round."; key: "iconRound"; from: 0; to: 210; step: 10; say: v => v === 0 ? "Square" : v >= 210 ? "Round" : v + "%" }
        OptPick { title: "Folder color"; key: "folderColor"; options: [{ id: "platinum", name: "Platinum" }, { id: "blue", name: "Blue" }, { id: "gold", name: "Gold" }, { id: "red", name: "Red" }, { id: "green", name: "Green" }, { id: "violet", name: "Violet" }] }
        Line { title: "Your own picture for an app"; info: "Any picture, for any app in the dock."; find: "custom icon change dock"; Btn { label: "Open Dock"; onClicked: Shell.openSetting("dock", "Icons") } }
    }
    Card { title: "Glass and shape"
        OptChips { title: "Look"; info: Theme.full ? "Live blur and a moving background." : "Still glass. Best for this laptop."; find: "effects blur transparency"; options: [{ id: "light", name: "Light" }, { id: "full", name: "Full" }]; value: Shell.effects; onPicked: id => Shell.effects = id }
        OptSlide { title: "Glass darkness"; info: "Lower lets more of the background through."; key: "glassDark"; from: 40; to: 160; step: 5 }
        OptSlide { title: "Corner roundness"; info: "Panels, widgets, the dock and the top bar."; key: "round"; from: 0; to: 180; step: 10; say: v => v === 0 ? "Square" : v + "%" }
        OptChips { title: "Animations"; find: "motion speed"; options: [{ id: "off", name: "Off" }, { id: "quick", name: "Quick" }, { id: "smooth", name: "Smooth" }]; value: Theme.motion; onPicked: id => Shell.motion = id }
    }
    Card { title: "Text"
        OptPick { title: "Font"; key: "font"; find: "typeface"; options: [{ id: "Geist", name: "Geist" }, { id: "Noto Sans", name: "Noto Sans" }, { id: "Noto Serif", name: "Noto Serif" }, { id: "Noto Sans Mono", name: "Noto Sans Mono" }].concat(Store.fonts.filter(f => !f.startsWith("Geist")).map(f => ({ id: f, name: f }))) }
        OptSlide { title: "Text size"; key: "textScale"; from: 85; to: 150; step: 5 }
        Line { visible: Shell.app("fonts") !== undefined; title: "Your own fonts"; info: "Fonts you install show up in the list above."; Btn { label: "Open Fonts"; onClicked: Shell.open("fonts") } }
    }
    Component.onCompleted: Store.readFonts()
}
