//! The ROMs that come with MacApple2 are what their source says they are, and do what Apple's manuals say a II+ and
//! a IIe do. MACAPPLE2_WRITE_ROM=1 makes them again from resources/roms.

use a2_core::cpu::{Bus as _, Chip};
use a2_core::keys;
use a2_core::machine::{Apple2, Hardware, AUX};
use a2_core::roms::{Model, Roms};
use a2_core::{asm, expr};
use std::path::{Path, PathBuf};

struct Nothing;
impl expr::Scope for Nothing {
    fn name(&self, _: &str) -> Option<i64> {
        None
    }
    fn read(&self, _: u32, _: u32) -> u32 {
        0
    }
}
fn dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../resources/roms")
}

// MARK: Making them

fn assembled(name: &str) -> asm::Program {
    asm::assemble_file(&dir().join(name), Chip::Nmos, &Nothing).unwrap()
}
fn same(name: &str, made: &[u8]) {
    if std::env::var("MACAPPLE2_WRITE_ROM").is_ok() {
        std::fs::write(dir().join(name), made).unwrap();
    }
    assert!(std::fs::read(dir().join(name)).unwrap() == made, "{name} isn't what its source makes");
}

#[test]
fn the_roms_are_their_source() {
    for (name, first) in [("apple2", 0xD000), ("apple2e", 0xC100)] {
        let mut rom = vec![0u8; 0x4000];
        let mut used = vec![false; 0x4000];
        for l in &assembled(&format!("{name}.asm")).lines {
            for (i, b) in l.bytes.iter().enumerate() {
                let a = l.address as usize + i;
                assert!((first..0x1_0000).contains(&a), "{name}: {a:X} isn't in it: {}", l.source);
                assert!(!std::mem::replace(&mut used[a - 0xC000], true), "{name}: two things at {a:X}: {}", l.source);
                rom[a - 0xC000] = *b;
            }
        }
        same(&format!("{name}.rom"), &rom);
    }
    // The cards' are a page each.
    for (name, first) in [("disk2", 0xC600usize), ("harddisc", 0xC700), ("mouse", 0xC200)] {
        let (mut rom, mut next) = (vec![0u8; 256], first);
        for l in &assembled(&format!("{name}.asm")).lines {
            for (i, b) in l.bytes.iter().enumerate() {
                let a = l.address as usize + i;
                assert!((next..first + 256).contains(&a), "{name}: {a:X}: {}", l.source);
                rom[a - first] = *b;
                next = a + 1;
            }
        }
        same(&format!("{name}.rom"), &rom);
    }
    // Rows of eight pictures, 7 across and 8 down.
    let text = std::fs::read_to_string(dir().join("characters.txt")).unwrap();
    let rows: Vec<Vec<&str>> = text.lines().map(|l| l.split("  ").collect::<Vec<_>>()).filter(|r| r.len() == 8 && r.iter().all(|c| c.len() == 7 && c.chars().all(|c| c == '.' || c == '#'))).collect();
    assert_eq!(rows.len(), 128);
    let made: Vec<u8> = (0..1024).map(|i| rows[i / 64 * 8 + i % 8][i / 8 % 8].chars().enumerate().map(|(x, c)| ((c == '#') as u8) << x).sum()).collect();
    same("characters.rom", &made);
}

