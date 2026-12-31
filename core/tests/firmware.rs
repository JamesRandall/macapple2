//! The cards' own ROMs, used as programs use them: by the addresses and bytes that are published.

use a2_core::disc::{Disc, Format, SECTOR, SIZE};
use a2_core::hard::Blocks;
use a2_core::keys::NO_KEYS;
use a2_core::machine::{Apple2, Hardware};
use a2_core::roms::{Model, Roms};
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
fn machine(model: Model) -> Apple2 {
    let mut a = Apple2::new();
    a.set_hardware(
        Hardware {
            model,
            ..Hardware::default()
        },
        Roms::default(),
    )
    .unwrap();
    a.power_cycle();
    a
}
/// The bytes of a program that goes at `at`.
fn code(at: u16, text: &str) -> Vec<u8> {
    let p = asm::assemble(text, at, Apple2::new().cpu.chip, &Nobody).unwrap();
    let mut d = vec![];
    for l in &p.lines {
        if !l.bytes.is_empty() {
            assert_eq!(l.address as usize, at as usize + d.len());
            d.extend(&l.bytes);
        }
    }
    d
}
/// Runs until it's going round on the spot in memory (not in a ROM, waiting).
fn finish(a: &mut Apple2, seconds: u64) {
    let end = a.bus.now + seconds * a.bus.hz() as u64;
    while a.bus.now < end {
        let pc = a.cpu.pc;
        a.step();
        if a.cpu.pc == pc && pc < 0xC000 {
            return;
        }
    }
    panic!("it's still going, at ${:04X}", a.cpu.pc);
}
/// Puts it at $6000 and runs it.
fn run(a: &mut Apple2, text: &str) {
    let d = code(0x6000, text);
    a.bus.mem[0x6000..][..d.len()].copy_from_slice(&d);
    (a.cpu.pc, a.cpu.next) = (0x6000, Default::default());
    a.cpu.s = 0xFF;
    finish(a, 5);
}

/// Three sectors come in by themselves, and then the program has another brought in, as DOS and ProDOS do.
#[test]
fn a_disc_starts() {
    // Where the sectors of a track are in a DSK, in the order they're numbered on the disc.
    const ORDER: [usize; 16] = [0, 7, 14, 6, 13, 5, 12, 4, 11, 3, 10, 2, 9, 1, 8, 15];
    let boot = code(
        0x801,
        "        ldy times
        bne second
        inc times
        stx $6000
        lda $2B
        sta $6001
        lda $27
        sta $6002
        lda $3D
        sta $6003
        lda #9
        sta $3D
        jmp $C65C
second: stx $6004
        lda $27
        sta $6005
        lda $3D
        sta $6006
here:   jmp here
times:  .byte 0
",
    );
    let mut d: Vec<u8> = (0..SIZE)
        .map(|i| (i * 7 + i / SECTOR * 31 + i / 1000) as u8)
        .collect();
    d[0] = 3;
    d[1..1 + boot.len()].copy_from_slice(&boot);
    for model in [Model::Plus, Model::E, Model::Enhanced] {
        for f in [Format::Dsk, Format::Nib, Format::Woz1, Format::Woz2] {
            // And from wherever the arm was left.
            for quarter in [0, 5, 68, 139] {
                let mut a = machine(model);
                a.bus.disk.drives[0].quarter = quarter;
                a.insert_disc(
                    0,
                    Some(Disc::open(&Disc::with(&d, false, 254, f).save(), false).unwrap()),
                );
                finish(&mut a, 6);
                assert_eq!(a.bus.disk.drives[0].quarter, 0, "{f:?} from {quarter}");
                assert_eq!(
                    a.bus.mem[0x6000..0x6007],
                    [0x60, 0x60, 0x0B, 3, 0x60, 0x0C, 10],
                    "{f:?}"
                );
                for (page, sector) in [(9, 1), (10, 2), (11, 9)] {
                    assert!(
                        a.bus.mem[page * 256..][..256] == d[ORDER[sector] * SECTOR..][..SECTOR],
                        "{f:?}: sector {sector}"
                    );
                }
            }
        }
    }
}

const HARD: &str = "        lda #$4C
        sta $300
        sta $303
        lda $C7FF
        sta $301
        clc
        adc #3
        sta $304
        lda #$C7
        sta $302
        sta $305
";

