//! With MacApple2's own ROMs: BASIC, starting from discs, and making programs from text as the ROM does.

use a2_core::machine::Stop;
use a2_core::roms::{Model, Roms};
use a2_core::session::{lone_command, Session};
use a2_core::basic;
use serde_json::{json, Value};

/// (While they're being written there's nothing in them, and nothing here can be tried.)
fn there() -> bool {
    let r = Roms::default();
    let all = [&r.machine[Model::Plus as usize], &r.machine[Model::Enhanced as usize], &r.disk, &r.hard, &r.mouse, &r.characters[1]];
    let yes = all.iter().all(|d| d.iter().any(|b| *b != 0));
    if !yes {
        eprintln!("NOT TRIED: resources/roms hasn't got its ROMs yet.");
    }
    yes
}
fn session(model: &str) -> Session {
    let mut s = Session::new();
    s.command("set_machine", &json!({"model": model})).unwrap();
    s.command("power_cycle", &json!({"basic": true})).unwrap();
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
fn screen(s: &mut Session) -> String {
    ask(s, "screen_text", json!({}))["text"].as_str().unwrap().to_string()
}
fn wait(s: &mut Session, seconds: f64, text: &str) {
    for _ in 0..(seconds * 5.0) as u32 {
        if screen(s).contains(text) {
            return;
        }
        run(s, 0.2);
    }
    panic!("no “{text}” in {seconds} seconds:\n{}", screen(s));
}
fn file(name: &str, d: &[u8]) -> String {
    let dir = std::env::temp_dir().join(format!("macapple2-basic-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let p = dir.join(name);
    std::fs::write(&p, d).unwrap();
    p.to_string_lossy().into_owned()
}

const PROGRAM: &str = r###"10 REM  A REMARK: WITH "THINGS" IN
20 A=1:B%=10:C$="HELLO":D=1.5:E=1E10:F=-.25
30 PRINT A;B%,C$:?A:PRINT"X"
40 IF A=1 THEN 60:GOTO 30
50 ON A GOSUB 100,110:GO TO 20
60 DATA 1,2,"A:B",FOR:READ X,Y,Z$
70 DEF FN A(X)=X*2+A:PRINT FN A(3)
80 FORI=1TO10STEP2:NEXTI:RETURN
90 FORX=ATOB:IFXORYTHEN30
95 HGR2:HCOLOR=3:HPLOT 1,2 TO 3,4:X=SCRN(1,2):HLIN 1,2 AT 3:Y=ATN(1)
100 PRINT LEFT$(C$,2)+MID$(C$,2)+CHR$(65)
110 POKE 49200,0:CALL -936:WAIT 1,2:ONERR GOTO 10
120 DIM A(1,2),N$(3):A(1,2)=NOT A AND 5 OR 6
"###;

#[test]
fn tokenises_like_the_rom() {
    if !there() {
        return;
    }
    let mut s = session("ii+");
    ask(&mut s, "type", json!({"text": PROGRAM}));
    while s.a2.bus.is_typing() {
        run(&mut s, 0.2);
    }
    run(&mut s, 1.0);
    let ours = basic::tokenise(PROGRAM).unwrap();
    let rom = &s.a2.bus.mem[0x801..0x801 + ours.len() + 40];
    let (a, b) = (basic::list(&ours), basic::list(rom));
    for (x, y) in a.iter().zip(&b) {
        assert_eq!((x.number, &x.text), (y.number, &y.text));
    }
    assert_eq!(a.len(), b.len(), "{}", screen(&mut s));
    assert_eq!(&rom[..ours.len()], &ours[..]);
}

#[test]
fn every_model_does_sums() {
    if !there() {
        return;
    }
    for model in ["ii+", "iie", "enhanced"] {
        let mut s = session(model);
        ask(&mut s, "type", json!({"text": "PRINT 2+2*3;\"!\"\n"}));
        wait(&mut s, 3.0, "8!");
        ask(&mut s, "open", json!({"path": file("x.bas", b"10 PRINT \"FROM A FILE\"\n20 PR#1:PRINT \"PRINTED\":PR#0\n")}));
        wait(&mut s, 3.0, "\nFROM A FILE");
        run(&mut s, 1.0);
        assert!(ask(&mut s, "printer", json!({}))["text"].as_str().unwrap().contains("PRINTED"), "{model}");
        ask(&mut s, "open", json!({"path": file("x.asm", b" lda #\"!\"|$80\n jsr $FDED\n lda #\"?\"|$80\n jmp $FDED\n")}));
        wait(&mut s, 3.0, "!?");
    }
}

#[test]
fn debugs_basic() {
    if !there() {
        return;
    }
    let mut s = session("enhanced");
    ask(&mut s, "set_listing", json!({"text": "10 N%=3:T$=\"A2\":DIM A(2,1)\n20 A(1,1)=1.5\n30 FOR I=1 TO 3\n40 X=X+I\n50 NEXT\n60 PRINT \"TOTAL\";X\n", "run": true}));
    ask(&mut s, "add_breakpoint", json!({"kind": "basic", "line": 40}));
    assert!(run(&mut s, 3.0));
    for want in [50, 40] {
        ask(&mut s, "step", json!({"kind": "basic"}));
        assert!(run(&mut s, 1.0));
        assert_eq!(ask(&mut s, "listing", json!({}))["current"], want);
    }
    let v = ask(&mut s, "variables", json!({}));
    let get = |n: &str| v.as_array().unwrap().iter().find(|x| x["name"] == n).map(|x| x["value"].as_str().unwrap().to_string()).unwrap_or_else(|| panic!("{n}: {v:#}"));
    assert_eq!((get("N%"), get("T$"), get("X"), get("I")), ("3".into(), "\"A2\"".into(), "1".into(), "2".into()));
    assert!(get("A(2,1)").contains("1.5"), "{v:#}");
    ask(&mut s, "delete_breakpoint", json!({"all": true}));
    wait(&mut s, 2.0, "TOTAL6");
}

#[test]
fn starts_from_discs() {
    if !there() {
        return;
    }
    // A new disc has nothing to start, and says so: which takes the drive's ROM, the head and the bits to do.
    for (name, system, says) in [("a.dsk", "dos", "THERE'S NO DOS"), ("b.po", "prodos", "THERE'S NO PRODOS"), ("c.nib", "dos", "THERE'S NO DOS"), ("d.woz", "dos", "THERE'S NO DOS"), ("e.hdv", "prodos", "THERE'S NO PRODOS")] {
        for model in ["ii+", "enhanced"] {
            let p = file(name, b"");
            lone_command("new_disc", &json!({"path": p, "system": system})).unwrap();
            let mut s = session(model);
            ask(&mut s, "open", json!({"path": p}));
            wait(&mut s, 6.0, says);
        }
    }
}
