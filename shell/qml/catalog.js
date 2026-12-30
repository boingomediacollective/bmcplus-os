.pragma library
// Apps worth offering, by what they are for. Nothing here is on the laptop until someone asks for it.
// id is the app's name on Flathub, pic its icon in branding/icons.
const groups = [
    { name: "Video and audio", apps: [
        { id: "com.obsproject.Studio", pic: "obs", name: "OBS Studio", about: "Record and go live" },
        { id: "org.kde.kdenlive", pic: "kdenlive", name: "Kdenlive", about: "Edit video" },
        { id: "org.audacityteam.Audacity", pic: "audacity", name: "Audacity", about: "Record and clean up sound" },
        { id: "org.ardour.Ardour", pic: "ardour", name: "Ardour", about: "A full recording studio" },
        { id: "fr.handbrake.ghb", pic: "handbrake", name: "HandBrake", about: "Shrink or convert video" },
        { id: "org.videolan.VLC", pic: "vlc", name: "VLC", about: "Plays almost anything" }] },
    { name: "Photo and design", apps: [
        { id: "org.gimp.GIMP", pic: "gimp", name: "GIMP", about: "Edit photos in layers" },
        { id: "org.kde.krita", pic: "krita", name: "Krita", about: "Draw and paint" },
        { id: "org.inkscape.Inkscape", pic: "inkscape", name: "Inkscape", about: "Logos and sharp shapes" },
        { id: "org.blender.Blender", pic: "blender", name: "Blender", about: "3D scenes and titles" }] },
    { name: "Everyday", apps: [
        { id: "com.bitwarden.desktop", pic: "bitwarden", name: "Bitwarden", about: "Keeps your passwords" },
        { id: "org.localsend.localsend_app", pic: "localsend", name: "LocalSend", about: "Send files to your phone" },
        { id: "org.libreoffice.LibreOffice", pic: "libreoffice", name: "LibreOffice", about: "Documents and slides" },
        { id: "org.mozilla.firefox", pic: "firefox", name: "Firefox", about: "A second browser" },
        { id: "com.google.Chrome", pic: "chrome", name: "Chrome", about: "Google’s browser" }] }]
// These show on the Gaming page only.
const launchers = [
    { id: "com.valvesoftware.Steam", pic: "steam", name: "Steam", about: "Your Steam games" },
    { id: "com.heroicgameslauncher.hgl", pic: "heroic", name: "Heroic", about: "Epic, GOG and Amazon" },
    { id: "net.lutris.Lutris", pic: "lutris", name: "Lutris", about: "Games from everywhere else" }]
// A first look at what fits. The answers come from Steam when the page opens; nothing about these games is written here.
const games = [["413150", "Stardew Valley"], ["105600", "Terraria"], ["391540", "Undertale"], ["220", "Half-Life 2"], ["620", "Portal 2"], ["550", "Left 4 Dead 2"], ["367520", "Hollow Knight"],
               ["1794680", "Vampire Survivors"], ["730", "Counter-Strike 2"], ["1245620", "Elden Ring"], ["1091500", "Cyberpunk 2077"], ["1172470", "Apex Legends"]].map(g => ({ id: g[0], name: g[1] }))
const all = groups.reduce((list, g) => list.concat(g.apps), []).concat(launchers)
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
    case "offline": return "Can’t reach the app store. Check your Wi-Fi."
    case "missing": return "The app store doesn’t have it now."
    default: return "It didn’t finish. Nothing changed."
    }
}
