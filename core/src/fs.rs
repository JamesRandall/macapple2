//! The files on DOS 3.3's discs and ProDOS's, from outside: listing, reading, adding and deleting them, and new discs.
//!
//! It's done from what both have published about how their discs are laid out. Neither's code is here.

use crate::disc::{Disc, SECTOR, SIZE, TRACK};
use crate::hard::{Blocks, BLOCK};

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum System {
    Dos,
    Prodos,
}
impl System {
    pub fn name(self) -> &'static str {
        match self {
            System::Dos => "DOS 3.3",
            System::Prodos => "ProDOS",
        }
    }
}

/// What sort of file it is, whichever system it's on.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Sort {
    Text,
    Basic,
    Integer,
    Binary,
    System,
    Folder,
    /// By its number, on the system it's from.
    Other(u8),
}

const DOS_KINDS: [(u8, &str, Sort); 8] = [(0, "T", Sort::Text), (1, "I", Sort::Integer), (2, "A", Sort::Basic), (4, "B", Sort::Binary), (8, "S", Sort::Other(8)), (0x10, "R", Sort::Other(0x10)), (0x20, "A", Sort::Other(0x20)), (0x40, "B", Sort::Other(0x40))];
const PRODOS_KINDS: [(u8, &str, Sort); 16] = [
    (0x04, "TXT", Sort::Text), (0xFC, "BAS", Sort::Basic), (0xFA, "INT", Sort::Integer), (0x06, "BIN", Sort::Binary), (0xFF, "SYS", Sort::System), (0x0F, "DIR", Sort::Folder),
    (0x01, "BAD", Sort::Other(1)), (0x19, "ADB", Sort::Other(0x19)), (0x1A, "AWP", Sort::Other(0x1A)), (0x1B, "ASP", Sort::Other(0x1B)), (0xEF, "PAS", Sort::Other(0xEF)), (0xF0, "CMD", Sort::Other(0xF0)), (0xFB, "IVR", Sort::Other(0xFB)), (0xFD, "VAR", Sort::Other(0xFD)), (0xFE, "REL", Sort::Other(0xFE)), (0xB3, "S16", Sort::Other(0xB3)),
];

#[derive(Clone, Debug)]
pub struct File {
    /// With its folders, on ProDOS.
    pub name: String,
    pub sort: Sort,
    pub kind: String,
    /// Bytes in it, not counting what DOS puts in front to say how many.
    pub size: usize,
    /// Sectors or blocks it takes up.
    pub blocks: usize,
    pub locked: bool,
    /// Where it loads, if it says.
    pub load: Option<u16>,
    /// Where its entry is.
    at: (usize, usize),
}

enum Data {
    Flat(Vec<u8>),
    Hard(Blocks),
}
impl Data {
    fn count(&self) -> usize {
        match self {
            Data::Flat(d) => d.len() / BLOCK,
            Data::Hard(b) => b.count,
        }
    }
    fn block(&self, n: usize) -> Vec<u8> {
        match self {
            Data::Flat(d) => d.get(n * BLOCK..(n + 1) * BLOCK).map(|b| b.to_vec()),
            Data::Hard(b) => b.read(n).map(|b| b.to_vec()),
        }
        .unwrap_or_else(|| vec![0; BLOCK])
    }
    fn put(&mut self, n: usize, d: &[u8]) {
        match self {
            Data::Flat(v) => if let Some(x) = v.get_mut(n * BLOCK..(n + 1) * BLOCK) {
                x.copy_from_slice(d);
            },
            Data::Hard(b) => {
                b.write(n, d);
            }
        }
    }
    /// A sector, on a DOS disc.
    fn at(&self, t: usize, s: usize) -> &[u8] {
        match self {
            Data::Flat(d) => d.get(t * TRACK + (s & 15) * SECTOR..).and_then(|d| d.get(..SECTOR)).unwrap_or(&[0; SECTOR]),
            _ => &[0; SECTOR],
        }
    }
    fn at_mut(&mut self, t: usize, s: usize) -> &mut [u8] {
        match self {
            Data::Flat(d) => &mut d[t * TRACK + (s & 15) * SECTOR..][..SECTOR],
            _ => unreachable!("only a floppy has sectors"),
        }
    }
}

/// A disc's files, if it's one that has them.
pub struct Volume {
    pub system: System,
    data: Data,
    /// The date a new file's given: seconds since 1970.
    pub now: u64,
}

fn word(d: &[u8], at: usize) -> usize {
    u16::from_le_bytes([d[at], d[at + 1]]) as usize
}
fn is_prodos(d: &Data) -> bool {
    let b = d.block(2);
    b[4] >> 4 == 15 && b[4] & 15 > 0 && b[0x23] == 0x27 && b[0x24] == 0x0D && word(&b, 0x27) < d.count()
}

