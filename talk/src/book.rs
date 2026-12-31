//! The conversation. Each side writes only its own list, numbered from 1, and copies the other's. Editing,
//! deleting and reacting are lines in the list too, so both ends always come out the same.
use anyhow::{Result, ensure};
use serde::{Deserialize, Serialize};
use std::{
    collections::BTreeMap,
    fs,
    io::{BufRead, Write},
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

pub const MOST_TEXT: usize = 8000;
const MOST_FILES: usize = 20;

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct Note {
    pub name: String,
    pub size: u64,
}

/// Something from BMC+: `page` and `id` say where the Hub finds it.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct Card {
    pub page: String,
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub about: String,
}

/// A message, seen from whoever wrote the line: `own` is one of their own.
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq)]
pub struct Ref {
    pub own: bool,
    pub seq: u64,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(tag = "is", rename_all = "lowercase")]
pub enum What {
    Say {
        text: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        reply: Option<Ref>,
        #[serde(default, skip_serializing_if = "Vec::is_empty")]
        files: Vec<Note>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        card: Option<Card>,
    },
    Edit { to: u64, text: String },
    Drop { to: u64 },
    Mark { to: Ref, mark: String },
    /// Written by whoever called. `how` is talked, missed or declined.
    Call { how: String, secs: u64, video: bool },
    /// From a newer version. Kept, so the numbers still fit.
    #[serde(other)]
    New,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct Entry {
    pub seq: u64,
    pub at: u64,
    #[serde(flatten)]
    pub what: What,
}

/// One bubble on screen.
#[derive(Serialize, Clone, Debug, PartialEq)]
pub struct Item {
    pub id: String,
    pub mine: bool,
    pub seq: u64,
    pub at: u64,
    pub text: String,
    pub reply: String,
    pub files: Vec<Note>,
    pub card: Option<Card>,
    pub call: String,
    pub secs: u64,
    pub video: bool,
    pub edited: bool,
    pub gone: bool,
    /// What each of us put on it.
    pub mark: String,
    pub theirs: String,
    /// From before the other laptop was linked again: can be read, not changed.
    pub old: bool,
}

#[derive(Serialize, Deserialize, Default, Clone)]
pub struct State {
    pub them: String,
    pub name: String,
    /// How far they have and have read my list, and how far I have read theirs.
    pub have: u64,
    pub read: u64,
    pub seen: u64,
    /// Files: "seq/number" -> where mine are, and where I put theirs.
    pub mine: BTreeMap<String, PathBuf>,
    pub theirs: BTreeMap<String, PathBuf>,
}

pub struct Book {
    dir: PathBuf,
    part: usize,
    old: bool,
    pub state: State,
    mine: Vec<Entry>,
    theirs: Vec<Entry>,
    items: BTreeMap<String, Item>,
}

pub fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

/// Only the name, without folders, hidden files, control letters or letters that turn text around.
pub fn plain_name(name: &str) -> String {
    let last = name.rsplit(['/', '\\']).next().unwrap_or("");
    let clean: String = last.chars().filter(|c| !c.is_control() && !matches!(*c, '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2060}'..='\u{2069}')).collect();
    let clean = clean.trim().trim_start_matches('.');
    if clean.len() <= 180 {
        return if clean.is_empty() { "File".into() } else { clean.into() };
    }
    // Keep the ending, which says what kind of file it is.
    let end = clean.rfind('.').filter(|i| clean.len() - i <= 12).map(|i| &clean[i..]).unwrap_or("");
    let mut cut = 180 - end.len();
    while !clean.is_char_boundary(cut) {
        cut -= 1;
    }
    format!("{}{end}", &clean[..cut])
}

fn short(s: &str, most: usize) -> bool {
    s.chars().count() <= most
}

impl What {
    pub fn check(&self) -> Result<()> {
        ensure!(
            match self {
                What::Say { text, files, card, .. } => {
                    short(text, MOST_TEXT)
                        && files.len() <= MOST_FILES
                        && files.iter().all(|f| short(&f.name, 255))
                        && card.as_ref().is_none_or(|c| short(&c.page, 40) && short(&c.id, 100) && short(&c.name, 300) && short(&c.about, 300))
                }
                What::Edit { text, .. } => short(text, MOST_TEXT),
                What::Mark { mark, .. } => short(mark, 8),
                What::Call { how, .. } => ["talked", "missed", "declined"].contains(&how.as_str()),
                What::Drop { .. } | What::New => true,
            },
            "a message out of shape"
        );
        Ok(())
    }
}

impl Book {
    /// All conversations in `dir`, oldest first. The last one is alive, if it is with `them`.
    pub fn open_all(dir: &Path) -> Result<Vec<Book>> {
        let mut parts: Vec<usize> = match fs::read_dir(dir) {
            Ok(d) => d.flatten().filter_map(|e| e.file_name().to_str()?.parse().ok()).collect(),
            Err(_) => vec![],
        };
        parts.sort();
        parts.into_iter().map(|n| Book::open(dir, n)).collect()
    }

