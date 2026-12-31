//! The 6502 and the 65C02 against other people's tests.

use a2_core::cpu::{Bus, Chip, Cpu, U};
use serde_json::Value;
use std::io::Read;

/// Memory, and a note of each cycle.
struct Flat {
    memory: Vec<u8>,
    cycles: Vec<(u16, u8, bool)>,
    note: bool,
}
impl Bus for Flat {
    fn read(&mut self, a: u16) -> u8 {
        let v = self.memory[a as usize];
        if self.note {
            self.cycles.push((a, v, false));
        }
        v
    }
    fn write(&mut self, a: u16, v: u8) {
        self.memory[a as usize] = v;
        if self.note {
            self.cycles.push((a, v, true));
        }
    }
    fn waiting(&self, _: u32) -> (bool, bool) {
        (false, false)
    }
    fn take_nmi(&mut self) {}
}

fn number(v: &Value) -> u16 {
    v.as_u64().unwrap() as u16
}

/// (Where a decimal sum looks in its last cycle, with a number that's in the instruction, is anybody's guess, and theirs
/// changes from chip to chip.)
fn timed(chip: Chip, op: u8, c: &[(u16, u8, bool)]) -> Vec<(u16, u8, bool)> {
    let mut c = c.to_vec();
    if chip != Chip::Nmos && matches!(op, 0x69 | 0xE9) && c.len() == 3 {
        c[2] = (0, 0, false);
    }
    c
}

/// SingleStepTests' cases: registers, memory and every cycle on the bus. Returns those tried, and what went wrong.
fn single_steps(chip: Chip, tests: &[Value]) -> (usize, Vec<String>) {
    let mut wrong = vec![];
    let mut b = Flat { memory: vec![0; 65536], cycles: vec![], note: true };
    let mut left = 0;
    for t in tests {
        let op = u8::from_str_radix(&t["name"].as_str().unwrap()[..2], 16).unwrap();
        // These do nothing. Theirs take the lengths and times of what's near them in the table: ours are as the chip's
        // makers have them, in a byte and a cycle (and 5C in eight).
        if chip != Chip::Nmos && (matches!(op, 0x5C | 0xCB | 0xDB) || chip == Chip::Cmos && op & 7 == 7) {
            left += 1;
            continue;
        }
        let (from, to) = (&t["initial"], &t["final"]);
        let load = |s: &Value| Cpu { pc: number(&s["pc"]), s: number(&s["s"]) as u8, a: number(&s["a"]) as u8, x: number(&s["x"]) as u8, y: number(&s["y"]) as u8, p: number(&s["p"]) as u8 | U, chip, ..Cpu::default() };
        for r in from["ram"].as_array().unwrap() {
            b.memory[number(&r[0]) as usize] = number(&r[1]) as u8;
        }
        b.cycles.clear();
        let mut c = load(from);
        c.step(&mut b);
        let want = load(to);
        let cycles: Vec<(u16, u8, bool)> = t["cycles"].as_array().unwrap().iter().map(|c| (number(&c[0]), number(&c[1]) as u8, c[2] == "write")).collect();
        let jam = c.jammed;
        let memory = to["ram"].as_array().unwrap().iter().all(|r| b.memory[number(&r[0]) as usize] == number(&r[1]) as u8);
        (c.jammed, c.next, c.entered) = (false, Default::default(), 0);
        // (One that jams has no end to compare: only how it starts.)
        let same = if jam { cycles.starts_with(&b.cycles) } else { c == want && memory && timed(chip, op, &cycles) == timed(chip, op, &b.cycles) };
        if !same {
            wrong.push(format!("{}: {c:?} not {want:?}, {:X?} not {cycles:X?}", t["name"], b.cycles));
        }
        for r in from["ram"].as_array().unwrap().iter().chain(to["ram"].as_array().unwrap()) {
            b.memory[number(&r[0]) as usize] = 0;
        }
    }
    (tests.len() - left, wrong)
}

fn unpack(d: &[u8]) -> Vec<u8> {
    let mut o = vec![];
    flate2::read::GzDecoder::new(d).read_to_end(&mut o).unwrap();
    o
}

