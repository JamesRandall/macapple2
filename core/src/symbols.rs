//! Names for addresses: assemblers' symbol files, the Monitor's own, and where source lines are.

use std::collections::{BTreeMap, HashMap};
use std::path::Path;

/// The Monitor's entry points, which every program knows, the vectors in page 3, and the switches.
const KNOWN: &str = "FB1E PREAD FB2F INIT FB39 SETTXT FB40 SETGR FB5B TABV FBB3 VERSION FBDD BELL1 FBE4 BELL2 FC10 BS FC1A UP FC22 VTAB FC42 CLREOP FC58 HOME FC62 CR FC66 LF FC70 SCROLL FC9C CLREOL FCA8 WAIT FD0C RDKEY FD1B KEYIN FD35 RDCHAR FD67 GETLNZ FD6A GETLN FD6F GETLN1 FD8B CROUT1 FD8E CROUT FDDA PRBYTE FDE3 PRHEX FDED COUT FDF0 COUT1 FE2C MOVE FE80 SETINV FE84 SETNORM FE89 SETKBD FE93 SETVID FF2D PRERR FF3A BELL FF3F IOREST FF4A IOSAVE FF58 IORTS FF65 MON FF69 MONZ \
F800 PLOT F819 HLINE F828 VLINE F832 CLRSCR F836 CLRTOP F85F NXTCOL F864 SETCOL F871 SCRN F940 PRNTYX F941 PRNTAX F94A PRBL2 D7D2 NEWSTT E000 BASIC E003 BASIC2 \
03F0 BRKV 03F2 SOFTEV 03F4 PWREDUP 03F5 AMPERV 03F8 USRADR 03FB NMI 03FE IRQLOC FFFA NMI_VECTOR FFFC RESET_VECTOR FFFE IRQ_VECTOR BF00 MLI \
C000 KBD C010 KBDSTRB C011 RDLCBNK2 C012 RDLCRAM C013 RDRAMRD C014 RDRAMWRT C015 RDCXROM C016 RDALTZP C017 RDC3ROM C018 RD80STORE C019 RDVBLBAR C01A RDTEXT C01B RDMIXED C01C RDPAGE2 C01D RDHIRES C01E RDALTCHAR C01F RD80VID \
C020 TAPEOUT C030 SPKR C050 TXTCLR C051 TXTSET C052 MIXCLR C053 MIXSET C054 PAGE1 C055 PAGE2 C056 LORES C057 HIRES C05E DHIRESON C05F DHIRESOFF C060 TAPEIN C061 BUTN0 C062 BUTN1 C063 BUTN2 C064 PADDL0 C065 PADDL1 C066 PADDL2 C067 PADDL3 C070 PTRIG \
C001 SET80STORE C002 RDMAINRAM C003 RDCARDRAM C004 WRMAINRAM C005 WRCARDRAM C006 SETSLOTCXROM C007 SETINTCXROM C008 SETSTDZP C009 SETALTZP C00A SETINTC3ROM C00B SETSLOTC3ROM C00C CLR80VID C00D SET80VID C00E CLRALTCHAR C00F SETALTCHAR \
C080 LCRAM2 C081 LCROM2W C082 LCROM2 C083 LCRAM2W C088 LCRAM1 C089 LCROM1W C08A LCROM1 C08B LCRAM1W";

pub struct Symbols {
    /// Several can be at one address: the last named wins.
    by_address: BTreeMap<u16, String>,
    by_name: HashMap<String, u16>,
    known: BTreeMap<u16, &'static str>,
    pub files: Vec<String>,
    /// Address, file, line; in order. Line 0 ends some code.
    lines: Vec<(u16, u32, u32)>,
}
impl Default for Symbols {
    fn default() -> Self {
        let words: Vec<&'static str> = KNOWN.split_whitespace().collect();
        let known = words.chunks(2).map(|w| (u16::from_str_radix(w[0], 16).unwrap(), w[1])).collect();
        Symbols { by_address: BTreeMap::new(), by_name: HashMap::new(), known, files: vec![], lines: vec![] }
    }
}

impl Symbols {
    pub fn len(&self) -> usize {
        self.by_name.len()
    }
    pub fn is_empty(&self) -> bool {
        self.by_name.is_empty()
    }
    pub fn clear(&mut self) {
        *self = Symbols::default();
    }
    pub fn add(&mut self, name: &str, address: u16) {
        self.by_name.insert(name.to_lowercase(), address);
        self.by_address.insert(address, name.into());
    }
    pub fn address(&self, name: &str) -> Option<u16> {
        let l = name.to_lowercase();
        self.by_name.get(&l).copied().or_else(|| self.known.iter().find(|f| f.1.eq_ignore_ascii_case(name)).map(|f| *f.0))
    }
    pub fn exact(&self, a: u16) -> Option<&str> {
        self.by_address.get(&a).map(|s| s.as_str()).or_else(|| self.known.get(&a).copied())
    }
    /// The symbol an address is in, and how far.
    pub fn at(&self, a: u16) -> Option<(&str, u16)> {
        if let Some(n) = self.exact(a) {
            return Some((n, 0));
        }
        let (from, n) = self.by_address.range(..=a).next_back()?;
        (a - from < 0x400).then_some((n, a - from))
    }
    /// "main", "main+$14".
    pub fn describe(&self, a: u16) -> Option<String> {
        self.at(a).map(|(s, off)| if off == 0 { s.into() } else { format!("{s}+${off:X}") })
    }
    pub fn name(&self, a: u16) -> String {
        self.describe(a).unwrap_or(format!("${a:04X}"))
    }

