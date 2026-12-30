//! Reads Windows programs the way the Python library "pefile" does, down to its warnings, because the model learned
//! from what pefile sees. Every read is checked: a broken or hostile file gives an error, never a crash.

use std::cell::{Cell, RefCell};
use std::collections::{BTreeSet, HashMap, HashSet};
use std::sync::OnceLock;

pub struct Bad; // pefile's PEFormatError
type Res<T> = Result<T, Bad>;

const MAX_IMPORT_SYMBOLS: usize = 0x2000;

pub fn u16_at(d: &[u8], at: usize) -> Option<u16> {
    d.get(at..at.checked_add(2)?).map(|b| u16::from_le_bytes([b[0], b[1]]))
}
pub fn u32_at(d: &[u8], at: usize) -> Option<u32> {
    d.get(at..at.checked_add(4)?).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
}
pub fn u64_at(d: &[u8], at: usize) -> Option<u64> {
    d.get(at..at.checked_add(8)?).map(|b| u64::from_le_bytes(b.try_into().unwrap()))
}
/// data[a:b] in Python: what is missing is left out.
fn cut(d: &[u8], a: usize, b: usize) -> &[u8] {
    let b = b.min(d.len());
    if a >= b { &[] } else { &d[a..b] }
}
fn until_zero(s: &[u8]) -> &[u8] {
    &s[..s.iter().position(|&c| c == 0).unwrap_or(s.len())]
}

pub fn warning_lines() -> &'static Vec<&'static str> {
    static L: OnceLock<Vec<&'static str>> = OnceLock::new();
    L.get_or_init(|| include_str!("warnings.txt").lines().map(str::trim).collect())
}

fn ordinals() -> &'static HashMap<(&'static str, u32), &'static str> {
    static M: OnceLock<HashMap<(&'static str, u32), &'static str>> = OnceLock::new();
    M.get_or_init(|| {
        include_str!("ordinals.txt").lines().filter_map(|l| {
            let mut w = l.split(' ');
            Some(((w.next()?, w.next()?.parse().ok()?), w.next()?))
        }).collect()
    })
}

#[derive(Clone)]
pub struct Section {
    pub name: [u8; 8],
    pub vsize: u32,
    pub va: u32,
    pub raw_size: u32,
    pub raw_at: u32,
    pub flags: u32,
    from: u64,
    to: u64,
    at_adj: u64,
}

pub struct Import {
    pub dll: Vec<u8>,
    pub names: Vec<Name>,
}
pub enum Name {
    Text(Vec<u8>),
    Ordinal(u32),
}

pub struct Pe<'a> {
    pub d: &'a [u8],
    pub file_at: usize, // where the file header starts
    pub opt_at: usize,
    pub opt: Vec<u8>, // the optional header, filled up with zeros when it is cut short
    pub plus: bool,
    known_type: bool,
    pub sections: Vec<Section>,
    pub dirs: Vec<(u32, u32)>, // address, size
    header_len: usize,
    pub warnings: RefCell<BTreeSet<usize>>,
    last: Cell<Option<usize>>,
    symbols: Cell<usize>,
    pub imports: Vec<Import>,
    pub exports: Vec<Name>,
    pub has_relocs: bool,
    pub has_dynamic_relocs: bool,
    pub rich: Vec<u32>,
}

impl<'a> Pe<'a> {
    fn warn(&self, line: &str) {
        let i = warning_lines().iter().position(|l| *l == line);
        debug_assert!(i.is_some(), "{line}");
        if let Some(i) = i {
            self.warnings.borrow_mut().insert(i);
        }
    }
    pub fn o16(&self, at: usize) -> u16 { u16_at(&self.opt, at).unwrap_or(0) }
    pub fn o32(&self, at: usize) -> u32 { u32_at(&self.opt, at).unwrap_or(0) }
    pub fn o64(&self, at: usize) -> u64 { u64_at(&self.opt, at).unwrap_or(0) }
    pub fn f16(&self, at: usize) -> u16 { u16_at(self.d, self.file_at + at).unwrap_or(0) }
    pub fn f32(&self, at: usize) -> u32 { u32_at(self.d, self.file_at + at).unwrap_or(0) }
    pub fn image_base(&self) -> u64 { if self.plus { self.o64(24) } else { self.o32(28) as u64 } }

