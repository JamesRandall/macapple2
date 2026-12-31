//! Floppy discs, as the bits that go past the head. A file that's only sectors is made into a track's bits when it's
//! opened, and back again when it's saved.

use std::sync::{Arc, OnceLock};

pub const SECTOR: usize = 256;
pub const TRACK: usize = 16 * SECTOR;
/// A disc's worth of sectors.
pub const SIZE: usize = 35 * TRACK;
/// The bits in a track of ours: a fifth of a second of them.
const LENGTH: usize = 50_000;
const NIB: usize = 6656;

/// The sector DOS calls each one, going round the disc, and where ProDOS has it.
const DOS: [usize; 16] = [0, 7, 14, 6, 13, 5, 12, 4, 11, 3, 10, 2, 9, 1, 8, 15];
const PRODOS: [usize; 16] = [0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15];

/// The disc bytes that can stand for six bits: the top bit's on, two ones are together somewhere below it, there's no
/// more than one pair of noughts, and $AA and $D5 are kept for marks.
fn codes() -> &'static ([u8; 64], [u8; 256]) {
    static T: OnceLock<([u8; 64], [u8; 256])> = OnceLock::new();
    T.get_or_init(|| {
        let (mut to, mut from) = ([0; 64], [0xFF; 256]);
        let mut n = 0;
        for c in 0x80..=0xFFu8 {
            let pairs = !c & !c >> 1 & 0x7F;
            if c & c >> 1 & 0x3F == 0 || pairs.count_ones() > 1 || matches!(c, 0xAA | 0xD5) {
                continue;
            }
            to[n] = c;
            from[c as usize] = n as u8;
            n += 1;
        }
        assert_eq!(n, 64);
        (to, from)
    })
}