/// A few of the cases for each opcode, kept here.
#[test]
fn single_step_sample() {
    for (chip, d, count) in [
        (Chip::Nmos, &include_bytes!("data/singlestep-6502.json.gz")[..], 256),
        (Chip::Cmos, &include_bytes!("data/singlestep-65c02.json.gz")[..], 256 - 35),
        (Chip::Rockwell, &include_bytes!("data/singlestep-rockwell.json.gz")[..], 32),
    ] {
        let all: Vec<Value> = serde_json::from_slice(&unpack(d)).unwrap();
        let (tried, wrong) = single_steps(chip, &all);
        assert!(wrong.is_empty(), "{chip:?}: {} of {tried}: {:#?}", wrong.len(), &wrong[..wrong.len().min(5)]);
        assert_eq!(tried, count * 12);
    }
}

/// All of them, a gigabyte for each: MACAPPLE2_SINGLESTEP is a folder with 6502, synertek65c02 and rockwell65c02 in it,
/// and 00.json to ff.json in each of those.
#[test]
fn single_step_whole() {
    let Ok(folder) = std::env::var("MACAPPLE2_SINGLESTEP") else { return };
    for (chip, name) in [(Chip::Nmos, "6502"), (Chip::Cmos, "synertek65c02"), (Chip::Rockwell, "rockwell65c02")] {
        let folder = format!("{folder}/{name}");
        if !std::path::Path::new(&folder).exists() {
            println!("SingleStepTests {name}: not there");
            continue;
        }
        let next = std::sync::atomic::AtomicU32::new(0);
        let results = std::sync::Mutex::new((0, 0, vec![]));
        std::thread::scope(|s| {
            for _ in 0..4 {
                s.spawn(|| {
                    loop {
                        let op = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                        if op > 255 {
                            break;
                        }
                        let t: Vec<Value> = serde_json::from_slice(&std::fs::read(format!("{folder}/{op:02x}.json")).unwrap()).unwrap();
                        let (tried, wrong) = single_steps(chip, &t);
                        let mut r = results.lock().unwrap();
                        r.0 += tried;
                        r.1 += wrong.len();
                        if !wrong.is_empty() {
                            r.2.push(format!("{op:02x}: {} of {tried} wrong. {}", wrong.len(), wrong[0]));
                        }
                    }
                });
            }
        });
        let r = results.into_inner().unwrap();
        println!("SingleStepTests {name}: {} of {} passed, of {} there are", r.0 - r.1, r.0, 256 * 10_000);
        assert!(r.2.is_empty(), "{:#?}", r.2);
    }
}

/// Klaus Dormann's: it stays in one place when it's done, or has found something wrong.
fn dormann(chip: Chip, d: &[u8], end: u16) -> u64 {
    let mut b = Flat { memory: unpack(d), cycles: vec![], note: false };
    let mut c = Cpu { pc: 0x400, s: 0xFF, p: U, chip, ..Cpu::default() };
    for n in 0.. {
        let at = c.pc;
        c.step(&mut b);
        if c.pc == at {
            assert_eq!(at, end, "{chip:?} stopped at ${at:04X} after {n} instructions");
            return n;
        }
    }
    0
}
#[test]
fn dormann_functional() {
    for chip in [Chip::Nmos, Chip::Cmos, Chip::Rockwell] {
        assert!(dormann(chip, include_bytes!("data/dormann-functional.bin.gz"), 0x3469) > 30_000_000);
    }
}
/// (As it's assembled it wants a 65C02 with the instructions for single bits.)
#[test]
fn dormann_extended() {
    assert!(dormann(Chip::Rockwell, include_bytes!("data/dormann-65c02.bin.gz"), 0x24F1) > 10_000_000);
}

/// Decimal arithmetic, against what a 6502 does digit by digit, for every pair of numbers that are really decimal.
#[test]
fn decimal() {
    let mut b = Flat { memory: vec![0; 65536], cycles: vec![], note: false };
    for (chip, (x, y, carry)) in [Chip::Nmos, Chip::Cmos].into_iter().flat_map(|c| (0..100u32).flat_map(move |x| (0..100u32).flat_map(move |y| [(c, (x, y, 0)), (c, (x, y, 1))]))) {
        let bcd = |v: u32| (v / 10 % 10 * 16 + v % 10) as u8;
        for (op, sum) in [(0x69, x + y + carry), (0xE9, 100 + x - y - (1 - carry))] {
            b.memory[0x200] = op;
            b.memory[0x201] = bcd(y);
            let mut c = Cpu { pc: 0x200, a: bcd(x), p: U | 8 | carry as u8, chip, ..Cpu::default() };
            c.step(&mut b);
            assert_eq!((c.a, c.p & 1 != 0), (bcd(sum), sum > 99), "{op:X} {x} {y} {carry}");
        }
    }
}
