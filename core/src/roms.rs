//! The machine's ROMs: the free ones MacApple2 comes with, or someone's own, told apart by what's in them.
//!
//! What's in each of the ones it comes with is written down in resources/roms/README.md.

use crate::zip;
use flate2::Crc;
use std::path::{Path, PathBuf};
use std::sync::Arc;

/// Which machine it is.
#[derive(Clone, Copy, PartialEq, Debug, Default)]
#[repr(u8)]
pub enum Model {
    /// The first, with Integer BASIC: only with someone's own ROM.
    Original,
    Plus,
    E,
    #[default]
    Enhanced,
}
pub const MODELS: [(&str, &str, Model); 4] = [("ii", "Apple II", Model::Original), ("ii+", "Apple II+", Model::Plus), ("iie", "Apple IIe", Model::E), ("enhanced", "Enhanced Apple IIe", Model::Enhanced)];
impl Model {
    /// A IIe of either sort.
    pub fn is_e(self) -> bool {
        matches!(self, Model::E | Model::Enhanced)
    }
    pub fn key(self) -> &'static str {
        MODELS[self as usize].0
    }
    pub fn title(self) -> &'static str {
        MODELS[self as usize].1
    }
    pub fn named(n: &str) -> Option<Model> {
        let l = n.trim().to_lowercase().replace([' ', '-', '_'], "").replace("][", "ii").replace("//", "ii").replace("apple", "");
        Some(match l.as_str() {
            "ii" | "2" | "original" => Model::Original,
            "ii+" | "iiplus" | "2+" | "2plus" | "plus" => Model::Plus,
            "iie" | "2e" | "e" => Model::E,
            "enhanced" | "enhancediie" | "iieenhanced" | "enhanced2e" | "2ee" | "iiee" => Model::Enhanced,
            _ => return None,
        })
    }
}

static PLUS: &[u8; 0x4000] = include_bytes!("../../resources/roms/apple2.rom");
static E: &[u8; 0x4000] = include_bytes!("../../resources/roms/apple2e.rom");
static DISK: &[u8; 0x100] = include_bytes!("../../resources/roms/disk2.rom");
static HARD: &[u8; 0x100] = include_bytes!("../../resources/roms/harddisc.rom");
static MOUSE: &[u8; 0x100] = include_bytes!("../../resources/roms/mouse.rom");
/// 128 characters of 8 bytes in ASCII's order, bit 0 on the left, with MouseText in the first 32.
static CHARACTERS: &[u8; 0x400] = include_bytes!("../../resources/roms/characters.rom");

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Kind {
    /// $D000 to $FFFF, or $C000 to $FFFF.
    Machine(Model),
    /// One of a IIe's two chips: $C000-$DFFF and $E000-$FFFF.
    LowHalf(Model),
    HighHalf(Model),
    Disk,
    HardDisc,
    Mouse,
    /// A II or II+'s letters, and a IIe's.
    OldCharacters,
    Characters,
    Unknown,
}
impl Kind {
    pub fn name(self) -> &'static str {
        match self {
            Kind::Machine(m) => m.key(),
            Kind::LowHalf(_) | Kind::HighHalf(_) => "half",
            Kind::Disk => "disk",
            Kind::HardDisc => "hard disc",
            Kind::Mouse => "mouse",
            Kind::OldCharacters => "old characters",
            Kind::Characters => "characters",
            Kind::Unknown => "unknown",
        }
    }
}

#[derive(Clone, Debug)]
pub struct Info {
    pub kind: Kind,
    pub name: String,
    pub crc: u32,
    /// It's one that's on the list.
    pub known: bool,
}

pub fn crc(d: &[u8]) -> u32 {
    let mut c = Crc::new();
    c.update(d);
    c.sum()
}

/// Checksums that are written down in public, for the names. Only the whole of a chip's is here.
const KNOWN: [(u32, Kind, &str); 8] = [
    (0xE248_835E, Kind::LowHalf(Model::E), "Apple IIe, $C000 to $DFFF"),
    (0xFC3D_59D8, Kind::HighHalf(Model::E), "Apple IIe, $E000 to $FFFF"),
    (0x443A_A7C4, Kind::LowHalf(Model::Enhanced), "Enhanced Apple IIe, $C000 to $DFFF"),
    (0x95E1_0034, Kind::HighHalf(Model::Enhanced), "Enhanced Apple IIe, $E000 to $FFFF"),
    (0xCE71_44F6, Kind::Disk, "Apple Disk II, 16 sectors"),
    (0x64F4_15C6, Kind::OldCharacters, "Apple II and II+ characters"),
    (0x2651_014D, Kind::Characters, "Enhanced Apple IIe characters"),
    (0xB081_DF66, Kind::Characters, "Apple IIe characters"),
];

