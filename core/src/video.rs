//! The picture. The Apple II makes a stream of dots, 14 to a cycle, and nothing else: colour is what a television
//! makes of them. So that's what's kept here, a line at a time, and made into colours when somebody looks.
//!
//! It's drawn up to now only when something that shows is about to change, which is as good as every cycle.

use crate::state::{State, Sync};
use crate::sync_fields;

/// The picture's 560 dots by 192 lines, with an edge round it. The dots are about 0.43 as wide as a line's high.
pub const WIDTH: usize = 608;
pub const HEIGHT: usize = 216;
/// Where the dots start. (Double-width modes start seven sooner, as they do.)
pub const LEFT: usize = 24;
pub const TOP: usize = 12;
pub const LINES: u32 = 192;
pub const LINE: u32 = 65;
/// Cycles of a line that go by before its first byte's fetched.
pub const BLANK: u32 = 25;

/// The switches that choose what's shown.
#[derive(Clone, Copy, Default, PartialEq, Debug)]
pub struct Switches {
    pub text: bool,
    pub mixed: bool,
    pub page2: bool,
    pub hires: bool,
    /// 80STORE: page 2's switch is for something else.
    pub store80: bool,
    pub col80: bool,
    pub alt: bool,
    pub dhires: bool,
}
sync_fields!(Switches { text, mixed, page2, hires, store80, col80, alt, dhires });

/// What each cycle of a line showed.
pub const TEXT40: u8 = 0;
pub const TEXT80: u8 = 1;
pub const LORES: u8 = 2;
pub const DLORES: u8 = 3;
pub const HIRES: u8 = 4;
pub const DHIRES: u8 = 5;
/// Hi-res with the half-dot shift off.
pub const HIRES_PLAIN: u8 = 6;

#[derive(Clone)]
pub struct Line {
    /// The dots, from LEFT - 7.
    pub dots: [u64; 9],
    /// The bytes they came from, and the mode.
    pub cells: [[u8; 3]; 40],
    /// It had the colour burst that makes a television show colour.
    pub burst: bool,
}
impl Default for Line {
    fn default() -> Line {
        Line { dots: [0; 9], cells: [[0; 3]; 40], burst: false }
    }
}
sync_fields!(Line { dots, cells, burst });

impl Line {
    #[inline(always)]
    fn put(&mut self, at: usize, bits: u16) {
        let (w, s) = (at >> 6, at & 63);
        let m = 0x3FFFu64;
        let v = bits as u64;
        self.dots[w] = self.dots[w] & !(m << s) | v << s;
        if s > 50 {
            self.dots[w + 1] = self.dots[w + 1] & !(m >> (64 - s)) | v >> (64 - s);
        }
    }
    #[inline(always)]
    fn dot(&self, at: usize) -> u32 {
        (self.dots[at >> 6] >> (at & 63)) as u32 & 1
    }
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Monitor {
    /// A composite colour one: colours come from the signal, with their fringes.
    Composite,
    /// Each dot the colour it was meant to be, and text that's white.
    Rgb,
    White,
    Green,
    Amber,
}
pub const MONITORS: [(&str, Monitor); 5] = [("colour", Monitor::Composite), ("rgb", Monitor::Rgb), ("white", Monitor::White), ("green", Monitor::Green), ("amber", Monitor::Amber)];

pub struct Video {
    pub pal: bool,
    pub on: Switches,
    /// How many whole pictures there have been.
    pub frames: u32,
    pub frame_ready: bool,
    /// When the last picture's bottom line ended.
    pub blank_at: u64,
    /// How much of this one's drawn, in cycles from the top.
    pub drawn: u32,
    burst: bool,
    /// The one being drawn, and the last that was finished.
    lines: Vec<Line>,
    pub shown: Vec<Line>,
    /// Each character as it's shown: the primary set, that with the flashing ones the other way, and the alternate.
    pub glyphs: Vec<[u8; 8]>,
    pub monitor: Monitor,
    table: Vec<u32>,
    pixels: Vec<u32>,
    made: Option<(u32, Monitor)>,
}

/// What it can see: the main memory and, in a IIe, the other 64K.
pub struct Memory<'a> {
    pub main: &'a [u8],
    pub aux: &'a [u8],
}