/// A track's bits, first ones highest.
#[derive(Clone, Default)]
pub struct Track {
    pub bits: Vec<u8>,
    pub count: usize,
}
impl Track {
    fn blank() -> Track {
        Track { bits: vec![0; LENGTH.div_ceil(8)], count: LENGTH }
    }
    #[inline(always)]
    pub fn bit(&self, at: usize) -> u8 {
        self.bits[at >> 3] >> (7 - (at & 7)) & 1
    }
    #[inline(always)]
    pub fn set(&mut self, at: usize, v: u8) {
        let m = 0x80 >> (at & 7);
        self.bits[at >> 3] = self.bits[at >> 3] & !m | if v != 0 { m } else { 0 };
    }
    fn push(&mut self, v: u8, bits: usize) {
        for i in 0..bits {
            if self.count & 7 == 0 {
                self.bits.push(0);
            }
            let b = if i < 8 { v >> (7 - i) & 1 } else { 0 };
            self.count += 1;
            self.set(self.count - 1, b);
        }
    }
    /// The bytes as the controller would find them, for so many times round.
    fn nibbles(&self, turns: usize) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.count * turns / 8);
        if self.count == 0 {
            return out;
        }
        let (mut v, mut at) = (0u8, 0);
        for _ in 0..self.count * turns {
            v = v << 1 | self.bit(at);
            at += 1;
            if at == self.count {
                at = 0;
            }
            if v & 0x80 != 0 {
                out.push(v);
                v = 0;
            }
        }
        out
    }

    /// Sixteen sectors, in the order they go round.
    fn encode(sectors: &[&[u8]; 16], volume: u8, track: u8) -> Track {
        let mut t = Track { bits: Vec::with_capacity(LENGTH / 8 + 64), count: 0 };
        let to = &codes().0;
        let gap = |t: &mut Track, n: usize| (0..n).for_each(|_| t.push(0xFF, 10));
        gap(&mut t, 16);
        for (s, d) in sectors.iter().enumerate() {
            [0xD5, 0xAA, 0x96].iter().for_each(|b| t.push(*b, 8));
            for v in [volume, track, s as u8, volume ^ track ^ s as u8] {
                t.push(v >> 1 | 0xAA, 8);
                t.push(v | 0xAA, 8);
            }
            [0xDE, 0xAA, 0xEB].iter().for_each(|b| t.push(*b, 8));
            gap(&mut t, 6);
            [0xD5, 0xAA, 0xAD].iter().for_each(|b| t.push(*b, 8));
            // Each byte's two bottom bits go first, three bytes' together, and then the rest of each.
            let low = |i: usize| d.get(i).map_or(0, |b| (b & 1) << 1 | b >> 1 & 1);
            let mut was = 0;
            for v in (0..86).map(|i| low(i) | low(i + 86) << 2 | low(i + 172) << 4).chain(d.iter().map(|b| b >> 2)) {
                t.push(to[(v ^ was) as usize], 8);
                was = v;
            }
            t.push(to[was as usize], 8);
            [0xDE, 0xAA, 0xEB].iter().for_each(|b| t.push(*b, 8));
            gap(&mut t, 16);
        }
        t
    }
    /// Finds sectors, by the number each says it has. Its volume and track, too.
    pub fn decode(&self) -> (Vec<Option<[u8; SECTOR]>>, u8, u8) {
        let mut out = vec![None; 16];
        let (mut volume, mut track) = (254, 0xFF);
        let n = self.nibbles(2);
        let from = &codes().1;
        let mut at = 0;
        let mut next: Option<usize> = None;
        while at + 11 < n.len() {
            if n[at] != 0xD5 || n[at + 1] != 0xAA {
                at += 1;
                continue;
            }
            match n[at + 2] {
                0x96 => {
                    let v: Vec<u8> = n[at + 3..at + 11].chunks(2).map(|p| (p[0] << 1 | 1) & p[1]).collect();
                    next = (v[0] ^ v[1] ^ v[2] == v[3] && v[2] < 16).then_some(v[2] as usize);
                    if next.is_some() {
                        (volume, track) = (v[0], v[1]);
                    }
                    at += 11;
                }
                0xAD if at + 3 + 343 <= n.len() => {
                    let s = next.take();
                    let mut was = 0;
                    let mut bad = false;
                    let v: Vec<u8> = n[at + 3..at + 3 + 343].iter().map(|c| {
                        let x = from[*c as usize];
                        bad |= x == 0xFF;
                        was ^= x & 0x3F;
                        was
                    }).collect();
                    // (The last's a check: it brings it all to nought.)
                    if let (Some(s), false, 0) = (s, bad, v[342]) {
                        if out[s].is_none() {
                            out[s] = Some(std::array::from_fn(|i| {
                                let two = v[i % 86] >> (i / 86 * 2) & 3;
                                v[86 + i] << 2 | (two & 1) << 1 | two >> 1
                            }));
                        }
                    }
                    at += 3;
                }
                _ => at += 1,
            }
        }
        (out, volume, track)
    }

    /// From a NIB, which says what the bytes were but not that some had longer than others.
    fn from_nibbles(d: &[u8]) -> Track {
        let mut t = Track::default();
        let mut i = 0;
        while i < d.len() {
            let run = d[i..].iter().take_while(|b| **b == 0xFF).count();
            if run == 0 {
                t.push(d[i], if d[i] & 0x80 == 0 { 0 } else { 8 });
                i += 1;
                continue;
            }
            // (A run's what the controller finds its place by: but one $FF by itself is only a byte.)
            for _ in 0..run {
                t.push(0xFF, if run >= 4 { 10 } else { 8 });
            }
            i += run;
        }
        if t.count == 0 { Track::blank() } else { t }
    }
    fn to_nibbles(&self) -> Vec<u8> {
        // (From just after a mark, so that nothing's cut in half.)
        let n = self.nibbles(3);
        let start = n.windows(3).position(|w| w == [0xD5, 0xAA, 0x96]).unwrap_or(0);
        let once = self.nibbles(1).len().max(1);
        let mut o: Vec<u8> = n[start..].iter().copied().take(once.min(NIB)).collect();
        o.resize(NIB, 0xFF);
        o
    }
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Format {
    /// Sectors in DOS 3.3's order.
    Dsk,
    /// In ProDOS's.
    Po,
    Nib,
    Woz1,
    Woz2,
}