const FULL: &str = "There isn’t room for it on that disc.";

impl Volume {
    pub fn floppy(d: &Disc) -> Option<Volume> {
        let po = Data::Flat(d.sectors(true).0);
        if is_prodos(&po) {
            return Some(Volume { system: System::Prodos, data: po, now: 0 });
        }
        let dos = Data::Flat(d.sectors(false).0);
        let v = dos.at(17, 0);
        (v[0x27] == 122 && v[0x35] == 16 && v[1] < 40 && v[2] < 16 && matches!(v[3], 1..=3)).then_some(Volume { system: System::Dos, data: dos, now: 0 })
    }
    pub fn hard(d: &Blocks) -> Option<Volume> {
        let data = Data::Hard(d.clone());
        is_prodos(&data).then_some(Volume { system: System::Prodos, data, now: 0 })
    }
    /// Puts what's been changed back on the disc.
    pub fn put_floppy(&self, d: &mut Disc) {
        if let Data::Flat(v) = &self.data {
            d.set_sectors(v, self.system == System::Prodos);
        }
    }
    pub fn take_hard(self) -> Option<Blocks> {
        match self.data {
            Data::Hard(b) => Some(b),
            _ => None,
        }
    }
    pub fn flat(self) -> Vec<u8> {
        match self.data {
            Data::Flat(v) => v,
            Data::Hard(b) => b.save(),
        }
    }

    // MARK: New discs

    pub fn new_dos(volume: u8) -> Volume {
        let mut d = Data::Flat(vec![0; SIZE]);
        d.at_mut(0, 0).copy_from_slice(&boot("THERE'S NO DOS ON THIS DISC.")[..SECTOR]);
        let v = d.at_mut(17, 0);
        v[1..4].copy_from_slice(&[17, 15, 3]);
        (v[6], v[0x27], v[0x30], v[0x31], v[0x34], v[0x35], v[0x37]) = (volume, 122, 18, 1, 35, 16, 1);
        // (Track 0 can't be used, since a file at track 0 is one that isn't there.)
        for t in (1..35).filter(|t| *t != 17) {
            v[0x38 + t * 4..][..2].fill(0xFF);
        }
        for s in 2..16 {
            d.at_mut(17, s)[1..3].copy_from_slice(&[17, s as u8 - 1]);
        }
        Volume { system: System::Dos, data: d, now: 0 }
    }
    /// `hard` for one that isn't a floppy.
    pub fn new_prodos(name: &str, blocks: usize, hard: bool, now: u64) -> Result<Volume, String> {
        let name = prodos_name(name)?;
        let mut d = if hard { Data::Hard(Blocks::blank(blocks)) } else { Data::Flat(vec![0; SIZE]) };
        let count = d.count();
        d.put(0, &boot("THERE'S NO PRODOS ON THIS DISC."));
        for i in 2..6 {
            let mut b = vec![0; BLOCK];
            b[0..2].copy_from_slice(&(if i > 2 { i as u16 - 1 } else { 0 }).to_le_bytes());
            b[2..4].copy_from_slice(&(if i < 5 { i as u16 + 1 } else { 0 }).to_le_bytes());
            if i == 2 {
                b[4] = 0xF0 | name.len() as u8;
                b[5..5 + name.len()].copy_from_slice(name.as_bytes());
                b[0x1C..0x20].copy_from_slice(&stamp(now));
                b[0x22..0x25].copy_from_slice(&[0xC3, 0x27, 0x0D]);
                b[0x27..0x29].copy_from_slice(&6u16.to_le_bytes());
                b[0x29..0x2B].copy_from_slice(&(count.min(65535) as u16).to_le_bytes());
            }
            d.put(i, &b);
        }
        let maps = count.div_ceil(BLOCK * 8);
        for m in 0..maps {
            let mut b = vec![0u8; BLOCK];
            for n in (m * BLOCK * 8..(m + 1) * BLOCK * 8).filter(|n| *n >= 6 + maps && *n < count) {
                b[n / 8 % BLOCK] |= 0x80 >> (n & 7);
            }
            d.put(6 + m, &b);
        }
        Ok(Volume { system: System::Prodos, data: d, now })
    }

    // MARK: What's there

