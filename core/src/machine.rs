//! An Apple II: the processor and everything round it, a cycle at a time.

use crate::cards::{Clock, Mockingboard, Mouse, Printer, CLOCK_ROM, PRINTER_ROM};
use crate::cpu::{self, Chip, Cpu};
use crate::disc::Disc;
use crate::disk2::Disk2;
use crate::hard::{self, Blocks, Card};
use crate::keys::{self, held, Keys, NO_KEYS};
use crate::roms::{Model, Roms};
use crate::sound::Sound;
use crate::state::{State, Sync};
use crate::video::{Memory, Video};
use std::collections::VecDeque;
use std::sync::{Arc, OnceLock};

/// Cycles a second. (One in 65 is a seventh longer, so it's not quite the crystal's fourteenth.)
pub const NTSC_HZ: u32 = 1_020_484;
pub const PAL_HZ: u32 = 1_015_657;

/// What it is, and what's plugged into it.
#[derive(Clone, PartialEq, Debug)]
pub struct Hardware {
    pub model: Model,
    pub pal: bool,
    pub mockingboard: bool,
    pub mouse: bool,
    pub printer: bool,
    pub clock: bool,
}
impl Default for Hardware {
    fn default() -> Self {
        Hardware { model: Model::Enhanced, pal: false, mockingboard: true, mouse: true, printer: true, clock: true }
    }
}

/// Something watched happened.
#[derive(Clone, Copy, Debug)]
pub struct Access {
    pub address: u16,
    pub value: u8,
    pub was: u8,
    pub write: bool,
}
pub const WATCH_READ: u8 = 1;
pub const WATCH_WRITE: u8 = 2;

#[derive(Default)]
pub struct Watch {
    pub marks: Vec<u8>,
    pub hits: Vec<Access>,
}

/// What answers at an address.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Place {
    Main,
    Aux,
    /// The language card's 16K, in either memory.
    MainCard,
    AuxCard,
    Rom,
    Io,
    Slot(u8),
    Nothing,
}

/// The switches that choose what's in memory.
#[derive(Clone, Copy, PartialEq, Debug, Default)]
pub struct Banks {
    pub ramrd: bool,
    pub ramwrt: bool,
    pub altzp: bool,
    pub intcxrom: bool,
    pub slotc3rom: bool,
    /// The internal ROM has $C800 because something looked at $C300.
    pub intc8rom: bool,
    pub ioudis: bool,
    /// The language card: reading it, writing it, its second bank, and one read of the two that let it be written.
    pub lcread: bool,
    pub lcwrite: bool,
    pub bank2: bool,
    pub prewrite: bool,
}
crate::sync_fields!(Banks { ramrd, ramwrt, altzp, intcxrom, slotc3rom, intc8rom, ioudis, lcread, lcwrite, bank2, prewrite });

// Where things are in `mem`. (Each memory's $C000 to $CFFF is its language card's bank 1.)
pub const AUX: usize = 0x1_0000;
pub const ROM: usize = 0x2_0000;
/// Writes that go nowhere.
const NOWHERE: usize = 0x2_4000;
/// Somewhere that needs thinking about.
const IO: u32 = u32::MAX;

/// Pages the picture can come from.
static SHOWS: [bool; 256] = {
    let mut t = [false; 256];
    let mut i = 4;
    while i < 0x60 {
        t[i] = i < 0x0C || i >= 0x20;
        i += 1;
    }
    t
};

pub struct Bus {
    pub now: u64,
    /// When something next has to be seen to.
    event: u64,
    /// The main 64K, the auxiliary 64K, and the ROM.
    pub mem: Vec<u8>,
    reads: [u32; 256],
    writes: [u32; 256],
    pub roms: Roms,
    pub hardware: Hardware,
    pub banks: Banks,
    pub video: Video,
    pub sound: Sound,
    pub board: Mockingboard,
    pub disk: Disk2,
    pub card: Card,
    pub hard: [Option<Blocks>; 2],
    pub mouse: Mouse,
    pub printer: Printer,
    pub clock: Clock,
    pub annunciators: [bool; 4],
    /// The last key, with its top bit set until it's been taken.
    pub latch: u8,
    pub keys: Keys,
    repeat: u8,
    repeating: u8,
    /// When each paddle's timer runs out.
    paddles: [u64; 4],
    typing: VecDeque<u32>,
    type_wait: u16,
    typed: bool,
    pub cassette: bool,
    /// A bit for each cycle just gone: whether an interrupt was asked for.
    irqs: u32,
    pub watch: Option<Box<Watch>>,
    /// Hear the drives' heads.
    pub disc_sound: bool,
}