/// What a file is: from the list, or failing that from the bytes that programs look at to tell.
pub fn identify(d: &[u8]) -> Info {
    let c = crc(d);
    if let Some(k) = KNOWN.iter().find(|k| k.0 == c) {
        return Info { kind: k.1, name: k.2.into(), crc: c, known: true };
    }
    // (With the end of it at $FFFF.)
    let at = |a: usize| d.get((a + d.len()).wrapping_sub(0x10000)).copied().unwrap_or(0);
    let model = || match (at(0xFBB3), at(0xFBC0)) {
        (0x38, _) => Some(Model::Original),
        (0xEA, _) => Some(Model::Plus),
        (0x06, 0xEA) => Some(Model::E),
        (0x06, 0xE0) => Some(Model::Enhanced),
        _ => None,
    };
    let sane = |d: &[u8]| d.len() >= 4 && d[d.len() - 3] >= 0xC1;
    let own = |m: Model| format!("An {} ROM", m.title());
    let (kind, name) = match d.len() {
        0x3000 | 0x4000 if sane(d) && model().is_some() && (d.len() == 0x4000 || !model().unwrap().is_e()) => (Kind::Machine(model().unwrap()), own(model().unwrap())),
        0x2000 if sane(d) && model().is_some_and(|m| m.is_e()) => (Kind::HighHalf(model().unwrap()), format!("{}, $E000 to $FFFF", own(model().unwrap()))),
        0x100 if d[1] == 0x20 && d[3] == 0 && d[5] == 3 && d[0xFF] == 0 => (Kind::Disk, "A Disk II card’s ROM".into()),
        0x100 if d[1] == 0x20 && d[3] == 0 && d[5] == 3 => (Kind::HardDisc, "A hard disc card’s ROM".into()),
        0x100 if d[5] == 0x38 && d[7] == 0x18 => (Kind::Mouse, "A mouse card’s ROM".into()),
        0x400 => (Kind::Characters, "Characters as MacApple2 keeps them".into()),
        0x800 => (Kind::OldCharacters, "An Apple II’s characters".into()),
        0x1000 | 0x2000 if glyphs_in(d).is_some() => (Kind::Characters, "An Apple IIe’s characters".into()),
        _ => (Kind::Unknown, "Not one MacApple2 knows".into()),
    };
    Info { kind, name, crc: c, known: false }
}

type Rom = Arc<Vec<u8>>;

/// The set to hand: a machine uses the ones for its model.
#[derive(Clone, PartialEq)]
pub struct Roms {
    /// 16K for each model: empty if there isn't one.
    pub machine: [Rom; 4],
    pub disk: Rom,
    pub hard: Rom,
    pub mouse: Rom,
    /// A II+'s and a IIe's.
    pub characters: [Rom; 2],
}
impl Default for Roms {
    fn default() -> Roms {
        let a = |d: &[u8]| Arc::new(d.to_vec());
        // (The two IIes differ only in the byte that says which it is.)
        let mut plain = E.to_vec();
        plain[0x3BC0] = 0xEA;
        Roms { machine: [Arc::default(), a(PLUS), Arc::new(plain), a(E)], disk: a(DISK), hard: a(HARD), mouse: a(MOUSE), characters: [a(CHARACTERS), a(CHARACTERS)] }
    }
}
impl Roms {
    /// Puts one of someone's own in. Which model a machine's ROM is for can be said, if it's not one that says itself.
    pub fn fit(&mut self, d: &[u8], model: Option<Model>) -> Result<Info, String> {
        let mut i = identify(d);
        let own = Arc::new(d.to_vec());
        if let (Kind::Unknown, 0x3000 | 0x4000, Some(m)) = (i.kind, d.len(), model) {
            (i.kind, i.name) = (Kind::Machine(m), "A ROM of its own".into());
        }
        match i.kind {
            Kind::Machine(m) => self.machine[m as usize] = Arc::new([&vec![0; 0x4000 - d.len()], d].concat()),
            Kind::LowHalf(m) => self.half(m, 0, d),
            Kind::HighHalf(m) => self.half(m, 0x2000, d),
            Kind::Disk => self.disk = own,
            Kind::HardDisc => self.hard = own,
            Kind::Mouse => self.mouse = own,
            Kind::OldCharacters => self.characters[0] = own,
            Kind::Characters if d.len() == 0x400 => self.characters = [own.clone(), own],
            Kind::Characters => self.characters[1] = own,
            Kind::Unknown => return Err("That isn’t an Apple II ROM that MacApple2 knows.".into()),
        }
        Ok(i)
    }
    /// (Half of someone's own with half of ours wouldn't work: but the other half comes next.)
    fn half(&mut self, m: Model, at: usize, d: &[u8]) {
        let r = Arc::make_mut(&mut self.machine[m as usize]);
        r.resize(0x4000, 0);
        r[at..at + 0x2000].copy_from_slice(d);
    }