    pub fn title(&self) -> String {
        match self.system {
            System::Dos => format!("Volume {}", self.data.at(17, 0)[6]),
            System::Prodos => {
                let b = self.data.block(2);
                String::from_utf8_lossy(&b[5..5 + (b[4] & 15) as usize]).into_owned()
            }
        }
    }
    /// Sectors or blocks that aren't used, and how many there are.
    pub fn free(&self) -> (usize, usize) {
        match self.system {
            System::Dos => {
                let v = self.data.at(17, 0);
                let t = (v[0x34] as usize).clamp(35, 40);
                ((0..t).map(|t| (v[0x38 + t * 4].count_ones() + v[0x39 + t * 4].count_ones()) as usize).sum(), t * 16)
            }
            System::Prodos => {
                let (map, total) = self.bitmap();
                let n = (0..total.div_ceil(BLOCK * 8)).map(|i| self.data.block(map + i).iter().map(|b| b.count_ones() as usize).sum::<usize>()).sum();
                (n, total)
            }
        }
    }
    fn bitmap(&self) -> (usize, usize) {
        let b = self.data.block(2);
        (word(&b, 0x27), word(&b, 0x29).min(self.data.count()))
    }

    pub fn files(&self) -> Vec<File> {
        let mut out = vec![];
        match self.system {
            System::Dos => {
                let v = self.data.at(17, 0);
                let (mut t, mut s) = (v[1] as usize, v[2] as usize);
                for _ in 0..64 {
                    if t == 0 || t >= 40 {
                        break;
                    }
                    let d = self.data.at(t, s);
                    for i in 0..7 {
                        let e = &d[11 + i * 35..][..35];
                        if e[0] == 0 || e[0] == 0xFF {
                            continue;
                        }
                        let kind = DOS_KINDS.iter().find(|k| k.0 == e[2] & 0x7F).unwrap_or(&DOS_KINDS[4]);
                        let name: String = e[3..33].iter().map(|c| (c & 0x7F) as char).map(|c| if c.is_control() { '?' } else { c }).collect();
                        let first = self.dos_sectors(e[0] as usize, e[1] as usize).0.first().map_or(&[0u8; SECTOR][..], |p| self.data.at(p.0, p.1));
                        let sectors = word(e, 33);
                        let (load, size) = match kind.2 {
                            Sort::Binary => (Some(word(first, 0) as u16), word(first, 2)),
                            Sort::Basic | Sort::Integer => (None, word(first, 0)),
                            _ => (None, sectors.saturating_sub(1) * SECTOR),
                        };
                        out.push(File { name: name.trim_end().into(), sort: kind.2, kind: kind.1.into(), size, blocks: sectors, locked: e[2] & 0x80 != 0, load, at: (t * 16 + s, 11 + i * 35) });
                    }
                    (t, s) = (d[1] as usize, d[2] as usize);
                }
            }
            System::Prodos => self.folder(2, "", 0, &mut out),
        }
        out
    }
    fn folder(&self, key: usize, path: &str, depth: u32, out: &mut Vec<File>) {
        for (block, at, e) in self.entries(key) {
            let name = format!("{path}{}", String::from_utf8_lossy(&e[1..1 + (e[0] & 15) as usize]));
            let kind = PRODOS_KINDS.iter().find(|k| k.0 == e[0x10]);
            let sort = kind.map_or(Sort::Other(e[0x10]), |k| k.2);
            let size = e[0x15] as usize | (e[0x16] as usize) << 8 | (e[0x17] as usize) << 16;
            let load = matches!(sort, Sort::Binary | Sort::System).then_some(if sort == Sort::System { 0x2000 } else { word(&e, 0x1F) as u16 });
            out.push(File { name: name.clone(), sort, kind: kind.map_or(format!("${:02X}", e[0x10]), |k| k.1.into()), size, blocks: word(&e, 0x13), locked: e[0x1E] & 2 == 0, load, at: (block, at) });
            if e[0] >> 4 == 13 && depth < 16 && out.len() < 10_000 {
                self.folder(word(&e, 0x11), &format!("{name}/"), depth + 1, out);
            }
        }
    }
    /// The live entries in a folder, and where each is.
    fn entries(&self, key: usize) -> Vec<(usize, usize, Vec<u8>)> {
        let mut out = vec![];
        self.slots(key, |b, at, e| {
            if e[0] >> 4 != 0 && e[0] >> 4 < 14 {
                out.push((b, at, e.to_vec()));
            }
            false
        });
        out
    }
    /// Every place for an entry after the folder's own, until one's wanted. Gives the last block, too.
    fn slots(&self, key: usize, mut f: impl FnMut(usize, usize, &[u8]) -> bool) -> usize {
        let (mut n, mut last) = (key, key);
        for _ in 0..2000 {
            let b = self.data.block(n);
            for i in 0..13 {
                if (n != key || i > 0) && f(n, 4 + i * 39, &b[4 + i * 39..][..39]) {
                    return n;
                }
            }
            last = n;
            n = word(&b, 2);
            if n == 0 || n >= self.data.count() {
                break;
            }
        }
        last
    }

