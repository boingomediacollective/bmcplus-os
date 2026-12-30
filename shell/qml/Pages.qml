pragma Singleton
import QtQuick
import BMC.System
// The pages of Settings, also for search everywhere else. To add one, add a line; a page whose file isn't built in
// stays out by itself.
QtObject {
    readonly property var groups: [
        { name: "", pages: [{ id: "account", name: "Account", icon: "person", file: "SetAccount.qml", find: "username sign in email profile setup file reset" }] },
        { name: "Connections", pages: [
            { id: "wifi", name: "Wi-Fi", icon: "wifi", file: "SetWifi.qml", find: "internet network wireless password" },
            { id: "bluetooth", name: "Bluetooth", icon: "bluetooth", file: "SetBluetooth.qml", find: "headphones mouse keyboard controller pair" },
            { id: "network", name: "Network", icon: "globe", file: "SetNetwork.qml", find: "ethernet cable vpn dns ip address hotspot flight mode" }] },
        { name: "Look and feel", pages: [
            { id: "look", name: "Appearance", icon: "paint", file: "SetLook.qml", find: "theme dark light accent color icons glass font" },
            { id: "wall", name: "Background", icon: "picture", file: "SetWall.qml", find: "wallpaper picture photo import own custom" },
            { id: "widgets", name: "Desktop and widgets", icon: "grid", file: "SetDesk.qml", find: "calendar clock notes trash files" },
            { id: "dock", name: "Dock", icon: "dock", file: "SetDock.qml", find: "taskbar icons apps" },
            { id: "bar", name: "Top bar", icon: "bar", file: "SetBar.qml", find: "menu bar clock battery" },
            { id: "control", name: "Control center", icon: "sliders", file: "SetControl.qml", find: "quick settings toggles" },
            { id: "windows", name: "Windows and workspaces", icon: "windows", file: "SetWindows.qml", find: "snap hot corners desktops alt tab" },
            { id: "notify", name: "Notifications", icon: "bell", file: "SetNotify.qml", find: "do not disturb quiet pop-ups" },
            { id: "sound", name: "Sound", icon: "sound", file: "SetSound.qml", find: "volume speakers headphones microphone output input audio" }] },
        { name: "Laptop", pages: [
            { id: "screen", name: "Display", icon: "desktop", file: "SetDisplay.qml", find: "screen resolution scale monitor refresh brightness night light hdr" },
            { id: "keyboard", name: "Keyboard", icon: "keyboard", file: "SetKeyboard.qml", find: "layout language typing caps" },
            { id: "keys", name: "Shortcuts", icon: "lines", file: "SetKeys.qml", find: "keyboard shortcuts hotkeys windows key" },
            { id: "touch", name: "Mouse and touchpad", icon: "mouse", file: "SetPointer.qml", find: "pointer cursor scroll click gestures" },
            { id: "printers", name: "Printers", icon: "printer", file: "SetPrinters.qml", find: "print scan" },
            { id: "power", name: "Power and battery", icon: "power", file: "SetPower.qml", find: "sleep lid charge performance" },
            { id: "storage", name: "Storage", icon: "disk", file: "SetStorage.qml", find: "space clean trash disk usb" }] },
        { name: "Private and safe", pages: [
            { id: "lock", name: "Lock and PIN", icon: "lock", file: "SetLock.qml", find: "password lock screen unlock" },
            { id: "privacy", name: "Privacy", icon: "eye", file: "SetPrivacy.qml", find: "permissions camera microphone files history" },
            { id: "security", name: "Firewall and defender", icon: "shield", file: "SetSecurity.qml", find: "firewall virus malware defender ports" },
            { id: "lost", name: "Lost laptop", icon: "lock", file: "SetLost.qml", find: "find erase stolen" },
            { id: "phones", name: "Phones", icon: "phone", file: "SetPhones.qml", find: "iphone android send" }] },
        { name: "System", pages: [
            { id: "apps", name: "Apps", icon: "grid", file: "SetApps.qml", find: "default open with startup permissions uninstall" },
            { id: "access", name: "Accessibility", icon: "access", file: "SetAccess.qml", find: "zoom contrast screen reader text size sticky keys color blind" },
            { id: "time", name: "Time and region", icon: "clock", file: "SetTime.qml", find: "date clock zone week" },
            { id: "health", name: "Health and reports", icon: "info", file: "SetHealth.qml", find: "crash report" },
            { id: "updates", name: "Updates", icon: "undo", file: "UpdatePage.qml", find: "new version what's new github" },
            { id: "laptop", name: typeof Laptop !== "undefined" && Laptop.mode === "stick" ? "This USB" : "This laptop", icon: "laptop", file: "LaptopPage.qml", find: "encryption recovery code laptop password previous version" },
            { id: "about", name: "About", icon: "info", file: "SetAbout.qml", find: "version edition processor memory update" }] },
        { name: "Developer", pages: [{ id: "dev", name: "Developer tools", icon: "code", file: "SetDev.qml", find: "terminal root advanced overlay ssh" }].concat(!Pref.dev ? [] : [
            { id: "tuning", name: "Performance tuning", icon: "chip", file: "SetTuning.qml", find: "swap scheduler kernel" },
            { id: "logs", name: "Logs", icon: "list", file: "SetLogs.qml", find: "journal errors" },
            { id: "startup", name: "Startup and services", icon: "rocket", file: "SetStartup.qml", find: "boot systemd" }]) }]
    readonly property var all: [].concat(...groups.map(g => g.pages)).filter(p => Desk.hasPage(p.file) && (!["laptop", "updates"].includes(p.id) || (typeof Laptop !== "undefined" && (p.id === "updates" ? Laptop.kept : ["desk", "stick"].includes(Laptop.mode)))))
    onAllChanged: Pref.index(all)
}