impl Video {
    pub fn new(pal: bool, glyphs: Vec<[u8; 8]>) -> Video {
        Video {
            pal, on: Switches { text: true, ..Default::default() }, frames: 0, frame_ready: false, blank_at: 0, drawn: 0, burst: false, lines: vec![Line::default(); LINES as usize], shown: vec![Line::default(); LINES as usize],
            glyphs, monitor: Monitor::Composite, table: vec![], pixels: vec![], made: None,
        }
    }
    pub fn lines(&self) -> u32 {
        if self.pal { 312 } else { 262 }
    }
    pub fn frame_cycles(&self) -> u32 {
        self.lines() * LINE
    }
    /// How far through a frame it is, from the start of the top line, for a cycle that's just gone by.
    #[inline(always)]
    pub fn position(&self, now: u64) -> u32 {
        let p = (now - self.blank_at) as u32 + LINES * LINE;
        if p >= self.frame_cycles() { p - self.frame_cycles() } else { p }
    }
    pub fn line(&self, now: u64) -> u32 {
        self.position(now) / LINE
    }
    pub fn blanking(&self, now: u64) -> bool {
        self.position(now) >= LINES * LINE
    }

    /// The scanner: where the picture's being read from, even when it's not being shown.
    #[inline(always)]
    pub fn address(&self, position: u32, second: bool, hires: bool) -> u16 {
        let (line, cycle) = (position / LINE, position % LINE);
        // (Its count across says 0 twice, and its count down starts again partway.)
        let h = cycle.saturating_sub(1) & 63;
        let v = if line < 256 { line } else { line + 512 - self.lines() } & 0x1FF;
        let row = v >> 3 & 31;
        let sum = (0x0D + (h >> 3) + ((row >> 3) << 2 | row >> 3)) & 15;
        let a = h & 7 | sum << 3 | (row & 7) << 7;
        (if hires { a | (v & 7) << 10 | if second { 0x4000 } else { 0x2000 } } else { a | if second { 0x800 } else { 0x400 } }) as u16
    }
    fn second(&self) -> bool {
        self.on.page2 && !self.on.store80
    }
    /// Whether this cycle's hi-res: not if it's the text under a mixed picture.
    fn is_hires(&self, position: u32) -> bool {
        let v = position / LINE;
        self.on.hires && !self.on.text && !(self.on.mixed && (v & 0xA0 == 0xA0 || v >= 224))
    }
    /// Where a read of nothing in particular finds what the picture's reading.
    pub fn floating(&self, now: u64, ii: bool) -> u16 {
        let p = self.position(now);
        let hires = self.is_hires(p);
        let a = self.address(p, self.second(), hires);
        // (In a II, text's address strays while the beam goes back.)
        if ii && !hires && p % LINE < BLANK { a | 0x1000 } else { a }
    }

    /// Draws up to and including the cycle that's just gone by.
    #[inline(always)]
    pub fn catch_up(&mut self, now: u64, m: &Memory) {
        // (While the beam goes back there's nothing to draw: the last picture's done, and the next's not begun.)
        let to = self.position(now) + 1;
        if self.drawn < to && to <= LINES * LINE {
            self.draw(to, m);
        }
    }
    #[inline(never)]
    fn draw(&mut self, to: u32, m: &Memory) {
        let on = self.on;
        let second = self.second();
        while self.drawn < to {
            let (line, cycle) = (self.drawn / LINE, self.drawn % LINE);
            let end = to.min((line + 1) * LINE);
            if cycle < BLANK {
                // (The burst comes in the middle of the blank part.)
                if cycle <= 14 && end > line * LINE + 14 {
                    self.burst = !on.text;
                }
                if end <= line * LINE + BLANK {
                    self.drawn = end;
                    continue;
                }
                self.drawn = line * LINE + BLANK;
            }
            let from = self.drawn - line * LINE - BLANK;
            let last = end - line * LINE - BLANK;
            self.drawn = end;
            let l = &mut self.lines[line as usize];
            if from == 0 {
                l.burst = self.burst;
                l.dots = [0; 9];
            }
            let words = on.text || on.mixed && line >= 160;
            let mode = match (words, on.hires, on.col80, on.dhires) {
                (true, _, false, _) => TEXT40,
                (true, _, true, _) => TEXT80,
                (_, false, true, true) => DLORES,
                (_, false, ..) => LORES,
                (_, true, true, true) => DHIRES,
                (_, true, false, true) => HIRES_PLAIN,
                _ => HIRES,
            };
            let y = line as usize & 7;
            let row = line >> 3;
            let base = ((row & 7) << 7 | (row >> 3) * 40) as usize;
            let base = if mode >= HIRES { base | y << 10 | if second { 0x4000 } else { 0x2000 } } else { base | if second { 0x800 } else { 0x400 } };
            // (Which characters flash changes every sixteen frames.)
            let set = if on.alt { 512 } else { (self.frames >> 4 & 1) as usize * 256 };
            for i in from as usize..last as usize {
                let (b, x) = (m.main[base + i], if mode & 1 != 0 { m.aux[base + i] } else { 0 });
                l.cells[i] = [mode, b, x];
                let at = i * 14 + if mode & 1 != 0 { 0 } else { 7 };
                let dots = match mode {
                    TEXT40 => DOUBLE[self.glyphs[set + b as usize][y] as usize & 0x7F],
                    TEXT80 => self.glyphs[set + x as usize][y] as u16 & 0x7F | (self.glyphs[set + b as usize][y] as u16 & 0x7F) << 7,
                    HIRES => {
                        let d = DOUBLE[b as usize & 0x7F];
                        // (The top bit's half a dot's delay, and what was there before stays till then.)
                        if b & 0x80 != 0 { d << 1 & 0x3FFF | (at > 7 && l.dot(at - 1) != 0) as u16 } else { d }
                    }
                    HIRES_PLAIN => DOUBLE[b as usize & 0x7F],
                    DHIRES => x as u16 & 0x7F | (b as u16 & 0x7F) << 7,
                    _ => {
                        let n = |v: u8| if y < 4 { v & 15 } else { v >> 4 } as u32 * 0x1111_1111;
                        let turn = (i & 1) as u32 * 2;
                        if mode == LORES { (n(b) >> turn) as u16 & 0x3FFF } else { (n(x) >> turn) as u16 & 0x7F | ((n(b) >> turn) as u16 & 0x7F) << 7 }
                    }
                };
                l.put(at, dots);
            }
        }
    }

