.pragma library
// Apps worth offering, by what they are for. Nothing here is on the laptop until someone asks for it.
// id is the app's name on Flathub, pic its icon in branding/icons.
const groups = [
    { name: "Video and audio", apps: [
        { id: "com.obsproject.Studio", pic: "obs", name: "OBS Studio", about: "Record and go live" },
        { id: "org.kde.kdenlive", pic: "kdenlive", name: "Kdenlive", about: "Edit video with many tracks" },
        { id: "org.audacityteam.Audacity", pic: "audacity", name: "Audacity", about: "Record and clean up sound" },
        { id: "org.ardour.Ardour", pic: "ardour", name: "Ardour", about: "A full recording studio" },
        { id: "fr.handbrake.ghb", pic: "handbrake", name: "HandBrake", about: "Make video files smaller, or change their format" },
        { id: "org.videolan.VLC", pic: "vlc", name: "VLC", about: "Plays almost any video or sound" }] },
    { name: "Photo and design", apps: [
        { id: "org.gimp.GIMP", pic: "gimp", name: "GIMP", about: "Edit photos in layers" },
        { id: "org.kde.krita", pic: "krita", name: "Krita", about: "Draw and paint" },
        { id: "org.inkscape.Inkscape", pic: "inkscape", name: "Inkscape", about: "Logos and other shapes that stay sharp" },
        { id: "org.blender.Blender", pic: "blender", name: "Blender", about: "3D scenes, titles and animation" }] },
    { name: "Everyday", apps: [
        { id: "com.bitwarden.desktop", pic: "bitwarden", name: "Bitwarden", about: "Keeps your passwords" },
        { id: "org.localsend.localsend_app", pic: "localsend", name: "LocalSend", about: "Send files to a phone on the same Wi-Fi" },
        { id: "org.libreoffice.LibreOffice", pic: "libreoffice", name: "LibreOffice", about: "Documents, spreadsheets and slides" },
        { id: "org.mozilla.firefox", pic: "firefox", name: "Firefox", about: "A second browser" },
        { id: "com.google.Chrome", pic: "chrome", name: "Chrome", about: "Google’s browser" }] },
    { name: "Gaming", extra: true, apps: [
        { id: "com.valvesoftware.Steam", pic: "steam", name: "Steam", about: "Your Steam games" },
        { id: "com.heroicgameslauncher.hgl", pic: "heroic", name: "Heroic", about: "Games from Epic, GOG and Amazon" },
        { id: "net.lutris.Lutris", pic: "lutris", name: "Lutris", about: "Every other game, in one list" }] }]
const all = groups.flatMap(g => g.apps)
function matches(text) {
    const q = text.trim().toLowerCase()
    return q ? all.filter(a => (a.name + " " + a.about).toLowerCase().includes(q)) : []
}
function size(bytes) {
    if (bytes >= 1e9) return (bytes / 1e9).toFixed(1) + " GB"
    return Math.max(1, Math.round(bytes / 1e6)) + " MB"
}
function trouble(job, room) {
    switch (job?.why) {
    case "room": return job.need ? "Needs " + size(job.need) + ". There’s room for " + size(room) + "." : "There isn’t enough room."
    case "offline": return "Can’t reach the app store. Check the Wi-Fi, then try again."
    case "missing": return "The app store doesn’t have this right now."
    default: return "That didn’t finish, and nothing was changed. Try again."
    }
}
