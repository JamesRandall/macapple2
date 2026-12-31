//! The Disk II: its controller's switches, the register the bits go through, the arm, and what's going past the head.
//!
//! The controller's little state machine is followed for what it does to the register with each bit, not step by step.

use crate::disc::Disc;
use crate::state::{State, Sync};

/// The motor goes on for a second after it's told to stop.
const COASTING: u64 = 1_000_000;

#[derive(Default)]
pub struct Drive {
    disc: Option<Disc>,
    /// Where the arm is, in quarters of a track.
    pub quarter: u8,
    at: u32,
    /// How far into a bit it is, in eighths of a cycle.
    part: u32,
    /// The last few bits as they came.
    window: u8,
}

pub struct Disk2 {
    pub drives: [Drive; 2],
    pub selected: usize,
    pub on: bool,
    stops: u64,
    phases: u8,
    q6: bool,
    q7: bool,
    /// The register, and whether the bit that starts the next byte's been seen.
    pub data: u8,
    begun: bool,
    now: u64,
    chance: u32,
    wrote: bool,
    /// When it last wrote, for the light.
    pub written: u64,
    /// How many times the arm's moved since somebody last asked.
    pub steps: u32,
}
impl Default for Disk2 {
    fn default() -> Disk2 {
        Disk2 { drives: Default::default(), selected: 0, on: false, stops: 0, phases: 0, q6: false, q7: false, data: 0, begun: false, now: 0, chance: 0x2545_F491, wrote: false, written: 0, steps: 0 }
    }
}

fn random(s: &mut u32) -> u32 {
    *s ^= *s << 13;
    *s ^= *s >> 17;
    *s ^= *s << 5;
    *s
}

impl Disk2 {
    pub fn power(&mut self, now: u64) {
        let drives = std::mem::take(&mut self.drives);
        *self = Disk2 { drives, now, ..Disk2::default() };
    }
    pub fn reset(&mut self, now: u64) {
        self.run(now);
        self.end_write();
        if self.on {
            self.stops = now + COASTING;
        }
        (self.on, self.selected, self.phases, self.q6, self.q7) = (false, 0, 0, false, false);
    }
    pub fn insert(&mut self, i: usize, d: Option<Disc>) {
        self.end_write();
        self.drives[i].disc = d;
        self.drives[i].fit();
    }
    pub fn disc(&self, i: usize) -> Option<&Disc> {
        self.drives[i].disc.as_ref()
    }
    /// To change from outside.
    pub fn disc_mut(&mut self, i: usize) -> Option<&mut Disc> {
        self.drives[i].disc.as_mut()
    }
    pub fn discs(&self) -> [Option<Disc>; 2] {
        [self.drives[0].disc.clone(), self.drives[1].disc.clone()]
    }
    pub fn settle(&mut self) {
        self.drives.iter_mut().for_each(|d| d.fit());
    }
    pub fn spinning(&self, now: u64) -> bool {
        self.on || now < self.stops
    }
    /// Its light, whether it's turning, and whether it's writing.
    pub fn lights(&self, i: usize, now: u64) -> (bool, bool, bool) {
        let on = self.selected == i && self.spinning(now);
        (on, on, on && self.written > 0 && now < self.written + 200_000)
    }

    /// The disc turns.
    #[inline]
    pub fn run(&mut self, now: u64) {
        if now > self.now {
            if self.spinning(self.now) {
                self.turn(now);
            }
            self.now = now;
        }
    }
    #[inline(never)]
    fn turn(&mut self, now: u64) {
        let mut left = if self.on { now - self.now } else { now.min(self.stops) - self.now } as u32;
        if self.q6 && !self.q7 {
            // It's looking at whether the disc's protected, which comes in at the top.
            let p = self.protected();
            for _ in 0..left.min(4) {
                self.data = self.data >> 2 | if p { 0xC0 } else { 0 };
            }
            self.begun = false;
        }
        let d = &mut self.drives[self.selected];
        let q = d.quarter as usize;
        let writing = self.q7;
        let cell = d.disc.as_ref().map_or(32, |d| if writing { 32 } else { d.timing as u32 });
        if writing && d.disc.as_ref().is_some_and(|d| !d.protected) {
            let t = d.disc.as_mut().unwrap().track_mut(q);
            self.wrote = true;
            loop {
                let need = (cell - d.part.min(cell)).div_ceil(8);
                if left < need {
                    d.part += left * 8;
                    return;
                }
                left -= need;
                d.part = d.part + need * 8 - cell;
                t.set(d.at as usize, self.data >> 7);
                self.data <<= 1;
                d.at = if d.at as usize + 1 >= t.count { 0 } else { d.at + 1 };
            }
        }
        let t = d.disc.as_ref().and_then(|d| d.track(q));
        let sense = self.q6;
        loop {
            let need = (cell - d.part.min(cell)).div_ceil(8);
            if left < need {
                d.part += left * 8;
                return;
            }
            left -= need;
            d.part = d.part + need * 8 - cell;
            let raw = match t {
                Some(t) => {
                    d.at = if d.at as usize + 1 >= t.count { 0 } else { d.at + 1 };
                    t.bit(d.at as usize)
                }
                None => 0,
            };
            d.window = d.window << 1 | raw;
            // (With nothing to go on for a while, the amplifier turns up until it hears things.)
            let bit = if d.window & 15 != 0 { d.window >> 1 & 1 } else { (random(&mut self.chance) % 10 < 3) as u8 };
            if writing || sense {
                continue;
            }
            // A byte's done when its top bit is on. It stays while the next one's first bit comes, and goes with the second.
            if self.data & 0x80 == 0 {
                self.data = self.data << 1 | bit;
            } else if self.begun {
                (self.data, self.begun) = (2 | bit, false);
            } else {
                self.begun = bit != 0;
            }
        }
    }
    fn protected(&self) -> bool {
        self.drives[self.selected].disc.as_ref().is_some_and(|d| d.protected)
    }
    fn end_write(&mut self) {
        if self.wrote {
            self.wrote = false;
            self.written = self.now;
            if let Some(d) = &mut self.drives[self.selected].disc {
                d.writes += 1;
            }
        }
    }