/// A 2MG's header.
pub struct Image {
    /// 0 is DOS's order, 1 ProDOS's, 2 a NIB.
    pub format: u32,
    pub from: usize,
    pub length: usize,
    pub protected: bool,
}
impl Image {
    pub fn read(d: &[u8]) -> Result<Option<Image>, String> {
        if !d.starts_with(b"2IMG") || d.len() < 64 {
            return Ok(None);
        }
        let n = |at: usize| u32::from_le_bytes(d[at..at + 4].try_into().unwrap());
        let (from, mut length) = (n(0x18) as usize, n(0x1C) as usize);
        if length == 0 {
            length = n(0x14) as usize * 512;
        }
        if from < 52 || from.checked_add(length).is_none_or(|e| e > d.len()) {
            return Err("That 2MG’s damaged: it says there’s more in it than there is.".into());
        }
        Ok(Some(Image { format: n(0xC), from, length, protected: n(0x10) & 0x8000_0000 != 0 }))
    }
    /// One for a new disc.
    pub fn header(format: u32, length: usize) -> Vec<u8> {
        let mut h = b"2IMGMAA2".to_vec();
        h.extend([64, 0, 1, 0]);
        for v in [format, 0, if format == 1 { length as u32 / 512 } else { 0 }, 64, length as u32] {
            h.extend(v.to_le_bytes());
        }
        h.resize(64, 0);
        h
    }
}

#[derive(Clone)]
pub struct Disc {
    pub format: Format,
    tracks: Vec<Arc<Track>>,
    /// The track under the head at each quarter: 255 for none.
    map: [u8; 160],
    pub protected: bool,
    /// Goes up whenever it's written to.
    pub writes: u64,
    /// How long a bit takes, in eighths of a millionth of a second.
    pub timing: u8,
    /// How many tracks there were in the file.
    pub count: usize,
    /// What came before and after the sectors in its file (a 2MG's header).
    head: Vec<u8>,
    tail: Vec<u8>,
    /// A WOZ's other parts.
    chunks: Vec<([u8; 4], Vec<u8>)>,
}

impl Disc {
    pub fn is(d: &[u8]) -> bool {
        d.starts_with(b"WOZ1") || d.starts_with(b"WOZ2")
    }
    /// `po` if its name says it's in ProDOS's order.
    pub fn open(d: &[u8], po: bool) -> Result<Disc, String> {
        if Disc::is(d) {
            return Disc::woz(d);
        }
        let (mut body, mut head, mut tail, mut protected) = (d, vec![], vec![], false);
        let mut format = if po { Format::Po } else { Format::Dsk };
        if let Some(i) = Image::read(d)? {
            body = &d[i.from..i.from + i.length];
            (head, tail, protected) = (d[..i.from].to_vec(), d[i.from + i.length..].to_vec(), i.protected);
            format = match i.format {
                0 => Format::Dsk,
                1 => Format::Po,
                2 => Format::Nib,
                _ => return Err("That 2MG has something in it MacApple2 doesn’t know.".into()),
            };
        } else if body.len() % NIB == 0 && (35..=40).contains(&(body.len() / NIB)) {
            format = Format::Nib;
        }
        let each = if format == Format::Nib { NIB } else { TRACK };
        let count = body.len() / each;
        if body.len() % each != 0 || !(35..=40).contains(&count) {
            return Err("It isn’t the size of an Apple II’s floppy disc.".into());
        }
        let mut out = Disc { format, tracks: vec![], map: [255; 160], protected, writes: 0, timing: 32, count, head, tail, chunks: vec![] };
        for (i, t) in body.chunks(each).enumerate() {
            let t = if format == Format::Nib { Track::from_nibbles(t) } else { encode(t, format, 254, i as u8) };
            out.tracks.push(Arc::new(t));
            for q in [i * 4, i * 4 + 1].into_iter().chain((i > 0).then(|| i * 4 - 1)) {
                out.map[q] = i as u8;
            }
        }
        Ok(out)
    }