/// Where books and magazines told programs to call.
#[test]
fn everything_is_where_programs_call_it() {
    const BASIC: &str = "D393 bltu D3D6 getstk D3E3 reason D410 omerr D412 error D43C ready D52C inlin D553 inchr D559 crunch D61A fndlin D649 scrath D665 runc D66C clearc D697 stxtpt D7D2 newstt D849 restor D858 iscntc D93E goto \
        D995 data D998 addon DA0C linget DA46 let DAFB crdo DB3A strout DB5C outdo DD67 frmnum DD6A chknum DD6C chkstr DD7B frmevl DEB2 parchk DEBE chkcom DEC0 synchr DEC9 snerr DFE3 ptrget E07D isletc E10C ayint E199 fcerr E2F2 givayf \
        E301 sngflt E3E7 strlit E452 getspa E484 garba2 E5E2 movstr E5FD frestr E6F5 gtbytc E6F8 getbyt E6FB conint E746 getnum E74C combyt E752 getadr E7A7 fsub E7BE fadd E941 log E97F fmult EA66 fdiv EAF9 movfm EB2B movmf EB53 movfa \
        EB63 movaf EB72 round EB82 sign EBB2 fcomp EBF2 qint EC23 int EC4A fin ED24 linprt ED34 fout EE8D sqr EF09 exp EFAE rnd EFEA cos EFF1 sin F03A tan F09E atn F3D8 hgr2 F3E2 hgr F3F2 hclr F3F6 bkgnd F411 hposn F457 hplot0 F53A hglin \
        F5CB hfind F601 drawsh F65D xdrawsh F6B9 hfns F6F0 sethcol F7D9 getarypt";
    let p = assembled("apple2.asm");
    let e = assembled("apple2e.asm");
    let w: Vec<&str> = BASIC.split_whitespace().collect();
    for x in w.chunks(2) {
        for p in [&p, &e] {
            let at = p.labels.iter().find(|l| l.0 == x[1]).unwrap_or_else(|| panic!("no {}", x[1])).1;
            assert_eq!(format!("{at:04X}"), x[0], "{}", x[1]);
        }
    }
    // And the Monitor's: something starts at each.
    for a in [
        0xF800u16, 0xF80E, 0xF819, 0xF828, 0xF832, 0xF836, 0xF847, 0xF85F, 0xF864, 0xF871, 0xF882, 0xF88E, 0xF8D0, 0xF940, 0xF941, 0xF944, 0xF948, 0xF94A, 0xF953, 0xF956, 0xFA40, 0xFA62, 0xFAA6, 0xFABA, 0xFAD7, 0xFB1E, 0xFB2F, 0xFB39, 0xFB40, 0xFB4B, 0xFB5B,
        0xFB60, 0xFB6F, 0xFB78, 0xFB88, 0xFBC1, 0xFBD9, 0xFBDD, 0xFBE4, 0xFBF0, 0xFBF4, 0xFBFD, 0xFC10, 0xFC1A, 0xFC22, 0xFC24, 0xFC2C, 0xFC42, 0xFC58, 0xFC62, 0xFC66, 0xFC70, 0xFC9C, 0xFC9E, 0xFCA8, 0xFCB4, 0xFCBA, 0xFCC9, 0xFD0C, 0xFD1B, 0xFD35, 0xFD67,
        0xFD6A, 0xFD6F, 0xFD75, 0xFD8B, 0xFD8E, 0xFD92, 0xFD96, 0xFDA3, 0xFDB3, 0xFDDA, 0xFDE3, 0xFDED, 0xFDF0, 0xFDF6, 0xFE1F, 0xFE2C, 0xFE36, 0xFE5E, 0xFE63, 0xFE75, 0xFE80, 0xFE84, 0xFE86, 0xFE89, 0xFE8B, 0xFE93, 0xFE95, 0xFEB0, 0xFEB3, 0xFEB6,
        0xFECD, 0xFEFD, 0xFF2D, 0xFF3A, 0xFF3F, 0xFF4A, 0xFF58, 0xFF59, 0xFF65, 0xFF69, 0xFFA7, 0xFFC7,
    ] {
        for p in [&p, &e] {
            assert!(p.lines.iter().any(|l| l.address == a && !l.bytes.is_empty()), "nothing starts at {a:04X}");
        }
    }
}

// MARK: Using them

struct Mac(Apple2);
impl Mac {
    fn new(model: Model) -> Mac {
        let mut a = Apple2::new();
        a.set_hardware(Hardware { model, ..Hardware::default() }, Roms::default()).unwrap();
        let mut m = Mac(a);
        m.run(1.0);
        let name = if model == Model::Plus { "MACAPPLE ][" } else { "MacApple //e" };
        assert_eq!(m.screen().lines().next().unwrap().trim(), name);
        // (It's waiting for a disc.)
        if !m.screen().ends_with(']') {
            m.0.reset();
            m.run(0.5);
        }
        assert!(m.screen().ends_with(']'), "no prompt:\n{}", m.screen());
        m
    }
    fn run(&mut self, seconds: f64) {
        let to = self.0.bus.now + (seconds * self.0.bus.hz() as f64) as u64;
        self.0.run(to, false);
    }
    /// Types it, and waits until there's a prompt to type more at (or not, if it's waiting for something else).
    fn types(&mut self, t: &str) {
        self.0.bus.type_text(t);
        for _ in 0..2000 {
            self.run(0.05);
            if !self.0.bus.is_typing() {
                break;
            }
        }
        for _ in 0..600 {
            self.run(0.1);
            if matches!(self.screen().lines().last(), Some("]" | "*")) {
                return;
            }
        }
        panic!("it never came back, at {:04X}:\n{}", self.0.cpu.pc, self.screen());
    }
    fn wide(&self) -> bool {
        self.0.bus.is_e() && self.0.bus.peek(0xC01F) & 0x80 != 0
    }
    fn screen(&self) -> String {
        let b = &self.0.bus;
        let alternate = b.is_e() && b.peek(0xC01E) & 0x80 != 0;
        let show = |c: u8| keys::shown(c, alternate, true, !b.is_e());
        let mut lines = vec![];
        for y in 0..24 {
            let at = 0x400 + y % 8 * 128 + y / 8 * 40;
            let l: String = (0..40).flat_map(|x| if self.wide() { vec![show(b.mem[AUX + at + x]), show(b.mem[at + x])] } else { vec![show(b.mem[at + x])] }).collect();
            // (The cursor's whatever it is.)
            lines.push(l.trim_end_matches([' ', '▒']).to_string());
        }
        lines.join("\n").trim_end().to_string()
    }
    /// What a line of BASIC prints.
    fn says(&mut self, t: &str) -> String {
        self.types("HOME\n");
        self.types(&format!("{t}\n"));
        let s = self.screen();
        let s = s.strip_suffix(']').unwrap_or(&s);
        // The line itself may go over two.
        let mut typed = String::new();
        let mut rest = s.lines().skip_while(|l| l.is_empty()).peekable();
        while let Some(l) = rest.next() {
            typed.push_str(l);
            if typed.len() + 1 >= t.trim_end().len() + 1 {
                break;
            }
            typed.push_str(&" ".repeat((40 - l.chars().count() % 40) % 40));
        }
        rest.collect::<Vec<_>>().join("\n").trim().to_string()
    }
}
const ALL: [Model; 3] = [Model::Plus, Model::E, Model::Enhanced];