    pub fn find(&self, name: &str) -> Option<File> {
        let l = name.trim().trim_start_matches('/');
        let mut f = self.files();
        // (With the disc's own name in front, or not.)
        let title = format!("{}/", self.title());
        let short = l.get(..title.len()).filter(|s| self.system == System::Prodos && s.eq_ignore_ascii_case(&title)).map_or(l, |_| &l[title.len()..]);
        let i = f.iter().position(|f| f.name == l).or_else(|| f.iter().position(|f| f.name.eq_ignore_ascii_case(short)))?;
        Some(f.swap_remove(i))
    }

    // MARK: Reading

    /// A DOS file's sectors (nought for ones that aren't there), and those its lists are in.
    fn dos_sectors(&self, t: usize, s: usize) -> (Vec<(usize, usize)>, Vec<(usize, usize)>) {
        let (mut out, mut lists) = (vec![], vec![]);
        let (mut t, mut s) = (t, s);
        while t != 0 && t < 40 && lists.len() < 40 && !lists.contains(&(t, s)) {
            lists.push((t, s));
            let d = self.data.at(t, s);
            out.extend(d[12..256].chunks(2).map(|p| (p[0] as usize, p[1] as usize)));
            (t, s) = (d[1] as usize, d[2] as usize);
        }
        while out.last() == Some(&(0, 0)) {
            out.pop();
        }
        (out, lists)
    }
    /// A ProDOS file's blocks, and those that say where they are.
    fn blocks(&self, storage: u8, key: usize, size: usize) -> (Vec<usize>, Vec<usize>) {
        let index = |n: usize| -> Vec<usize> {
            let b = self.data.block(n);
            (0..256).map(|i| b[i] as usize | (b[i + 256] as usize) << 8).collect()
        };
        let want = size.div_ceil(BLOCK).max(1);
        let (mut out, mut lists) = (vec![], vec![]);
        match storage {
            1 => out.push(key),
            2 => {
                lists.push(key);
                out = index(key);
            }
            3 => {
                lists.push(key);
                for n in index(key).into_iter().take(want.div_ceil(256)) {
                    if n == 0 {
                        out.extend([0; 256]);
                    } else {
                        lists.push(n);
                        out.extend(index(n));
                    }
                }
            }
            _ => {}
        }
        out.truncate(want);
        (out, lists)
    }

    /// What's in a file: only that, without what DOS puts in front of it.
    pub fn read(&self, f: &File) -> Vec<u8> {
        match self.system {
            System::Dos => {
                let e = &self.data.at(f.at.0 / 16, f.at.0 % 16)[f.at.1..];
                let mut d: Vec<u8> = vec![];
                for (t, s) in self.dos_sectors(e[0] as usize, e[1] as usize).0 {
                    d.extend(if t == 0 { &[0; SECTOR][..] } else { self.data.at(t, s) });
                }
                let cut = |d: &[u8], from: usize, n: usize| d.get(from..).map(|d| d[..n.min(d.len())].to_vec()).unwrap_or_default();
                match f.sort {
                    Sort::Binary => cut(&d, 4, f.size),
                    Sort::Basic | Sort::Integer => cut(&d, 2, f.size),
                    // (Text ends at the first nought.)
                    Sort::Text => {
                        d.truncate(d.iter().position(|b| *b == 0).unwrap_or(d.len()));
                        d
                    }
                    _ => d,
                }
            }
            System::Prodos => {
                let b = self.data.block(f.at.0);
                let e = &b[f.at.1..];
                let (mut storage, mut key, mut size) = (e[0] >> 4, word(e, 0x11), f.size);
                if storage == 5 {
                    // (One with a GS's resources: what's wanted is the other half.)
                    let x = self.data.block(key);
                    (storage, key, size) = (x[0] & 15, word(&x, 1), x[5] as usize | (x[6] as usize) << 8 | (x[7] as usize) << 16);
                }
                let mut d = vec![];
                for n in self.blocks(storage, key, size).0 {
                    d.extend(if n == 0 { vec![0; BLOCK] } else { self.data.block(n) });
                }
                d.truncate(size);
                d
            }
        }
    }

    // MARK: Writing