fn firmware(slot: usize) -> &'static [u8] {
    static R: OnceLock<[Vec<u8>; 2]> = OnceLock::new();
    struct Nobody;
    impl crate::expr::Scope for Nobody {
        fn name(&self, _: &str) -> Option<i64> {
            None
        }
        fn read(&self, _: u32, _: u32) -> u32 {
            0
        }
    }
    &R.get_or_init(|| {
        [PRINTER_ROM, CLOCK_ROM].map(|t| {
            let p = crate::asm::assemble(t, 0xC100, Chip::Nmos, &Nobody).expect("our own firmware");
            let mut o = vec![0; 256];
            for l in &p.lines {
                o[l.address as usize & 0xFF..][..l.bytes.len()].copy_from_slice(&l.bytes);
            }
            o
        })
    })[(slot == 5) as usize]
}

impl Bus {
    fn new() -> Bus {
        let roms = Roms::default();
        let hardware = Hardware::default();
        let glyphs = roms.glyphs(hardware.model);
        Bus {
            now: 0, event: 0, mem: vec![0; NOWHERE + 256], reads: [0; 256], writes: [0; 256], roms, hardware, banks: Banks::default(), video: Video::new(false, glyphs), sound: Sound::new(NTSC_HZ), board: Mockingboard::default(),
            disk: Disk2::default(), card: Card::default(), hard: [None, None], mouse: Mouse::default(), printer: Printer::default(), clock: Clock::new(1_798_675_200), annunciators: [false; 4],
            latch: 0, keys: NO_KEYS, repeat: 0xFF, repeating: 0, paddles: [0; 4], typing: VecDeque::new(), type_wait: 0, typed: false, cassette: false, irqs: 0, watch: None, disc_sound: true,
        }
    }
    pub fn hz(&self) -> u32 {
        if self.hardware.pal { PAL_HZ } else { NTSC_HZ }
    }
    pub fn is_e(&self) -> bool {
        self.hardware.model.is_e()
    }

    /// The RESET line, which goes to everything. (A II's switches don't have it, and its firmware sets them.)
    fn reset(&mut self) {
        self.show_up();
        if self.is_e() {
            self.banks = Banks { bank2: true, lcwrite: true, ..Banks::default() };
            let on = &mut self.video.on;
            (on.page2, on.hires, on.store80, on.col80, on.alt, on.dhires) = (false, false, false, false, false, false);
            self.annunciators = [false; 4];
        }
        self.sound.run(self.now);
        self.sound.reset();
        self.board.reset();
        self.disk.reset(self.now);
        self.mouse.reset();
        self.printer.reset();
        self.irqs = 0;
        self.stop_typing();
        self.remap();
    }

    // MARK: Time

    /// Everything but the processor, for a cycle. Most of it's worked out only when it matters.
    #[inline(always)]
    fn tick(&mut self) {
        self.now += 1;
        if self.now >= self.event {
            self.bottom();
        }
        if self.board.awake {
            self.board.tick();
        }
        self.irqs = self.irqs << 1 | (self.board.awake && self.board.irq() || self.mouse.waiting != 0) as u32;
    }
    /// The picture's done, and the beam's going back up.
    #[inline(never)]
    fn bottom(&mut self) {
        let (main, aux) = self.mem.split_at(AUX);
        self.video.finish(self.now, &Memory { main, aux });
        self.event = self.now + self.video.frame_cycles() as u64;
        self.catch_up();
        self.mouse.blank();
        self.typed = false;
        // A key held down repeats, after a while.
        if self.repeat != 0xFF {
            self.repeating += 1;
            if self.repeating >= 34 {
                self.repeating = 30;
                self.press(self.repeat);
            }
        }
        self.type_next();
    }
    /// The sound's made in batches, and the disc turns when it's looked at: this brings them up to now.
    pub fn catch_up(&mut self) {
        self.disk.run(self.now);
        if self.disk.steps > 0 {
            let n = std::mem::take(&mut self.disk.steps);
            if self.disc_sound {
                self.sound.knock(self.now, if n & 1 == 0 { 0.06 } else { 0.08 });
            }
        }
        self.sound.run(self.now);
    }
    /// Draws what's been shown so far, because it's about to change.
    #[inline(always)]
    fn show_up(&mut self) {
        let (main, aux) = self.mem.split_at(AUX);
        self.video.catch_up(self.now, &Memory { main, aux });
    }
    fn floating(&self) -> u8 {
        self.mem[self.video.floating(self.now, !self.is_e()) as usize]
    }

    // MARK: The keyboard, and what's on the games socket

