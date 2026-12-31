//! How a session starts programs, types, and follows BASIC: with a ROM of a hundred lines that only keeps to what
//! resources/roms/README.md says the core looks for. (basic.rs has the real one.)

use a2_core::machine::{Hardware, Stop};
use a2_core::roms::{Model, Roms};
use a2_core::session::Session;
use a2_core::{asm, expr};
use serde_json::{json, Value};

/// It has a prompt, RUN, which goes through a program's lines doing nothing but count them, and CALL.
const ROM: &str = "
* = $D7D2
; NEWSTT: TXTPTR's at the nought before a line, or a colon.
newstt ldy #0
 lda ($B8),y
 bne colon
 ldy #2
 lda ($B8),y
 beq ended
 iny
 lda ($B8),y
 sta $75
 iny
 lda ($B8),y
 sta $76
 clc
 lda $B8
 adc #4
 sta $B8
 bcc colon
 inc $B9
colon inc $B8           ; to the next colon or nought
 bne c2
 inc $B9
c2 inc $300
 ldy #0
c3 lda ($B8),y
 beq newstt
 cmp #':'
 beq newstt
 inc $B8
 bne c3
 inc $B9
 bne c3
ended lda #$FF
 sta $76
 jmp warm
* = $E000
start lda #$FF
 sta $76
 ldx #0
 lda #$A0
clear sta $400,x
 sta $500,x
 sta $600,x
 sta $700,x
 inx
 bne clear
 lda #$D0            ; the bottom line
 sta $28
 lda #7
 sta $29
warm lda #$DD
 sta $33
 jsr up
 ldy #0
 lda $33
 sta ($28),y
 iny
get lda $C000
 bpl get
 sta $C010
 cmp #$8D
 beq line
 sta ($28),y
 iny
 bne get
line sty $301
 ldy #1
 lda ($28),y
 cmp #$D2
 beq run
 cmp #$C3
 bne warm
; CALL n
 lda #0
 sta $50
 sta $51
 ldy #6
digit lda ($28),y
 and #$7F
 sec
 sbc #'0'
 bcc go
 cmp #10
 bcs go
 pha
 lda $50
 asl
 rol $51
 sta $50
 ldx $51
 asl
 rol $51
 asl
 rol $51
 adc $50
 sta $50
 txa
 adc $51
 sta $51
 pla
 adc $50
 sta $50
 bcc d2
 inc $51
d2 iny
 bne digit
go jsr up
 lda #$E0
 pha
 lda #<warm-1
 pha
 jmp ($50)
run jsr up
 lda #0
 sta $300
 sec
 lda $67
 sbc #1
 sta $B8
 lda $68
 sbc #0
 sta $B9
 jmp newstt
up ldy #0             ; (Only the last two lines: enough to see.)
u2 lda ($28),y
 sta $750,y
 lda #$A0
 sta ($28),y
 iny
 cpy #40
 bne u2
 rts
* = $FA62
reset cld
 ldx #$FF
 txs
 lda $C051
 lda $3F4
 cmp #$A5
 beq warmly
 lda #$A5
 sta $3F4
 lda $C705            ; a hard disc's looked for first
 cmp #3
 bne floppy
 jmp $C700
floppy jmp $C600
warmly jmp start
* = $FDED
cout stx $303         ; (Kept here, since BASIC clears the screen.)
 ldx $302
 sta $B00,x
 inc $302
 ldx $303
 rts
; What a Disk II's own ROM does, near enough: track 0's sector 0 to $800, and off to $801.
* = $F000
boot lda #0
 sta $302
 ldx #0
 ldy #0               ; which numbers the disc's bytes stand for: those with no two noughts together, and two ones
table tya
 ora #$80
 sta $10
 lsr
 and $10
 and #$3F
 beq t3               ; no two ones, below the top
 lda $10
 eor #$FF
 sta $11
 asl
 and $11
 beq t2               ; no two noughts
 sta $12
 sec
 sbc #1
 and $12
 bne t3               ; more than one pair
t2 txa
 sta $A80,y
 inx
t3 iny
 bpl table
 lda $C0E9
 lda $C0EA
 lda $C0EE
 lda $C0EC
find jsr take
f2 cmp #$D5
 bne find
 jsr take
 cmp #$AA
 bne f2
 jsr take
 cmp #$96
 bne f2
 ldy #4
f3 jsr take
 dey
 bne f3
 jsr take             ; ($AA $AA is nought)
 cmp #$AA
 bne find
 jsr take
 cmp #$AA
 bne find
data jsr take
d3 cmp #$D5
 bne data
 jsr take
 cmp #$AA
 bne d3
 jsr take
 cmp #$AD
 bne d3
 ldy #0
 lda #0
 sta $13