    fn take_sector(&mut self) -> Option<(usize, usize)> {
        // Out from the catalogue's track, as DOS does.
        let order = (18..35).chain((1..17).rev());
        for t in order {
            let v = self.data.at_mut(17, 0);
            let at = 0x38 + t * 4;
            let m = u16::from_be_bytes([v[at], v[at + 1]]);
            if m != 0 {
                let s = 15 - m.leading_zeros() as usize;
                v[at..at + 2].copy_from_slice(&(m & !(1 << s)).to_be_bytes());
                return Some((t, s));
            }
        }
        None
    }
    fn mark_block(&mut self, n: usize, free: bool) {
        let map = self.bitmap().0 + n / (BLOCK * 8);
        let mut b = self.data.block(map);
        let (at, bit) = (n / 8 % BLOCK, 0x80 >> (n & 7));
        b[at] = if free { b[at] | bit } else { b[at] & !bit };
        self.data.put(map, &b);
    }
    fn take_blocks(&mut self, want: usize) -> Option<Vec<usize>> {
        let (map, total) = self.bitmap();
        let mut out = vec![];
        for i in 0..total.div_ceil(BLOCK * 8) {
            let mut b = self.data.block(map + i);
            for n in 0..BLOCK * 8 {
                if out.len() == want {
                    break;
                }
                if b[n / 8] & 0x80 >> (n & 7) != 0 && i * BLOCK * 8 + n < total {
                    b[n / 8] &= !(0x80 >> (n & 7));
                    out.push(i * BLOCK * 8 + n);
                }
            }
            self.data.put(map + i, &b);
        }
        (out.len() == want).then_some(out)
    }

    pub fn delete(&mut self, f: &File) -> Result<(), String> {
        match self.system {
            System::Dos => {
                let (t, s) = (f.at.0 / 16, f.at.0 % 16);
                let e = self.data.at(t, s)[f.at.1..].to_vec();
                let (data, lists) = self.dos_sectors(e[0] as usize, e[1] as usize);
                for (t, s) in data.into_iter().chain(lists).filter(|p| p.0 != 0 && p.0 < 40) {
                    let v = self.data.at_mut(17, 0);
                    let at = 0x38 + t * 4;
                    let m = u16::from_be_bytes([v[at], v[at + 1]]) | 1 << s;
                    v[at..at + 2].copy_from_slice(&m.to_be_bytes());
                }
                // (The track's kept at the end of the name, for anybody who wants it back.)
                let d = self.data.at_mut(t, s);
                (d[f.at.1 + 32], d[f.at.1]) = (d[f.at.1], 0xFF);
            }
            System::Prodos => {
                let mut b = self.data.block(f.at.0);
                let e = b[f.at.1..][..39].to_vec();
                let (storage, key) = (e[0] >> 4, word(&e, 0x11));
                let mut used = vec![];
                let mut fork = |storage: u8, key: usize, size: usize| {
                    let (d, l) = self.blocks(storage, key, size);
                    used.extend(d.into_iter().chain(l));
                };
                match storage {
                    13 => {
                        if !self.entries(key).is_empty() {
                            return Err("That folder has files in it.".into());
                        }
                        let mut n = key;
                        while n != 0 && used.len() < 2000 {
                            used.push(n);
                            n = word(&self.data.block(n), 2);
                        }
                    }
                    5 => {
                        let x = self.data.block(key);
                        for at in [0, 256] {
                            fork(x[at] & 15, word(&x, at + 1), x[at + 5] as usize | (x[at + 6] as usize) << 8 | (x[at + 7] as usize) << 16);
                        }
                        used.push(key);
                    }
                    s => fork(s, key, f.size),
                }
                for n in used.into_iter().filter(|n| *n > 5) {
                    self.mark_block(n, true);
                }
                b[f.at.1] = 0;
                self.data.put(f.at.0, &b);
                let head = word(&e, 0x25);
                self.count(head, -1);
            }
        }
        Ok(())
    }
    /// How many files a folder says it has.
    fn count(&mut self, key: usize, by: i32) {
        let mut b = self.data.block(key);
        let n = (word(&b, 0x25) as i32 + by).max(0) as u16;
        b[0x25..0x27].copy_from_slice(&n.to_le_bytes());
        self.data.put(key, &b);
    }