    pub fn set_keys(&mut self, k: Keys) -> bool {
        let was = std::mem::replace(&mut self.keys, k);
        let old = !self.is_e();
        for (i, (now, was)) in k.iter().zip(was).enumerate().take(7) {
            let new = now & !was;
            if new != 0 {
                self.repeat = (i << 4) as u8 | new.trailing_zeros() as u8;
                self.repeating = 0;
                self.press(self.repeat);
            }
        }
        if self.repeat != 0xFF && !held(&k, self.repeat) {
            self.repeat = 0xFF;
        }
        let at = |k: &Keys, i: usize| u16::from_le_bytes([k[i], k[i + 1]]);
        let by = |i: usize| at(&k, i).wrapping_sub(at(&was, i)) as i16 as i32;
        if self.hardware.mouse {
            self.mouse.host(by(16), by(18), held(&k, 0x83));
        }
        // (Whether it's just been told to reset: the key does nothing without CONTROL.)
        let reset = |k: &Keys| held(k, 0x75) && (held(k, keys::CONTROL) || old);
        reset(&k) && !reset(&was)
    }
    fn press(&mut self, key: u8) {
        let k = &self.keys;
        if let Some(c) = keys::code(key, held(k, keys::SHIFT), held(k, keys::CONTROL), held(k, keys::CAPS), !self.is_e()) {
            self.latch = c | 0x80;
        }
    }
    fn any_key(&self) -> bool {
        self.typed || self.keys[..7].iter().any(|b| *b != 0)
    }
    fn button(&self, i: usize) -> bool {
        let k = &self.keys;
        match i {
            0 => held(k, 0x80) || held(k, 0x94) || self.is_e() && held(k, 0x73),
            1 => held(k, 0x81) || held(k, 0x95) || self.is_e() && held(k, 0x74),
            _ => held(k, 0x82),
        }
    }
    pub fn paddle(&self, i: usize) -> u8 {
        let k = &self.keys;
        let (low, high) = [(0x90, 0x91), (0x92, 0x93), (0xFF, 0xFF), (0xFF, 0xFF)][i];
        if low == 0xFF { k[12 + i] } else if held(k, low) { 0 } else if held(k, high) { 255 } else { k[12 + i] }
    }

    // MARK: Typing

    /// Types text as if at the keyboard. A \u{1} waits half a second.
    pub fn type_text(&mut self, t: &str) {
        for c in t.chars() {
            if matches!(c, '\u{1}') || keys::ascii(c).is_some() {
                self.typing.push_back(c as u32);
            }
        }
    }
    pub fn is_typing(&self) -> bool {
        !self.typing.is_empty() || self.type_wait > 0
    }
    pub fn stop_typing(&mut self) {
        self.typing.clear();
        self.type_wait = 0;
    }
    /// The next goes in when the last's been taken, and there's been a moment to do something about it.
    fn type_next(&mut self) {
        if self.type_wait > 0 {
            self.type_wait -= 1;
            return;
        }
        if self.typing.is_empty() || self.latch & 0x80 != 0 {
            return;
        }
        match self.typing.pop_front().and_then(char::from_u32) {
            Some('\u{1}') => self.type_wait = 30,
            Some(c) => {
                if let Some(c) = keys::ascii(c) {
                    self.latch = if self.is_e() { c } else { c.to_ascii_uppercase() } | 0x80;
                    self.typed = true;
                    // (The line's run after RETURN.)
                    self.type_wait = if c == 13 { 3 } else { 0 };
                }
            }
            None => {}
        }
    }

    // MARK: Memory

    pub fn remap(&mut self) {
        let (b, on, e) = (self.banks, self.video.on, self.is_e());
        let aux = |yes: bool| if yes && e { AUX } else { 0 };
        for page in 0..256usize {
            let at = page << 8;
            let (r, w) = match page {
                0..=1 => (at + aux(b.altzp), at + aux(b.altzp)),
                0x02..=0xBF => {
                    // (80STORE takes the parts that show, and page 2's switch chooses.)
                    let own = on.store80 && (matches!(page, 4..=7) || on.hires && matches!(page, 0x20..=0x3F));
                    if own { (at + aux(on.page2), at + aux(on.page2)) } else { (at + aux(b.ramrd), at + aux(b.ramwrt)) }
                }
                0xC0..=0xCF => {
                    let internal = e && match page {
                        0xC1..=0xC2 | 0xC4..=0xC7 => b.intcxrom,
                        // (Touching $C300 and $CFFF does something, so those go the long way.)
                        0xC8..=0xCE => b.intcxrom || b.intc8rom,
                        _ => false,
                    };
                    (if internal { ROM + at - 0xC000 } else { IO as usize }, IO as usize)
                }
                _ => {
                    let ram = at + aux(b.altzp) - if page < 0xE0 && !b.bank2 { 0x1000 } else { 0 };
                    (if b.lcread { ram } else { ROM + at - 0xC000 }, if b.lcwrite { ram } else { NOWHERE })
                }
            };
            (self.reads[page], self.writes[page]) = (r as u32, w as u32);
        }
    }
    /// What a read gets.
    pub fn place(&self, a: u16) -> Place {
        let page = a >> 8;
        match self.reads[page as usize] as usize {
            m if m == IO as usize => match page {
                0xC0 => Place::Io,
                0xC1..=0xC7 => match page as u8 & 7 {
                    3 if self.is_e() && !(self.banks.slotc3rom && !self.banks.intcxrom) => Place::Rom,
                    s if self.slot_there(s as usize) => Place::Slot(s),
                    _ => Place::Nothing,
                },
                _ if self.is_e() && (self.banks.intcxrom || self.banks.intc8rom) => Place::Rom,
                _ => Place::Nothing,
            },
            m if m >= ROM => Place::Rom,
            m if m >= AUX => if page >= 0xD0 { Place::AuxCard } else { Place::Aux },
            _ => if page >= 0xD0 { Place::MainCard } else { Place::Main },
        }
    }
    fn slot_there(&self, s: usize) -> bool {
        let h = &self.hardware;
        match s {
            1 => h.printer,
            2 => h.mouse,
            4 => h.mockingboard,
            5 => h.clock,
            6 => true,
            7 => self.card.there,
            _ => false,
        }
    }
    fn slot_rom(&self, a: u16) -> u8 {
        let s = a as usize >> 8 & 7;
        if !self.slot_there(s) {
            return self.floating();
        }
        let i = a as usize & 0xFF;
        match s {
            1 | 5 => firmware(s)[i],
            2 => self.roms.mouse[i],
            4 => self.board.peek(a, &self.sound),
            6 => self.roms.disk[i],
            _ => self.roms.hard[i],
        }
    }