twos lda $C0EC
 bpl twos
 tax
 lda $A00,x
 eor $13
 sta $13
 sta $900,y
 iny
 cpy #86
 bne twos
 ldy #0
sixes lda $C0EC
 bpl sixes
 tax
 lda $A00,x
 eor $13
 sta $13
 sta $800,y
 iny
 bne sixes
 ldx #0
join lda $800,y
 lsr $900,x
 rol
 lsr $900,x
 rol
 sta $800,y
 inx
 cpx #86
 bne j2
 ldx #0
j2 iny
 bne join
 ldx #$60
 jmp $801
take lda $C0EC
 bpl take
 rts
* = $FFFA
 .word reset,reset,reset
";

struct Nobody;
impl expr::Scope for Nobody {
    fn name(&self, _: &str) -> Option<i64> {
        None
    }
    fn read(&self, _: u32, _: u32) -> u32 {
        0
    }
}
fn session(model: Model) -> Session {
    let p = asm::assemble(ROM, 0xE000, a2_core::cpu::Chip::Nmos, &Nobody).unwrap();
    let mut b = vec![0; 0x4000];
    for l in &p.lines {
        b[l.address as usize - 0xC000..][..l.bytes.len()].copy_from_slice(&l.bytes);
    }
    let mut r = Roms::default();
    r.machine[model as usize] = std::sync::Arc::new(b);
    r.disk = std::sync::Arc::new([&[0x4C, 0, 0xF0][..], &[0; 253]].concat());
    // The first block to $800, by the card's registers.
    let hard = "* = $C700\n lda #$20\n lda #0\n lda #3\n lda #0\n sta $C0F4\n sta $C0F6\n sta $C0F7\n sta $302\n lda #1\n sta $C0F2\n lda #$70\n sta $C0F3\n lda #8\n sta $C0F5\n lda $C0F0\n ldx #$70\n jmp $801\n";
    let p = asm::assemble(hard, 0xC700, a2_core::cpu::Chip::Nmos, &Nobody).unwrap();
    let mut h: Vec<u8> = p.lines.iter().flat_map(|l| l.bytes.clone()).collect();
    h.resize(256, 0);
    r.hard = std::sync::Arc::new(h);
    let mut s = Session::new();
    s.a2.set_hardware(Hardware { model, ..Hardware::default() }, r).unwrap();
    s
}
fn run(s: &mut Session, seconds: f64) -> bool {
    let end = s.a2.bus.now + (seconds * s.a2.bus.hz() as f64) as u64;
    while s.a2.bus.now < end {
        if s.run(end - s.a2.bus.now) == Stop::Debugger {
            return true;
        }
    }
    false
}
fn ask(s: &mut Session, n: &str, a: Value) -> Value {
    s.command(n, &a).unwrap_or_else(|e| panic!("{n} {a}: {e}"))
}
fn file(name: &str, d: &[u8]) -> String {
    let dir = std::env::temp_dir().join(format!("macapple2-prompt-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let p = dir.join(name);
    std::fs::write(&p, d).unwrap();
    p.to_string_lossy().into_owned()
}

#[test]
fn starts_programs() {
    // Whichever sort of file it was, it's put 77 at $1000.
    let code = [0xA9u8, 77, 0x8D, 0, 0x10, 0x60];
    let mut single = vec![0, 5, 0x16, 0, 0, 2, 0, 0];
    single.extend([0; 16]);
    single.extend([0, 2, 0, 0, 0, 11, 0, 0, 0, 50, 0, 0, 0, 8, 0, 0, 0, 1, 0, 0, 0, 58, 0, 0, 0, 6]);
    single.extend([0, 0xC3, 0, 6, 0, 0, 0x40, 0]);
    single.extend(code);
    let files = [
        ("a.asm", b" lda #77\n sta $1000\n rts\n".to_vec()),
        ("b.s", b"* = $0900\nn = 77\n lda #n\n sta $1000\n rts\n".to_vec()),
        ("c.bin", [&[0u8, 0x40, 6, 0][..], &code].concat()),
        ("D#064000", code.to_vec()),
        ("e.sys", code.to_vec()),
        ("f.as", single),
    ];
    for model in [Model::Enhanced, Model::Plus] {
        let mut s = session(model);
        for (n, d) in &files {
            let a = ask(&mut s, "open", json!({"path": file(n, d)}));
            run(&mut s, 1.5);
            assert_eq!(std::mem::take(&mut s.a2.bus.mem[0x1000]), 77, "{n} {a:#}");
        }
        let a = ask(&mut s, "open", json!({"path": file("a.asm", b" nop\nx: jmp x\n"), "stopAtStart": true}));
        assert_eq!((a["kind"].as_str(), a["entry"].as_u64()), (Some("source"), Some(0x6000)));
        assert!(run(&mut s, 2.0) && s.a2.cpu.pc == 0x6000);
        assert_eq!(ask(&mut s, "source_line", json!({"address": "pc"}))["line"], 1);
    }
}

#[test]
fn follows_basic() {
    let mut s = session(Model::Enhanced);
    let p = file("x.bas", b"10 HOME:PRINT \"A:B\"\n20 REM NOTHING\n30 END\n");
    let a = ask(&mut s, "open", json!({"path": p, "start": false}));
    assert_eq!((a["kind"].as_str(), a["lines"].as_u64()), (Some("basic"), Some(3)));
    assert_eq!(ask(&mut s, "listing", json!({}))["current"], 0);
    ask(&mut s, "add_breakpoint", json!({"kind": "basic", "line": 20}));
    ask(&mut s, "type", json!({"text": "RUN\n"}));
    assert!(run(&mut s, 2.0));
    let l = ask(&mut s, "listing", json!({}));
    assert_eq!((l["current"].as_u64(), l["lines"][1]["text"].as_str()), (Some(20), Some("REM NOTHING")), "{l:#}");
    ask(&mut s, "step", json!({"kind": "basic"}));
    assert!(run(&mut s, 1.0));
    assert_eq!(ask(&mut s, "listing", json!({}))["current"], 30);
    ask(&mut s, "reverse_continue", json!({}));
    assert_eq!(ask(&mut s, "status", json!({}))["basicLine"], 20);
    ask(&mut s, "delete_breakpoint", json!({"all": true}));
    run(&mut s, 0.5);
    assert_eq!(ask(&mut s, "listing", json!({}))["current"], 0);
    assert!(s.command("step", &json!({"kind": "basic"})).is_err());
}

#[test]
fn control_reset() {
    let mut s = session(Model::Enhanced);
    ask(&mut s, "power_cycle", json!({"basic": true}));
    run(&mut s, 0.5);
    s.a2.bus.mem[0x7D0] = 0;
    let mut k = a2_core::keys::NO_KEYS;
    k[7] = 1 << 5;
    s.input(k);
    run(&mut s, 0.1);
    assert_eq!(s.a2.bus.mem[0x7D0], 0, "RESET does nothing by itself");
    k[7] |= 1 << 1;
    s.input(k);
    run(&mut s, 0.1);
    assert_eq!(s.a2.bus.mem[0x7D0], 0xDD);
}

/// A new disc's own first sector says there's nothing to start: so getting there takes the drive, the head and the bits.
#[test]
fn starts_from_discs() {
    let show = |s: &mut Session| s.a2.bus.mem[0xB00..0xB40].iter().map(|c| (c & 0x7F) as char).collect::<String>();
    for (name, system, format) in [("a.dsk", "dos", "dsk"), ("a.po", "prodos", "po"), ("b.dsk", "prodos", "dsk"), ("a.nib", "dos", "nib"), ("a.woz", "dos", "woz"), ("b.woz", "prodos", "woz1"), ("a.2mg", "prodos", "2mg"), ("a.hdv", "prodos", "hdv")] {
        for model in [Model::Enhanced, Model::Plus] {
            let p = file(name, b"");
            a2_core::session::lone_command("new_disc", &json!({"path": p, "system": system, "format": format})).unwrap();
            let mut s = session(model);
            ask(&mut s, "open", json!({"path": p}));
            run(&mut s, 2.0);
            let says = if system == "dos" { "THERE'S NO DOS" } else { "THERE'S NO PRODOS" };
            let t = show(&mut s);
            assert!(t.contains(says), "{name} {format} {model:?} at ${:04X}:\n{t}", s.a2.cpu.pc);
            assert_eq!(s.a2.bus.mem[0x7D0], 0xDD, "and it's gone to BASIC");
        }
    }
    // A floppy that's opened starts, though there's a hard disc that'd go first.
    let mut s = session(Model::Enhanced);
    let (h, f) = (file("both.hdv", b""), file("both.dsk", b""));
    a2_core::session::lone_command("new_disc", &json!({"path": h, "format": "hdv"})).unwrap();
    a2_core::session::lone_command("new_disc", &json!({"path": f, "system": "dos"})).unwrap();
    ask(&mut s, "open", json!({"path": h, "start": false}));
    ask(&mut s, "open", json!({"path": f}));
    run(&mut s, 2.0);
    let t = show(&mut s);
    assert!(t.contains("NO DOS") && s.a2.bus.card.there, "{t}");
    ask(&mut s, "power_cycle", json!({}));
    run(&mut s, 2.0);
    assert!(show(&mut s).contains("NO PRODOS"));
}