#[test]
fn starts() {
    for model in [Model::Plus, Model::E, Model::Enhanced] {
        let mut m = Mac::new(model);
        // RESET leaves a program alone, and the vectors say where it goes.
        m.types("10 PRINT \"STILL\";\"HERE\"\n");
        m.0.reset();
        m.run(0.5);
        m.types("RUN\n");
        assert!(m.screen().contains("STILLHERE"), "{}", m.screen());
        let b = &m.0.bus;
        assert_eq!((b.peek(0xFBB3), b.peek(0xFBC0)), match model { Model::Plus => (0xEA, 0xEA), Model::E => (0x06, 0xEA), _ => (0x06, 0xE0) });
        assert_eq!([0xFFFA, 0xFFFB, 0xFFFC, 0xFFFD, 0xFFFE, 0xFFFF].map(|a| b.peek(a)), [0xFB, 0x03, 0x62, 0xFA, 0x40, 0xFA]);
        assert_eq!((b.word(0x3F0), b.word(0x3F2), b.peek(0x3F4)), (0xFA59, 0xE003, 0xE0 ^ 0xA5));
        assert_eq!((b.word(0x67), b.word(0x73), b.peek(0x33), b.peek(0x76)), (0x801, 0xC000, 0xDD, 0xFF));
    }
}

#[test]
fn numbers() {
    let mut m = Mac::new(Model::Plus);
    for (t, want) in [
        ("PRINT 2+2*3;\" \";(2+2)*3;\" \";7/2;\" \";-2^2;\" \";2^10", "8 12 3.5 4 1024"),
        ("PRINT 1/3;\" \";1E10;\" \";.5;\" \";-.001;\" \";123456789", ".333333333 1E+10 .5 -1E-03 123456789"),
        ("PRINT 1234567890", "1.23456789E+09"),
        ("PRINT SQR(2);\" \";EXP(1);\" \";LOG(10)", "1.41421356 2.71828183 2.30258509"),
        ("PRINT SIN(1);\" \";COS(1);\" \";TAN(1)", ".841470985 .540302306 1.55740772"),
        ("PRINT ATN(1)*4", "3.14159266"),
        ("PRINT INT(3.7);INT(-3.5);ABS(-2);SGN(-3);SGN(0);SGN(8)", "3-42-101"),
        ("PRINT 5>3;5<3;NOT 1;NOT 0;1 AND 2;0 OR 0;3<=3;1<>1", "10011010"),
        ("PRINT \"A\"<\"B\";\"AB\"=\"AB\";\"B\"<\"A\"", "110"),
        ("PRINT INT(RND(1)*10)<10;RND(0)=RND(0);RND(-3)=RND(-3)", "111"),
        ("A%=3.9:PRINT A%:A%=-3.1:PRINT A%", "3\n-4"),
        ("PRINT 1E38*10", "?OVERFLOW ERROR"),
        ("PRINT PEEK(-151+65536)=PEEK(-151)", "1"),
    ] {
        assert_eq!(m.says(t), want, "{t}");
    }
}

#[test]
fn strings() {
    let mut m = Mac::new(Model::Enhanced);
    for (t, want) in [
        ("A$=\"HELLO\":PRINT LEFT$(A$,2);\" \";MID$(A$,2,3);\" \";MID$(A$,4);\" \";RIGHT$(A$,1);LEN(A$)", "HE ELL LO O5"),
        ("PRINT ASC(\"A\");CHR$(66);STR$(12)+\"X\";VAL(\"3.5E2\")+1", "65B12X351"),
        ("PRINT LEFT$(\"A\",0)", "?ILLEGAL QUANTITY ERROR"),
        ("PRINT \"small Letters\"", "small Letters"),
        ("PRINT 1,2", "1               2"),
        ("PRINT \"A\";SPC(3);\"B\";TAB(10);\"C\";POS(0)", "A   B    C10"),
    ] {
        assert_eq!(m.says(t), want, "{t}");
    }
    // Enough to have to tidy up, a good many times.
    m.types("HIMEM:8192\n10 DIM A$(20):FOR I=1 TO 400:J=I-INT(I/20)*20:A$(J)=STR$(I)+\"ABCDEFGHIJKLMNOPQRSTUVWXYZ\":NEXT\n20 FOR I=0 TO 19:S=S+VAL(A$(I)):L=L+LEN(A$(I)):NEXT:PRINT \"SUM\";S;\" \";L\nRUN\n");
    assert!(m.screen().contains(&format!("SUM{} {}", (381..=400).sum::<i32>(), 20 * 29)), "{}", m.screen());
}

