//! What it sounds like: the speaker, which a program clicks, and a Mockingboard's two AY-3-8913s.
//!
//! Every change of level goes in at the moment it happens, as a step with nothing in it above what the output can
//! carry, so a speaker clicked faster than anyone can hear makes the sound that was meant and no others.

use crate::state::{State, Sync};
use crate::sync_fields;
use std::sync::OnceLock;

pub const RATE: u32 = 44_100;
/// How many samples a step's spread over, and how finely it's placed.
const TAPS: usize = 16;
const PHASES: usize = 64;
/// Samples waiting to be made: more than there are in half a second.
const ROOM: usize = 1 << 15;

fn steps() -> &'static [[f32; TAPS]; PHASES] {
    static T: OnceLock<[[f32; TAPS]; PHASES]> = OnceLock::new();
    T.get_or_init(|| {
        std::array::from_fn(|p| {
            let mut t: [f32; TAPS] = std::array::from_fn(|i| {
                // A windowed sinc, cut off at 0.42 of the rate: its average across the sample, as they'll be added up.
                let x = i as f64 - (TAPS / 2 - 1) as f64 - p as f64 / PHASES as f64;
                (0..16).map(|k| {
                    let x = x + (k as f64 + 0.5) / 16.0 - 0.5;
                    let a = std::f64::consts::PI * 0.84 * x;
                    let s = if a == 0.0 { 1.0 } else { a.sin() / a };
                    s * (std::f64::consts::PI * x.clamp(-8.0, 8.0) / TAPS as f64).cos().powi(2)
                }).sum::<f64>() as f32
            });
            let sum: f32 = t.iter().sum();
            t.iter_mut().for_each(|v| *v /= sum);
            t
        })
    })
}

/// One side of the output.
struct Side {
    /// How much it changes at each sample to come, and from which.
    changes: Vec<f32>,
    level: f32,
    /// A speaker doesn't follow a steady level.
    drift: f32,
}
impl Side {
    fn new() -> Side {
        Side { changes: vec![0.0; ROOM + TAPS], level: 0.0, drift: 0.0 }
    }
    #[inline(always)]
    fn step(&mut self, at: usize, phase: usize, by: f32) {
        for (c, t) in self.changes[at..at + TAPS].iter_mut().zip(&steps()[phase]) {
            *c += by * t;
        }
    }
}

/// The three tones, noise and envelope of one chip.
#[derive(Clone, Default)]
pub struct Psg {
    pub regs: [u8; 16],
    pub selected: u8,
    counts: [u16; 3],
    high: [bool; 3],
    noise_count: u8,
    noise: u32,
    env_count: u32,
    env_step: u8,
    env_done: bool,
    /// Steps of eight cycles are counted from here.
    part: u8,
    /// What it was putting out last.
    out: [f32; 3],
}
sync_fields!(Psg { regs, selected, counts, high, noise_count, noise, env_count, env_step, env_done, part });

/// Measured, and not quite logarithmic.
const LEVELS: [f32; 16] = [0.0, 0.0137, 0.0205, 0.0291, 0.0423, 0.0618, 0.0847, 0.1369, 0.1691, 0.2647, 0.3527, 0.4499, 0.5704, 0.6873, 0.8482, 1.0];
/// Bits each register has.
const MASKS: [u8; 16] = [255, 15, 255, 15, 255, 15, 31, 255, 31, 31, 31, 255, 255, 15, 255, 255];

impl Psg {
    pub fn reset(&mut self) {
        *self = Psg { noise: 1, out: self.out, part: self.part, ..Psg::default() };
    }
    pub fn write(&mut self, v: u8) {
        let r = self.selected as usize & 15;
        self.regs[r] = v & MASKS[r];
        if r == 13 {
            (self.env_count, self.env_step, self.env_done) = (0, 0, false);
        }
    }
    pub fn read(&self) -> u8 {
        self.regs[self.selected as usize & 15]
    }
    pub fn period(&self, channel: usize) -> u16 {
        u16::from_le_bytes([self.regs[channel * 2], self.regs[channel * 2 + 1]])
    }
    /// The envelope's level now, 0 to 15.
    pub fn envelope(&self) -> u8 {
        let shape = self.regs[13];
        let (cont, attack, alternate, hold) = (shape & 8 != 0, shape & 4 != 0, shape & 2 != 0, shape & 1 != 0);
        if self.env_done {
            return if cont && attack != alternate && hold { 15 } else { 0 };
        }
        let ramp = self.env_step & 15;
        if attack != (self.env_step & 16 != 0 && cont && alternate) { ramp } else { 15 - ramp }
    }
    /// Whether anything would be heard, whatever its generators do.
    fn silent(&self) -> bool {
        self.regs[8..11].iter().all(|v| *v == 0) && self.out == [0.0; 3]
    }