    pub fn glyphs(&self, m: Model) -> Vec<[u8; 8]> {
        let d = &self.characters[m.is_e() as usize];
        let own = |c: usize| -> [u8; 8] { std::array::from_fn(|y| d[c * 8 + y] & 0x7F) };
        let inverse = |g: [u8; 8]| g.map(|b| b ^ 0x7F);
        if d.len() != 0x400 {
            if let Some(g) = glyphs_in(d) {
                return arrange(&|c| if m.is_e() { g[c | 0x80] } else { g[c & 0x3F | 0x80] }, &|c| g[c], m);
            }
        }
        let ascii = |c: usize| -> [u8; 8] {
            match c & 0x7F {
                c if !m.is_e() => own(if c & 0x3F < 0x20 { c & 0x3F | 0x40 } else { c & 0x3F }),
                c if c < 0x20 => own(c + 0x40),
                c => own(c),
            }
        };
        arrange(&ascii, &|c| match c {
            0x40..=0x5F if m == Model::Enhanced => own(c - 0x40),
            0x40..=0x7F => inverse(ascii(c)),
            c => ascii(c),
        }, m)
    }
    /// What the machine's running, for telling whether a state's from the same one.
    pub fn marks(&self, m: Model) -> [u32; 5] {
        [crc(&self.machine[m as usize]), crc(&self.characters[m.is_e() as usize]), crc(&self.disk), crc(&self.hard), crc(&self.mouse)]
    }
}

/// The three sets of 256: the primary, the primary with its flashing ones inverse, and the alternate.
fn arrange(normal: &dyn Fn(usize) -> [u8; 8], alternate: &dyn Fn(usize) -> [u8; 8], m: Model) -> Vec<[u8; 8]> {
    let inverse = |g: [u8; 8]| g.map(|b| b ^ 0x7F);
    let mut out = Vec::with_capacity(768);
    for set in 0..3 {
        for c in 0..256usize {
            // (Below $40, and flashing, it's capitals and then signs.)
            let low = normal(if c & 0x3F < 0x20 { c & 0x3F | 0x40 } else { c & 0x3F });
            out.push(match c {
                0..=0x3F => inverse(low),
                0x40..=0x7F if set == 2 && m.is_e() => alternate(c),
                0x40..=0x7F => if set & 1 != 0 { inverse(low) } else { low },
                _ => normal(c & 0x7F),
            });
        }
    }
    out
}

/// The characters in a chip from a real machine, all 256 as it has them, with a lit dot a 1 and the left one bit 0:
/// which way round it has them can be told from its space and its L.
fn glyphs_in(d: &[u8]) -> Option<Vec<[u8; 8]>> {
    let glyph = |c: usize| -> [u8; 8] { std::array::from_fn(|y| d.get(c * 8 + y).copied().unwrap_or(0)) };
    let space = glyph(0xA0);
    let flip = if space.iter().all(|b| b & 0x7F == 0x7F) { 0x7F } else if space.iter().all(|b| b & 0x7F == 0) { 0 } else { return None };
    let l = glyph(0xCC).map(|b| (b & 0x7F) ^ flip);
    let count = |bits: u8| l.iter().filter(|b| *b & bits != 0).count();
    // (Its upright's on the left.)
    let turn = count(0x70) > 6 && count(0x07) < 6;
    if count(0x7F) < 5 {
        return None;
    }
    Some((0..256).map(|c| glyph(c).map(|b| {
        let b = (b & 0x7F) ^ flip;
        if turn { b.reverse_bits() >> 1 } else { b }
    })).collect())
}

pub struct Found {
    pub info: Info,
    pub origin: String,
    /// Its file in the folder.
    pub file: String,
    pub had: bool,
}
#[derive(Default)]
pub struct Report {
    pub found: Vec<Found>,
    pub rejected: Vec<(String, String)>,
}

/// A name in the folder that isn't taken.
fn free(folder: &Path, name: &str) -> PathBuf {
    let (stem, ext) = name.rsplit_once('.').unwrap_or((name, "rom"));
    let clean = |s: &str| s.chars().map(|c| if matches!(c, '/' | ':' | '\\') || c.is_control() { '-' } else { c }).collect::<String>();
    let (stem, ext) = (clean(stem.trim_start_matches('.')), clean(ext));
    (1..).map(|n| folder.join(if n == 1 { format!("{stem}.{ext}") } else { format!("{stem} {n}.{ext}") })).find(|p| !p.exists()).unwrap()
}