    /// Reads I/O without disturbing it.
    fn io_peek(&self, a: u16) -> u8 {
        if a >= 0xC100 {
            return match self.place(a) {
                Place::Rom => self.mem[ROM + a as usize - 0xC000],
                Place::Slot(_) => self.slot_rom(a),
                _ => self.floating(),
            };
        }
        let (b, on, e) = (&self.banks, &self.video.on, self.is_e());
        let flag = |v: bool| (v as u8) << 7;
        let r = a as u8;
        match r {
            0x00..=0x0F => self.latch,
            0x10..=0x1F if !e => self.latch,
            0x10..=0x1F => self.latch & 0x7F | flag(match r {
                0x10 => self.any_key(),
                0x11 => b.bank2,
                0x12 => b.lcread,
                0x13 => b.ramrd,
                0x14 => b.ramwrt,
                0x15 => b.intcxrom,
                0x16 => b.altzp,
                0x17 => b.slotc3rom,
                0x18 => on.store80,
                // (It's 0 while the beam goes back.)
                0x19 => !self.video.blanking(self.now),
                0x1A => on.text,
                0x1B => on.mixed,
                0x1C => on.page2,
                0x1D => on.hires,
                0x1E => on.alt,
                _ => on.col80,
            }),
            0x60 | 0x68 => self.floating() & 0x7F | flag(self.cassette),
            0x61..=0x63 | 0x69..=0x6B => self.floating() & 0x7F | flag(self.button((r & 7) as usize - 1)),
            0x64..=0x67 | 0x6C..=0x6F => self.floating() & 0x7F | flag(self.now < self.paddles[(r & 3) as usize]),
            0x7E if e => self.floating() & 0x7F | flag(!b.ioudis),
            0x7F if e => self.floating() & 0x7F | flag(on.dhires),
            0x90..=0x9F if self.hardware.printer => flag(self.printer.quiet),
            0xA0..=0xAF if self.hardware.mouse => self.mouse.register(),
            0xD0..=0xDF if self.hardware.clock => self.clock.peek(),
            0xE0..=0xEF => self.disk.peek(r & 15).unwrap_or(self.floating()),
            0xF0..=0xFF if self.card.there => match r & 15 {
                0 | 1 | 8 => self.card.answer,
                9 => self.card.count as u8,
                10 => (self.card.count >> 8) as u8,
                11 => self.hard.iter().flatten().count() as u8,
                n => self.card.regs[n as usize],
            },
            _ => self.floating(),
        }
    }

    /// What happens at an address in I/O whichever way it's touched.
    fn touch(&mut self, a: u16, write: bool) {
        let r = a as u8;
        let e = self.is_e();
        match r {
            0x10 => self.latch &= 0x7F,
            0x11..=0x1F if write || !e => self.latch &= 0x7F,
            0x20..=0x2F => self.cassette = !self.cassette,
            0x30..=0x3F => self.sound.click(self.now),
            0x50..=0x57 => {
                self.show_up();
                let (on, yes) = (&mut self.video.on, r & 1 != 0);
                match r >> 1 & 3 {
                    0 => on.text = yes,
                    1 => on.mixed = yes,
                    2 => on.page2 = yes,
                    _ => on.hires = yes,
                }
                if r >= 0x54 && self.video.on.store80 {
                    self.remap();
                }
            }
            0x58..=0x5F => {
                self.annunciators[(r >> 1 & 3) as usize] = r & 1 != 0;
                if r >= 0x5E && e {
                    self.show_up();
                    self.video.on.dhires = r & 1 == 0;
                }
            }
            0x70..=0x7F => {
                for i in 0..4 {
                    // (One that's still running isn't started again.)
                    if self.now >= self.paddles[i] {
                        self.paddles[i] = self.now + self.paddle(i) as u64 * 11 + 8;
                    }
                }
                if write && e && r >= 0x7E {
                    self.banks.ioudis = r == 0x7E;
                }
            }
            0x80..=0x8F => {
                let b = &mut self.banks;
                b.bank2 = r & 8 == 0;
                b.lcread = matches!(r & 3, 0 | 3);
                if r & 1 == 0 {
                    (b.lcwrite, b.prewrite) = (false, false);
                } else if write {
                    b.prewrite = false;
                } else {
                    b.lcwrite |= b.prewrite;
                    b.prewrite = true;
                }
                self.remap();
            }
            _ => {}
        }
    }