/// Each message, and the number ONERR gives for it.
#[test]
fn errors() {
    let mut m = Mac::new(Model::Plus);
    for (n, t, message) in [
        (0, "NEXT", "NEXT WITHOUT FOR"),
        (16, "PRINT )", "SYNTAX"),
        (22, "RETURN", "RETURN WITHOUT GOSUB"),
        (42, "READ A", "OUT OF DATA"),
        (53, "PRINT CHR$(300)", "ILLEGAL QUANTITY"),
        (69, "PRINT 1E30*1E30", "OVERFLOW"),
        (77, "DIM A(9999)", "OUT OF MEMORY"),
        (90, "GOTO 7", "UNDEF'D STATEMENT"),
        (107, "PRINT A(11)", "BAD SUBSCRIPT"),
        (120, "DIM B(1):DIM B(1)", "REDIM'D ARRAY"),
        (133, "PRINT 1/0", "DIVISION BY ZERO"),
        (163, "PRINT \"A\"+1", "TYPE MISMATCH"),
        (176, "A$=\"0123456789ABCDEF\":FOR I=1 TO 5:A$=A$+A$:NEXT", "STRING TOO LONG"),
        (224, "PRINT FN Z(1)", "UNDEF'D FUNCTION"),
    ] {
        m.types(&format!("NEW\n10 {t}\nHOME\nRUN\n"));
        assert!(m.screen().contains(&format!("?{message} ERROR IN 10")), "{t}:\n{}", m.screen());
        m.types("5 ONERR GOTO 100\n100 PRINT \"N=\";PEEK(222);\" L=\";PEEK(218)+256*PEEK(219)\nHOME\nRUN\n");
        assert!(m.screen().contains(&format!("N={n} L=10")), "{t}:\n{}", m.screen());
    }
    for (t, want) in [("INPUT A", "?\n?ILLEGAL DIRECT ERROR"), ("NEW", ""), ("CONT", "?CAN'T CONTINUE ERROR"), ("FOO", "?SYNTAX ERROR")] {
        assert_eq!(m.says(t), want, "{t}");
    }
    // RESUME does the statement again.
    m.types("NEW\n10 ONERR GOTO 50\n20 PRINT 6/D;\"!\"\n30 END\n50 D=2:RESUME\nHOME\nRUN\n");
    assert!(m.screen().contains("\n3!"), "{}", m.screen());
}

#[test]
fn programs() {
    let mut m = Mac::new(Model::Enhanced);
    m.types("10 FOR I=1 TO 9 STEP 4:PRINT I;:NEXT I:PRINT\n20 GOSUB 100:ON 2 GOTO 30,40\n30 PRINT \"NO\"\n40 READ A,B$,C%:PRINT A;B$;C%:RESTORE:READ A:PRINT A\n50 DATA 1.5,\"X,Y\",7\n60 DEF FN S(X)=X*X+1:X=9:PRINT FN S(4);\"/\";X\n70 DIM Q(3,3),N$(4):Q(2,3)=9:N$(1)=\"ZZ\":PRINT Q(2,3);N$(1);LEN(N$(2))\n80 POKE 768,96:CALL 768:PRINT PEEK(768):END\n100 PRINT \"SUB\":GOSUB 120:RETURN\n120 POP:RETURN\nHOME\nRUN\n");
    assert!(m.screen().contains("\n159\nSUB\n1.5X,Y7\n1.5\n17/9\n9ZZ0\n96\n"), "{}", m.screen());
    // (A THEN has AT in it, and that’s how Applesoft takes it.)
    m.types("NEW\n30 PRINT 3\n10 PRINT 1:REM  two\n20 A=1:IF A THEN PRINT\"Y\"\nHOME\nLIST\n");
    assert!(m.screen().contains("10  PRINT 1: REM   two\n20 A = 1: IF  AT HEN PRINT \"Y\"\n30  PRINT 3\n"), "{}", m.screen());
    m.types("DEL 10,20\nHOME\nLIST\n");
    assert!(m.screen().contains("LIST\n\n30  PRINT 3\n]"), "{}", m.screen());
    // Typing things in.
    m.types("NEW\n10 INPUT \"NAME?\";A$:INPUT B,C\n20 GET K$:PRINT A$;B+C;\"<\";K$;\">\"\nHOME\nRUN\nBOB\n1\n2\nQ");
    assert!(m.screen().contains("BOB3<Q>"), "{}", m.screen());
    m.types("NEW\n10 A=1:STOP\n20 PRINT A+1\nHOME\nRUN\nA=5\nCONT\n");
    assert!(m.screen().contains("BREAK IN 10") && m.screen().contains("\n6\n"), "{}", m.screen());
    m.types("NEW\n10 GOTO 10\nHOME\nRUN\n\u{3}");
    assert!(m.screen().contains("BREAK IN 10"), "{}", m.screen());
}