    pub fn search(&self, text: &str, max: usize) -> Vec<(&str, u16)> {
        let t = text.to_lowercase();
        let mut v: Vec<(&str, u16)> = self.by_address.iter().map(|(a, n)| (n.as_str(), *a)).chain(self.known.iter().map(|(a, n)| (*n, *a))).filter(|s| s.0.to_lowercase().contains(&t)).collect();
        v.sort_by_key(|s| (s.0.to_lowercase() != t, !s.0.to_lowercase().starts_with(&t), s.1));
        v.truncate(max);
        v
    }

    pub fn line(&self, a: u16) -> Option<(&str, u32)> {
        let i = self.lines.partition_point(|l| l.0 <= a);
        let l = self.lines[..i].last()?;
        (l.2 != 0).then(|| (self.files[l.1 as usize].as_str(), l.2))
    }
    /// The first address of a line, or the next with any code.
    pub fn line_address(&self, file: &str, line: u32) -> Option<(u16, u32)> {
        let tail = |p: &str| Path::new(p).file_name().map(|f| f.to_string_lossy().to_lowercase());
        let exact: Vec<u32> = (0..self.files.len() as u32).filter(|&i| self.files[i as usize] == file).collect();
        let files = if exact.is_empty() { (0..self.files.len() as u32).filter(|&i| tail(&self.files[i as usize]) == tail(file)).collect() } else { exact };
        self.lines.iter().filter(|l| files.contains(&l.1) && l.2 >= line && l.2 < line + 20).min_by_key(|l| (l.2, l.0)).map(|l| (l.0, l.2))
    }

    /// Takes in what the assembler found.
    pub fn take(&mut self, p: &crate::asm::Program) {
        // (A constant, from `=`, has a value but isn't the name of a place.)
        let places: std::collections::HashSet<u16> = p.lines.iter().map(|l| l.address).collect();
        for (n, a) in &p.labels {
            if places.contains(a) {
                self.add(n, *a);
            } else {
                self.by_name.insert(n.to_lowercase(), *a);
            }
        }
        let base = self.files.len() as u32;
        self.files.extend(p.files.iter().cloned());
        let mut end = None;
        for l in p.lines.iter().filter(|l| !l.bytes.is_empty()) {
            if let Some(e) = end.filter(|e| *e != l.address) {
                self.lines.push((e, 0, 0));
            }
            self.lines.push((l.address, base + l.file as u32, l.line));
            end = Some(l.address.wrapping_add(l.bytes.len() as u16));
        }
        if let Some(e) = end {
            self.lines.push((e, 0, 0));
        }
        self.lines.sort_by_key(|l| (l.0, l.2 != 0));
        self.lines.dedup_by_key(|l| (l.0, l.2 == 0));
    }

    /// Reads a symbol file: VICE's label files, or what Merlin, ACME, 64tass and ca65 write.
    pub fn load(&mut self, path: &Path) -> Result<usize, String> {
        let b = std::fs::read(path).map_err(|e| e.to_string())?;
        let before = self.len();
        for l in String::from_utf8_lossy(&b).lines() {
            if let Some((n, a)) = parse(l) {
                self.add(&n, a);
            }
        }
        if self.len() == before && before == 0 {
            return Err("There are no symbols in it.".into());
        }
        Ok(self.len() - before)
    }
}

/// A line with a name and an address, however it's put.
fn parse(l: &str) -> Option<(String, u16)> {
    let l = l.split(';').next()?.trim();
    let w: Vec<&str> = l.split([' ', '\t', '=', ',']).filter(|w| !w.is_empty()).collect();
    let marked = |w: &str| {
        let t = w.trim_end_matches(':');
        let h = t.strip_prefix('$').or(t.strip_prefix("0x"))?;
        u32::from_str_radix(h, 16).ok().filter(|v| *v < 0x10000).map(|v| v as u16)
    };
    let bare = |w: &str| w.strip_prefix("C:").or(Some(w)).and_then(|w| if (4..=6).contains(&w.len()) { u32::from_str_radix(w, 16).ok().filter(|v| *v < 0x10000).map(|v| v as u16) } else { None });
    let named = |w: &str| {
        let n = w.trim_end_matches(':').trim_start_matches(['.', '@']);
        (n.starts_with(|c: char| c.is_ascii_alphabetic() || "_@".contains(c)) && !matches!(n.to_lowercase().as_str(), "al" | "label" | "export" | "const")).then(|| n.to_string())
    };
    let i = w.iter().position(|w| marked(w).is_some()).or_else(|| w.iter().rposition(|w| bare(w).is_some()))?;
    let a = marked(w[i]).or_else(|| bare(w[i]))?;
    let n = w.iter().enumerate().filter(|(k, _)| *k != i).find_map(|(_, w)| named(w))?;
    Some((n, a))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reads_symbol_files() {
        for l in ["al 008000 .main", "al C:8000 .main", "main = $8000", "main\t= $8000 ; ?", ".label main=$8000", "main 8000", "8000 main", "main = 0x8000"] {
            let (n, a) = parse(l).unwrap_or_else(|| panic!("{l}"));
            assert_eq!((n.to_lowercase().as_str(), a), ("main", 0x8000), "{l}");
        }
        let s = Symbols::default();
        assert_eq!((s.address("cout"), s.exact(0xFC58), s.address("HIRES")), (Some(0xFDED), Some("HOME"), Some(0xC057)));
    }
}