    #[inline(never)]
    fn io_read(&mut self, a: u16) -> u8 {
        if a >= 0xC100 {
            return self.outer(a, None);
        }
        let r = a as u8;
        match r {
            0xD0 if self.hardware.clock => return self.clock.read(),
            0xE0..=0xEF => {
                self.disk.run(self.now);
                let v = self.disk.access(r & 15, None, self.now);
                return v.unwrap_or_else(|| self.floating());
            }
            0xF0 | 0xF8 if self.card.there => {
                self.card.answer = if r == 0xF0 { self.hard_command() } else { self.smart_port() };
                return self.card.answer;
            }
            _ => {}
        }
        let v = self.io_peek(a);
        self.touch(a, false);
        v
    }
    #[inline(never)]
    fn io_write(&mut self, a: u16, v: u8) {
        if a >= 0xC100 {
            self.outer(a, Some(v));
            return;
        }
        let r = a as u8;
        match r {
            0x00..=0x0F if self.is_e() => {
                self.show_up();
                let yes = r & 1 != 0;
                let (b, on) = (&mut self.banks, &mut self.video.on);
                match r >> 1 {
                    0 => on.store80 = yes,
                    1 => b.ramrd = yes,
                    2 => b.ramwrt = yes,
                    3 => b.intcxrom = yes,
                    4 => b.altzp = yes,
                    5 => b.slotc3rom = yes,
                    6 => on.col80 = yes,
                    _ => on.alt = yes,
                }
                if r < 0x0C {
                    self.remap();
                }
            }
            0x90 if self.hardware.printer => self.printer.write(v),
            0xA0..=0xAF if self.hardware.mouse => {
                self.show_up();
                self.mouse.write(a, v, &mut self.mem[..AUX]);
            }
            0xD1 if self.hardware.clock => {
                let hz = self.hz();
                self.clock.latch(self.now, hz);
            }
            0xE0..=0xEF => {
                self.disk.run(self.now);
                self.disk.access(r & 15, Some(v), self.now);
            }
            0xF0..=0xFF => self.card.regs[r as usize & 15] = v,
            _ => self.touch(a, true),
        }
    }
    /// $C100 to $CFFF: the cards' ROMs and the IIe's own.
    fn outer(&mut self, a: u16, v: Option<u8>) -> u8 {
        let page = a >> 8;
        let e = self.is_e();
        let r = match page {
            0xC4 if self.hardware.mockingboard && !(e && self.banks.intcxrom) => {
                match v {
                    Some(v) => self.board.write(a, v, &mut self.sound, self.now),
                    None => return self.board.read(a, &self.sound),
                }
                0
            }
            _ if v.is_none() => self.io_peek(a),
            _ => 0,
        };
        if e {
            if page == 0xC3 && !self.banks.slotc3rom && !self.banks.intc8rom {
                self.banks.intc8rom = true;
                self.remap();
            } else if a == 0xCFFF && self.banks.intc8rom {
                self.banks.intc8rom = false;
                self.remap();
            }
        }
        r
    }

    // MARK: The hard disc