/// What the others don't come to.
#[test]
fn the_rest_of_the_statements() {
    let mut m = Mac::new(Model::Enhanced);
    // INVERSE and FLASH by what's in the screen, and NORMAL.
    m.types("HOME:VTAB 10:INVERSE:PRINT \"A1\":FLASH:PRINT \"A1\":NORMAL:PRINT \"A1\"\n");
    let line = |m: &Mac, y: usize| [0, 1].map(|x| m.0.bus.mem[0x400 + y % 8 * 128 + y / 8 * 40 + x]);
    assert_eq!([9, 10, 11].map(|y| line(&m, y)), [[0x01, 0x31], [0x41, 0x71], [0xC1, 0xB1]]);
    for (t, want) in [
        // USR goes through $0A, with its number in the accumulator, and gives back what it leaves: here, itself.
        ("POKE 10,76:POKE 11,0:POKE 12,3:POKE 768,96:PRINT USR(12.5)", "12.5"),
        ("POKE 1013,76:POKE 1014,0:POKE 1015,3:&:PRINT \"BACK\"", "BACK"),
        ("POKE 768,7:WAIT 768,2:WAIT 768,8,8:PRINT \"DONE\"", "DONE"),
        ("VTAB 20:PRINT PEEK(37);\" \";:HTAB 9:PRINT PEEK(36)", "19      8"),
        ("LOMEM:8192:PRINT PEEK(105)+256*PEEK(106):HIMEM:16384:PRINT PEEK(116)", "8192\n64"),
        ("HIMEM:49152:PRINT FRE(0)<0;FRE(\"\")>0", "10"),
        ("PRINT \"A\":PR#0:IN#0:PRINT \"B\"", "A\nB"),
        ("SPEED=100:PRINT \"SLOW\":SPEED=255", "SLOW"),
        ("A=5:STORE A", "?OUT OF DATA ERROR"),
        ("GR:COLOR=9:HLIN 3,9 AT 5:VLIN 2,8 AT 20:PLOT 0,0:PRINT SCRN(4,5);SCRN(20,8);SCRN(20,9);SCRN(0,0)", "9909"),
        ("TEXT:PRINT PEEK(34);PEEK(35)", "024"),
        ("HGR2:PRINT PEEK(230)", "64"),
        ("TEXT", ""),
        ("PRINT PDL(0)>=0;PDL(1)<256", "11"),
    ] {
        let s = m.says(t);
        // (GR's picture is in the same memory, above it.)
        assert!(s == want || s.ends_with(&format!("\n{want}")), "{t}: {s}");
    }
    // SPEED= really is slower.
    let time = |m: &mut Mac, s: u8| {
        let from = m.0.bus.now;
        m.types(&format!("SPEED={s}:FOR I=1 TO 100:PRINT \"+\";:NEXT:SPEED=255\n"));
        m.0.bus.now - from
    };
    assert!(time(&mut m, 50) > 2 * time(&mut m, 255));
    // Control-Y in the Monitor.
    m.types("CALL -151\n3F8:4C 00 03\n300:A9 D9 4C ED FD\n\u{19}\n");
    assert!(m.screen().ends_with("Y\n*"), "{}", m.screen());
}

/// ONERR and an interrupt from the keyboard, stopping a listing, and starting again.
#[test]
fn control_c_and_reset() {
    let mut m = Mac::new(Model::Plus);
    m.types("10 ONERR GOTO 50\n20 GOTO 20\n50 PRINT \"N=\";PEEK(222)\nHOME\nRUN\n\u{3}");
    assert!(m.screen().contains("N=255"), "{}", m.screen());
    // RESET with its check byte wrong starts everything again.
    m.types("NEW\n10 PRINT 1\n");
    m.0.bus.mem[0x3F4] ^= 1;
    m.0.reset();
    m.run(1.0);
    m.0.reset();
    m.run(0.5);
    m.types("HOME\nLIST\n");
    assert_eq!(m.screen(), "\n]LIST\n\n]");
}

// MARK: The screen

#[test]
fn editing() {
    for model in ALL {
        let mut m = Mac::new(model);
        // Up to the line above, along it with the right arrow, and something else at the end.
        m.types("10 PRINT \"ONE\"\n\u{1b}I \u{15}\u{15}\u{15}\u{15}\u{15}\u{15}\u{15}\u{15}\u{15}\u{15}TWO\"\nRUN\n");
        assert!(m.screen().contains("\nTWO\n"), "{}", m.screen());
        // Back with the left arrow, and Control-X gives up.
        m.types("PRINT 12\u{8}3\nPRINT 9\u{18}PRINT 8\n");
        assert!(m.screen().contains("\n13\n") && m.screen().contains("\\\n") && m.screen().contains("\n8\n"), "{}", m.screen());
        // ESC @ clears, and ESC E and F clear from here.
        m.types("\u{1b}@PRINT 5\n");
        assert_eq!(m.screen(), "PRINT 5\n5\n\n]");
    }
}

#[test]
fn windows() {
    for model in ALL {
        let mut m = Mac::new(model);
        m.types("10 HOME:FOR I=0 TO 23:VTAB I+1:HTAB 1:PRINT \"0123456789012345678901234567890123456789\";:NEXT\n20 POKE 32,10:POKE 33,20:POKE 34,5:POKE 35,15:HOME:FOR I=1 TO 12:PRINT I;\"ABCDEFGHIJKLMNOPQRSTU\":NEXT\n30 GET A$:TEXT:HOME\nRUN\n ");
        m.0.bus.type_text("RUN\n");
        m.run(8.0);
        let s = m.screen();
        let l: Vec<&str> = s.lines().collect();
        assert_eq!((l[4], &l[15][..40]), ("0123456789012345678901234567890123456789", "0123456789012345678901234567890123456789"), "{s}");
        assert_eq!((l[12], l[13]), ("012345678912ABCDEFGHIJKLMNOPQR0123456789", "0123456789STU                 0123456789"), "{s}");
    }
}