    /// The bottom line's done.
    pub fn finish(&mut self, now: u64, m: &Memory) {
        if self.drawn < LINES * LINE {
            self.draw(LINES * LINE, m);
        }
        std::mem::swap(&mut self.lines, &mut self.shown);
        self.blank_at = now;
        self.drawn = 0;
        self.frames = self.frames.wrapping_add(1);
        self.frame_ready = true;
    }

    /// The last whole picture: RGBA.
    pub fn picture(&mut self) -> &[u32] {
        if self.made != Some((self.frames, self.monitor)) || self.pixels.is_empty() {
            self.paint();
            self.made = Some((self.frames, self.monitor));
        }
        &self.pixels
    }
    pub fn stale(&mut self) {
        self.made = None;
    }

    #[inline(never)]
    fn paint(&mut self) {
        if self.table.is_empty() {
            self.table = composite();
        }
        self.pixels.clear();
        self.pixels.resize(WIDTH * HEIGHT, BLACK);
        let lit = match self.monitor {
            Monitor::Green => rgb(0x33, 0xFF, 0x66),
            Monitor::Amber => rgb(0xFF, 0xB0, 0x20),
            _ => rgb(0xFF, 0xFF, 0xFF),
        };
        for (y, l) in self.shown.iter().enumerate() {
            let out = &mut self.pixels[(TOP + y) * WIDTH..][..WIDTH];
            let start = LEFT - 7;
            match self.monitor {
                Monitor::Composite if l.burst => {
                    // The dots round each one, as a number: six before it, itself, and five after.
                    let mut near = 0usize;
                    for i in 0..567 + 12 {
                        near = near >> 1 | (if i < 576 { l.dot(i) as usize } else { 0 }) << 11;
                        if let Some(x) = (start + i).checked_sub(5) {
                            // (Its place in the colour's cycle, from where hi-res starts.)
                            out[x] = self.table[((x + 4 - LEFT % 4) & 3) << 12 | near];
                        }
                    }
                }
                Monitor::Rgb => ideal(l, &mut out[start..]),
                _ => {
                    for (i, p) in out[start..start + 574].iter_mut().enumerate() {
                        if l.dot(i) != 0 {
                            *p = lit;
                        }
                    }
                }
            }
        }
    }

    /// For a state: what's half drawn, and what's on the screen.
    pub fn sync(&mut self, s: &mut State) {
        self.on.sync(s);
        self.frames.sync(s);
        self.blank_at.sync(s);
        self.drawn.sync(s);
        self.burst.sync(s);
        for l in self.lines.iter_mut().chain(&mut self.shown) {
            l.sync(s);
        }
    }
    /// Whether what a state said makes sense.
    pub fn sound(&self, now: u64) -> bool {
        self.drawn <= LINES * LINE && self.blank_at <= now && now - self.blank_at <= self.frame_cycles() as u64
    }
}

/// Each of seven dots, twice as wide.
static DOUBLE: [u16; 128] = {
    let mut t = [0; 128];
    let mut i = 0;
    while i < 128 {
        let mut b = 0;
        while b < 7 {
            if i >> b & 1 != 0 {
                t[i] |= 3 << (b * 2);
            }
            b += 1;
        }
        i += 1;
    }
    t
};

pub const BLACK: u32 = 0xFF00_0000;
const fn rgb(r: u8, g: u8, b: u8) -> u32 {
    u32::from_le_bytes([r, g, b, 255])
}

pub const COLOURS: [&str; 16] = ["Black", "Magenta", "Dark blue", "Purple", "Dark green", "Grey 1", "Medium blue", "Light blue", "Brown", "Orange", "Grey 2", "Pink", "Green", "Yellow", "Aqua", "White"];