    /// Eight cycles' worth.
    #[inline(always)]
    fn step(&mut self) {
        for i in 0..3 {
            self.counts[i] += 1;
            if self.counts[i] >= self.period(i).max(1) {
                self.counts[i] = 0;
                self.high[i] = !self.high[i];
            }
        }
        self.noise_count += 1;
        if self.noise_count >= self.regs[6].max(1) * 2 {
            self.noise_count = 0;
            self.noise = self.noise >> 1 | ((self.noise ^ self.noise >> 3) & 1) << 16;
        }
        self.env_count += 1;
        if self.env_count >= u16::from_le_bytes([self.regs[11], self.regs[12]]).max(1) as u32 * 2 {
            self.env_count = 0;
            if !self.env_done {
                self.env_step += 1;
                let shape = self.regs[13];
                if self.env_step == 16 && (shape & 8 == 0 || shape & 1 != 0) {
                    self.env_done = true;
                }
                self.env_step &= 31;
            }
        }
    }
    #[inline(always)]
    fn output(&self, i: usize) -> f32 {
        let mix = self.regs[7] >> i;
        let on = (self.high[i] || mix & 1 != 0) && (self.noise & 1 != 0 || mix & 8 != 0);
        let v = self.regs[8 + i];
        if on { LEVELS[if v & 16 != 0 { self.envelope() } else { v & 15 } as usize] } else { 0.0 }
    }
}

/// The speaker, then the three voices of each of the Mockingboard's chips.
pub const VOICES: usize = 7;

pub struct Sound {
    hz: u32,
    /// How far it's got, and where that is in the samples being made.
    at: u64,
    phase: f64,
    sides: [Side; 2],
    pub speaker: bool,
    pub psg: [Psg; 2],
    /// The chips have been used.
    awake: bool,
    /// A bit for each voice that's not to be heard. (Not part of the machine.)
    pub muted: u8,
    clicked: bool,
    out: f32,
    /// What each voice has been putting out, for meters.
    pub peaks: [f32; VOICES],
    /// 44.1 kHz, left and right in turn.
    pub output: Vec<i16>,
}

impl Sound {
    pub fn new(hz: u32) -> Sound {
        let mut s = Sound { hz, at: 0, phase: 0.0, sides: [Side::new(), Side::new()], speaker: false, psg: Default::default(), awake: false, muted: 0, clicked: false, out: 0.0, peaks: [0.0; VOICES], output: vec![] };
        s.psg.iter_mut().for_each(|p| p.reset());
        s
    }
    pub fn restart(&mut self, now: u64, hz: u32) {
        (self.at, self.hz) = (now, hz);
    }
    /// RESET, which the chips have a line for and the speaker hasn't.
    pub fn reset(&mut self) {
        self.psg.iter_mut().for_each(|p| p.reset());
    }

    /// Puts a change at a time in the samples to come.
    #[inline(always)]
    fn step(sides: &mut [Side; 2], place: f64, by: [f32; 2]) {
        let at = place as usize;
        let phase = ((place - at as f64) * PHASES as f64) as usize;
        for (s, v) in sides.iter_mut().zip(by) {
            if v != 0.0 {
                s.step(at, phase, v);
            }
        }
    }

    /// Brings it up to a time.
    pub fn run(&mut self, now: u64) {
        while self.at < now {
            let n = (now - self.at).min(self.hz as u64 / 4);
            self.part(n as u32);
        }
    }
    fn part(&mut self, cycles: u32) {
        let each = RATE as f64 / self.hz as f64;
        if self.awake {
            for (side, p) in self.psg.iter_mut().enumerate() {
                if p.silent() {
                    // (Its generators go on, but nobody can tell.)
                    p.part = (p.part as u32 + cycles & 7) as u8;
                    continue;
                }
                let mut left = cycles;
                let mut done = 0;
                while left > 0 {
                    let n = (8 - p.part as u32).min(left);
                    left -= n;
                    done += n;
                    p.part += n as u8;
                    if p.part < 8 {
                        break;
                    }
                    p.part = 0;
                    p.step();
                    let mut by = 0.0;
                    for i in 0..3 {
                        let v = if self.muted >> (1 + side * 3 + i) & 1 != 0 { 0.0 } else { p.output(i) };
                        if v != p.out[i] {
                            by += v - p.out[i];
                            p.out[i] = v;
                            let peak = &mut self.peaks[1 + side * 3 + i];
                            *peak = peak.max(v);
                        }
                    }
                    if by != 0.0 {
                        // (A chip's all on its own side; a little's let through, as a room does.)
                        let v = by * 0.2;
                        Self::step(&mut self.sides, self.phase + done as f64 * each, if side == 0 { [v, v * 0.3] } else { [v * 0.3, v] });
                    }
                }
            }
        }
        self.at += cycles as u64;
        self.phase += cycles as f64 * each;
        let n = self.phase as usize;
        if n > 0 {
            self.phase -= n as f64;
            let from = self.output.len();
            self.output.resize(from + n * 2, 0);
            for (c, s) in self.sides.iter_mut().enumerate() {
                for i in 0..n {
                    s.level += s.changes[i];
                    s.drift += (s.level - s.drift) * 0.002;
                    self.output[from + i * 2 + c] = ((s.level - s.drift) * 26000.0).clamp(-32768.0, 32767.0) as i16;
                }
                s.changes.copy_within(n..n + TAPS, 0);
                s.changes[TAPS..(n + TAPS).max(TAPS * 2)].fill(0.0);
            }
            // (Nobody's listening.)
            if self.output.len() > RATE as usize * 8 {
                self.output.clear();
            }
        }
    }