#[test]
fn eighty_columns() {
    let mut m = Mac::new(Model::Enhanced);
    m.types("PR#3\n");
    assert!(m.wide());
    m.types("10 PRINT \"A\";:HTAB 60:PRINT \"AT 60\":PRINT PEEK(33)\nRUN\n");
    assert!(m.screen().contains(&format!("A{}AT 60\n80\n", " ".repeat(58))), "{}", m.screen());
    m.types("HOME\nFOR I=1 TO 30:PRINT I;TAB(40);\"X\":NEXT\n");
    assert!(m.screen().contains(&format!("30{}X\n", " ".repeat(37))) && !m.screen().contains("\n8 "), "{}", m.screen());
    // To 40 and back with ESC, and out of it altogether.
    m.types("\u{1b}4PRINT 41\n");
    assert!(!m.wide() && m.screen().contains("\n41\n"), "{}", m.screen());
    m.types("\u{1b}8PRINT 81\n");
    assert!(m.wide() && m.screen().contains("\n81\n"), "{}", m.screen());
    m.types("\u{1b}\u{11}PRINT 40\n");
    assert!(!m.wide() && m.screen().contains("\n40\n"), "{}", m.screen());
    assert_eq!((m.0.bus.word(0x36), m.0.bus.word(0x38)), (0xFDF0, 0xFD1B));
    // What makes it an 80 column card to Pascal.
    assert_eq!([0xC305, 0xC307, 0xC30B, 0xC30C].map(|a| m.0.bus.peek(a)), [0x38, 0x18, 0x01, 0x88]);
}

// MARK: The Monitor

#[test]
fn monitor() {
    for model in ALL {
        let mut m = Mac::new(model);
        m.types("CALL -151\n300:A9 C1 20 ED FD 60\n300G\n");
        assert!(m.screen().contains("*300G\nA"), "{}", m.screen());
        m.types("300.305\n310<300.305M\n310.315 20+13 50-1\n");
        assert!(m.screen().contains("0300- A9 C1 20 ED FD 60\n") && m.screen().contains("0310- A9 C1 20 ED FD 60\n=33\n=4F"), "{}", m.screen());
        m.types("303:FF\n310<300.305V\n303:ED\n300L\n");
        assert!(m.screen().contains("0300-   A9 C1       LDA   #$C1\n0302-   20 ED FD    JSR   $FDED\n0305-   60          RTS"), "{}", m.screen());
        m.types("310<300.305V\n303:FF\n310<300.305V\n");
        assert!(m.screen().ends_with("310<300.305V\n\n0303-FF (ED)\n*"), "{}", m.screen());
        // A BRK shows the registers, and then G goes on with them.
        m.types("300:A9 12 A2 34 A0 56 00\n300G\n");
        assert!(m.screen().contains("0308-") && m.screen().contains("A=12 X=34 Y=56"), "{}", m.screen());
        m.types("\u{3}\nPRINT 7\n");
        assert!(m.screen().ends_with("\n7\n\n]"), "{}", m.screen());
    }
}

/// Every opcode, as the core's own disassembler has it.
#[test]
fn lists_every_opcode() {
    for (model, chip) in [(Model::Plus, Chip::Nmos), (Model::Enhanced, Chip::Cmos)] {
        let mut m = Mac::new(model);
        m.types("CALL -151\n");
        for op in 0..=255u8 {
            m.0.bus.mem[0x300..0x303].copy_from_slice(&[op, 0x12, 0x34]);
            // (Straight to INSTDSP: typing every one would take all day.)
            m.0.bus.mem[0x3A] = 0;
            m.0.bus.mem[0x3B] = 3;
            m.0.bus.mem[0x310..0x316].copy_from_slice(&[0x20, 0xD0, 0xF8, 0x4C, 0x13, 0x03]);
            (m.0.cpu.pc, m.0.cpu.next) = (0x310, Default::default());
            m.run(0.06);
            let s = m.screen();
            let line = s.lines().rfind(|l| l.starts_with("0300-")).unwrap_or_else(|| panic!("{op:02X}:\n{s}")).to_string();
            let known = if chip == Chip::Nmos { !a2_core::disasm::undocumented(op) && !matches!(op, 0x9C | 0x9E) } else { a2_core::disasm::look(op, chip).0 != "nop" || op == 0xEA };
            // (The IIe's leaves out the Rockwell and WDC ones, which Apple's chip hasn't got.)
            if !known || chip == Chip::Cmos && (op & 7 == 7 || matches!(op, 0xCB | 0xDB)) {
                assert!(line.contains("???"), "{op:02X} {line}");
                continue;
            }
            let name = a2_core::disasm::look(op, chip).0.to_uppercase();
            assert_eq!(line.split_whitespace().skip_while(|w| w.ends_with('-') || w.len() == 2).next(), Some(name.as_str()), "{op:02X} {line}");
        }
    }
}

#[test]
fn assembles_a_line_at_a_time() {
    let mut m = Mac::new(Model::Enhanced);
    m.types("CALL -151\n!\n300:LDA #$C2\n sta $12,X\n BNE $300\n JMP ($1234)\n INC\n LDA ($12)\n JSR FDED\n BOO\n LDA $1234,Y\n LDA $12,Y\n LDA ($12),Y\n STZ 1234\n BRA 300\n\n");
    let want = [0xA9, 0xC2, 0x95, 0x12, 0xD0, 0xFA, 0x6C, 0x34, 0x12, 0x1A, 0xB2, 0x12, 0x20, 0xED, 0xFD, 0xB9, 0x34, 0x12, 0xB9, 0x12, 0x00, 0xB1, 0x12, 0x9C, 0x34, 0x12, 0x80, 0xE4];
    assert_eq!(m.0.bus.mem[0x300..][..want.len()], want, "{}", m.screen());
}