    pub fn parse(d: &'a [u8], counts: &[u64; 256]) -> Res<Pe<'a>> {
        if d.len() < 64 || &d[..2] != b"MZ" {
            return Err(Bad);
        }
        let nt = u32_at(d, 60).ok_or(Bad)? as usize;
        if nt > d.len() || u32_at(d, nt) != Some(0x4550) {
            return Err(Bad);
        }
        let file_at = nt + 4;
        if d.len() < file_at + 20 {
            return Err(Bad);
        }
        let opt_at = file_at + 20;
        let have = cut(d, opt_at, opt_at + 0x200);
        let mut corrupt = 0;
        // Sizes of the header without the directories: 96 bytes, or 112 for 64-bit programs.
        let mut opt = have.to_vec();
        if have.len() < 96 {
            corrupt += 1;
            if have.len() < 69 {
                return Err(Bad);
            }
        }
        let magic = u16_at(have, 0).unwrap_or(0);
        let plus = magic == 0x20b;
        if plus && have.len() < 112 {
            corrupt += 1;
            if have.len() < 73 {
                return Err(Bad);
            }
        }
        opt.resize(0x200 + 128, 0);
        let mut pe = Pe {
            d, file_at, opt_at, opt, plus, known_type: plus || magic == 0x10b, sections: vec![], dirs: vec![], header_len: 0,
            warnings: Default::default(), last: Cell::new(None), symbols: Cell::new(0), imports: vec![], exports: vec![],
            has_relocs: false, has_dynamic_relocs: false, rich: vec![],
        };
        for (byte, &n) in counts.iter().enumerate() {
            let part = n as f64 / d.len() as f64;
            if part > if byte == 0 { 0.5 } else { 0.15 } {
                pe.warn("Byte 0x...");
            }
        }
        if corrupt > 0 { pe.warn("Corrupt header..."); }
        if !pe.known_type { pe.warn("Invalid type 0x..."); }
        if pe.o32(16) < pe.o32(60) { pe.warn("SizeOfHeaders is smaller than AddressOfEntryPoint..."); }

        let count = pe.o32(if plus { 108 } else { 92 }) & 0x7fff_ffff;
        if count > 16 || pe.o32(if plus { 108 } else { 92 }) > 16 { pe.warn("Suspicious NumberOfRvaAndSizes in the Optional Header..."); }
        let size = if plus { 112 } else { 96 };
        for i in 0..count.min(16) as usize {
            let at = opt_at + size + i * 8;
            if at >= d.len() { break; }
            let mut b = [0u8; 8];
            let have = cut(d, at, at + 8);
            b[..have.len()].copy_from_slice(have);
            pe.dirs.push((u32_at(&b, 0).unwrap(), u32_at(&b, 4).unwrap()));
        }

        let sections_at = opt_at + pe.f16(16) as usize;
        let end = pe.parse_sections(sections_at);
        let lowest = pe.sections.iter().filter(|s| s.raw_at > 0).map(|s| (s.raw_at & !0x1ff) as usize).min();
        pe.header_len = match lowest { Some(l) if l != 0 && l >= end => l, _ => end }.min(d.len());

        let entry = pe.o32(16) as u64;
        match pe.section_of(entry) {
            Some(_) => if pe.offset(entry).map_or(false, |o| o > d.len() as u64) {
                pe.warn("Possibly corrupt file. AddressOfEntryPoint lies outside the file...");
            },
            None => pe.warn("AddressOfEntryPoint lies outside the sections' boundaries..."),
        }
        pe.parse_directories();
        pe.parse_rich();
        Ok(pe)
    }

    fn parse_sections(&mut self, at: usize) -> usize {
        let d = self.d;
        let n = self.f16(2) as usize;
        let (align, file_align) = (self.o32(32), self.o32(36));
        let mut found: Vec<Section> = vec![];
        let mut adjusted = false;
        for i in 0..n {
            if i >= 0x800 { self.warn("Too many sections..."); break; }
            let from = at + i * 40;
            let b = cut(d, from, from + 40);
            if b.len() == 40 && b.iter().all(|&c| c == 0) { self.warn("...Contents are null-bytes."); break; }
            if b.is_empty() { self.warn("...No data in the file (is this corkami's virtsectblXP?)."); break; }
            if b.len() < 40 { break; } // pefile gives up on the whole file here; the headers alone are enough for us
            let v = |o| u32_at(b, o).unwrap();
            let s = Section { name: b[..8].try_into().unwrap(), vsize: v(8), va: v(12), raw_size: v(16), raw_at: v(20), flags: v(36), from: 0, to: 0, at_adj: 0 };
            adjusted = true;
            let mut errors = 0;
            if s.raw_size as u64 + s.raw_at as u64 > d.len() as u64 { errors += 1; self.warn("...SizeOfRawData is larger than file."); }
            if (s.raw_at & !0x1ff) as usize > d.len() { errors += 1; self.warn("...PointerToRawData points beyond the end of the file."); }
            if s.vsize > 0x1000_0000 { errors += 1; self.warn("Suspicious value found parsing section..."); }
            if Self::align_section(s.va, align, file_align) > 0x1000_0000 { errors += 1; self.warn("Suspicious value found parsing section..."); }
            if file_align != 0 && s.raw_at % file_align != 0 {
                errors += 1;
                self.warn("...PointerToRawData should normally be a multiple of FileAlignment, this might imply the file is trying to confuse tools which parse this incorrectly.");
            }
            if errors >= 3 { self.warn("Too many warnings parsing section. Aborting..."); break; }
            if s.flags & 0x8000_0000 != 0 && s.flags & 0x2000_0000 != 0 { self.warn("Suspicious flags set for section..."); }
            found.push(s);
        }
        if adjusted {
            if file_align >= 0x200 && !file_align.is_power_of_two() { self.warn("If FileAlignment > 0x200 it should be a power of 2. Value..."); }
            if align < 0x1000 && align != file_align { self.warn("If SectionAlignment..."); }
        }
        found.sort_by_key(|s| s.va);
        for i in 0..found.len() {
            let next = found.get(i + 1).map(|s| s.va as u64);
            let s = &mut found[i];
            let from = Self::align_section(s.va, align, file_align) as u64;
            s.at_adj = if align < 0x1000 && s.raw_at == s.va { s.va as u64 } else { (s.raw_at & !0x1ff) as u64 };
            let mut size = if (d.len() as i64 - s.at_adj as i64) < s.raw_size as i64 { s.vsize } else { s.raw_size.max(s.vsize) } as u64;
            if let Some(n) = next {
                if n > s.va as u64 && from + size > n { size = n - from; }
            }
            s.from = from;
            s.to = from + size;
        }
        self.sections = found;
        if n > 0 && !self.sections.is_empty() { at + 40 * n } else { at }
    }

    fn align_section(va: u32, align: u32, file_align: u32) -> u32 {
        let a = if align < 0x1000 { file_align } else { align };
        if a != 0 && va % a != 0 { a * (va / a) } else { va }
    }

    fn section_of(&self, rva: u64) -> Option<&Section> {
        let hit = |i: usize| self.sections.get(i).filter(|s| s.from <= rva && rva < s.to);
        if let Some(s) = self.last.get().and_then(hit) { return Some(s); }
        let i = (0..self.sections.len()).find(|&i| hit(i).is_some())?;
        self.last.set(Some(i));
        self.sections.get(i)
    }
    pub fn section_with(&self, rva: u64) -> Option<usize> {
        // pefile keeps the last section that holds the address
        (0..self.sections.len()).filter(|&i| self.sections[i].from <= rva && rva < self.sections[i].to).last()
    }
    fn section_data(&self, s: &Section, start: u64, len: u64) -> &'a [u8] {
        let from = start.wrapping_sub(s.from).wrapping_add(s.at_adj);
        let to = from.saturating_add(len).min(s.raw_at as u64 + s.raw_size as u64);
        cut(self.d, from as usize, to as usize)
    }
    pub fn whole_section(&self, s: &Section) -> &'a [u8] { self.section_data(s, s.from, s.raw_size as u64) }