/// A colour whose dots are on for each of four places in the cycle, as YIQ says.
fn decode(y: f32, i: f32, q: f32) -> u32 {
    let c = |v: f32| (v.clamp(0.0, 1.0).powf(1.0 / 1.1) * 255.0 + 0.5) as u8;
    rgb(c(y + 0.956 * i + 0.619 * q), c(y - 0.272 * i - 0.647 * q), c(y - 1.106 * i + 1.703 * q))
}
/// The burst's angle from the first dot, so that lo-res's colours come out as they're named.
const HUE: f32 = 0.576;

/// What a composite monitor makes of every run of twelve dots, at each of the four places in the colour's cycle.
fn composite() -> Vec<u32> {
    // Brightness is taken over about one cycle of the colour, and the colour itself over about two and a half.
    let luma = [0.0, 0.0, 0.0, 0.05, 0.2, 0.25, 0.25, 0.2, 0.05, 0.0, 0.0, 0.0f32];
    let chroma = [0.02, 0.05, 0.08, 0.12, 0.15, 0.16, 0.15, 0.12, 0.08, 0.05, 0.02, 0.0f32];
    let mut t = vec![0; 4 << 12];
    for place in 0..4 {
        for near in 0..1usize << 12 {
            let (mut y, mut i, mut q) = (0.0, 0.0, 0.0);
            for k in 0..12 {
                if near >> k & 1 != 0 {
                    y += luma[k];
                    // (Dot 6 is the one that's here.)
                    let a = std::f32::consts::FRAC_PI_2 * ((place + k + 2) % 4) as f32 + HUE;
                    i += chroma[k] * a.cos() * 2.0;
                    q += chroma[k] * a.sin() * 2.0;
                }
            }
            t[place << 12 | near] = decode(y, i * 0.62, q * 0.62);
        }
    }
    t
}

/// The sixteen, by the dots that are lit: bit 0 is the first of the four.
pub fn palette() -> [u32; 16] {
    std::array::from_fn(|n| {
        let (mut i, mut q) = (0.0, 0.0);
        for k in 0..4 {
            if n >> k & 1 != 0 {
                let a = std::f32::consts::FRAC_PI_2 * k as f32 + HUE;
                i += a.cos() * 0.5;
                q += a.sin() * 0.5;
            }
        }
        decode(n.count_ones() as f32 / 4.0, i * 0.62, q * 0.62)
    })
}

/// A line as an RGB card shows it: `out` starts seven dots before hi-res does.
fn ideal(l: &Line, out: &mut [u32]) {
    let colours = {
        static P: std::sync::OnceLock<[u32; 16]> = std::sync::OnceLock::new();
        P.get_or_init(palette)
    };
    for (i, &[mode, b, _]) in l.cells.iter().enumerate() {
        let at = i * 14 + if mode & 1 != 0 { 0 } else { 7 };
        match mode {
            TEXT40 | TEXT80 | HIRES_PLAIN => {
                for k in 0..14 {
                    out[at + k] = if l.dot(at + k) != 0 { colours[15] } else { BLACK };
                }
            }
            LORES | DLORES => {
                // (By its dots, since those say which half of the byte it is.)
                let four = |k: usize| (0..4).fold(0, |n, j| n | l.dot((at + k / 7 * 7 + j).min(574)) << ((at + k / 7 * 7 + j + 1) & 3));
                for k in 0..14 {
                    out[at + k] = colours[four(if mode == LORES { 0 } else { k }) as usize];
                }
            }
            HIRES => {
                let bit = |n: i32| {
                    let (c, k) = (i as i32 + n.div_euclid(7), n.rem_euclid(7));
                    (0..40).contains(&c) && l.cells[c as usize][0] == HIRES && l.cells[c as usize][1] >> k & 1 != 0
                };
                for k in 0..7 {
                    let odd = (i as i32 * 7 + k) & 1;
                    // Two together are white, or black; one alone has the colour of its place, and lends it to a gap.
                    let n = match (bit(k - 1), bit(k), bit(k + 1)) {
                        (true, true, _) | (_, true, true) => 15,
                        (false, true, false) => [3, 12][odd as usize],
                        (true, false, true) => [12, 3][odd as usize],
                        _ => 0,
                    };
                    let n = if matches!(n, 3 | 12) && b & 0x80 != 0 { (n << 1 | n >> 3) & 15 } else { n };
                    out[at + k as usize * 2..][..2].fill(colours[n]);
                }
            }
            _ => {
                // Dots in fours, from the left edge.
                for k in at..at + 14 {
                    let from = k & !3;
                    let four = (0..4).fold(0, |n, j| n | l.dot((from + j).min(574)) << ((from + j + 1) & 3));
                    out[k] = colours[four as usize];
                }
            }
        }
    }
}