    /// The card has the bus for a while.
    fn hold(&mut self, cycles: u32) {
        for _ in 0..cycles {
            self.tick();
        }
        self.card.busy_until = self.now + self.hz() as u64 / 8;
    }
    fn fetch_block(&mut self, from: u16) -> [u8; hard::BLOCK] {
        std::array::from_fn(|i| self.peek(from.wrapping_add(i as u16)))
    }
    fn hard_block(&mut self, drive: usize, command: u8, buffer: u16, block: usize) -> u8 {
        self.card.count = 0;
        let Some(d) = self.hard.get(drive).and_then(|d| d.as_ref()) else { return hard::NOTHING };
        if matches!(command, 1 | 2) && block >= d.count {
            return hard::IO_ERROR;
        }
        self.card.writing = false;
        match command {
            0 => {
                self.card.count = d.count.min(65535) as u16;
                return if d.protected { hard::PROTECTED } else { 0 };
            }
            1 => {
                let b: [u8; hard::BLOCK] = d.read(block).unwrap().try_into().unwrap();
                self.hold(512);
                for (i, v) in b.into_iter().enumerate() {
                    self.put(buffer.wrapping_add(i as u16), v);
                }
            }
            2 | 3 if d.protected => return hard::PROTECTED,
            2 => {
                let b = self.fetch_block(buffer);
                self.hold(512);
                self.hard[drive].as_mut().unwrap().write(block, &b);
                self.card.writing = true;
            }
            3 => return 0,
            _ => return hard::IO_ERROR,
        }
        self.card.count = 512;
        0
    }
    /// ProDOS's own call.
    fn hard_command(&mut self) -> u8 {
        let r = self.card.regs;
        self.hard_block((r[3] >> 7) as usize, r[2], u16::from_le_bytes([r[4], r[5]]), u16::from_le_bytes([r[6], r[7]]) as usize)
    }
    /// The SmartPort's, with a list of parameters.
    fn smart_port(&mut self) -> u8 {
        let r = self.card.regs;
        let list = u16::from_le_bytes([r[4], r[5]]);
        let p: [u8; 9] = std::array::from_fn(|i| self.peek(list.wrapping_add(i as u16)));
        let (unit, buffer) = (p[1] as usize, u16::from_le_bytes([p[2], p[3]]));
        let block = p[4] as usize | (p[5] as usize) << 8 | (p[6] as usize) << 16;
        self.card.count = 0;
        const COUNTS: [u8; 10] = [3, 3, 3, 1, 3, 1, 1, 1, 4, 4];
        match COUNTS.get(r[2] as usize) {
            None => return 0x01,
            Some(n) if *n != p[0] => return 0x04,
            _ => {}
        }
        let units = self.hard.iter().flatten().count();
        match r[2] {
            0 => {
                let out: Vec<u8> = if unit == 0 {
                    if p[4] != 0 {
                        return 0x21;
                    }
                    vec![units as u8, 0xFF, 0, 0, 0, 0, 0, 0]
                } else {
                    // (A drive with nothing in's there, but not online.)
                    let Some(d) = self.hard.get(unit - 1) else { return hard::NOTHING };
                    let n = d.as_ref().map_or(0, |d| d.count) as u32;
                    let s = 0xE8 | (d.is_some() as u8) << 4 | (d.as_ref().is_some_and(|d| d.protected) as u8) << 2;
                    let mut o = vec![s, n as u8, (n >> 8) as u8, (n >> 16) as u8];
                    match p[4] {
                        0 => {}
                        3 => {
                            o.push(9);
                            o.extend(b"HARD DISC       ");
                            o.extend([2, 0x20, 1, 0]);
                        }
                        _ => return 0x21,
                    }
                    o
                };
                for (i, v) in out.iter().enumerate() {
                    self.put(buffer.wrapping_add(i as u16), *v);
                }
                self.card.count = out.len() as u16;
                0
            }
            1 | 2 if unit > 0 => self.hard_block(unit - 1, r[2], buffer, block),
            3 if unit > 0 => self.hard_block(unit - 1, 3, 0, 0),
            4 => if p[4] == 0 { 0 } else { 0x21 },
            5 => 0,
            1..=3 => 0x11,
            _ => 0x01,
        }
    }

    /// What the processor sees.
    #[inline(always)]
    pub fn peek(&self, a: u16) -> u8 {
        match self.reads[a as usize >> 8] {
            IO => self.io_peek(a),
            m => self.mem[m as usize + (a as usize & 0xFF)],
        }
    }
    #[inline(always)]
    fn look(&mut self, a: u16) -> u8 {
        match self.reads[a as usize >> 8] {
            IO => self.io_read(a),
            m => self.mem[m as usize + (a as usize & 0xFF)],
        }
    }
    #[inline(always)]
    fn put(&mut self, a: u16, v: u8) {
        let page = a as usize >> 8;
        if SHOWS[page] {
            self.show_up();
        }
        match self.writes[page] {
            IO => self.io_write(a, v),
            m => self.mem[m as usize + (a as usize & 0xFF)] = v,
        }
    }
    /// Changes memory as the processor would.
    pub fn poke(&mut self, a: u16, v: u8) {
        self.put(a, v);
    }

    /// Any memory there is: 0 to $FFFF as the processor sees it, $10000 up all the main memory, $20000 up the auxiliary,
    /// $30000 the machine's ROM ($C000 up), and $34000 the characters, eight bytes each. (In each memory $C000 is the
    /// language card's bank 1, and $D000 its bank 2.)
    pub fn peek_any(&self, a: u32) -> u8 {
        let i = a as usize;
        match a {
            0..=0xFFFF => self.peek(a as u16),
            0x1_0000..=0x3_3FFF => self.mem[i - 0x1_0000],
            0x3_4000..=0x3_57FF => self.video.glyphs[(i - 0x3_4000) >> 3][i & 7],
            _ => 0xFF,
        }
    }
    pub fn poke_any(&mut self, a: u32, v: u8) -> bool {
        match a {
            0..=0xFFFF => self.poke(a as u16, v),
            0x1_0000..=0x2_FFFF => {
                self.show_up();
                self.mem[a as usize - 0x1_0000] = v;
            }
            _ => return false,
        }
        true
    }
    pub fn word(&self, a: u16) -> u16 {
        u16::from_le_bytes([self.mem[a as usize], self.mem[a.wrapping_add(1) as usize]])
    }

    #[inline(never)]
    fn note(&mut self, address: u16, value: u8, was: u8, write: bool) {
        if let Some(w) = &mut self.watch {
            if w.marks[address as usize] & if write { WATCH_WRITE } else { WATCH_READ } != 0 {
                w.hits.push(Access { address, value, was, write });
            }
        }
    }
}

