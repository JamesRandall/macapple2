//! The machine by itself, with no ROM: programs put straight in memory, and what the switches do.

use a2_core::cpu::Bus as _;
use a2_core::disc::{Disc, Format, SECTOR, SIZE, TRACK};
use a2_core::hard::Blocks;
use a2_core::keys::NO_KEYS;
use a2_core::machine::{Apple2, Hardware, Place, AUX, ROM};
use a2_core::roms::{Model, Roms};
use a2_core::video::{self, Monitor, BLACK, LEFT, TOP, WIDTH};
use a2_core::{asm, expr};

struct Nobody;
impl expr::Scope for Nobody {
    fn name(&self, _: &str) -> Option<i64> {
        None
    }
    fn read(&self, _: u32, _: u32) -> u32 {
        0
    }
}

/// (The included ones would run, and change what's on the screen and which key's been pressed.)
fn none() -> Roms {
    let mut r = Roms::default();
    for m in r.machine.iter_mut().chain(&mut r.characters) {
        *m = vec![0; m.len()].into();
    }
    r
}
fn machine(model: Model) -> Apple2 {
    let mut a = Apple2::new();
    a.set_hardware(Hardware { model, ..Hardware::default() }, none()).unwrap();
    a
}
fn put(a: &mut Apple2, text: &str) {
    let p = asm::assemble(text, 0x6000, a.cpu.chip, &Nobody).unwrap();
    for l in &p.lines {
        a.bus.mem[l.address as usize..][..l.bytes.len()].copy_from_slice(&l.bytes);
    }
    // (It'd be about to look for where RESET goes.)
    (a.cpu.pc, a.cpu.next) = (p.entry.unwrap(), Default::default());
    a.cpu.s = 0xFF;
}
/// Runs until it's going round on the spot. Says how many cycles it took.
fn finish(a: &mut Apple2, most: u64) -> u64 {
    let from = a.bus.now;
    while a.bus.now < from + most {
        let pc = a.cpu.pc;
        a.step();
        if a.cpu.pc == pc {
            return a.bus.now - from;
        }
    }
    panic!("it's still going, at ${:04X}", a.cpu.pc);
}
fn frames(a: &mut Apple2, n: u32) {
    let to = a.bus.video.frames + n;
    while a.bus.video.frames < to {
        a.run(u64::MAX, true);
    }
}

// MARK: Memory

/// Every setting of the switches, against the tables in the Technical Reference written out another way.
#[test]
fn auxiliary_memory() {
    let mut a = machine(Model::Enhanced);
    // Each page of each memory says where it is.
    for (i, v) in a.bus.mem[..ROM].iter_mut().enumerate() {
        *v = if i & 0xFF == 0x55 { (i >> 8) as u8 } else { (i >> 16) as u8 };
    }
    for n in 0..1u32 << 9 {
        let s = |i: u32| n >> i & 1 != 0;
        let (store, page2, hires, rd, wr, alt, lcread, bank2, lcwrite) = (s(0), s(1), s(2), s(3), s(4), s(5), s(6), s(7), s(8));
        let b = &mut a.bus;
        for (at, yes) in [(0xC000u16, store), (0xC002, rd), (0xC004, wr), (0xC008, alt)] {
            b.write(at + yes as u16, 0);
        }
        b.read(0xC054 + page2 as u16);
        b.read(0xC056 + hires as u16);
        let r = 0xC080 + if bank2 { 0 } else { 8 } + match (lcread, lcwrite) { (true, false) => 0, (false, true) => 1, (false, false) => 2, _ => 3 };
        b.read(r);
        b.read(r);
        for (flag, yes) in [(0xC011u16, bank2), (0xC012, lcread), (0xC013, rd), (0xC014, wr), (0xC016, alt), (0xC018, store), (0xC01C, page2), (0xC01D, hires)] {
            assert_eq!(b.peek(flag) >> 7 != 0, yes, "{flag:X}, {n:b}");
        }
        for page in (0..0xC0u16).chain(0xD0..0x100) {
            let shows = matches!(page, 4..=7) || hires && matches!(page, 0x20..=0x3F);
            let (read, write) = match page {
                0..=1 => (alt, alt),
                0..=0xBF if store && shows => (page2, page2),
                0..=0xBF => (rd, wr),
                _ => (alt, alt),
            };
            let stored = if page < 0xE0 && page >= 0xD0 && !bank2 { page - 0x10 } else { page };
            let at = page << 8;
            if page < 0xD0 || lcread {
                assert_eq!((b.peek(at | 0x55), b.peek(at)), (stored as u8, read as u8), "page {page:X} read, {n:b}");
            } else {
                assert_eq!(b.place(at), Place::Rom);
            }
            let real = (write as usize * AUX) + ((stored as usize) << 8) + 0x77;
            let was = b.mem[real];
            b.poke(at | 0x77, 0xA5);
            assert_eq!(b.mem[real] == 0xA5, page < 0xD0 || lcwrite, "page {page:X} written, {n:b}");
            b.mem[real] = was;
        }
    }
}