    /// Puts a file on, in place of one that has its name.
    pub fn write(&mut self, name: &str, sort: Sort, load: u16, d: &[u8]) -> Result<(), String> {
        if let Some(old) = self.find(name) {
            if old.sort == Sort::Folder {
                return Err(format!("There’s a folder called {}.", old.name));
            }
            if old.locked {
                return Err(format!("{} is locked.", old.name));
            }
            self.delete(&old)?;
        }
        match self.system {
            System::Dos => self.write_dos(name, sort, load, d),
            System::Prodos => self.write_prodos(name, sort, load, d),
        }
    }
    fn write_dos(&mut self, name: &str, sort: Sort, load: u16, d: &[u8]) -> Result<(), String> {
        let name: Vec<u8> = name.trim().bytes().filter(|c| (32..127).contains(c) && *c != b',').map(|c| c.to_ascii_uppercase()).take(30).collect();
        if !name.first().is_some_and(|c| c.is_ascii_alphabetic()) {
            return Err("DOS 3.3’s names have to start with a letter.".into());
        }
        let kind = match sort {
            Sort::Other(k) => k,
            s => DOS_KINDS.iter().find(|k| k.2 == s).map(|k| k.0).ok_or("DOS 3.3 doesn’t have files of that kind.")?,
        };
        let length = d.len().min(65535) as u16;
        let body = match sort {
            Sort::Binary => [&load.to_le_bytes()[..], &length.to_le_bytes(), d].concat(),
            Sort::Basic | Sort::Integer => [&length.to_le_bytes()[..], d].concat(),
            Sort::Text => [d, &[0]].concat(),
            _ => d.to_vec(),
        };
        let sectors: Vec<&[u8]> = body.chunks(SECTOR).collect();
        let lists = sectors.len().div_ceil(122).max(1);
        if sectors.len() + lists > self.free().0 {
            return Err(FULL.into());
        }
        // Somewhere to say it's there.
        let v = self.data.at(17, 0);
        let (mut t, mut s) = (v[1] as usize, v[2] as usize);
        let mut place = None;
        for _ in 0..64 {
            if t == 0 || t >= 40 || place.is_some() {
                break;
            }
            let c = self.data.at(t, s);
            place = (0..7).map(|i| 11 + i * 35).find(|at| matches!(c[*at], 0 | 0xFF)).map(|at| (t, s, at));
            (t, s) = (c[1] as usize, c[2] as usize);
        }
        let place = place.ok_or("There are as many files on that disc as it can have.")?;
        let mut first = None;
        let mut before: Option<(usize, usize)> = None;
        for (n, group) in sectors.chunks(122).enumerate() {
            let list = self.take_sector().ok_or(FULL)?;
            let mut l = [0; SECTOR];
            l[5..7].copy_from_slice(&(n as u16 * 122).to_le_bytes());
            for (i, d) in group.iter().enumerate() {
                let (t, s) = self.take_sector().ok_or(FULL)?;
                let to = self.data.at_mut(t, s);
                to.fill(0);
                to[..d.len()].copy_from_slice(d);
                l[12 + i * 2..][..2].copy_from_slice(&[t as u8, s as u8]);
            }
            self.data.at_mut(list.0, list.1).copy_from_slice(&l);
            if let Some(b) = before {
                self.data.at_mut(b.0, b.1)[1..3].copy_from_slice(&[list.0 as u8, list.1 as u8]);
            }
            before = Some(list);
            first = first.or(before);
        }
        let first = first.ok_or(FULL)?;
        let e = &mut self.data.at_mut(place.0, place.1)[place.2..][..35];
        e[..3].copy_from_slice(&[first.0 as u8, first.1 as u8, kind]);
        e[3..33].fill(0xA0);
        for (to, c) in e[3..33].iter_mut().zip(&name) {
            *to = c | 0x80;
        }
        e[33..35].copy_from_slice(&((sectors.len() + lists) as u16).to_le_bytes());
        Ok(())
    }
    fn write_prodos(&mut self, name: &str, sort: Sort, load: u16, d: &[u8]) -> Result<(), String> {
        let (folder, short) = name.trim().trim_start_matches('/').rsplit_once('/').map_or((None, name.trim()), |(f, n)| (Some(f), n));
        let short = prodos_name(short)?;
        let key = match folder {
            Some(f) if !f.eq_ignore_ascii_case(&self.title()) => {
                let f = self.find(f).filter(|f| f.sort == Sort::Folder).ok_or(format!("There’s no folder called {f}."))?;
                word(&self.data.block(f.at.0)[f.at.1..], 0x11)
            }
            _ => 2,
        };
        let (kind, aux) = match sort {
            Sort::Other(k) => (k, load),
            Sort::Folder => return Err("A folder can’t be added like that.".into()),
            s => (PRODOS_KINDS.iter().find(|k| k.2 == s).unwrap().0, match s {
                Sort::Basic => 0x801,
                Sort::Text => 0,
                Sort::System => 0x2000,
                _ => load,
            }),
        };
        let n = d.len().div_ceil(BLOCK).max(1);
        if n > 32768 {
            return Err("ProDOS’s files can’t be bigger than 16M.".into());
        }
        let lists = if n == 1 { 0 } else if n <= 256 { 1 } else { 1 + n.div_ceil(256) };
        let mut place = None;
        let last = self.slots(key, |b, at, e| {
            if e[0] >> 4 == 0 {
                place = Some((b, at));
            }
            place.is_some()
        });
        let more = place.is_none() as usize;
        if more == 1 && key == 2 {
            return Err("There are as many files on that disc as its first folder can have.".into());
        }
        if n + lists + more > self.free().0 {
            return Err(FULL.into());
        }
        if more == 1 {
            let b = self.take_blocks(1).ok_or(FULL)?[0];
            let mut l = self.data.block(last);
            l[2..4].copy_from_slice(&(b as u16).to_le_bytes());
            self.data.put(last, &l);
            let mut new = vec![0; BLOCK];
            new[0..2].copy_from_slice(&(last as u16).to_le_bytes());
            self.data.put(b, &new);
            place = Some((b, 4));
        }
        let (block, at) = place.unwrap();
        let used = self.take_blocks(n + lists).ok_or(FULL)?;
        let (index, data) = used.split_at(lists);
        for (i, b) in data.iter().enumerate() {
            let mut x = d.get(i * BLOCK..).map(|d| d[..d.len().min(BLOCK)].to_vec()).unwrap_or_default();
            x.resize(BLOCK, 0);
            self.data.put(*b, &x);
        }
        let mut list = |at: usize, l: &[usize]| {
            let mut x = vec![0; BLOCK];
            for (i, b) in l.iter().enumerate() {
                (x[i], x[i + 256]) = (*b as u8, (*b >> 8) as u8);
            }
            self.data.put(at, &x);
        };
        let storage = match lists {
            0 => 1,
            1 => {
                list(index[0], data);
                2
            }
            _ => {
                for (b, l) in index[1..].iter().zip(data.chunks(256)) {
                    list(*b, l);
                }
                list(index[0], &index[1..]);
                3
            }
        };
        let mut e = [0u8; 39];
        e[0] = storage << 4 | short.len() as u8;
        e[1..1 + short.len()].copy_from_slice(short.as_bytes());
        e[0x10] = kind;
        e[0x11..0x13].copy_from_slice(&(used[0] as u16).to_le_bytes());
        e[0x13..0x15].copy_from_slice(&(used.len() as u16).to_le_bytes());
        e[0x15..0x18].copy_from_slice(&(d.len() as u32).to_le_bytes()[..3]);
        e[0x18..0x1C].copy_from_slice(&stamp(self.now));
        e[0x1E] = 0xE3;
        e[0x1F..0x21].copy_from_slice(&aux.to_le_bytes());
        e[0x21..0x25].copy_from_slice(&stamp(self.now));
        e[0x25..0x27].copy_from_slice(&(key as u16).to_le_bytes());
        let mut b = self.data.block(block);
        b[at..at + 39].copy_from_slice(&e);
        self.data.put(block, &b);
        self.count(key, 1);
        Ok(())
    }
}