    fn woz(d: &[u8]) -> Result<Disc, String> {
        let bad = || String::from("That WOZ file’s damaged.");
        let two = d[3] == b'2';
        let word = |d: &[u8], at: usize| d.get(at..at + 2).map(|b| u16::from_le_bytes([b[0], b[1]]) as usize).ok_or_else(bad);
        let long = |d: &[u8], at: usize| d.get(at..at + 4).map(|b| u32::from_le_bytes(b.try_into().unwrap()) as usize).ok_or_else(bad);
        let sum = long(d, 8)? as u32;
        if sum != 0 && sum != crate::roms::crc(&d[12..]) {
            return Err(bad());
        }
        let mut out = Disc { format: if two { Format::Woz2 } else { Format::Woz1 }, tracks: vec![], map: [255; 160], protected: false, writes: 0, timing: 32, count: 35, head: vec![], tail: vec![], chunks: vec![] };
        let (mut at, mut seen, mut trks) = (12, false, None);
        while at + 8 <= d.len() {
            let n = long(d, at + 4)?;
            let body = d.get(at + 8..).and_then(|b| b.get(..n)).ok_or_else(bad)?;
            let id: [u8; 4] = d[at..at + 4].try_into().unwrap();
            match &id {
                b"TMAP" => out.map.copy_from_slice(body.get(..160).ok_or_else(bad)?),
                b"TRKS" => trks = Some(body),
                b"INFO" => {
                    if body.len() < 60 {
                        return Err(bad());
                    }
                    if body[1] != 1 {
                        return Err("That’s a 3½ inch disc, which MacApple2 doesn’t have a drive for.".into());
                    }
                    out.protected = body[2] != 0;
                    if two && (8..=64).contains(&body[39]) {
                        out.timing = body[39];
                    }
                    seen = true;
                    out.chunks.push((id, body.to_vec()));
                }
                [0, 0, 0, 0] => break,
                _ => out.chunks.push((id, body.to_vec())),
            }
            at += 8 + n;
        }
        let trks = trks.filter(|_| seen).ok_or_else(bad)?;
        let last = out.map.iter().filter(|t| **t != 255).max().map_or(0, |t| *t as usize + 1);
        for i in 0..last.min(160) {
            let (bits, count) = if two {
                let e = trks.get(i * 8..i * 8 + 8).ok_or_else(bad)?;
                let (from, count) = (word(e, 0)? * 512, long(e, 4)?);
                if count > 1 << 20 {
                    return Err(bad());
                }
                (d.get(from..from + count.div_ceil(8)).ok_or_else(bad)?, count)
            } else {
                let t = trks.get(i * NIB..(i + 1) * NIB).ok_or_else(bad)?;
                let count = word(t, 6648)?;
                (t.get(..count.div_ceil(8)).ok_or_else(bad)?, count)
            };
            out.tracks.push(Arc::new(if count < 8 { Track::blank() } else { Track { bits: bits.to_vec(), count } }));
        }
        Ok(out)
    }