    /// The register, at the addresses it can be read from.
    pub fn peek(&self, r: u8) -> Option<u8> {
        (r & 1 == 0).then_some(self.data)
    }
    /// One of its sixteen addresses is touched, with what's written if anything is. Call `run` first.
    pub fn access(&mut self, r: u8, v: Option<u8>, now: u64) -> Option<u8> {
        match r {
            0..=7 => {
                let p = 1 << (r >> 1);
                self.phases = if r & 1 != 0 { self.phases | p } else { self.phases & !p };
                if self.spinning(now) {
                    self.pull();
                }
            }
            8 => if self.on {
                self.on = false;
                self.stops = now + COASTING;
            },
            9 => {
                self.on = true;
                self.pull();
            }
            10 | 11 => {
                self.end_write();
                self.selected = (r & 1) as usize;
            }
            12 | 13 => self.q6 = r & 1 != 0,
            _ => {
                let was = self.q7;
                self.q7 = r & 1 != 0;
                if self.q7 && !was {
                    // (Bits go out in the middle of the time between one byte being put in and the next.)
                    self.drives[self.selected].part = 16;
                } else if was && !self.q7 {
                    self.end_write();
                    self.begun = false;
                }
            }
        }
        if let (Some(v), true, true) = (v, self.q6, self.q7) {
            self.data = v;
        }
        self.peek(r)
    }

    /// The arm goes to where the magnets that are on hold it.
    fn pull(&mut self) {
        // Each magnet's at a half track, and two next to each other hold it between them.
        let rest = match self.phases {
            0b0001 | 0b1011 => 0,
            0b0011 => 1,
            0b0010 | 0b0111 => 2,
            0b0110 => 3,
            0b0100 | 0b1110 => 4,
            0b1100 => 5,
            0b1000 | 0b1101 => 6,
            0b1001 => 7,
            _ => return,
        };
        let d = &mut self.drives[self.selected];
        let by = (rest - d.quarter as i32 + 4).rem_euclid(8) - 4;
        // (One that's exactly opposite pulls it neither way.)
        if by == 0 || by == -4 {
            return;
        }
        let to = (d.quarter as i32 + by).clamp(0, 159) as u8;
        self.steps += 1;
        if to != d.quarter {
            let count = |q: u8| d.disc.as_ref().and_then(|x| x.track(q as usize)).map_or(50_000, |t| t.count as u64);
            d.at = (d.at as u64 * count(to) / count(d.quarter)) as u32;
            d.quarter = to;
        }
        d.fit();
    }

    pub fn sync(&mut self, s: &mut State) {
        self.end_write();
        for d in &mut self.drives {
            d.quarter.sync(s);
            d.at.sync(s);
            d.part.sync(s);
            d.window.sync(s);
        }
        self.selected.sync(s);
        self.selected &= 1;
        self.on.sync(s);
        self.stops.sync(s);
        self.phases.sync(s);
        self.q6.sync(s);
        self.q7.sync(s);
        self.data.sync(s);
        self.begun.sync(s);
        self.now.sync(s);
        self.chance.sync(s);
        self.written.sync(s);
    }
}

impl Drive {
    /// Keeps the head somewhere there is.
    fn fit(&mut self) {
        self.quarter = self.quarter.min(159);
        self.part = self.part.min(64);
        let n = self.disc.as_ref().and_then(|d| d.track(self.quarter as usize)).map_or(50_000, |t| t.count as u32);
        self.at %= n.max(1);
    }
}