    pub fn open(dir: &Path, part: usize) -> Result<Book> {
        let dir = dir.join(part.to_string());
        fs::create_dir_all(&dir)?;
        let state = fs::read(dir.join("state")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        let mut b = Book { mine: read(&dir.join("mine"))?, theirs: read(&dir.join("theirs"))?, dir, part, old: false, state, items: BTreeMap::new() };
        b.replay();
        Ok(b)
    }

    fn replay(&mut self) {
        self.items.clear();
        let mut all: Vec<(bool, Entry)> = self.mine.iter().map(|e| (true, e.clone())).chain(self.theirs.iter().map(|e| (false, e.clone()))).collect();
        // Marks point across lists, so everything that is said comes first.
        all.sort_by_key(|(mine, e)| (!matches!(e.what, What::Say { .. } | What::Call { .. }), e.at, e.seq, *mine));
        for (mine, e) in all {
            self.fold(mine, &e);
        }
    }

    pub fn retire(&mut self) {
        self.old = true;
        self.items.values_mut().for_each(|i| i.old = true);
    }
    pub fn part(&self) -> usize {
        self.part
    }
    pub fn folder(&self) -> &Path {
        &self.dir
    }
    pub fn items(&self) -> Vec<Item> {
        let mut v: Vec<Item> = self.items.values().cloned().collect();
        v.sort_by_key(|i| (i.at, i.seq));
        v
    }
    pub fn item(&self, id: &str) -> Option<&Item> {
        self.items.get(id)
    }
    pub fn written(&self) -> u64 {
        self.mine.len() as u64
    }
    pub fn copied(&self) -> u64 {
        self.theirs.len() as u64
    }
    /// My lines after the first `have`.
    pub fn after(&self, have: u64) -> &[Entry] {
        self.mine.get(have as usize..).unwrap_or(&[])
    }
    /// Theirs that I haven't read.
    pub fn unread(&self) -> usize {
        self.items.values().filter(|i| !i.mine && !i.gone && i.call.is_empty() && i.seq > self.state.seen).count()
    }

    fn id(&self, mine: bool, seq: u64) -> String {
        format!("{}{}{seq}", self.part, if mine { "m" } else { "t" })
    }

    /// Adds a line of my own. Gives the line and the bubble it changed.
    pub fn write(&mut self, what: What) -> Result<(Entry, Option<Item>)> {
        what.check()?;
        let last = self.mine.last().map_or(0, |e| e.at).max(self.theirs.last().map_or(0, |e| e.at));
        let e = Entry { seq: self.written() + 1, at: now().max(last + 1), what };
        add(&self.dir.join("mine"), &e)?;
        self.mine.push(e.clone());
        let item = self.take(true, &e)?;
        Ok((e, item))
    }

    /// Adds a line of theirs, if it is the next one. A line I already have is fine and changes nothing.
    pub fn copy(&mut self, mut e: Entry) -> Result<Option<Item>> {
        if e.seq <= self.copied() {
            return Ok(None);
        }
        ensure!(e.seq == self.copied() + 1, "a line is missing");
        e.what.check()?;
        if let What::Say { files, .. } = &mut e.what {
            files.iter_mut().for_each(|f| f.name = plain_name(&f.name));
        }
        // A clock that runs ahead must not push its messages below everything written later.
        e.at = e.at.min(now() + 60_000);
        add(&self.dir.join("theirs"), &e)?;
        self.theirs.push(e.clone());
        self.take(false, &e)
    }

    fn take(&mut self, mine: bool, e: &Entry) -> Result<Option<Item>> {
        if let What::Drop { to } = e.what {
            self.scrub(mine, to)?;
        }
        Ok(self.fold(mine, e).and_then(|id| self.items.get(&id).cloned()))
    }

    /// A deleted message leaves the disk too, on both ends.
    fn scrub(&mut self, mine: bool, to: u64) -> Result<()> {
        let list = if mine { &mut self.mine } else { &mut self.theirs };
        for e in list.iter_mut() {
            match &mut e.what {
                What::Say { text, files, card, .. } if e.seq == to => {
                    text.clear();
                    files.clear();
                    *card = None;
                }
                What::Edit { to: t, text } if *t == to => text.clear(),
                _ => {}
            }
        }
        let (file, tmp) = (self.dir.join(if mine { "mine" } else { "theirs" }), self.dir.join("new"));
        let mut f = fs::File::create(&tmp)?;
        for e in list.iter() {
            writeln!(f, "{}", serde_json::to_string(e)?)?;
        }
        f.sync_all()?;
        fs::rename(tmp, file)?;
        let of = format!("{to}/");
        if mine {
            self.state.mine.retain(|k, _| !k.starts_with(&of));
        } else {
            let own = self.dir.clone();
            self.state.theirs.retain(|k, p| {
                let gone = k.starts_with(&of);
                if gone && p.starts_with(&own) {
                    let _ = fs::remove_file(p);
                }
                !gone
            });
        }
        self.save()
    }

    fn fold(&mut self, mine: bool, e: &Entry) -> Option<String> {
        // Whose message a line is about, seen from here.
        let of = |r: &Ref| self.id(r.own == mine, r.seq);
        let id = match &e.what {
            What::Say { .. } | What::Call { .. } | What::New => self.id(mine, e.seq),
            What::Edit { to, .. } | What::Drop { to } => self.id(mine, *to),
            What::Mark { to, .. } => of(to),
        };
        match &e.what {
            What::Say { text, reply, files, card } => {
                let reply = reply.as_ref().map(of).unwrap_or_default();
                let mut i = blank(&id, mine, e, self.old);
                (i.text, i.reply, i.files, i.card) = (text.clone(), reply, files.clone(), card.clone());
                self.items.insert(id.clone(), i);
            }
            What::Call { how, secs, video } => {
                let mut i = blank(&id, mine, e, self.old);
                (i.call, i.secs, i.video) = (how.clone(), *secs, *video);
                self.items.insert(id.clone(), i);
            }
            What::Edit { text, .. } => {
                let i = self.items.get_mut(&id).filter(|i| !i.gone && i.call.is_empty())?;
                i.text = text.clone();
                i.edited = true;
            }
            What::Drop { .. } => {
                let i = self.items.get_mut(&id)?;
                *i = Item { gone: true, text: String::new(), files: vec![], card: None, reply: String::new(), mark: String::new(), theirs: String::new(), edited: false, ..i.clone() };
            }
            What::Mark { mark, .. } => {
                let i = self.items.get_mut(&id).filter(|i| !i.gone)?;
                *(if mine { &mut i.mark } else { &mut i.theirs }) = mark.clone();
            }
            What::New => return None,
        }
        Some(id)
    }

    pub fn save(&self) -> Result<()> {
        let tmp = self.dir.join("state.new");
        fs::write(&tmp, serde_json::to_vec(&self.state)?)?;
        fs::rename(tmp, self.dir.join("state"))?;
        Ok(())
    }
}

fn blank(id: &str, mine: bool, e: &Entry, old: bool) -> Item {
    Item {
        id: id.into(), mine, seq: e.seq, at: e.at, text: String::new(), reply: String::new(), files: vec![], card: None, call: String::new(), secs: 0, video: false, edited: false, gone: false,
        mark: String::new(), theirs: String::new(), old,
    }
}

fn read(file: &Path) -> Result<Vec<Entry>> {
    let Ok(bytes) = fs::read(file) else { return Ok(vec![]) };
    let mut out: Vec<Entry> = vec![];
    let mut good = 0;
    for line in bytes.split_inclusive(|b| *b == b'\n') {
        // The laptop may have lost power in the middle of the last line.
        match serde_json::from_slice::<Entry>(line) {
            Ok(e) if e.seq == out.len() as u64 + 1 && line.ends_with(b"\n") => out.push(e),
            _ => break,
        }
        good += line.len();
    }
    if good < bytes.len() {
        fs::copy(file, file.with_extension("broken"))?;
        fs::OpenOptions::new().write(true).open(file)?.set_len(good as u64)?;
    }
    Ok(out)
}

fn add(file: &Path, e: &Entry) -> Result<()> {
    let mut f = fs::OpenOptions::new().create(true).append(true).open(file)?;
    f.write_all(format!("{}\n", serde_json::to_string(e)?).as_bytes())?;
    f.sync_data()?;
    Ok(())
}

#[allow(dead_code)]
fn lines(file: &Path) -> usize {
    fs::File::open(file).map(|f| std::io::BufReader::new(f).lines().count()).unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn say(t: &str) -> What {
        What::Say { text: t.into(), reply: None, files: vec![], card: None }
    }
    fn pair() -> (tempfile::TempDir, Book, Book) {
        let d = tempfile::tempdir().unwrap();
        let (a, b) = (Book::open(&d.path().join("a"), 1).unwrap(), Book::open(&d.path().join("b"), 1).unwrap());
        (d, a, b)
    }

    #[test]
    fn both_ends_come_out_the_same() {
        let (_d, mut a, mut b) = pair();
        let (one, _) = a.write(say("Hello")).unwrap();
        b.copy(one.clone()).unwrap();
        let (back, _) = b.write(What::Say { text: "Hi".into(), reply: Some(Ref { own: false, seq: 1 }), files: vec![], card: None }).unwrap();
        a.copy(back).unwrap();
        let (mark, _) = b.write(What::Mark { to: Ref { own: false, seq: 1 }, mark: "👍".into() }).unwrap();
        a.copy(mark).unwrap();
        let (edit, _) = a.write(What::Edit { to: 1, text: "Hello!".into() }).unwrap();
        b.copy(edit).unwrap();
        assert_eq!(a.item("1m1").unwrap().theirs, "👍");
        assert_eq!(b.item("1t1").unwrap().mark, "👍");
        assert_eq!(b.item("1t1").unwrap().text, "Hello!");
        assert_eq!(a.item("1t1").unwrap().reply, "1m1");
        assert_eq!(b.item("1m1").unwrap().reply, "1t1");
        assert!(b.copy(one).unwrap().is_none(), "the same line twice changes nothing");
        assert_eq!(b.items().iter().map(|i| i.text.as_str()).collect::<Vec<_>>(), ["Hello!", "Hi"]);
        assert_eq!(b.unread(), 1);
    }

    #[test]
    fn deleting_leaves_nothing_on_disk() {
        let (d, mut a, mut b) = pair();
        for w in [say("the secret"), What::Edit { to: 1, text: "the secret, again".into() }, What::Drop { to: 1 }] {
            let (e, _) = a.write(w).unwrap();
            b.copy(e).unwrap();
        }
        for (who, file) in [("a", "mine"), ("b", "theirs")] {
            let text = fs::read_to_string(d.path().join(who).join("1").join(file)).unwrap();
            assert!(!text.contains("secret"), "{text}");
        }
        let again = Book::open(&d.path().join("b"), 1).unwrap();
        assert!(again.item("1t1").unwrap().gone);
        assert_eq!(again.copied(), 3);
        // A laptop that was off all along never gets the words.
        assert!(!serde_json::to_string(a.after(0)).unwrap().contains("secret"));
    }

    #[test]
    fn a_torn_last_line_is_dropped() {
        let (d, mut a, _) = pair();
        a.write(say("one")).unwrap();
        a.write(say("two")).unwrap();
        let file = d.path().join("a/1/mine");
        fs::OpenOptions::new().append(true).open(&file).unwrap().write_all(b"{\"seq\":3,\"at").unwrap();
        let mut a = Book::open(&d.path().join("a"), 1).unwrap();
        assert_eq!(a.written(), 2);
        a.write(say("three")).unwrap();
        assert_eq!(lines(&file), 3);
        assert_eq!(Book::open(&d.path().join("a"), 1).unwrap().items().len(), 3);
    }

    #[test]
    fn a_stranger_shape_is_refused() {
        let (_d, _a, mut b) = pair();
        let e = |seq, what| Entry { seq, at: 1, what };
        assert!(b.copy(e(2, say("skipped one"))).is_err());
        assert!(b.copy(e(1, say(&"x".repeat(MOST_TEXT + 1)))).is_err());
        assert!(b.copy(e(1, What::Mark { to: Ref { own: true, seq: 1 }, mark: "far too long".into() })).is_err());
        // About messages that don't exist: kept, shown nowhere.
        assert!(b.copy(e(1, What::Edit { to: 99, text: "x".into() })).unwrap().is_none());
        // Only the writer can change a message.
        let (mine, _) = b.write(say("mine")).unwrap();
        b.copy(e(2, What::Drop { to: mine.seq })).unwrap();
        assert_eq!(b.item("1m1").unwrap().text, "mine");
        let far = b.copy(Entry { seq: 3, at: u64::MAX, what: say("from the future") }).unwrap().unwrap();
        assert!(far.at <= now() + 60_000);
        let new: Entry = serde_json::from_str(r#"{"seq":4,"at":5,"is":"hologram","size":3}"#).unwrap();
        assert!(b.copy(new).unwrap().is_none());
    }

    #[test]
    fn names_lose_their_tricks() {
        for (from, to) in [("../../.bashrc", "bashrc"), ("C:\\x\\cut.mp4", "cut.mp4"), ("..", "File"), ("", "File"), ("a\u{202e}gpj.exe", "agpj.exe"), ("a\nb", "ab")] {
            assert_eq!(plain_name(from), to);
        }
        let long = plain_name(&format!("{}.mp4", "é".repeat(300)));
        assert!(long.len() <= 180 && long.ends_with(".mp4"));
    }
}