    /// The file it'd be.
    pub fn save(&self) -> Vec<u8> {
        match self.format {
            Format::Woz1 | Format::Woz2 => return self.save_woz(),
            _ => {}
        }
        let mut o = self.head.clone();
        if self.format == Format::Nib {
            for i in 0..self.count {
                o.extend(self.tracks[i].to_nibbles());
            }
        } else {
            o.extend(self.sectors(self.format == Format::Po).0);
        }
        o.extend(&self.tail);
        o
    }
    fn save_woz(&self) -> Vec<u8> {
        let two = self.format == Format::Woz2;
        let mut o = vec![];
        let mut chunk = |id: &[u8], d: &[u8]| {
            o.extend(id);
            o.extend((d.len() as u32).to_le_bytes());
            o.extend(d);
        };
        let blocks: Vec<usize> = self.tracks.iter().map(|t| t.count.div_ceil(8).div_ceil(512)).collect();
        for (id, d) in self.chunks.iter().filter(|c| &c.0 == b"INFO") {
            let mut d = d.clone();
            d[2] = self.protected as u8;
            if two {
                d[44..46].copy_from_slice(&(blocks.iter().copied().max().unwrap_or(0) as u16).to_le_bytes());
            }
            chunk(id, &d);
        }
        chunk(b"TMAP", &self.map);
        let mut t = vec![];
        if two {
            // (Where each starts, in blocks of the whole file, and then the bits from the fourth.)
            let mut at = 3;
            for i in 0..160 {
                match self.tracks.get(i) {
                    Some(x) => {
                        t.extend((at as u16).to_le_bytes());
                        t.extend((blocks[i] as u16).to_le_bytes());
                        t.extend((x.count as u32).to_le_bytes());
                        at += blocks[i];
                    }
                    None => t.extend([0; 8]),
                }
            }
            for (x, n) in self.tracks.iter().zip(&blocks) {
                let from = t.len();
                t.extend(&x.bits);
                t.resize(from + n * 512, 0);
            }
        } else {
            for x in &self.tracks {
                let from = t.len();
                t.extend(&x.bits);
                t.resize(from + 6646, 0);
                for v in [x.count.div_ceil(8) as u16, x.count as u16, 0xFFFF] {
                    t.extend(v.to_le_bytes());
                }
                t.resize(from + NIB, 0);
            }
        }
        chunk(b"TRKS", &t);
        for (id, d) in self.chunks.iter().filter(|c| &c.0 != b"INFO") {
            // (What was written where is no longer so.)
            if id != b"WRIT" && id != b"FLUX" {
                chunk(id, d);
            }
        }
        [&b"WOZ"[..], if two { b"2" } else { b"1" }, b"\xFF\n\r\n", &crate::roms::crc(&o).to_le_bytes(), &o].concat()
    }

    /// One that's had nothing done to it at all.
    pub fn unformatted(format: Format) -> Disc {
        let mut d = Disc { format, tracks: vec![], map: [255; 160], protected: false, writes: 0, timing: 32, count: 35, head: vec![], tail: vec![], chunks: vec![] };
        for i in 0..35 {
            d.tracks.push(Arc::new(Track::blank()));
            for q in [i * 4, i * 4 + 1].into_iter().chain((i > 0).then(|| i * 4 - 1)) {
                d.map[q] = i as u8;
            }
        }
        if matches!(format, Format::Woz1 | Format::Woz2) {
            let mut info = vec![0; 60];
            info[0] = if format == Format::Woz2 { 2 } else { 1 };
            info[1] = 1;
            info[4] = 1;
            info[5..37].fill(b' ');
            info[5..14].copy_from_slice(b"MacApple2");
            if format == Format::Woz2 {
                (info[37], info[39]) = (1, 32);
            }
            d.chunks.push((*b"INFO", info));
        }
        d
    }
    /// One with these sectors, in a file of any format.
    pub fn with(sectors: &[u8], po: bool, volume: u8, format: Format) -> Disc {
        let mut d = Disc::unformatted(format);
        for (i, t) in sectors.chunks(TRACK).enumerate().take(d.count) {
            d.tracks[i] = Arc::new(encode(t, if po { Format::Po } else { Format::Dsk }, volume, i as u8));
        }
        d
    }
    pub fn image_header(&mut self, format: u32) {
        self.head = Image::header(format, self.count * TRACK);
    }
    pub fn is_image(&self) -> bool {
        !self.head.is_empty()
    }