// MARK: From machine code

/// Calls something with these in the registers, and says how long it took and what came back.
fn call(m: &mut Mac, at: u16, r: [u8; 3], carry: bool) -> (u64, [u8; 3], bool) {
    m.0.bus.mem[0x300..0x306].copy_from_slice(&[0x20, at as u8, (at >> 8) as u8, 0x4C, 0x03, 0x03]);
    let c = &mut m.0.cpu;
    (c.pc, c.next, c.a, c.x, c.y) = (0x300, Default::default(), r[0], r[1], r[2]);
    c.p = c.p & !1 | carry as u8;
    let from = m.0.bus.now;
    while m.0.cpu.pc != 0x303 {
        m.0.step();
        assert!(m.0.bus.now - from < 3_000_000, "{at:04X} never came back");
    }
    let c = &m.0.cpu;
    (m.0.bus.now - from, [c.a, c.x, c.y], c.p & 1 != 0)
}

#[test]
fn routines() {
    for model in ALL {
        let mut m = Mac::new(model);
        // WAIT takes (26 + 27A + 5A²) / 2 cycles, and there's the JSR.
        for a in [1u64, 12, 64, 200] {
            let took = call(&mut m, 0xFCA8, [a as u8, 0, 0], false).0;
            assert!(took.abs_diff((26 + 27 * a + 5 * a * a) / 2) < 14, "{a}: {took}");
        }
        // Where each line of text starts.
        for y in 0..24usize {
            call(&mut m, 0xFBC1, [y as u8, 0, 0], false);
            assert_eq!(m.0.bus.word(0x28) as usize, 0x400 + y % 8 * 128 + y / 8 * 40);
        }
        // A paddle's count is about how far round it is.
        for want in [0u8, 40, 128, 255] {
            let mut k = keys::NO_KEYS;
            k[12] = want;
            m.0.set_keys(k);
            m.run(0.01);
            let y = call(&mut m, 0xFB1E, [0, 0, 0], false).1[2];
            assert!(y.abs_diff(want) < 3, "{want}: {y}");
        }
        // Lo-res: what's put is what's there.
        call(&mut m, 0xFB40, [0; 3], false);
        call(&mut m, 0xF864, [9, 0, 0], false);
        call(&mut m, 0xF800, [21, 0, 13], false);
        assert_eq!([(21, 13), (20, 13), (21, 12)].map(|(y, x)| call(&mut m, 0xF871, [y, 0, x], false).1[0]), [9, 0, 0]);
    }
}

#[test]
fn hires() {
    let mut m = Mac::new(Model::Plus);
    m.types("HGR:HCOLOR=3:HPLOT 10,20 TO 200,90:HPLOT 270,5 TO 270,150:HPLOT 0,159 TO 279,159\n");
    let lit = |m: &Mac, x: usize, y: usize| m.0.bus.mem[0x2000 + (y & 7) * 1024 + (y >> 3 & 7) * 128 + (y >> 6) * 40 + x / 7] >> (x % 7) & 1 != 0;
    let mut n = 0;
    for y in 0..159 {
        for x in 0..269 {
            if lit(&m, x, y) {
                n += 1;
                // Nowhere's further than a dot from the line itself.
                assert!((20.0 + (x as f64 - 10.0) * 70.0 / 190.0 - y as f64).abs() <= 1.0, "{x},{y}");
            }
        }
    }
    assert!((191..=261).contains(&n), "{n}");
    assert!(lit(&m, 10, 20) && lit(&m, 200, 90));
    assert!((5..=150).all(|y| lit(&m, 270, y)) && (0..280).all(|x| lit(&m, x, 159)));
    // A shape: a square of four sides, drawn, and then XDRAWn away.
    m.types("NEW\n10 HGR:FOR I=0 TO 7:READ A:POKE 768+I,A:NEXT:DATA 1,0,4,0,53,63,36,0\n20 POKE 232,0:POKE 233,3:ROT=0:SCALE=9:HCOLOR=3\n30 XDRAW 1 AT 100,80\nRUN\n");
    let count = |m: &Mac| m.0.bus.mem[0x2000..0x4000].iter().map(|b| (b & 127).count_ones()).sum::<u32>();
    assert!(count(&m) > 18, "{}", count(&m));
    m.types("XDRAW 1 AT 100,80\n");
    assert_eq!(count(&m), 0);
}

#[test]
fn between_the_two_memories() {
    let mut m = Mac::new(Model::Enhanced);
    for i in 0..300 {
        m.0.bus.mem[0x2000 + i] = (i * 7) as u8;
    }
    let to = |m: &mut Mac, a: [u16; 3]| for (i, a) in a.into_iter().enumerate() {
        m.0.bus.mem[0x3C + i * 2 + (i == 2) as usize * 2..][..2].copy_from_slice(&a.to_le_bytes());
    };
    to(&mut m, [0x2000, 0x212B, 0x3000]);
    call(&mut m, 0xC311, [0; 3], true);
    assert!((0..300).all(|i| m.0.bus.mem[AUX + 0x3000 + i] == (i * 7) as u8));
    to(&mut m, [0x3000, 0x312B, 0x4000]);
    call(&mut m, 0xC311, [0; 3], false);
    assert!((0..300).all(|i| m.0.bus.mem[0x4000 + i] == (i * 7) as u8));
    // XFER to something over there that comes back the same way, with the registers left alone.
    m.0.bus.mem[AUX + 0x1000..][..12].copy_from_slice(&[0x8D, 0x00, 0x20, 0x8E, 0x01, 0x20, 0x18, 0xB8, 0x4C, 0x08, 0x10, 0x00]);
    m.0.bus.mem[0x3ED..0x3EF].copy_from_slice(&[0x00, 0x10]);
    m.0.bus.mem[0x300..0x305].copy_from_slice(&[0x38, 0xB8, 0x4C, 0x14, 0xC3]);
    let c = &mut m.0.cpu;
    (c.pc, c.next, c.a, c.x) = (0x300, Default::default(), 0x5A, 0xA5);
    m.run(0.001);
    assert_eq!((m.0.cpu.pc, &m.0.bus.mem[AUX + 0x2000..][..2]), (0x1008, &[0x5A, 0xA5][..]));
}