impl cpu::Bus for Bus {
    #[inline(always)]
    fn fetch(&mut self, a: u16) -> u8 {
        self.tick();
        self.look(a)
    }
    #[inline(always)]
    fn read(&mut self, a: u16) -> u8 {
        self.tick();
        let v = self.look(a);
        if self.watch.is_some() {
            self.note(a, v, v, false);
        }
        v
    }
    #[inline(always)]
    fn idle(&mut self, a: u16) {
        self.tick();
        self.look(a);
    }
    #[inline(always)]
    fn write(&mut self, a: u16, v: u8) {
        self.tick();
        if self.watch.is_some() {
            self.note(a, v, self.peek(a), true);
        }
        self.put(a, v);
    }
    #[inline(always)]
    fn waiting(&self, ago: u32) -> (bool, bool) {
        (self.irqs >> ago & 1 != 0, false)
    }
    fn take_nmi(&mut self) {}
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Stop {
    /// It ran for as long as it was asked.
    Done,
    Frame,
    Debugger,
}

pub struct Apple2 {
    pub cpu: Cpu,
    pub bus: Bus,
}

const MAGIC: &[u8; 8] = b"MACA2\x00\x01\x00";

impl Default for Apple2 {
    fn default() -> Apple2 {
        Apple2::new()
    }
}

impl Apple2 {
    pub fn new() -> Apple2 {
        let mut c = Apple2 { cpu: Cpu::default(), bus: Bus::new() };
        c.power_cycle();
        c
    }

    /// Off and on again: memory's forgotten, and comes back in stripes, as the chips do.
    pub fn power_cycle(&mut self) {
        let b = &mut self.bus;
        for (i, v) in b.mem[..ROM].iter_mut().enumerate() {
            *v = if i & 2 != 0 { 0xFF } else { 0 };
        }
        // (The autostart ROM looks here for whether it's been on. These two never happen to be right.)
        b.mem[0x3F3] = 0;
        b.mem[0x3F4] = 0;
        let rom = b.roms.machine[b.hardware.model as usize].clone();
        if rom.len() == 0x4000 {
            b.mem[ROM..NOWHERE].copy_from_slice(&rom);
        } else {
            b.mem[ROM..NOWHERE].fill(0xFF);
        }
        let (frames, monitor) = (b.video.frames, b.video.monitor);
        b.video = Video::new(b.hardware.pal, b.roms.glyphs(b.hardware.model));
        (b.video.frames, b.video.monitor) = (frames, monitor);
        b.video.blank_at = b.now;
        b.event = b.now + b.video.frame_cycles() as u64;
        b.banks = Banks { bank2: true, lcwrite: true, ..Banks::default() };
        b.annunciators = [false; 4];
        b.latch = 0;
        b.paddles = [0; 4];
        b.repeat = 0xFF;
        b.cassette = false;
        b.card = Card { there: b.hard.iter().any(|d| d.is_some()), ..Card::default() };
        b.disk.power(b.now);
        let hz = b.hz();
        b.sound.run(b.now);
        b.sound.restart(b.now, hz);
        self.cpu = Cpu { chip: if b.hardware.model == Model::Enhanced { Chip::Cmos } else { Chip::Nmos }, ..Cpu::default() };
        self.reset();
    }
    pub fn reset(&mut self) {
        self.bus.reset();
        self.cpu.reset();
    }

    /// False if there's no ROM for that model.
    pub fn set_hardware(&mut self, h: Hardware, roms: Roms) -> Result<(), String> {
        if roms.machine[h.model as usize].len() != 0x4000 {
            return Err(format!("There’s no ROM for an {}: add one of your own in the ROMs window.", h.model.title()));
        }
        (self.bus.hardware, self.bus.roms) = (h, roms);
        self.power_cycle();
        Ok(())
    }

    pub fn set_keys(&mut self, k: Keys) {
        if self.bus.set_keys(k) {
            self.reset();
        }
    }

    #[inline(always)]
    pub fn step(&mut self) {
        self.cpu.step(&mut self.bus);
    }

    /// Runs until a time, or until a frame ends if asked.
    pub fn run(&mut self, target: u64, frame: bool) -> Stop {
        while self.bus.now < target {
            self.cpu.step(&mut self.bus);
            if self.bus.video.frame_ready {
                self.bus.video.frame_ready = false;
                if frame {
                    return Stop::Frame;
                }
            }
        }
        Stop::Done
    }

    pub fn seconds(&self) -> f64 {
        self.bus.now as f64 / self.bus.hz() as f64
    }
    /// Waiting on something slow that nobody would mind hurrying: a disc, or typing.
    pub fn is_loading(&self) -> bool {
        let b = &self.bus;
        b.disk.spinning(b.now) || b.is_typing() || b.now < b.card.busy_until
    }

    // MARK: Discs

