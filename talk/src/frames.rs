//! Hands moving pictures to the desktop through a file in memory: three places, always writing to the
//! oldest, so the desktop can read the newest while the next one is made.
//!
//! Layout, little endian: 64 bytes of head (magic, how many pictures so far), then per place 16 bytes
//! (width, height) inside the head, then the three pictures as I420 without gaps.
use anyhow::{Result, ensure};
use memmap2::MmapMut;
use std::{
    fs::OpenOptions,
    os::unix::fs::OpenOptionsExt,
    path::Path,
    sync::atomic::{AtomicU64, Ordering},
};

pub const WIDEST: usize = 1920;
pub const TALLEST: usize = 1200;
const HEAD: usize = 64;
const ROOM: usize = WIDEST * TALLEST * 3 / 2;
const MAGIC: u32 = 0x31_43_4d_42; // "BMC1"

pub struct Board {
    map: MmapMut,
    count: u64,
}

impl Board {
    pub fn new(file: &Path) -> Result<Board> {
        let _ = std::fs::remove_file(file);
        let f = OpenOptions::new().read(true).write(true).create_new(true).mode(0o600).open(file)?;
        f.set_len((HEAD + 3 * ROOM) as u64)?;
        // SAFETY: the file is ours alone, never made shorter, and the desktop only reads it.
        let mut map = unsafe { MmapMut::map_mut(&f)? };
        map[..4].copy_from_slice(&MAGIC.to_le_bytes());
        Ok(Board { map, count: 0 })
    }

    /// `planes` are Y, U and V with their line lengths.
    pub fn put(&mut self, w: usize, h: usize, planes: [(&[u8], usize); 3]) -> Result<()> {
        ensure!(w >= 2 && h >= 2 && w <= WIDEST && h <= TALLEST && w % 2 == 0 && h % 2 == 0, "a picture of {w}x{h}");
        let place = (self.count % 3) as usize;
        let mut at = HEAD + place * ROOM;
        for (i, (from, line)) in planes.into_iter().enumerate() {
            let (w, h) = if i == 0 { (w, h) } else { (w / 2, h / 2) };
            ensure!(line >= w && from.len() >= line * (h - 1) + w, "a picture that is too short");
            for row in 0..h {
                self.map[at..at + w].copy_from_slice(&from[row * line..row * line + w]);
                at += w;
            }
        }
        let head = 16 + place * 16;
        self.map[head..head + 4].copy_from_slice(&(w as u32).to_le_bytes());
        self.map[head + 4..head + 8].copy_from_slice(&(h as u32).to_le_bytes());
        self.count += 1;
        // SAFETY: inside the map, and 8 is a good place for a u64 because the map starts at a page.
        unsafe { AtomicU64::from_ptr(self.map.as_mut_ptr().add(8).cast()) }.store(self.count, Ordering::Release);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pictures_land_where_the_desktop_looks() {
        let d = tempfile::tempdir().unwrap();
        let file = d.path().join("cam");
        let mut b = Board::new(&file).unwrap();
        let (y, u, v) = ([1u8; 6 * 2], [2u8; 2], [3u8; 2]);
        for _ in 0..2 {
            b.put(4, 2, [(&y, 6), (&u, 2), (&v, 2)]).unwrap();
        }
        let f = std::fs::read(&file).unwrap();
        assert_eq!(&f[8..16], 2u64.to_le_bytes());
        assert_eq!(&f[32..40], [4, 0, 0, 0, 2, 0, 0, 0]);
        assert_eq!(&f[HEAD + ROOM..HEAD + ROOM + 12], [1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 3, 3]);
        assert!(b.put(5000, 2, [(&y, 6), (&u, 2), (&v, 2)]).is_err());
        assert!(b.put(8, 8, [(&y, 8), (&u, 4), (&v, 4)]).is_err());
    }
}