/// An interrupt leaves everything as it was, whatever was switched in.
#[test]
fn interrupts() {
    for model in [Model::Plus, Model::Enhanced] {
        let mut m = Mac::new(model);
        // The timer on the Mockingboard, and a count at $6000.
        m.types("CALL -151\n320:EE 00 60 2C 04 C4 A5 45 40\n3FE:20 03\n");
        m.0.bus.mem[0x6000] = 0;
        // (Waiting for a key, a IIe has its own ROM where the card is.)
        m.0.bus.write(0xC006, 0);
        for (r, v) in [(11, 0x40), (14, 0xC0), (4, 0x00), (5, 0x10)] {
            m.0.bus.write(0xC400 + r, v);
        }
        // Counting in all three registers, with sums to check them by.
        let code = [0x58, 0xA9, 0, 0xA2, 0, 0xA0, 0, 0x18, 0x69, 1, 0xE8, 0xC8, 0x8D, 0, 0x61, 0xEC, 0, 0x61, 0xD0, 6, 0xCC, 0, 0x61, 0xF0, 0xEE, 0xEA, 0x02];
        m.0.bus.mem[0x1000..][..code.len()].copy_from_slice(&code);
        (m.0.cpu.pc, m.0.cpu.next) = (0x1000, Default::default());
        m.run(1.0);
        assert!(m.0.bus.mem[0x6000] > 100, "{model:?}: {}", m.0.bus.mem[0x6000]);
        assert!((0x1007..0x1019).contains(&m.0.cpu.pc) || m.0.cpu.pc < 0x400 || m.0.cpu.pc >= 0xC000, "{model:?}: it stopped at {:04X}", m.0.cpu.pc);
    }
}

/// What WRITE puts on a tape has the times in it that the manual says, and READ makes the same bytes of it.
#[test]
fn tape() {
    let mut m = Mac::new(Model::Enhanced);
    let start = |m: &mut Mac, at: u16, from: u16, to: u16| {
        m.0.bus.mem[0x300..0x306].copy_from_slice(&[0x20, at as u8, (at >> 8) as u8, 0x4C, 0x03, 0x03]);
        m.0.bus.mem[0x3C..0x40].copy_from_slice(&[from as u8, (from >> 8) as u8, to as u8, (to >> 8) as u8]);
        (m.0.cpu.pc, m.0.cpu.next) = (0x300, Default::default());
    };
    let kept: Vec<u8> = (0..300u32).map(|i| (i * 37 >> 1) as u8).collect();
    m.0.bus.mem[0x2000..0x212C].copy_from_slice(&kept);
    start(&mut m, 0xFECD, 0x2000, 0x212B);
    let (mut turns, mut was) = (vec![], m.0.bus.cassette);
    while m.0.cpu.pc != 0x303 {
        m.0.step();
        if m.0.bus.cassette != was {
            was = !was;
            turns.push(m.0.bus.now);
        }
    }
    let half: Vec<f64> = turns.windows(2).map(|w| (w[1] - w[0]) as f64 * 1e6 / m.0.bus.hz() as f64).collect();
    let leader = half.iter().take_while(|h| (**h - 650.0).abs() < 30.0).count();
    assert!(leader > 10000, "{leader}");
    let near = |h: f64, want: f64| (h - want).abs() < 25.0;
    assert!(near(half[leader], 200.0) && near(half[leader + 1], 250.0), "{:?}", &half[leader..leader + 4]);
    assert_eq!(half.len(), leader + 2 + 301 * 16);
    assert!(half[leader + 2..].as_chunks::<2>().0.iter().all(|[a, b]| near(*a, 250.0) && near(*b, 250.0) || near(*a, 500.0) && near(*b, 500.0)));
    // And back, a little faster than it was, as another recorder might.
    start(&mut m, 0xFEFD, 0x4000, 0x412B);
    let (from, first) = (m.0.bus.now, turns[0]);
    let mut n = 0;
    while m.0.cpu.pc != 0x303 {
        m.0.step();
        while n < turns.len() && m.0.bus.now - from > (turns[n] - first) * 19 / 20 {
            m.0.bus.cassette = !m.0.bus.cassette;
            n += 1;
        }
        assert!(m.0.bus.now - from < 30_000_000, "READ never came back");
    }
    assert!(m.0.bus.mem[0x4000..0x412C] == kept[..]);
    assert!(!m.screen().contains("ERR"), "{}", m.screen());
}