    /// All its sectors, in DOS's order or ProDOS's; how many couldn't be read; and its volume number.
    pub fn sectors(&self, po: bool) -> (Vec<u8>, usize, u8) {
        let order = if po { &PRODOS } else { &DOS };
        let mut o = vec![0; self.count.max(35) * TRACK];
        let (mut missing, mut volume) = (0, 254);
        for i in 0..self.count.max(35) {
            let found = self.track(i * 4).map(|t| t.decode());
            let Some((s, v, _)) = found else {
                missing += 16;
                continue;
            };
            if i == 17 || i == 0 {
                volume = v;
            }
            for (p, d) in s.iter().enumerate() {
                match d {
                    Some(d) => o[i * TRACK + order[p] * SECTOR..][..SECTOR].copy_from_slice(d),
                    None => missing += 1,
                }
            }
        }
        (o, missing, volume)
    }
    /// Puts changed sectors back: only the tracks that are different are written again.
    pub fn set_sectors(&mut self, d: &[u8], po: bool) {
        let (was, _, volume) = self.sectors(po);
        for (i, (new, old)) in d.chunks(TRACK).zip(was.chunks(TRACK)).enumerate() {
            if new != old {
                let t = Arc::new(encode(new, if po { Format::Po } else { Format::Dsk }, volume, i as u8));
                self.replace(i * 4, t);
            }
        }
        self.writes += 1;
    }
    fn replace(&mut self, quarter: usize, t: Arc<Track>) {
        match self.map[quarter] {
            255 => {
                self.tracks.push(t);
                let n = (self.tracks.len() - 1) as u8;
                for q in quarter.saturating_sub(1)..=(quarter + 1).min(159) {
                    self.map[q] = n;
                }
            }
            n => self.tracks[n as usize] = t,
        }
    }

    #[inline(always)]
    pub fn track(&self, quarter: usize) -> Option<&Track> {
        self.tracks.get(*self.map.get(quarter)? as usize).map(|t| &**t)
    }
    /// To write to: where there was nothing there's now a track.
    pub fn track_mut(&mut self, quarter: usize) -> &mut Track {
        if self.track(quarter).is_none() {
            self.replace(quarter, Arc::new(Track::blank()));
        }
        Arc::make_mut(&mut self.tracks[self.map[quarter] as usize])
    }
    pub fn used(&self) -> usize {
        (0..40).filter(|i| self.map[i * 4] != 255).count()
    }
}

fn encode(t: &[u8], format: Format, volume: u8, track: u8) -> Track {
    let order = if format == Format::Po { &PRODOS } else { &DOS };
    let s: [&[u8]; 16] = std::array::from_fn(|p| &t[order[p] * SECTOR..][..SECTOR]);
    Track::encode(&s, volume, track)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn noise() -> Vec<u8> {
        let mut n = 12345u32;
        (0..SIZE).map(|_| { n = n.wrapping_mul(1_103_515_245).wrapping_add(12345); (n >> 16) as u8 }).collect()
    }
    #[test]
    fn every_format_goes_there_and_back() {
        let d = noise();
        assert_eq!((codes().0[0], codes().0[1], codes().0[63]), (0x96, 0x97, 0xFF));
        for po in [false, true] {
            let one = Disc::open(&d, po).unwrap();
            assert_eq!(one.save(), d);
            assert_eq!(one.tracks[0].count, 50144);
            for f in [Format::Nib, Format::Woz1, Format::Woz2] {
                let saved = Disc::with(&d, po, 7, f).save();
                let back = Disc::open(&saved, false).unwrap();
                assert_eq!(back.format, f);
                let (s, missing, volume) = back.sectors(po);
                assert!(s == d && missing == 0 && volume == 7, "{f:?} {missing} {volume}");
                assert_eq!(back.save(), saved);
            }
            let mut two = one.clone();
            two.image_header(po as u32);
            let saved = two.save();
            assert_eq!(saved.len(), SIZE + 64);
            assert_eq!(Disc::open(&saved, !po).unwrap().save(), saved);
        }
        assert!(Disc::open(&d[1..], false).is_err() && Disc::open(b"WOZ2\xFF\n\r\n\0\0\0\0", false).is_err());
    }
    #[test]
    fn changes_only_what_is_different() {
        let mut d = noise();
        let mut one = Disc::open(&d, false).unwrap();
        let before = one.clone();
        d[5 * TRACK + 100] ^= 0xFF;
        one.set_sectors(&d, false);
        assert!(one.save() == d);
        let same = one.tracks.iter().zip(&before.tracks).filter(|(a, b)| Arc::ptr_eq(a, b)).count();
        assert_eq!(same, 34);
    }
}