    fn data(&self, rva: u64, len: u64) -> Res<&'a [u8]> {
        match self.section_of(rva) {
            Some(s) => Ok(self.section_data(s, rva, len)),
            None if (rva as usize) < self.header_len => Ok(cut(&self.d[..self.header_len], rva as usize, rva.saturating_add(len) as usize)),
            None if rva < self.d.len() as u64 => Ok(cut(self.d, rva as usize, rva.saturating_add(len) as usize)),
            None => Err(Bad),
        }
    }
    pub fn offset(&self, rva: u64) -> Res<u64> {
        match self.section_of(rva) {
            Some(s) => Ok(rva - s.from + s.at_adj),
            None if rva < self.d.len() as u64 => Ok(rva),
            None => Err(Bad),
        }
    }
    /// Reads a structure of a fixed size. Too few bytes is pefile's "Corrupt header".
    fn whole(&self, rva: u64, len: u64) -> Res<Option<&'a [u8]>> {
        let b = self.data(rva, len)?;
        self.offset(rva)?;
        if (b.len() as u64) < len { self.warn("Corrupt header..."); return Ok(None); }
        Ok(Some(b))
    }
    fn text(&self, rva: u64, max: u64) -> &'a [u8] {
        until_zero(match self.section_of(rva) {
            Some(s) => self.section_data(s, rva, max),
            None => cut(self.d, rva as usize, rva.saturating_add(max) as usize),
        })
    }

    fn parse_directories(&mut self) {
        let dir = |i: usize| self.dirs.get(i).copied();
        // pefile stops at the first directory that isn't there, in this order.
        let Some((va, _)) = dir(1) else { return };
        if va != 0 { let i = self.parse_imports(va as u64); self.imports = i; }
        let Some((va, size)) = self.dirs.first().copied() else { return };
        if va != 0 { let e = self.parse_exports(va as u64, size as u64); self.exports = e.unwrap_or_default(); }
        let dir = |i: usize| self.dirs.get(i).copied();
        if dir(2).is_none() || dir(6).is_none() { return; }
        let Some((va, size)) = dir(5) else { return };
        if va != 0 { let r = self.parse_relocs(va as u64, size as u64); self.has_relocs = r; }
        let dir = |i: usize| self.dirs.get(i).copied();
        let Some((va, _)) = dir(9) else { return };
        if va != 0 && self.whole(va as u64, if self.plus { 40 } else { 24 }).is_err() { self.warn("Invalid TLS information. Can't read..."); }
        let Some((va, _)) = dir(10) else { return };
        if va != 0 { let r = self.parse_load_config(va as u64); self.has_dynamic_relocs = r; }
        let Some((va, _)) = self.dirs.get(13).copied() else { return };
        if va != 0 { self.parse_delay_imports(va as u64); }
        let (va, size) = self.dirs[3];
        if va != 0 { self.parse_exceptions(va as u64, size as u64); }
    }

    /// How functions are unwound on 64-bit Windows. Only the oddities matter here.
    fn parse_exceptions(&self, mut rva: u64, size: u64) {
        if self.f16(0) != 0x8664 && self.f16(0) != 0x200 { return; }
        let mut known: HashMap<u64, Option<u32>> = HashMap::new(); // unwind data and the function it belongs to
        let mut begins = HashSet::new();
        let mut linked = vec![];
        for _ in 0..size / 12 {
            let b = match self.whole(rva, 12) {
                Ok(Some(b)) => b,
                Ok(None) => break,
                Err(_) => { self.warn("Failed to process directory..."); return; }
            };
            let (begin, info) = (u32_at(b, 0).unwrap(), u32_at(b, 8).unwrap() as u64);
            if info & 1 == 0 {
                let parent = match known.get(&info) {
                    Some(p) => *p,
                    None => {
                        if self.offset(info).is_err() { self.warn("Failed to process directory..."); return; }
                        match self.unwind_info(info) {
                            Ok(p) => { known.insert(info, p); p }
                            Err(w) => { self.warn(w); break; }
                        }
                    }
                };
                if let Some(p) = parent { linked.push((info, p)); }
            }
            begins.insert(begin);
            rva += 12;
        }
        let mut done = HashSet::new();
        for (info, parent) in linked {
            if !begins.contains(&parent) { self.warn("FunctionEntry of UNWIND_INFO at..."); }
            else if !done.insert(info) { self.warn("Failed parsing FunctionEntry of UNWIND_INFO at..."); }
        }
    }

    fn unwind_info(&self, rva: u64) -> Result<Option<u32>, &'static str> {
        let b = self.data(rva, 4 + 256 * 2 + 4).unwrap_or(&[]);
        if b.len() < 4 { return Err("Failed to process directory..."); }
        let (version, flags, codes) = (b[0] & 7, b[0] >> 3, b[2] as usize);
        let end = 4 + ((codes + 1) & !1) * 2;
        if b.len() < end + if flags == 0 { 0 } else { 4 } { return Ok(None); }
        if version != 1 && version != 2 { return Err("Unsupported version of UNWIND_INFO..."); }
        let (mut i, mut epilog) = (0, false);
        while i < codes {
            let (op, info) = (b[4 + i * 2 + 1] & 15, b[4 + i * 2 + 1] >> 4);
            i += match op {
                0 | 2 | 3 | 10 => 1,
                1 => if info == 0 { 2 } else { 3 },
                4 | 8 => 2,
                5 | 9 => 3,
                6 => { let n = if !epilog && info & 1 == 0 { 2 } else { 1 }; epilog = true; n }
                _ => return Err("Unknown UNWIND_CODE at..."),
            };
        }
        Ok(if flags & 4 != 0 { u32_at(b, end) } else { None })
    }

    fn parse_imports(&self, mut rva: u64) -> Vec<Import> {
        let mut out = vec![];
        let mut errors = 0;
        let mut suspicious = 0;
        let mut total = 0;
        loop {
            let b = match self.data(rva, 20) {
                Ok(b) => b,
                Err(_) => { self.warn("Error parsing the import directory at RVA..."); break; }
            };
            let Ok(at) = self.offset(rva) else { self.warn("Failed to process directory..."); return vec![] };
            if b.len() < 20 { self.warn("Corrupt header..."); break; }
            if b.iter().all(|&c| c == 0) { break; }
            let v = |o| u32_at(b, o).unwrap() as u64;
            let (first, name, thunk) = (v(0), v(12), v(16));
            rva += 20;
            let mut max = (self.d.len() as u64).saturating_sub(at);
            if rva > first || rva > thunk { max = rva.saturating_sub(first).max(rva.saturating_sub(thunk)); }
            let found = match self.parse_thunks(first, thunk, max, false) {
                Ok(f) => f,
                Err(_) => { self.warn("Error parsing the import directory. Invalid Import data at RVA..."); vec![] }
            };
            if errors > 5 { self.warn("Too many errors parsing the import directory..."); break; }
            if found.is_empty() { errors += 1; continue; }
            let mut dll = self.text(name, 0x200).to_vec();
            if !dll.iter().all(|&c| c.is_ascii_alphanumeric() || b"!#$%&'()-@^_`{}~+,.;=[]:\\/".contains(&c)) { dll = b"*invalid*".to_vec(); }
            if dll.is_empty() { continue; }
            let names: Vec<Name> = found.into_iter().map(|n| Self::named(&dll, n)).collect();
            for n in &names {
                total += 1;
                if matches!(n, Name::Text(t) if t.starts_with(b"LoadLibrary") || t.starts_with(b"GetProcAddress")) { suspicious += 1; }
            }
            out.push(Import { dll, names });
        }
        if suspicious == 2 && total < 20 { self.warn("Imported symbols contain entries typical of packed executables..."); }
        out
    }

    /// The names behind ordinals of three well-known libraries.
    fn named(dll: &[u8], n: Name) -> Name {
        let Name::Ordinal(o) = n else { return n };
        let low = dll.to_ascii_lowercase();
        match low.as_slice() {
            b"oleaut32.dll" | b"ws2_32.dll" | b"wsock32.dll" => {
                let lib = std::str::from_utf8(&low).unwrap_or("");
                Name::Text(match ordinals().iter().find(|((l, x), _)| *l == lib && *x == o) {
                    Some((_, t)) => t.as_bytes().to_vec(),
                    None => format!("ord{o}").into_bytes(),
                })
            }
            _ => Name::Ordinal(o),
        }
    }

    fn parse_thunks(&self, first: u64, thunk: u64, max: u64, addresses: bool) -> Res<Vec<Name>> {
        let ilt = self.thunk_table(first, max, addresses)?;
        let iat = self.thunk_table(thunk, max, addresses)?;
        let table = match (ilt, iat) {
            (Some(l), _) if !l.is_empty() => l,
            (_, Some(a)) if !a.is_empty() => a,
            _ => { self.warn("Damaged Import Table information..."); return Ok(vec![]); }
        };
        let flag = if self.plus { 1u64 << 63 } else { 1 << 31 };
        let mut out = vec![];
        let mut invalid = 0;
        for (i, v) in table.into_iter().enumerate() {
            if v == 0 { return Err(Bad); }
            if v & flag != 0 {
                let o = (v & 0xffff) as u32;
                if o != 0 { out.push(Name::Ordinal(o)); }
                continue;
            }
            let hint = self.data(v & (flag - 1), 2);
            if hint.is_err() { return Err(Bad); }
            let name = self.text(v.saturating_add(2), 0x200);
            if !name.iter().all(|c| c.is_ascii_alphanumeric() || b"._?@$()<>".contains(c)) {
                if invalid > 1000 && invalid == i { return Err(Bad); }
                invalid += 1;
                continue;
            }
            if !name.is_empty() { out.push(Name::Text(name.to_vec())); }
        }
        Ok(out)
    }

    fn thunk_table(&self, start: u64, max: u64, addresses: bool) -> Res<Option<Vec<u64>>> {
        let step = if self.plus { 8 } else { 4 };
        let flag = if self.plus { 1u64 << 63 } else { 1 << 31 };
        let mut out = vec![];
        let mut rva = start;
        let mut again = 0;
        let mut seen = HashSet::new();
        let (mut low, mut high) = ([u64::MAX; 2], [0u64; 2]);
        while rva != 0 {
            if rva >= start.saturating_add(max) { self.warn("Error parsing the import table. Entries go beyond bounds..."); break; }
            if self.symbols.get() > MAX_IMPORT_SYMBOLS { self.warn("Excessive number of imports..."); break; }
            self.symbols.set(self.symbols.get() + 1);
            if again >= 15 { return Ok(Some(vec![])); }
            for k in 0..2 { if low[k] != u64::MAX && high[k] - low[k] > 128 << 20 { return Ok(Some(vec![])); } }
            let b = match self.data(rva, step) {
                Ok(b) if b.len() as u64 == step => b,
                _ => { self.warn("Error parsing the import table. Invalid data at RVA..."); return Ok(None); }
            };
            self.offset(rva)?;
            let mut v = if self.plus { u64_at(b, 0).unwrap() } else { u32_at(b, 0).unwrap() as u64 };
            if addresses { v = self.without_base(v); }
            if v >= start && v <= rva { self.warn("Error parsing the import table. AddressOfData overlaps with THUNK_DATA for THUNK at RVA..."); break; }
            if v == 0 { break; }
            if v & flag != 0 {
                if v & 0x7fff_ffff > 0xffff { return Ok(Some(vec![])); }
            } else {
                let k = (v >= 1 << 32) as usize;
                if !seen.insert(v) { again += 1; }
                low[k] = low[k].min(v);
                high[k] = high[k].max(v);
            }
            rva += step;
            out.push(v);
        }
        Ok(Some(out))
    }

    fn without_base(&self, v: u64) -> u64 {
        let base = self.image_base();
        if base <= v && v < base.saturating_add(self.o32(56) as u64) { v - base } else { v }
    }

    fn parse_delay_imports(&self, mut rva: u64) {
        let mut errors = 0;
        loop {
            let b = match self.data(rva, 32) {
                Ok(b) => b,
                Err(_) => { self.warn("Error parsing the Delay import directory at RVA..."); return; }
            };
            let Ok(at) = self.offset(rva) else { self.warn("Failed to process directory..."); return };
            if b.len() < 32 { self.warn("Corrupt header..."); return; }
            if b.iter().all(|&c| c == 0) { return; }
            let v = |o| u32_at(b, o).unwrap() as u64;
            let old = v(0) == 0 && self.f16(0) == 0x14c;
            let fix = |x| if old { self.without_base(x) } else { x };
            let (iat, int) = (fix(v(12)), fix(v(16)));
            rva += 32;
            let mut max = (self.d.len() as u64).saturating_sub(at);
            if rva > int || rva > iat { max = rva.saturating_sub(int).max(rva.saturating_sub(iat)); }
            let empty = match self.parse_thunks(int, iat, max, old) {
                Ok(f) => f.is_empty(),
                Err(_) => { self.warn("Error parsing the Delay import directory..."); true }
            };
            if errors > 5 { self.warn("Too many errors parsing the Delay import directory..."); return; }
            if empty { errors += 1; continue; }
            if self.symbols.get() > MAX_IMPORT_SYMBOLS { self.warn("Error, too many imported symbols..."); return; }
        }
    }

    fn parse_exports(&self, rva: u64, size: u64) -> Option<Vec<Name>> {
        let b = match self.whole(rva, 40) {
            Ok(b) => b?,
            Err(_) => { self.warn("Error parsing export directory at RVA..."); return None; }
        };
        let v = |o| u32_at(b, o).unwrap() as u64;
        let (base, functions, names, funcs_at, names_at, ords_at) = (v(16), v(20), v(24), v(28), v(32), v(36));
        let table = |at: u64, n: u64| -> Res<&[u8]> {
            let left = (self.d.len() as u64).saturating_sub(self.offset(at)?);
            self.data(at, left.min(n * 4))
        };
        let (Ok(name_t), Ok(ord_t), Ok(func_t)) = (table(names_at, names), table(ords_at, names), table(funcs_at, functions)) else {
            self.warn("Error parsing export directory at RVA...");
            return None;
        };
        let bound = |at: u64| match self.section_of(at) {
            Some(s) => (s.va as u64 + self.whole_section(s).len() as u64).saturating_sub(at),
            None => self.d.len() as u64,
        } / 4;
        let mut out = vec![];
        let mut taken = HashSet::new();
        let mut counts: HashMap<(&[u8], u32), u32> = HashMap::new();
        let mut whole = true;
        for i in 0..names.min(bound(names_at)) as usize {
            let ord = u16_at(ord_t, i * 2)? as usize;
            let address = if ord * 4 < func_t.len() { u32_at(func_t, ord * 4) } else { return None };
            let Some(address) = address.filter(|&a| a != 0) else { continue };
            let Some(name_at) = u32_at(name_t, i * 4) else { continue };
            let name = self.text(name_at as u64, 0x200);
            if !name.iter().all(|c| c.is_ascii_alphanumeric() || b"!\"#$%&'()*+,-./:<>?[\\]^_`{|}~@".contains(c)) { whole = false; break; }
            if self.offset(name_at as u64).is_err() { whole = false; break; }
            let n = counts.entry((name, address)).or_default();
            *n += 1;
            if *n > 10 { self.warn("Export directory contains more than 10 repeated entries..."); break; }
            if counts.len() > 0x2000 { self.warn("...symbol entries. Assuming corrupt."); break; }
            let o = base + ord as u64;
            taken.insert(o);
            out.push(if name.is_empty() { Name::Ordinal(o as u32) } else { Name::Text(name.to_vec()) });
        }
        if !whole { self.warn("RVA AddressOfNames in the export directory points to an invalid..."); }
        let mut counts: HashMap<u32, u32> = HashMap::new();
        let mut failed = 0;
        for i in 0..functions.min(bound(funcs_at)) {
            if taken.contains(&(i + base)) { continue; }
            match u32_at(func_t, i as usize * 4) {
                None => {
                    failed += 1;
                    if failed >= 10 { self.warn("RVA AddressOfFunctions in the export directory points to an invalid..."); return None; }
                }
                Some(0) => continue,
                Some(a) => {
                    let n = counts.entry(a).or_default();
                    *n += 1;
                    if *n > 120 || counts.len() > 0x2000 { self.warn("...ordinal entries. Assuming corrupt."); break; }
                }
            }
            out.push(Name::Ordinal((i + base) as u32));
        }
        let _ = size;
        Some(out)
    }

    fn parse_relocs(&self, mut rva: u64, size: u64) -> bool {
        let end = rva + size;
        let mut any = false;
        while rva < end {
            let b = match self.whole(rva, 8) {
                Ok(Some(b)) => b,
                Ok(None) => break,
                Err(_) => { self.warn("Invalid relocation information. Can't read..."); break; }
            };
            let (va, block) = (u32_at(b, 0).unwrap(), u32_at(b, 4).unwrap());
            if va > self.o32(56) { self.warn("Invalid relocation information. VirtualAddress outside..."); break; }
            if block > self.o32(56) { self.warn("Invalid relocation information. SizeOfBlock too large..."); break; }
            any = true;
            match self.data(rva + 8, (block as u64).saturating_sub(8)) {
                Err(_) => self.warn("Bad RVA in relocation data..."),
                Ok(e) => {
                    let mut seen = HashSet::new();
                    if !e.chunks_exact(2).all(|w| seen.insert([w[0], w[1]])) { self.warn("Overlapping offsets in relocation data..."); }
                }
            }
            if block == 0 { break; }
            rva += block as u64;
        }
        any
    }

    fn parse_load_config(&self, rva: u64) -> bool {
        if !self.known_type { self.warn("Don't know how to parse LOAD_CONFIG information for non-PE32..."); return false; }
        // Field sizes, in order. The size at the start says how many of them the file has.
        const F32: &[u8] = &[4, 4, 2, 2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 2, 2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 2, 2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 2, 2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4];
        const F64: &[u8] = &[4, 4, 2, 2, 4, 4, 4, 8, 8, 8, 8, 8, 8, 4, 2, 2, 8, 8, 8, 8, 8, 8, 8, 8, 4, 2, 2, 4, 4, 8, 8, 8, 8, 8, 8, 8, 8, 4, 2, 2, 8, 4, 4, 8, 8, 8, 8, 8, 8, 8, 8, 8];
        let fields = if self.plus { F64 } else { F32 };
        let Ok(b) = self.data(rva, 4) else { self.warn("Failed to process directory..."); return false };
        let want = u32_at(b, 0).unwrap_or(u32::MAX) as u64;
        let (mut n, mut total) = (0, 0u64);
        for f in fields { n += 1; total += *f as u64; if total == want { break; } }
        let b = match self.whole(rva, total) {
            Ok(Some(b)) => b,
            Ok(None) => return false,
            Err(_) => { self.warn("Invalid LOAD_CONFIG information..."); return false; }
        };
        if n <= 38 { return false; }
        let at: usize = fields[..37].iter().map(|f| *f as usize).sum();
        let (offset, section) = (u32_at(b, at).unwrap_or(0) as u64, u16_at(b, at + 4).unwrap_or(0) as usize);
        if offset == 0 || section == 0 { return false; }
        let Some(s) = self.sections.get(section - 1) else { return false };
        let mut rva = s.va as u64 + offset;
        let head = match self.whole(rva, 8) {
            Ok(Some(b)) => b,
            Ok(None) => return false,
            Err(_) => { self.warn("Invalid IMAGE_DYNAMIC_RELOCATION_TABLE information..."); return false; }
        };
        if u32_at(head, 0) != Some(1) { self.warn("No parsing available for IMAGE_DYNAMIC_RELOCATION_TABLE..."); return false; }
        rva += 8;
        let end = rva + u32_at(head, 4).unwrap() as u64;
        let step = if self.plus { 12 } else { 8 };
        while rva < end {
            let Ok(Some(b)) = self.whole(rva, step) else { self.warn("Invalid relocation information. Can't read..."); break };
            let symbol = if self.plus { u64_at(b, 0).unwrap() } else { u32_at(b, 0).unwrap() as u64 };
            if symbol >= 3 { return true; }
            rva += step + u32_at(b, step as usize - 4).unwrap() as u64;
        }
        false
    }

    fn parse_rich(&mut self) {
        let area = cut(self.d, 0x80, self.opt_at);
        let Some(at) = area.windows(4).position(|w| w == b"Rich") else { return };
        let all = cut(self.d, 0x80, 0x80 + at + 8);
        let w: Vec<u32> = all.chunks_exact(4).map(|c| u32::from_le_bytes(c.try_into().unwrap())).collect();
        const RICH: u32 = 0x6863_6952;
        let Some(i) = w.iter().position(|&x| x == RICH) else { return };
        let Some(&key) = w.get(i + 1) else { return };
        if w[0] ^ key != 0x536e_6144 || w.get(1..4) != Some(&[key; 3][..]) { self.warn("Rich Header is not in Microsoft format, possibly malformed..."); }
        let mut out = vec![];
        for p in w.get(4..).unwrap_or(&[]).chunks_exact(2) {
            if p[0] == RICH { if p[1] != key { self.warn("Rich Header is malformed..."); } break; }
            out.push(p[0] ^ key);
            out.push(p[1] ^ key);
        }
        self.rich = out;
    }

    /// Where the data after the program starts, or None when there is none.
    pub fn overlay(&self) -> Option<&'a [u8]> {
        let len = self.d.len() as u64;
        let mut best = 0u64;
        let mut take = |a: u64, b: u64| if best < a + b && a + b <= len { best = a + b };
        take(self.opt_at as u64, self.f16(16) as u64);
        for s in &self.sections { take(s.raw_at as u64, s.raw_size as u64); }
        for (i, &(va, size)) in self.dirs.iter().enumerate() {
            if i != 4 { if let Ok(o) = self.offset(va as u64) { take(o, size as u64); } }
        }
        (len > best).then(|| &self.d[best as usize..])
    }
}
