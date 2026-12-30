//! Which names may travel over the link. Everything Windows treats specially is refused here,
//! on both ends, before a path gets anywhere near a disk.
use crate::proto::Fault;

pub const DEEPEST: usize = 64;
const LONGEST_PATH: usize = 4096;

/// A path inside the shared folder. The empty one is the folder itself.
#[derive(Clone, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct Rel(String);

impl Rel {
    pub fn root() -> Self {
        Rel(String::new())
    }

    pub fn parse(raw: &str) -> Result<Self, Fault> {
        if raw.is_empty() {
            return Ok(Self::root());
        }
        if raw.len() > LONGEST_PATH || raw.split('/').count() > DEEPEST || !raw.split('/').all(fine) {
            return Err(Fault::BadName);
        }
        Ok(Rel(raw.to_owned()))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
    pub fn is_root(&self) -> bool {
        self.0.is_empty()
    }
    pub fn name(&self) -> &str {
        self.0.rsplit('/').next().unwrap_or("")
    }
    pub fn parent(&self) -> Rel {
        Rel(self.0.rsplit_once('/').map(|(p, _)| p.to_owned()).unwrap_or_default())
    }
    pub fn join(&self, name: &str) -> Result<Rel, Fault> {
        if !fine(name) {
            return Err(Fault::BadName);
        }
        Rel::parse(&if self.is_root() { name.to_owned() } else { format!("{}/{name}", self.0) })
    }
    /// This path and every folder above it, the topmost first, without the shared folder itself.
    pub fn steps(&self) -> impl Iterator<Item = &str> {
        let ends = self.0.match_indices('/').map(|(i, _)| i).chain((!self.is_root()).then_some(self.0.len()));
        ends.map(|i| &self.0[..i])
    }
    pub fn starts_with(&self, other: &Rel) -> bool {
        other.is_root() || self.0 == other.0 || self.0.strip_prefix(&other.0).is_some_and(|r| r.starts_with('/'))
    }
    /// How the path is looked up in our own lists: Windows sees "A" and "a" as one file.
    pub fn key(&self) -> String {
        self.0.to_lowercase()
    }
}

impl std::fmt::Display for Rel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.0)
    }
}

/// One plain name that means the same on Windows and Linux.
pub fn fine(name: &str) -> bool {
    if name.is_empty() || name.encode_utf16().count() > 240 || name.len() > 255 {
        return false;
    }
    if name.ends_with(['.', ' ']) || name.starts_with(' ') {
        return false; // Windows drops these, so "a." would open "a". Covers "." and ".." too.
    }
    if name.chars().any(|c| c < ' ' || c == '\u{7f}' || "<>:\"/\\|?*".contains(c)) {
        return false;
    }
    !device(name)
}

/// CON, NUL, COM1 and friends reach hardware on Windows, with any ending.
fn device(name: &str) -> bool {
    let stem = name.split('.').next().unwrap_or("").trim_end().to_uppercase();
    if ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$", "CLOCK$"].contains(&stem.as_str()) {
        return true;
    }
    let mut c = stem.chars();
    let head: String = c.by_ref().take(3).collect();
    let tail: Vec<char> = c.collect();
    (head == "COM" || head == "LPT") && tail.len() == 1 && (tail[0].is_ascii_digit() || "¹²³".contains(tail[0]))
}

/// "Report.docx" and " (Sam’s version)" make "Report (Sam’s version).docx".
pub fn with_note(name: &str, note: &str) -> String {
    let (stem, tail) = match name.rfind('.') {
        Some(i) if i > 0 && name.len() - i <= 12 => name.split_at(i),
        _ => (name, ""),
    };
    let mut stem = stem.to_owned();
    while stem.encode_utf16().count() + note.encode_utf16().count() + tail.encode_utf16().count() > 230
        || stem.len() + note.len() + tail.len() > 250
    {
        stem.pop();
    }
    format!("{stem}{note}{tail}")
}

/// Someone's name, safe to put in a file name.
pub fn plain_person(name: &str) -> String {
    let n: String = name.chars().filter(|c| c.is_alphanumeric() || " -_'’".contains(*c)).take(32).collect();
    let n = n.trim();
    if n.is_empty() { "Someone".into() } else { n.into() }
}

/// What programs leave behind while they work. Not worth keeping in the trash.
pub fn throwaway(name: &str) -> bool {
    let n = name.to_lowercase();
    n.starts_with("~$") || n.starts_with(".~") || n == ".ds_store" || n == "thumbs.db" || n == "desktop.ini"
        || [".tmp", ".crdownload", ".part", ".swp", ".swx"].iter().any(|e| n.ends_with(e))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plain_paths_pass() {
        for p in ["", "a", "Film 1/Cut 3/scene é.mov", ".hidden", "a.b.c", "COMET.txt", "Console", "日本/編集.prproj"] {
            assert!(Rel::parse(p).is_ok(), "{p}");
        }
    }

    #[test]
    fn nothing_that_leaves_the_folder_passes() {
        for p in [
            "..", ".", "a/../b", "../x", "/", "/etc/passwd", "a//b", "a/", "C:", "C:/Windows", "c:x", "a\\b", "..\\x", "\\\\pc\\c$",
            "a:stream", "a.txt::$DATA", "CON", "con.txt", "nul", "NUL .txt", "com1", "LPT9.log", "COM¹", "conin$", "a.", "a ", " a", "...",
            "a\0b", "a\nb", "a?", "a*", "<a", "\"a", "a|b", "\u{7f}",
        ] {
            assert_eq!(Rel::parse(p), Err(Fault::BadName), "{p:?}");
        }
        assert!(Rel::parse(&"a".repeat(256)).is_err());
        assert!(Rel::parse(&["a"; 65].join("/")).is_err());
        assert!(Rel::root().join("a/b").is_err());
        assert!(Rel::root().join("").is_err());
    }

    #[test]
    fn pieces() {
        let p = Rel::parse("a/b/c.txt").unwrap();
        assert_eq!(p.name(), "c.txt");
        assert_eq!(p.parent().as_str(), "a/b");
        assert_eq!(p.steps().collect::<Vec<_>>(), ["a", "a/b", "a/b/c.txt"]);
        assert_eq!(Rel::root().steps().count(), 0);
        assert!(p.starts_with(&Rel::parse("a/b").unwrap()));
        assert!(!Rel::parse("ab").unwrap().starts_with(&Rel::parse("a").unwrap()));
    }

    #[test]
    fn notes_keep_the_ending_and_stay_legal() {
        assert_eq!(with_note("Report.docx", " (Sam’s version)"), "Report (Sam’s version).docx");
        assert_eq!(with_note(".env", " (x)"), ".env (x)");
        assert_eq!(with_note("Folder", " 2"), "Folder 2");
        let long = with_note(&format!("{}.mov", "é".repeat(120)), " (Sam’s version)");
        assert!(fine(&long) && long.ends_with("version).mov"));
        assert_eq!(plain_person("../Sam:"), "Sam");
        assert_eq!(plain_person("///"), "Someone");
    }
}