    /// The speaker's clicked.
    pub fn click(&mut self, now: u64) {
        self.run(now);
        self.speaker = !self.speaker;
        self.place();
        self.clicked = true;
    }
    /// The speaker's where it says it is.
    fn place(&mut self) {
        let to = if self.speaker && self.muted & 1 == 0 { 0.5 } else { 0.0 };
        if to != self.out {
            Self::step(&mut self.sides, self.phase, [to - self.out; 2]);
            self.out = to;
            self.peaks[0] = 1.0;
        }
    }
    /// A noise that isn't the machine's: a drive's head.
    pub fn knock(&mut self, now: u64, by: f32) {
        self.run(now);
        Self::step(&mut self.sides, self.phase, [by; 2]);
        Self::step(&mut self.sides, self.phase + 12.0, [-by * 1.6; 2]);
        Self::step(&mut self.sides, self.phase + 30.0, [by * 0.6; 2]);
    }
    pub fn mute(&mut self, now: u64, voices: u8) {
        self.run(now);
        self.muted = voices;
        self.place();
    }
    /// A chip's about to be told something.
    pub fn chip(&mut self, now: u64, i: usize) -> &mut Psg {
        self.run(now);
        self.awake = true;
        &mut self.psg[i]
    }

    pub fn sync(&mut self, s: &mut State) {
        self.speaker.sync(s);
        self.psg.sync(s);
        self.awake.sync(s);
        // (Where it is between samples, so that what follows a state's the same every time.)
        let one_loading = s.loading();
        let mut whole = self.phase.to_bits();
        whole.sync(s);
        self.phase = f64::from_bits(whole);
        let mut one = |v: &mut f32| {
            let mut b = v.to_bits();
            b.sync(s);
            *v = f32::from_bits(b);
        };
        one(&mut self.out);
        self.psg.iter_mut().flat_map(|p| &mut p.out).for_each(&mut one);
        for side in &mut self.sides {
            one(&mut side.level);
            one(&mut side.drift);
            side.changes[..TAPS * 4].iter_mut().for_each(&mut one);
            if one_loading {
                side.changes[TAPS * 4..].fill(0.0);
            }
        }
        if !(0.0..1.0).contains(&self.phase) {
            self.phase = 0.0;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn strength(s: &[i16], hz: f64) -> f64 {
        let (mut a, mut b) = (0.0, 0.0);
        for (i, v) in s.iter().step_by(2).enumerate() {
            let t = i as f64 * hz * std::f64::consts::TAU / RATE as f64;
            a += *v as f64 * t.cos();
            b += *v as f64 * t.sin();
        }
        (a * a + b * b).sqrt() / (s.len() / 2) as f64 * 2.0
    }
    #[test]
    fn a_square_wave_has_nothing_that_is_not_in_it() {
        let mut s = Sound::new(1_020_484);
        // 3001 Hz, more or less: 170 cycles each way.
        for n in 0..6000u64 {
            s.click(n * 170);
        }
        s.run(1_020_000);
        assert!((s.output.len() as i32 / 2 - 44079).abs() < 3, "{}", s.output.len());
        let o = &s.output[8820..];
        let tone = 1_020_484.0 / 340.0;
        let first = strength(o, tone);
        assert!((first / (13000.0 * 2.0 / std::f64::consts::PI) - 1.0).abs() < 0.03, "{first}");
        assert!((strength(o, tone * 3.0) / first - 1.0 / 3.0).abs() < 0.02, "{}", strength(o, tone * 3.0) / first);
        // Its ninth harmonic would fold back to here.
        assert!(strength(o, 44100.0 - tone * 9.0) < first * 0.01);
    }
    #[test]
    fn a_chip_plays_what_it_is_told() {
        let mut s = Sound::new(1_020_484);
        for (r, v) in [(0, 0x1D), (1, 1), (7, 0x3E), (8, 15)] {
            let p = s.chip(0, 0);
            p.selected = r;
            p.write(v);
        }
        s.run(1_020_484);
        let hz = 1_020_484.0 / 16.0 / 285.0;
        let o = &s.output[8820..];
        assert!(strength(o, hz) > 2000.0 && strength(o, hz * 1.03) < 100.0);
        // The other side's quieter.
        let right: Vec<i16> = o[1..].to_vec();
        assert!(strength(&right, hz) < strength(o, hz) * 0.35);
    }
}