/// The kind of file somebody means, by either system's name for it.
pub fn sort_named(n: &str, on: System) -> Option<Sort> {
    let u = n.trim().to_uppercase();
    let (a, b): (&[_], &[_]) = if on == System::Dos { (&DOS_KINDS, &PRODOS_KINDS) } else { (&PRODOS_KINDS, &DOS_KINDS) };
    let known = |l: &[(u8, &str, Sort)]| l.iter().find(|k| k.1 == u).map(|k| k.2);
    known(a).or_else(|| known(b).filter(|s| !matches!(s, Sort::Other(_)))).or_else(|| u8::from_str_radix(u.strip_prefix('$')?, 16).ok().map(Sort::Other)).or(match u.as_str() {
        "TEXT" => Some(Sort::Text),
        "BASIC" | "APPLESOFT" => Some(Sort::Basic),
        "BINARY" => Some(Sort::Binary),
        "SYSTEM" => Some(Sort::System),
        _ => None,
    })
}
/// A ProDOS type's number as a sort, as archives have it.
pub fn sort_numbered(n: u8) -> Sort {
    PRODOS_KINDS.iter().find(|k| k.0 == n).map_or(Sort::Other(n), |k| k.2)
}

/// Fifteen letters, figures and full stops.
fn prodos_name(n: &str) -> Result<String, String> {
    let n: String = n.trim().chars().map(|c| if c.is_ascii_alphanumeric() { c.to_ascii_uppercase() } else { '.' }).take(15).collect();
    if n.starts_with(|c: char| c.is_ascii_uppercase()) { Ok(n) } else { Err("ProDOS’s names have to start with a letter.".into()) }
}
/// As ProDOS keeps a date and time.
fn stamp(now: u64) -> [u8; 4] {
    if now == 0 {
        return [0; 4];
    }
    let d = crate::cards::date(now);
    let day = (d[0] % 100) << 9 | d[1] << 5 | d[2];
    [day as u8, (day >> 8) as u8, d[4] as u8, d[3] as u8]
}