#[test]
fn language_card_takes_two_reads() {
    for model in [Model::Plus, Model::Enhanced] {
        let mut a = machine(model);
        let b = &mut a.bus;
        let writes = |b: &mut a2_core::machine::Bus| {
            let old = b.mem[0xE123];
            b.poke(0xE123, old ^ 0xFF);
            let yes = b.mem[0xE123] != old;
            b.mem[0xE123] = old;
            yes
        };
        b.read(0xC082);
        assert!(!writes(b));
        b.read(0xC083);
        assert!(!writes(b), "one read isn't enough");
        b.write(0xC083, 0);
        b.read(0xC083);
        assert!(!writes(b), "a write between them starts it again");
        b.read(0xC08B);
        assert!(writes(b));
        b.write(0xC083, 0);
        assert!(writes(b), "and a write doesn't stop it once it's begun");
        b.read(0xC080);
        assert!(!writes(b));
    }
}

#[test]
fn slots_and_the_internal_rom() {
    let mut a = machine(Model::Enhanced);
    let mut r = Roms::default();
    r.machine[Model::Enhanced as usize] = std::sync::Arc::new((0..0x4000).map(|i| (i >> 8) as u8 | 0x80).collect());
    r.disk = std::sync::Arc::new((0..256).map(|i| i as u8).collect());
    a.set_hardware(Hardware::default(), r).unwrap();
    let b = &mut a.bus;
    assert_eq!((b.read(0xC612), b.place(0xC612)), (0x12, Place::Slot(6)));
    assert_eq!(b.read(0xC312), 0x83, "slot 3 is the machine's own");
    assert_eq!(b.read(0xC912), 0x89, "and brings its $C800 in");
    b.read(0xCFFF);
    assert_eq!(b.place(0xC912), Place::Nothing);
    b.write(0xC00B, 0);
    assert_eq!((b.place(0xC312), b.peek(0xC017) >> 7), (Place::Nothing, 1));
    b.write(0xC007, 0);
    assert_eq!((b.read(0xC612), b.read(0xC312), b.read(0xCE00), b.peek(0xC015) >> 7), (0x86, 0x83, 0x8E, 1));
}

#[test]
fn a_two_plus_has_none_of_it() {
    let mut a = machine(Model::Plus);
    let b = &mut a.bus;
    b.mem[0x400] = 1;
    b.mem[AUX + 0x400] = 2;
    b.write(0xC003, 0);
    assert_eq!(b.peek(0x400), 1);
    b.latch = 0xC1;
    assert_eq!((b.read(0xC013), b.peek(0xC000)), (0xC1, 0x41), "all of $C010 to $C01F clears the key");
}

// MARK: The picture

fn dots(a: &mut Apple2, line: usize, from: usize, n: usize) -> String {
    a.bus.video.monitor = Monitor::White;
    let p = a.bus.video.picture();
    p[(TOP + line) * WIDTH + LEFT + from..][..n].iter().map(|c| if *c == BLACK { '.' } else { '#' }).collect()
}
fn letters(a: &mut Apple2) {
    // An `L` that leans, so that nothing's the same backwards.
    for set in 0..3 {
        let i = if set == 2 { 0xCC } else { 0xCC + set * 256 };
        a.bus.video.glyphs[i] = [1, 1, 1, 1, 1, 1, 0x1F, 0];
        a.bus.video.glyphs[set * 256 + 0xA0] = [0; 8];
    }
}

#[test]
fn text() {
    let mut a = machine(Model::Enhanced);
    letters(&mut a);
    a.bus.mem[..ROM].fill(0xA0);
    a.bus.mem[0x400] = 0xCC;
    a.bus.mem[0x7D0 + 39] = 0xCC;
    frames(&mut a, 2);
    assert_eq!(dots(&mut a, 0, 0, 16), "##..............");
    assert_eq!(dots(&mut a, 6, 0, 16), "##########......");
    assert_eq!(dots(&mut a, 23 * 8 + 6, 39 * 14, 14), "##########....");
    assert_eq!(dots(&mut a, 7, 0, 560), ".".repeat(560));
    // 80 columns: the other memory's come first.
    a.bus.mem[AUX + 0x400] = 0xCC;
    a.bus.mem[0x400] = 0xA0;
    a.bus.mem[0x401] = 0xCC;
    a.bus.write(0xC00D, 0);
    frames(&mut a, 2);
    assert_eq!(dots(&mut a, 6, 0, 28), "..........................##".replace("..........................##", &a_row(&[0, 3])));
}
/// A row of 80 column text's bottom line from hi-res's left edge, with an L in these places. (It starts seven dots before.)
fn a_row(at: &[usize]) -> String {
    let mut s = vec!['.'; 35];
    for i in at {
        s[i * 7..i * 7 + 5].fill('#');
    }
    s[7..].iter().collect()
}