/// Finds ROMs among files, folders and ZIPs, and copies them into `folder`. A IIe's two halves are put together.
pub fn add(paths: &[String], folder: &Path) -> Result<Report, String> {
    let mut r = Report::default();
    let mut all: Vec<(String, String, Vec<u8>, bool)> = vec![];
    fn walk(p: &Path, depth: u32, all: &mut Vec<(String, String, Vec<u8>, bool)>, r: &mut Report) {
        let name = p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        if p.is_dir() {
            let mut l: Vec<PathBuf> = std::fs::read_dir(p).map(|d| d.filter_map(|e| e.ok().map(|e| e.path())).collect()).unwrap_or_default();
            l.sort();
            for x in l.into_iter().filter(|x| !x.is_symlink() && !x.file_name().is_some_and(|n| n.to_string_lossy().starts_with('.'))) {
                if all.len() < 5000 && (depth < 4 || !x.is_dir()) {
                    walk(&x, depth + 1, all, r);
                }
            }
            return;
        }
        if depth > 0 && std::fs::metadata(p).is_ok_and(|m| m.len() > 16 << 20) {
            return;
        }
        match std::fs::read(p) {
            Ok(d) if zip::is(&d) => match zip::files(&d) {
                Ok(l) => all.extend(l.into_iter().map(|f| (f.0.rsplit('/').next().unwrap_or("").to_string(), format!("{name}: {}", f.0), f.1, false))),
                Err(e) => r.rejected.push((name, e)),
            },
            Ok(d) => all.push((name.clone(), name, d, depth == 0)),
            Err(e) if depth == 0 => r.rejected.push((name, format!("It can’t be read: {e}."))),
            Err(_) => {}
        }
    }
    for p in paths {
        walk(Path::new(p), 0, &mut all, &mut r);
    }
    let mut whole = vec![];
    for m in [Model::E, Model::Enhanced] {
        let half = |k: Kind| all.iter().find(|f| identify(&f.2).kind == k).map(|f| (f.1.clone(), f.2.clone()));
        if let (Some(l), Some(h)) = (half(Kind::LowHalf(m)), half(Kind::HighHalf(m))) {
            all.push((format!("{}.rom", m.title()), format!("{} and {}", l.0, h.0), [&l.1[..], &h.1].concat(), false));
            whole.push(m);
        }
    }
    std::fs::create_dir_all(folder).map_err(|e| e.to_string())?;
    let mut there: Vec<(String, u32)> = std::fs::read_dir(folder).map(|d| d.filter_map(|e| e.ok()).filter_map(|e| Some((e.file_name().to_string_lossy().into_owned(), crc(&std::fs::read(e.path()).ok()?)))).collect()).unwrap_or_default();
    for (name, origin, d, alone) in all {
        let info = identify(&d);
        match info.kind {
            Kind::Unknown if alone => {
                let why = if matches!(d.len(), 0x100 | 0x800 | 0x1000 | 0x2000 | 0x3000 | 0x4000) { "It isn’t a ROM MacApple2 knows." } else { "It isn’t the size of an Apple II ROM." };
                r.rejected.push((origin, why.into()));
            }
            Kind::Unknown => {}
            Kind::LowHalf(m) | Kind::HighHalf(m) if whole.contains(&m) => {}
            Kind::LowHalf(_) | Kind::HighHalf(_) => r.rejected.push((origin, "It’s only half of a IIe’s ROM: add both halves together.".into())),
            _ if r.found.iter().any(|f| f.info.crc == info.crc) => {}
            _ => {
                if let Some((file, _)) = there.iter().find(|t| t.1 == info.crc) {
                    r.found.push(Found { info, origin, file: file.clone(), had: true });
                    continue;
                }
                let to = free(folder, &name);
                std::fs::write(&to, &d).map_err(|e| format!("“{name}” couldn’t be copied: {e}."))?;
                let file = to.file_name().unwrap().to_string_lossy().into_owned();
                there.push((file.clone(), info.crc));
                r.found.push(Found { info, origin, file, had: false });
            }
        }
    }
    Ok(r)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reads_characters_whichever_way_a_chip_has_them() {
        // Our own letters, laid out as a real chip might have them: lit dots noughts, and the left one the highest.
        let r = Roms::default();
        if r.characters[1].iter().all(|b| *b == 0) {
            eprintln!("NOT TRIED: resources/roms hasn't got its letters yet.");
            return;
        }
        let sets = r.glyphs(Model::Enhanced);
        let chip: Vec<u8> = (0..512usize).flat_map(|c| sets[512 + (c & 255)].map(|b| ((b ^ 0x7F).reverse_bits() >> 1) | 0x80)).collect();
        assert_eq!(identify(&chip).kind, Kind::Characters);
        let mut own = r.clone();
        own.fit(&chip, None).unwrap();
        assert!(own.glyphs(Model::Enhanced) == sets);
        assert!(own.glyphs(Model::Plus) == r.glyphs(Model::Plus));
    }
}
