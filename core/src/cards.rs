//! What's in the slots besides the discs: the Mockingboard, the mouse, the printer and the clock.
//!
//! resources/roms/README.md says what each one's registers do.

use crate::sound::Sound;
use crate::sync_fields;
use crate::via::Via;

/// Two 6522s, each with an AY-3-8913 on its ports.
#[derive(Clone, Default)]
pub struct Mockingboard {
    pub via: [Via; 2],
    /// It's been used, so its timers matter.
    pub awake: bool,
    /// What each 6522 last told its chip to do.
    doing: [u8; 2],
}
sync_fields!(Mockingboard { via, awake, doing });

impl Mockingboard {
    #[inline(always)]
    pub fn tick(&mut self) {
        self.via[0].tick();
        self.via[1].tick();
    }
    #[inline(always)]
    pub fn irq(&self) -> bool {
        self.via[0].irq() || self.via[1].irq()
    }
    pub fn reset(&mut self) {
        self.via.iter_mut().for_each(|v| v.reset());
        self.doing = [0; 2];
        self.awake = false;
    }
    /// What the chip puts on port A, when it's been asked for a register.
    fn port(&self, i: usize, sound: &Sound) -> u8 {
        if self.doing[i] == 5 { sound.psg[i].read() } else { 0xFF }
    }
    pub fn peek(&self, a: u16, sound: &Sound) -> u8 {
        let i = (a >> 7 & 1) as usize;
        self.via[i].peek(a, self.port(i, sound) & self.via[i].port_a(), 0xFF)
    }
    pub fn read(&mut self, a: u16, sound: &Sound) -> u8 {
        self.awake = true;
        let i = (a >> 7 & 1) as usize;
        let pa = self.port(i, sound) & self.via[i].port_a();
        self.via[i].read(a, pa, 0xFF)
    }
    pub fn write(&mut self, a: u16, v: u8, sound: &mut Sound, now: u64) {
        self.awake = true;
        let i = (a >> 7 & 1) as usize;
        self.via[i].write(a, v);
        // Port B's three bottom bits are the chip's BC1, BDIR and RESET.
        let want = self.via[i].port_b() & 7;
        if self.via[i].ddrb & 7 == 0 || want == self.doing[i] && a & 15 != 1 {
            return;
        }
        self.doing[i] = want;
        let data = self.via[i].port_a();
        match want {
            0..=3 => sound.chip(now, i).reset(),
            6 => sound.chip(now, i).write(data),
            // (The top half of the address has to be nought.)
            7 if data < 16 => sound.chip(now, i).selected = data,
            _ => {}
        }
    }
}