#[test]
fn hires_and_its_half_dot() {
    let mut a = machine(Model::Enhanced);
    a.bus.mem[..ROM].fill(0);
    a.bus.read(0xC050);
    a.bus.read(0xC057);
    a.bus.mem[0x2000] = 0b0000101;
    a.bus.mem[0x2400] = 0b1000_0101;
    a.bus.mem[0x2000 + 0x28 + 1] = 0x40;
    a.bus.mem[0x4000] = 0x7F;
    frames(&mut a, 2);
    assert_eq!(dots(&mut a, 0, 0, 10), "##..##....");
    assert_eq!(dots(&mut a, 1, 0, 10), ".##..##...");
    assert_eq!(dots(&mut a, 64, 14, 16), "............##..");
    a.bus.read(0xC055);
    frames(&mut a, 2);
    assert_eq!(dots(&mut a, 0, 0, 16), "##############..");
}

/// The nearest of the sixteen colours to one that's shown.
fn near(c: u32) -> usize {
    let part = |c: u32| c.to_le_bytes().map(|b| b as i32);
    let p = video::palette();
    (0..16).min_by_key(|i| (0..3).map(|k| (part(p[*i])[k] - part(c)[k]).pow(2)).sum::<i32>()).unwrap()
}
/// What's across the middle of the top line.
fn middle(a: &mut Apple2, m: Monitor) -> usize {
    a.bus.video.monitor = m;
    let p = a.bus.video.picture()[TOP * WIDTH + LEFT + 280..][..4].to_vec();
    assert!(p.iter().all(|c| near(*c) == near(p[0])), "{m:?} {p:X?}");
    near(p[0])
}

#[test]
fn colours() {
    let mut a = machine(Model::Enhanced);
    a.bus.read(0xC050);
    // Lo-res's sixteen, by their numbers, whichever screen it's on, and so for double lo-res and double hi-res.
    for n in 0..16u8 {
        a.bus.mem[0x400..0x800].fill(n * 17);
        frames(&mut a, 2);
        for m in [Monitor::Composite, Monitor::Rgb] {
            // (The two greys look the same.)
            let want = if n == 10 { 5 } else { n as usize };
            let got = middle(&mut a, m);
            assert_eq!(if got == 10 { 5 } else { got }, want, "lo-res {n} {m:?}");
        }
    }
    // Hi-res: which columns are lit, and the top bit.
    a.bus.read(0xC057);
    for (even, odd, name) in [(0x55, 0x2A, "Purple"), (0x2A, 0x55, "Green"), (0xD5, 0xAA, "Medium blue"), (0xAA, 0xD5, "Orange"), (0x7F, 0x7F, "White"), (0x80, 0x80, "Black")] {
        for i in (0x2000..0x4000).step_by(2) {
            (a.bus.mem[i], a.bus.mem[i + 1]) = (even, odd);
        }
        frames(&mut a, 2);
        for m in [Monitor::Composite, Monitor::Rgb] {
            assert_eq!(video::COLOURS[middle(&mut a, m)], name, "{m:?}");
        }
    }
    // Double hi-res, four dots of 560 to a colour: magenta's $08 $11 $22 $44, by the book.
    a.bus.write(0xC00D, 0);
    a.bus.read(0xC05E);
    for (bytes, name) in [([0x08, 0x11, 0x22, 0x44], "Magenta"), ([0x44, 0x08, 0x11, 0x22], "Brown"), ([0x22, 0x44, 0x08, 0x11], "Dark green"), ([0x11, 0x22, 0x44, 0x08], "Dark blue"), ([0x4C, 0x19, 0x33, 0x66], "Orange"), ([0x33, 0x66, 0x4C, 0x19], "Medium blue"), ([0x7F; 4], "White")] {
        for i in (0x2000..0x4000).step_by(2) {
            (a.bus.mem[AUX + i], a.bus.mem[i], a.bus.mem[AUX + i + 1], a.bus.mem[i + 1]) = (bytes[0], bytes[1], bytes[2], bytes[3]);
        }
        frames(&mut a, 2);
        for m in [Monitor::Composite, Monitor::Rgb] {
            assert_eq!(video::COLOURS[middle(&mut a, m)], name, "double hi-res {m:?}");
        }
    }
}