#[test]
fn a_hard_disc_answers() {
    let block: Vec<u8> = (0..512).map(|i| (i / 3) as u8).collect();
    let mut d = Blocks::blank(1600);
    d.write(700, &block);
    let mut a = machine(Model::Enhanced);
    a.insert_hard(0, Some(d));
    // ProDOS's way: the block's read, changed, and written somewhere else; then how many there are, and one too many.
    run(
        &mut a,
        &format!(
            "{HARD}        ldx #5
@1:     lda what,x
        sta $42,x
        dex
        bpl @1
        jsr $300
        ror $320
        sta $321
        inc $2005
        lda #2
        sta $42
        lda #3
        sta $46
        lda #0
        sta $47
        jsr $300
        ror $322
        lda #0
        sta $42
        jsr $300
        ror $323
        stx $324
        sty $325
        lda #1
        sta $42
        lda #$FF
        sta $47
        jsr $300
        ror $326
        sta $327
here:   jmp here
what:   .byte 1,$70,0,$20,188,2
"
        ),
    );
    let m = &a.bus.mem[0x320..];
    assert_eq!((m[0] >> 7, m[1], m[2] >> 7, m[3] >> 7), (0, 0, 0, 0));
    assert_eq!((m[4], m[5], m[6] >> 7, m[7]), (0x40, 6, 1, 0x27));
    let (mut want, got) = (
        block.clone(),
        a.bus.hard[0].as_ref().unwrap().read(3).unwrap().to_vec(),
    );
    want[5] += 1;
    assert!(got == want);

    // A SmartPort's: what follows the JSR is skipped, and page nought and the stack are as they were.
    a.bus.mem[0x3000..0x3200].fill(0);
    run(
        &mut a,
        &format!(
            "{HARD}        ldx #$12
        stx $42
        inx
        stx $43
        jsr $303
        .byte 1
        .word list
        ror $320
        sta $321
        tsx
        stx $322
        jsr $303
        .byte 77
        .word list
        ror $323
        sta $324
here:   jmp here
list:   .byte 3,1
        .word $3000
        .byte 188,2,0
"
        ),
    );
    let m = &a.bus.mem[0x320..];
    assert_eq!((m[0] >> 7, m[1], m[2], m[3] >> 7, m[4]), (0, 0, 0xFF, 1, 1));
    assert_eq!(a.bus.mem[0x42..0x44], [0x12, 0x13]);
    assert!(a.bus.mem[0x3000..0x3200] == block);
}

/// With a hard disc that's got nothing to start, or none in, it's the floppy's turn.
#[test]
fn the_next_card_is_tried() {
    let mut d = vec![0u8; SIZE];
    d[..4].copy_from_slice(&[1, 0x4C, 1, 8]);
    for hard in [None, Some(Blocks::blank(1600))] {
        let mut a = machine(Model::Enhanced);
        a.insert_hard(0, hard);
        a.bus.card.there = true;
        a.insert_disc(0, Some(Disc::open(&d, false).unwrap()));
        finish(&mut a, 6);
        assert_eq!((a.cpu.pc, a.cpu.x), (0x801, 0x60));
    }
}

#[test]
fn a_mouse_answers() {
    let mut a = machine(Model::Enhanced);
    for (at, v) in [
        (0xC205, 0x38),
        (0xC207, 0x18),
        (0xC20B, 1),
        (0xC20C, 0x20),
        (0xC2FB, 0xD6),
    ] {
        assert_eq!(a.bus.peek(at), v, "{at:X}");
    }
    // By the table: INITMOUSE and SETMOUSE to 1, and then it's moved. (It isn't followed when it's off.)
    let call = "here:   jmp here
call:   pha
        lda $C200,y
        sta $300
        lda #$C2
        sta $301
        pla
        ldx #$C2
        ldy #$20
        jmp ($300)
";
    run(&mut a, &format!("        ldy #$19\n        jsr call\n        lda #1\n        ldy #$12\n        jsr call\n        ror $320\n{call}"));
    let mut k = NO_KEYS;
    (k[16], k[18]) = (100, 200);
    k[8] = 1 << 3;
    a.set_keys(k);
    // READMOUSE, CLEARMOUSE, and SETMOUSE to what it can't be.
    run(
        &mut a,
        &format!(
            "        ldy #$14
        jsr call
        ror $321
        lda $47A
        sta $322
        lda $4FA
        sta $323
        lda $77A
        sta $324
        ldy #$15
        jsr call
        lda $47A
        sta $325
        lda #$10
        ldy #$12
        jsr call
        ror $326
{call}"
        ),
    );
    let m = &a.bus.mem[0x320..];
    assert_eq!(
        (m[0] >> 7, m[1] >> 7, m[2], m[3], m[5], m[6] >> 7),
        (0, 0, 100, 200, 0, 1)
    );
    assert_eq!(m[4] & 0xA0, 0xA0);
}