/// The mouse card. Its numbers are kept here, and put in the screen's holes when it's asked.
#[derive(Clone)]
pub struct Mouse {
    pub x: i32,
    pub y: i32,
    low: [i32; 2],
    high: [i32; 2],
    pub mode: u8,
    /// Which interrupts are waiting: 2 it moved, 4 its button, 8 the picture's bottom.
    pub waiting: u8,
    argument: u8,
    failed: bool,
    pub button: bool,
    /// As they were when last read, and since the last interrupt.
    read_button: bool,
    moved: bool,
    stirred: bool,
    pressed: bool,
}
sync_fields!(Mouse { x, y, low, high, mode, waiting, argument, failed, button, read_button, moved, stirred, pressed });
impl Default for Mouse {
    fn default() -> Mouse {
        Mouse { x: 0, y: 0, low: [0; 2], high: [1023; 2], mode: 0, waiting: 0, argument: 0, failed: false, button: false, read_button: false, moved: false, stirred: false, pressed: false }
    }
}
pub const MOUSE_SLOT: usize = 2;
impl Mouse {
    pub fn reset(&mut self) {
        *self = Mouse { button: self.button, ..Mouse::default() };
    }
    fn clamp(&mut self) {
        self.x = self.x.min(self.high[0]).max(self.low[0]);
        self.y = self.y.min(self.high[1]).max(self.low[1]);
    }
    /// The host's mouse went so far, or its button changed.
    pub fn host(&mut self, dx: i32, dy: i32, button: bool) {
        if button != self.button {
            (self.button, self.pressed) = (button, true);
        }
        if self.mode & 1 == 0 || (dx, dy) == (0, 0) {
            return;
        }
        let was = (self.x, self.y);
        (self.x, self.y) = (self.x + dx, self.y + dy);
        self.clamp();
        if was != (self.x, self.y) {
            (self.moved, self.stirred) = (true, true);
        }
    }
    /// The picture's got to its bottom: when it interrupts, if it's to.
    pub fn blank(&mut self) {
        if self.mode & 1 != 0 {
            self.waiting |= self.mode & (8 | (self.pressed as u8) << 2 | (self.stirred as u8) << 1);
        }
        (self.pressed, self.stirred) = (false, false);
    }
    pub fn register(&self) -> u8 {
        (self.failed as u8) << 7
    }
    pub fn write(&mut self, a: u16, v: u8, main: &mut [u8]) {
        if a & 15 == 1 {
            self.argument = v;
        }
        if a & 15 != 0 {
            return;
        }
        let hole = |at: usize| at + MOUSE_SLOT;
        let word = |m: &[u8], lo: usize, hi: usize| i16::from_le_bytes([m[lo], m[hi]]) as i32;
        self.failed = false;
        match v {
            0 => {
                if self.argument > 15 {
                    self.failed = true;
                    return;
                }
                self.mode = self.argument;
                self.waiting = 0;
                main[hole(0x7F8)] = self.mode;
            }
            1 => {
                self.failed = self.waiting == 0;
                main[hole(0x778)] = main[hole(0x778)] & 0xF1 | self.waiting;
                self.waiting = 0;
            }
            2 => {
                let s = (self.button as u8) << 7 | (self.read_button as u8) << 6 | (self.moved as u8) << 5;
                main[hole(0x778)] = s;
                (self.read_button, self.moved) = (self.button, false);
                self.show(main);
            }
            3 => {
                (self.x, self.y) = (0, 0);
                self.show(main);
            }
            4 => {
                (self.x, self.y) = (word(main, hole(0x478), hole(0x578)), word(main, hole(0x4F8), hole(0x5F8)));
            }
            5 => {
                let i = (self.argument & 1) as usize;
                (self.low[i], self.high[i]) = (word(main, 0x478, 0x578), word(main, 0x4F8, 0x5F8));
                self.clamp();
            }
            6 => {
                (self.x, self.y) = (self.low[0], self.low[1]);
            }
            7 => {
                self.reset();
                self.show(main);
                (main[hole(0x778)], main[hole(0x7F8)]) = (0, 0);
            }
            _ => self.failed = true,
        }
    }
    fn show(&self, main: &mut [u8]) {
        for (v, lo, hi) in [(self.x, 0x478, 0x578), (self.y, 0x4F8, 0x5F8)] {
            let b = (v as i16).to_le_bytes();
            (main[lo + MOUSE_SLOT], main[hi + MOUSE_SLOT]) = (b[0], b[1]);
        }
    }
}

/// A parallel card and its printer. What's printed comes out as the bytes it was sent.
#[derive(Default)]
pub struct Printer {
    /// Control-I, and what's come after it.
    command: Vec<u8>,
    commanding: bool,
    /// Not to be shown on the screen too.
    pub quiet: bool,
    pub printed: Vec<u8>,
    pub total: u64,
}
impl Printer {
    pub fn reset(&mut self) {
        self.command.clear();
        (self.commanding, self.quiet) = (false, false);
    }
    pub fn write(&mut self, v: u8) {
        let c = v & 0x7F;
        if self.commanding {
            // Control-I then `80N` is for the card: how wide, and to leave the screen be. `I` gives it back.
            if c.is_ascii_digit() && self.command.len() < 4 {
                self.command.push(c);
                return;
            }
            self.commanding = false;
            self.command.clear();
            match c.to_ascii_uppercase() {
                b'N' => self.quiet = true,
                b'I' => self.quiet = false,
                b'K' | b'L' | b'H' | 13 => {}
                _ => self.keep(v),
            }
            return;
        }
        if c == 9 {
            self.commanding = true;
        } else {
            self.keep(v);
        }
    }
    fn keep(&mut self, v: u8) {
        self.printed.push(v);
        self.total += 1;
        if self.printed.len() > 1 << 20 {
            self.printed.drain(..1 << 19);
        }
    }
    pub fn sync(&mut self, s: &mut crate::state::State) {
        use crate::state::Sync;
        s.vec(&mut self.command, 8);
        self.commanding.sync(s);
        self.quiet.sync(s);
    }
}
/// What was printed as text.
pub fn printed_text(b: &[u8]) -> String {
    let mut o = String::new();
    let mut escape = false;
    for c in b.iter().map(|c| c & 0x7F) {
        match c {
            // (What follows ESC is for the printer.)
            _ if escape => escape = false,
            27 => escape = true,
            13 => o.push('\n'),
            32..=126 => o.push(c as char),
            _ => {}
        }
    }
    o
}