/// What a disc with no system on it does if somebody starts it: says so, and goes to BASIC.
fn boot(says: &str) -> Vec<u8> {
    let t = format!("* = $0800\n .byte 1\n sta $C088,x\n ldx #0\nnext lda words,x\n beq done\n jsr $FDED\n inx\n bne next\ndone jmp $E000\nwords .apple $8D,\"{says}\",$8D\n .byte 0");
    struct Nobody;
    impl crate::expr::Scope for Nobody {
        fn name(&self, _: &str) -> Option<i64> {
            None
        }
        fn read(&self, _: u32, _: u32) -> u32 {
            0
        }
    }
    let p = crate::asm::assemble(&t, 0x800, crate::cpu::Chip::Nmos, &Nobody).expect("our own boot sector");
    let mut o: Vec<u8> = p.lines.iter().flat_map(|l| l.bytes.clone()).collect();
    o.resize(BLOCK, 0);
    o
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::disc::Format;

    fn exercise(mut v: Volume) -> Volume {
        let free = v.free();
        let big: Vec<u8> = (0..60_000u32).map(|i| (i * 7 >> 3) as u8).collect();
        v.write("HELLO", Sort::Basic, 0x801, &big[..700]).unwrap();
        v.write("PICTURE", Sort::Binary, 0x2000, &big[..8192]).unwrap();
        v.write("LETTER", Sort::Text, 0, b"DEAR SIR\rGOODBYE\r").unwrap();
        v.write("LARGE", Sort::Binary, 0x800, &big[..40_000]).unwrap();
        let f = v.files();
        assert_eq!(f.iter().map(|f| f.name.as_str()).collect::<Vec<_>>(), ["HELLO", "PICTURE", "LETTER", "LARGE"]);
        assert_eq!((f[0].sort, f[0].size, f[1].load, f[3].size), (Sort::Basic, 700, Some(0x2000), 40_000));
        assert!(v.read(&f[0]) == big[..700] && v.read(&f[1]) == big[..8192] && v.read(&f[2]) == b"DEAR SIR\rGOODBYE\r" && v.read(&f[3]) == big[..40_000]);
        // One in place of another, and then all gone.
        v.write("picture", Sort::Binary, 0x4000, &big[5..20]).unwrap();
        assert_eq!((v.files().len(), v.find("Picture").unwrap().load), (4, Some(0x4000)));
        assert!(v.write("9", Sort::Text, 0, b"").is_err());
        for f in v.files() {
            v.delete(&f).unwrap();
        }
        assert!(v.files().is_empty());
        assert_eq!(v.free(), free);
        for i in 0..40 {
            v.write(&format!("FILE{i}"), Sort::Binary, i, &big[i as usize..i as usize + 300]).unwrap();
        }
        assert!(v.files().iter().enumerate().all(|(i, f)| v.read(f) == big[i..i + 300]));
        let e = loop {
            if let Err(e) = v.write(&format!("MORE{}", v.files().len()), Sort::Binary, 0, &big) {
                break e;
            }
        };
        assert!(e == FULL || e.contains("as many"), "{e}");
        v
    }
    #[test]
    fn dos_and_prodos_discs() {
        let v = exercise(Volume::new_dos(254));
        for f in [Format::Dsk, Format::Nib, Format::Woz2] {
            let mut d = Disc::with(&Volume::new_dos(77).flat(), false, 77, f);
            v.put_floppy(&mut d);
            let back = Volume::floppy(&Disc::open(&d.save(), false).unwrap()).unwrap();
            assert_eq!((back.system, back.files().len()), (System::Dos, v.files().len()));
        }
        let v = exercise(Volume::new_prodos("My disc", 280, false, 1_798_675_200).unwrap());
        assert_eq!((v.title().as_str(), v.system, v.free().1), ("MY.DISC", System::Prodos, 280));
        let mut d = Disc::with(&vec![0; SIZE], true, 254, Format::Po);
        v.put_floppy(&mut d);
        assert_eq!(Volume::floppy(&Disc::open(&d.save(), true).unwrap()).unwrap().files().len(), v.files().len());
        exercise(Volume::new_prodos("HD", 20000, true, 0).unwrap());
    }
    #[test]
    fn big_files() {
        let mut v = Volume::new_prodos("HD", 65535, true, 0).unwrap();
        assert_eq!(v.free(), (65535 - 6 - 16, 65535));
        let d: Vec<u8> = (0..700_000u32).map(|i| (i >> 5) as u8).collect();
        v.write("TREE", Sort::Other(0xE0), 5, &d).unwrap();
        let f = v.find("/HD/TREE").unwrap();
        assert_eq!((f.kind.as_str(), f.blocks), ("$E0", 1368 + 7));
        assert!(v.read(&f) == d);
        let back = Volume::hard(&Blocks::open(&v.take_hard().unwrap().save()).unwrap()).unwrap();
        assert!(back.read(&back.find("tree").unwrap()) == d);
    }
}