#[test]
fn switches_in_the_middle_of_a_picture() {
    let mut a = machine(Model::Enhanced);
    a.bus.mem[..ROM].fill(0);
    a.bus.mem[0x2000..0x4000].fill(0x7F);
    // Waits for the picture's bottom, and its top, then so many lines and a bit: and goes from page 1 to page 2.
    put(&mut a, "
 lda $C050
 lda $C057
top
w1 lda $C019
 bpl w1
w2 lda $C019
 bmi w2
 lda $C054
w3 lda $C019
 bpl w3
 ldx #100
line ldy #11
w4 dey
 bne w4
 nop
 nop
 dex
 bne line
 lda $C055
 jmp top");
    frames(&mut a, 4);
    a.bus.video.monitor = Monitor::White;
    let p = a.bus.video.picture();
    let lit: Vec<usize> = (0..192).map(|y| p[(TOP + y) * WIDTH + LEFT..][..560].iter().filter(|c| **c != BLACK).count()).collect();
    let part = lit.iter().position(|n| *n < 560).unwrap();
    assert!((95..108).contains(&part), "{lit:?}");
    assert!(lit[part] % 14 == 0 && lit[part + 1..].iter().all(|n| *n == 0) && lit[..part].iter().all(|n| *n == 560), "{lit:?}");
}

#[test]
fn the_beam() {
    for (pal, lines) in [(false, 262), (true, 312)] {
        let mut a = machine(Model::Enhanced);
        a.set_hardware(Hardware { pal, ..Hardware::default() }, none()).unwrap();
        let mut down = 0;
        frames(&mut a, 1);
        let from = a.bus.now;
        for _ in 0..lines * 65 {
            down += (a.bus.read(0xC019) < 128) as u32;
        }
        assert_eq!(down, (lines - 192) * 65);
        frames(&mut a, 1);
        assert!(a.bus.now - from < lines as u64 * 65 * 2 + 10);
    }
    // A read of nothing finds what's being shown: every byte of the screen goes by once, and in its order.
    let mut a = machine(Model::Plus);
    a.bus.read(0xC050);
    a.bus.read(0xC057);
    for y in 0..192usize {
        for x in 0..40 {
            a.bus.mem[0x2000 + (y & 7) * 1024 + (y >> 3 & 7) * 128 + (y >> 6) * 40 + x] = (y ^ x * 4) as u8;
        }
    }
    frames(&mut a, 1);
    while a.bus.video.position(a.bus.now) != 0 {
        a.bus.read(0x1000);
    }
    let mut seen = vec![a.bus.peek(0xC050)];
    seen.extend((1..192 * 65).map(|_| a.bus.read(0xC057)));
    for y in 0..192usize {
        let row: Vec<u8> = (0..40).map(|x| (y ^ x * 4) as u8).collect();
        let at = seen[y * 65..][..65].windows(40).position(|w| w == row).unwrap_or_else(|| panic!("line {y}"));
        assert_eq!(at, 25);
    }
}

// MARK: Keys, paddles, sound

#[test]
fn keyboard() {
    let mut a = machine(Model::Enhanced);
    let mut k = NO_KEYS;
    k[3] = 1 << 4;
    a.set_keys(k);
    assert_eq!((a.bus.read(0xC000), a.bus.read(0xC010), a.bus.read(0xC000), a.bus.read(0xC010)), (0xE1, 0xE1, 0x61, 0xE1), "`a`, and it's still down");
    frames(&mut a, 30);
    assert_eq!(a.bus.peek(0xC000), 0x61);
    frames(&mut a, 6);
    assert_eq!(a.bus.peek(0xC000), 0xE1, "it repeats");
    a.set_keys(NO_KEYS);
    assert_eq!((a.bus.read(0xC010), a.bus.read(0xC010)), (0x61, 0x61));
    k[7] = 1 << 3;
    a.set_keys(k);
    assert_eq!((a.bus.peek(0xC061) >> 7, a.bus.peek(0xC062) >> 7), (1, 0));
}

#[test]
fn paddles() {
    let mut a = machine(Model::Enhanced);
    // Counted as the Monitor's documented to: eleven cycles a time.
    put(&mut a, "
 lda $C070
 ldy #0
 nop
 nop
r lda $C064
 bpl done
 iny
 bne r
 dey
done sty $300
 jmp *");
    let pc = a.cpu.pc;
    for want in [0u8, 1, 60, 127, 200, 254, 255] {
        let mut k = NO_KEYS;
        k[12] = want;
        a.set_keys(k);
        a.cpu.pc = pc;
        finish(&mut a, 10_000);
        assert!(a.bus.mem[0x300].abs_diff(want) <= 1, "{want}: {}", a.bus.mem[0x300]);
        a.run(a.bus.now + 5000, false);
    }
}

/// How often a sound goes up past the middle, a second.
fn pitch(s: &[i16]) -> f64 {
    let one: Vec<i16> = s.iter().step_by(2).copied().collect();
    let mut up = 0;
    let mut low = false;
    for v in &one {
        if *v < -500 {
            low = true;
        } else if *v > 500 && low {
            low = false;
            up += 1;
        }
    }
    up as f64 * 44_100.0 / one.len() as f64
}

#[test]
fn speaker_and_mockingboard() {
    let mut a = machine(Model::Enhanced);
    put(&mut a, "
l lda $C030
 ldx #100
w dex
 bne w
 jmp l");
    a.run(a.bus.now + 200_000, false);
    a.bus.sound.output.clear();
    a.run(a.bus.now + 1_020_484, false);
    a.bus.catch_up();
    assert!((a.bus.sound.output.len() as i32 / 2 - 44_100).abs() < 40);
    // 4 + 2 + 499 + 3 cycles each way.
    let hz = 1_020_484.0 / 1016.0;
    assert!((pitch(&a.bus.sound.output) - hz).abs() < 3.0, "{} not {hz}", pitch(&a.bus.sound.output));

    let mut a = machine(Model::Enhanced);
    put(&mut a, "
 lda #$FF
 sta $C403
 sta $C402
 ldx #0
next lda what,x
 bmi timer
 sta $C401
 lda #7
 sta $C400
 lda #4
 sta $C400
 lda what+1,x
 sta $C401
 lda #6
 sta $C400
 lda #4
 sta $C400
 inx
 inx
 bne next
timer lda #<irq
 sta $FFFE
 lda #>irq
 sta $FFFF
 lda #$40
 sta $C40B
 lda #$C0
 sta $C40E
 lda #$0E
 sta $C404
 lda #$27
 sta $C405
 cli
 jmp *
irq pha
 lda $C404
 inc $300
 pla
 rti
what .byte 0,$1D,1,1,7,$3E,8,15,$FF");
    a.bus.read(0xC083);
    a.bus.read(0xC083);
    a.bus.mem[0x300] = 0;
    a.run(a.bus.now + 200_000, false);
    a.bus.sound.output.clear();
    let (from, count) = (a.bus.now, a.bus.mem[0x300]);
    a.run(from + 1_020_484, false);
    a.bus.catch_up();
    let hz = 1_020_484.0 / 16.0 / 285.0;
    assert!((pitch(&a.bus.sound.output) - hz).abs() < 2.0, "{}", pitch(&a.bus.sound.output));
    // The timer goes round in what it's given, and two.
    assert!((a.bus.mem[0x300].wrapping_sub(count) as i32 - 1_020_484 / (0x270E + 2)).abs() <= 1);
}

// MARK: Discs

fn contents() -> Vec<u8> {
    (0..SIZE).map(|i| (i * 7 ^ i >> 8 ^ i >> 13) as u8).collect()
}

/// Six and two, undone from the book rather than with the core's own.
fn sector(nibbles: &[u8], track: u8, want: u8) -> Option<Vec<u8>> {
    const TABLE: [u8; 64] = [
        0x96, 0x97, 0x9A, 0x9B, 0x9D, 0x9E, 0x9F, 0xA6, 0xA7, 0xAB, 0xAC, 0xAD, 0xAE, 0xAF, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF, 0xCB, 0xCD, 0xCE, 0xCF, 0xD3,
        0xD6, 0xD7, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF, 0xE5, 0xE6, 0xE7, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE, 0xEF, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0xFF,
    ];
    let four = |at: usize| (nibbles[at] << 1 | 1) & nibbles[at + 1];
    for i in 0..nibbles.len().saturating_sub(420) {
        if nibbles[i..i + 3] != [0xD5, 0xAA, 0x96] || four(i + 5) != track || four(i + 7) != want {
            continue;
        }
        assert_eq!(four(i + 9), four(i + 3) ^ track ^ want);
        let d = (i + 11..i + 60).find(|j| nibbles[*j..*j + 3] == [0xD5, 0xAA, 0xAD])? + 3;
        let mut last = 0;
        let v: Vec<u8> = nibbles[d..d + 343].iter().map(|n| {
            last ^= TABLE.iter().position(|t| t == n).expect("a byte that a disc can have") as u8;
            last
        }).collect();
        assert_eq!(v[342], v[341] ^ TABLE.iter().position(|t| *t == nibbles[d + 342]).unwrap() as u8);
        assert_eq!(last, 0, "its sum");
        return Some((0..256).map(|k| {
            let two = v[k % 86] >> (k / 86 * 2) & 3;
            v[86 + k] << 2 | two << 1 & 2 | two >> 1
        }).collect());
    }
    None
}

const READ_TRACK: &str = "
; The arm to track 17 from nought, and then $2000 bytes as they come.
 bit $C0EA
 bit $C0E9
 bit $C0EE
 bit $C0EC
 ldx #0
step inx
 txa
 and #3
 asl
 tay
 lda $C0E1,y
 jsr wait
 lda $C0E0,y
 cpx #34
 bne step
 lda $C0E1,y
 jsr wait
 lda $C0E0,y
 lda #0
 sta $10
 lda #$20
 sta $11
 ldy #0
read lda $C0EC
 bpl read
 sta ($10),y
 iny
 bne read
 inc $11
 lda $11
 cmp #$40
 bne read
 jmp *
wait lda #20
w2 pha
w3 lda #0
w4 dec
 bne w4
 pla
 dec
 bne w2
 rts";

#[test]
fn a_program_reads_a_disc() {
    // The order DOS has its sectors in.
    const ORDER: [usize; 16] = [0, 7, 14, 6, 13, 5, 12, 4, 11, 3, 10, 2, 9, 1, 8, 15];
    let d = contents();
    for f in [Format::Dsk, Format::Nib, Format::Woz1, Format::Woz2] {
        let mut a = machine(Model::Enhanced);
        let disc = Disc::open(&Disc::with(&d, false, 254, f).save(), false).unwrap();
        a.insert_disc(0, Some(disc));
        put(&mut a, READ_TRACK);
        finish(&mut a, 2_000_000);
        assert_eq!(a.bus.disk.drives[0].quarter, 17 * 4);
        let n = &a.bus.mem[0x2000..0x4000];
        for s in 0..16 {
            let want = &d[17 * TRACK + ORDER[s] * SECTOR..][..SECTOR];
            assert!(sector(n, 17, s as u8).unwrap_or_else(|| panic!("{f:?}: sector {s}")) == want, "{f:?} {s}");
        }
        // A byte goes by each 32 cycles.
        assert!(a.is_loading());
    }
    // With nothing in the drive there's only noise.
    let mut a = machine(Model::Enhanced);
    put(&mut a, READ_TRACK);
    finish(&mut a, 2_000_000);
    assert!(sector(&a.bus.mem[0x2000..0x4000], 17, 0).is_none());
}

/// Finds a sector's address, and writes 256 bytes' worth of data after it, as DOS does: 32 cycles a byte.
const WRITE_SECTOR: &str = "
 bit $C0EA
 bit $C0E9
 bit $C0EE
 bit $C0EC
 ldx #0
 ldy #250
settle dex
 bne settle
 dey
 bne settle
find jsr get
f2 cmp #$D5
 bne find
 jsr get
 cmp #$AA
 bne f2
 jsr get
 cmp #$96
 bne f2
 jsr get
 jsr get
 jsr get
 jsr get
 jsr get
 sec
 rol
 sta $12
 jsr get
 and $12
 cmp #5
 bne find
 jsr get
 jsr get
 ldx #30
gap dex
 bne gap
 bit $C0ED
 bit $C0EE
 bmi locked
 ldx #5
 lda #$FF
 sta $C0EF
 ora $C0EC
sync jsr twelve
 jsr twelve
 lda #$FF
 nop
 sta $C0ED
 ora $C0EC
 dex
 bne sync
 ldy #0
 nop
 jsr twelve
w1 lda $4000,y
 sta $C0ED
 ora $C0EC
 jsr twelve
 bit $10
 iny
 bne w1
 nop
w2 lda $4100,y
 sta $C0ED
 ora $C0EC
 jsr twelve
 bit $10
 iny
 cpy #97
 bne w2
 bit $C0EE
 bit $C0EC
 jmp *
locked inc $300
 jmp *
twelve rts
get lda $C0EC
 bpl get
 rts";

#[test]
fn a_program_writes_a_disc() {
    let d = contents();
    let new: Vec<u8> = (0..256).map(|i| (i * 3) as u8 ^ 0x5A).collect();
    // What to write comes off another disc that has it, from its $D5 $AA $AD on.
    let mut other = d.clone();
    other[5 * SECTOR..6 * SECTOR].copy_from_slice(&new);
    for f in [Format::Dsk, Format::Po, Format::Nib, Format::Woz1, Format::Woz2] {
        let start = |disc: Disc| {
            let mut a = machine(Model::Enhanced);
            a.insert_disc(0, Some(disc));
            a
        };
        // (Physical sector 5 is DOS's 5 too.)
        let mut a = start(Disc::with(&other, false, 254, Format::Dsk));
        put(&mut a, &READ_TRACK.replace("cpx #34", "cpx #0").replace("inx\n", "nop\n"));
        finish(&mut a, 2_000_000);
        let n = a.bus.mem[0x2000..0x4000].to_vec();
        let at = (0..7000).find(|i| n[*i..i + 3] == [0xD5, 0xAA, 0x96] && (n[i + 7] << 1 | 1) & n[i + 8] == 5).unwrap();
        let data = (at..at + 80).find(|i| n[*i..i + 3] == [0xD5, 0xAA, 0xAD]).unwrap();
        let disc = Disc::with(&d, false, 254, f);
        let mut a = start(disc);
        a.bus.mem[0x4000..0x4160].copy_from_slice(&n[data..data + 0x160]);
        put(&mut a, WRITE_SECTOR);
        let state = a.save_state();
        finish(&mut a, 2_000_000);
        a.bus.catch_up();
        let disc = a.bus.disk.disc(0).unwrap();
        assert!(disc.writes > 0);
        // From its file, as somebody would have it back.
        let back = Disc::open(&disc.save(), f == Format::Po).unwrap();
        let (got, missing, _) = back.sectors(false);
        assert_eq!(missing, 0, "{f:?}");
        // DOS's sector for physical 5 of track 0.
        let which = (0..16).filter(|s| got[s * SECTOR..][..SECTOR] != d[s * SECTOR..][..SECTOR]).collect::<Vec<_>>();
        assert_eq!(which, [5], "{f:?}");
        assert!(got[5 * SECTOR..6 * SECTOR] == new && got[TRACK..] == d[TRACK..], "{f:?}");
        // Nothing happens to one that's protected, and a program can tell.
        a.load_state(&state).unwrap();
        let mut locked = Disc::with(&d, false, 254, f);
        locked.protected = true;
        a.insert_disc(0, Some(locked));
        a.bus.mem[0x300] = 0;
        finish(&mut a, 2_000_000);
        assert_eq!((a.bus.mem[0x300], a.bus.disk.disc(0).unwrap().writes), (1, 0), "{f:?}");
        assert!(a.bus.disk.disc(0).unwrap().sectors(false).0 == d);
    }
}

#[test]
fn hard_disc() {
    let mut a = machine(Model::Enhanced);
    let mut d = Blocks::blank(1600);
    let block: Vec<u8> = (0..512).map(|i| (i / 3) as u8).collect();
    d.write(700, &block);
    a.insert_hard(0, Some(d));
    let command = |a: &mut Apple2, r: [u8; 6]| {
        for (i, v) in r.iter().enumerate() {
            a.bus.write(0xC0F2 + i as u16, *v);
        }
        let v = a.bus.read(0xC0F0);
        (v, a.bus.peek(0xC0F9) as usize | (a.bus.peek(0xC0FA) as usize) << 8)
    };
    assert_eq!(command(&mut a, [0, 0x70, 0, 0, 0, 0]), (0, 1600));
    assert_eq!(command(&mut a, [1, 0x70, 0, 0x20, 188, 2]), (0, 512));
    assert!(a.bus.mem[0x2000..0x2200] == block);
    a.bus.mem[0x2005] = 0xEE;
    assert_eq!(command(&mut a, [2, 0x70, 0, 0x20, 3, 0]).0, 0);
    assert_eq!(a.bus.hard[0].as_ref().unwrap().read(3).unwrap()[5], 0xEE);
    assert_eq!(command(&mut a, [1, 0x70, 0, 0x20, 0xFF, 0xFF]).0, 0x27);
    assert_eq!(command(&mut a, [1, 0xF0, 0, 0x20, 0, 0]).0, 0x28);
    a.bus.hard[0].as_mut().unwrap().protected = true;
    assert_eq!(command(&mut a, [2, 0x70, 0, 0x20, 3, 0]).0, 0x2B);
    // The SmartPort: how many there are, and a block.
    let smart = |a: &mut Apple2, c: u8, list: &[u8]| {
        a.bus.mem[0x310..0x310 + list.len()].copy_from_slice(list);
        a.bus.write(0xC0F2, c);
        a.bus.write(0xC0F4, 0x10);
        a.bus.write(0xC0F5, 3);
        a.bus.read(0xC0F8)
    };
    assert_eq!((smart(&mut a, 0, &[3, 0, 0, 0x30, 0]), a.bus.mem[0x3000]), (0, 1));
    assert_eq!((smart(&mut a, 0, &[3, 1, 0, 0x30, 0]), a.bus.mem[0x3001], a.bus.mem[0x3002]), (0, 0x40, 6));
    assert_eq!(smart(&mut a, 1, &[3, 1, 0, 0x30, 188, 2, 0]), 0);
    assert!(a.bus.mem[0x3000..0x3200] == block);
    assert_eq!((smart(&mut a, 1, &[2, 1, 0, 0x30, 0, 0, 0]), smart(&mut a, 77, &[3])), (4, 1));
}

// MARK: The other cards

#[test]
fn mouse() {
    let mut a = machine(Model::Enhanced);
    let call = |a: &mut Apple2, f: u8, v: u8| {
        a.bus.write(0xC0A1, v);
        a.bus.write(0xC0A0, f);
        a.bus.peek(0xC0A0) >> 7
    };
    let at = |a: &Apple2| (i16::from_le_bytes([a.bus.mem[0x47A], a.bus.mem[0x57A]]), i16::from_le_bytes([a.bus.mem[0x4FA], a.bus.mem[0x5FA]]), a.bus.mem[0x77A]);
    call(&mut a, 7, 0);
    assert_eq!((call(&mut a, 0, 0x10), call(&mut a, 0, 9)), (1, 0));
    let mut k = NO_KEYS;
    (k[16], k[18]) = (100, 200);
    k[8] = 1 << 3;
    a.set_keys(k);
    call(&mut a, 2, 0);
    assert_eq!(at(&a), (100, 200, 0xA0));
    k[8] = 0;
    // (It went back, past nought.)
    (k[16], k[17]) = (0x38, 0xFF);
    a.set_keys(k);
    call(&mut a, 2, 0);
    assert_eq!(at(&a), (0, 200, 0x60));
    for (i, v) in [(0x478, 10), (0x578, 0), (0x4F8, 50), (0x5F8, 0)] {
        a.bus.mem[i] = v;
    }
    call(&mut a, 5, 1);
    call(&mut a, 2, 0);
    assert_eq!(at(&a).1, 50);
    // It said to interrupt when the picture's done.
    a.bus.mem[0x6000..0x6003].copy_from_slice(&[0x4C, 0, 0x60]);
    a.cpu.pc = 0x6000;
    call(&mut a, 1, 0);
    assert_eq!(call(&mut a, 1, 0), 1);
    frames(&mut a, 1);
    assert_eq!((call(&mut a, 1, 0), a.bus.mem[0x77A] & 0xE), (0, 8));
}

#[test]
fn printer_and_clock() {
    let mut a = machine(Model::Enhanced);
    a.bus.clock.seconds = 1_798_675_200 + 13 * 3600 + 5 * 60;
    put(&mut a, "
 ldx #0
l lda words,x
 beq c
 jsr $C100
 inx
 bne l
c jsr $C508
 jmp *
words .apple 9,\"80N\",\"HELLO\",13
 .byte 0");
    // (Until it's told not to, it puts them on the screen as well, by the Monitor's way.)
    a.bus.read(0xC08B);
    a.bus.read(0xC08B);
    a.bus.poke(0xFDF0, 0x60);
    finish(&mut a, 100_000);
    assert_eq!((a2_core::cards::printed_text(&a.bus.printer.printed), a.bus.printer.total), ("HELLO\n".into(), 6));
    let t: String = a.bus.mem[0x200..0x211].iter().map(|c| (c & 0x7F) as char).collect();
    assert_eq!(t, "12,04,31,13,05,00");
}

// MARK: States

#[test]
fn a_state_goes_on_the_same() {
    let mut a = machine(Model::Enhanced);
    a.insert_disc(0, Some(Disc::with(&contents(), false, 254, Format::Dsk)));
    put(&mut a, "
 bit $C0E9
 lda #$FF
 sta $C403
 sta $C402
 lda $C050
 lda $C057
l inc $2000,x
 lda $C0EC
 sta $2100,x
 eor $C030
 sta $C401
 lda #7
 sta $C400
 inx
 bne l
 jmp l");
    a.run(a.bus.now + 1_234_567, false);
    let state = a.save_state();
    let on = |a: &mut Apple2| {
        a.bus.sound.output.clear();
        a.run(a.bus.now + 700_001, false);
        a.bus.catch_up();
        (std::mem::take(&mut a.bus.sound.output), a.bus.video.picture().to_vec(), a.save_state())
    };
    let first = on(&mut a);
    a.load_state(&state).unwrap();
    assert!(a.save_state() == state);
    let again = on(&mut a);
    assert!(first.2 == again.2 && first.1 == again.1, "the machine and its picture");
    assert!(first.0 == again.0, "the sound");
    // And in another machine, of another sort.
    let mut b = machine(Model::Plus);
    b.insert_disc(0, Some(Disc::with(&contents(), false, 254, Format::Dsk)));
    b.load_state(&state).unwrap();
    assert!(on(&mut b).2 == first.2);
    // One that's damaged does no harm.
    let before = b.save_state();
    assert!(b.load_state(&state[..state.len() / 2]).is_err() && b.load_state(b"MACA2").is_err() && b.load_state(b"no").is_err());
    let mut broken = state.clone();
    for i in (40..broken.len()).step_by(97) {
        broken[i] ^= 0x5A;
        if b.load_state(&broken).is_ok() {
            b.run(b.bus.now + 1000, false);
        }
        broken[i] ^= 0x5A;
    }
    b.load_state(&before).unwrap();
    assert!(b.save_state() == before);
}