/// A clock ProDOS knows, as a ThunderClock. The time's the host's to say, and goes on by the machine's own.
#[derive(Clone, Default)]
pub struct Clock {
    /// Seconds since 1970 began, by the clock on the wall, and when it was that.
    pub seconds: u64,
    pub at: u64,
    text: [u8; 18],
    next: u8,
}
sync_fields!(Clock { seconds, at, text, next });

/// The year, month, day, hour, minute, second and day of the week (Sunday's 0).
pub fn date(seconds: u64) -> [u32; 7] {
    let days = (seconds / 86400) as i64;
    let s = (seconds % 86400) as u32;
    // (Years that start in March have their odd day at the end.)
    let z = days + 719_468;
    let era = z / 146_097;
    let doe = z % 146_097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let (d, m) = (doy - (153 * mp + 2) / 5 + 1, if mp < 10 { mp + 3 } else { mp - 9 });
    [(yoe + era * 400 + (m <= 2) as i64) as u32, m as u32, d as u32, s / 3600, s / 60 % 60, s % 60, ((days + 4) % 7) as u32]
}

impl Clock {
    pub fn new(seconds: u64) -> Clock {
        Clock { seconds, ..Clock::default() }
    }
    pub fn now(&self, now: u64, hz: u32) -> u64 {
        self.seconds + (now - self.at) / hz as u64
    }
    /// It's asked what time it is: month, day of the week, day, hour, minute, second.
    pub fn latch(&mut self, now: u64, hz: u32) {
        let d = date(self.now(now, hz));
        let t = format!("{:02},{:02},{:02},{:02},{:02},{:02}\r", d[1], d[6], d[2], d[3], d[4], d[5]);
        self.text = [0x8D; 18];
        for (o, c) in self.text.iter_mut().zip(t.bytes()) {
            *o = c | 0x80;
        }
        self.next = 0;
    }
    pub fn read(&mut self) -> u8 {
        let v = self.peek();
        self.next = (self.next + 1).min(17);
        v
    }
    pub fn peek(&self) -> u8 {
        self.text[self.next as usize % 18]
    }
}

/// The printer's ROM and the clock's, which are nobody's but ours.
pub const PRINTER_ROM: &str = "
 .cpu 6502
* = $C100
 clc                    ; PR#1 comes here with each character
 bcc print
 .byte 0,0,$38,0,$18,0,0,0,1,$31    ; what a Pascal 1.1 card looks like
 .byte <init,<status,<write,<status
print bit $C091          ; quiet?
 sta $C090
 bmi done
 jmp $FDF0
write sta $C090
init
status ldx #0
 sec
done rts
";
pub const CLOCK_ROM: &str = "
 .cpu 6502
* = $C500
 .byte $08,$EA,$28,$EA,$58,$EA,$70,$EA    ; what ProDOS looks for
 jmp read
 rts                    ; (how it's to write it: there's only one way here)
 nop
 nop
read sta $C0D1
 ldx #0
next lda $C0D0
 sta $200,x
 inx
 cpx #18
 bne next
 rts
";

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn dates() {
        assert_eq!(date(0), [1970, 1, 1, 0, 0, 0, 4]);
        assert_eq!(date(951_782_399), [2000, 2, 28, 23, 59, 59, 1]);
        assert_eq!(date(1_798_675_200 + 3661), [2026, 12, 31, 1, 1, 1, 4]);
    }
    #[test]
    fn printers_take_commands() {
        let mut p = Printer::default();
        b"\x89\xB8\xB0NHI\x8D".iter().for_each(|c| p.write(*c));
        assert!(p.quiet && printed_text(&p.printed) == "HI\n");
    }
}