    pub fn insert_disc(&mut self, drive: usize, d: Option<Disc>) {
        self.bus.catch_up();
        self.bus.disk.insert(drive & 1, d);
    }
    pub fn insert_hard(&mut self, drive: usize, d: Option<Blocks>) {
        self.bus.card.there |= d.is_some();
        self.bus.hard[drive & 1] = d;
    }

    // MARK: States

    fn sync(&mut self, s: &mut State) {
        self.cpu.sync(s);
        let b = &mut self.bus;
        b.now.sync(s);
        b.event.sync(s);
        s.bytes(&mut b.mem[..ROM]);
        b.banks.sync(s);
        b.video.sync(s);
        b.sound.sync(s);
        b.board.sync(s);
        b.disk.sync(s);
        b.card.sync(s);
        b.mouse.sync(s);
        b.printer.sync(s);
        b.clock.sync(s);
        b.annunciators.sync(s);
        b.latch.sync(s);
        b.keys.sync(s);
        b.repeat.sync(s);
        b.repeating.sync(s);
        b.paddles.sync(s);
        s.deque(&mut b.typing, 1 << 20);
        b.type_wait.sync(s);
        b.typed.sync(s);
        b.cassette.sync(s);
        b.irqs.sync(s);
    }

    /// What the machine is, ahead of what it's doing: a state only fits the same one.
    fn sync_kind(h: &mut Hardware, marks: &mut [u32; 5], s: &mut State) {
        let mut m = h.model as u8;
        m.sync(s);
        h.model = crate::roms::MODELS[m as usize & 3].2;
        for x in [&mut h.pal, &mut h.mockingboard, &mut h.mouse, &mut h.printer, &mut h.clock] {
            x.sync(s);
        }
        marks.sync(s);
    }

    pub fn save_state(&mut self) -> Vec<u8> {
        let mut s = State::saver();
        self.bus.catch_up();
        s.bytes(&mut MAGIC.clone());
        let model = self.bus.hardware.model;
        Apple2::sync_kind(&mut self.bus.hardware.clone(), &mut self.bus.roms.marks(model), &mut s);
        self.sync(&mut s);
        s.finish()
    }

    pub fn load_state(&mut self, d: &[u8]) -> Result<(), String> {
        if !d.starts_with(MAGIC) {
            return Err(if d.starts_with(b"MACA2") { "That state’s from another version of MacApple2." } else { "That isn’t a MacApple2 state." }.into());
        }
        // A damaged one shouldn't leave the machine half changed.
        let before = self.save_state();
        if let Err(e) = self.restore(&d[8..]) {
            let _ = self.restore(&before[8..]);
            return Err(e);
        }
        Ok(())
    }
    fn restore(&mut self, d: &[u8]) -> Result<(), String> {
        let mut s = State::loader(d);
        let (mut h, mut marks) = (Hardware::default(), [0; 5]);
        Apple2::sync_kind(&mut h, &mut marks, &mut s);
        if s.failed() {
            return Err("That state’s damaged.".into());
        }
        let b = &mut self.bus;
        let ours = b.roms.marks(h.model);
        if marks != ours {
            // The bundled ones are always to hand.
            let own = Roms::default();
            let theirs = own.marks(h.model);
            if let Some(i) = (0..5).find(|i| marks[*i] != ours[*i] && marks[*i] != theirs[*i]) {
                return Err(format!("It was saved with a different {}: choose the same one in the ROMs window.", ["machine ROM", "character ROM", "Disk II ROM", "hard disc ROM", "mouse ROM"][i]));
            }
            let (m, c) = (h.model as usize, h.model.is_e() as usize);
            let r = &mut b.roms;
            for (i, (a, o)) in [(&mut r.machine[m], &own.machine[m]), (&mut r.characters[c], &own.characters[c]), (&mut r.disk, &own.disk), (&mut r.hard, &own.hard), (&mut r.mouse, &own.mouse)].into_iter().enumerate() {
                if marks[i] != ours[i] {
                    *a = o.clone();
                }
            }
        }
        if h != b.hardware || marks != ours {
            // (Time goes on, for whoever's counting samples.)
            b.hardware = h;
            self.power_cycle();
        }
        self.bus.catch_up();
        self.sync(&mut s);
        let b = &mut self.bus;
        let hz = b.hz();
        b.sound.restart(b.now, hz);
        b.video.frame_ready = false;
        b.video.stale();
        b.disk.settle();
        let ok = s.complete() && b.video.sound(b.now) && b.event > b.now && b.event - b.now <= b.video.frame_cycles() as u64;
        if !ok {
            b.video.blank_at = b.now;
            b.event = b.now + b.video.frame_cycles() as u64;
            b.video.drawn = 0;
            return Err("That state’s damaged.".into());
        }
        b.remap();
        Ok(())
    }

    /// Something for whoever's holding one of its discs: it's cheap to copy.
    pub fn discs(&self) -> [Option<Disc>; 2] {
        self.bus.disk.discs()
    }
    pub fn share(&self) -> Arc<([Option<Disc>; 2], [Option<Blocks>; 2])> {
        Arc::new((self.discs(), self.bus.hard.clone()))
    }
}
