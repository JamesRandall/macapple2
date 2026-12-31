//! The session: what the app, the agent and the command line use. Nothing here needs BASIC: basic.rs has what does.

use a2_core::machine::Stop;
use a2_core::session::{lone_command, Session};
use serde_json::{json, Value};

fn session() -> Session {
    Session::new()
}
/// Whether the debugger stopped it.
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
fn lone(n: &str, a: Value) -> Value {
    lone_command(n, &a).unwrap_or_else(|e| panic!("{n} {a}: {e}"))
}
fn folder(test: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!("macapple2-test-{}-{test}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    dir
}
fn file(test: &str, name: &str, d: &[u8]) -> String {
    let p = folder(test).join(name);
    std::fs::write(&p, d).unwrap();
    p.to_string_lossy().into_owned()
}
/// Puts a program in and goes to it, by the debugger's own commands.
fn start(s: &mut Session, text: &str) {
    ask(s, "assemble", json!({"source": text, "address": "$6000", "write": true}));
    ask(s, "set_register", json!({"name": "sp", "value": 255}));
    ask(s, "set_register", json!({"name": "pc", "value": "$6000"}));
}

#[test]
fn steps_stops_and_goes_back() {
    let mut s = session();
    start(&mut s, "start: ldx #5\nloop: txa\n jsr show\n dex\n bne loop\ndone: jmp done\nshow:\n sta $1000,x\n rts\n");
    let pc = |s: &Session| s.a2.cpu.pc;
    let step = |s: &mut Session, k: &str| {
        ask(s, "step", json!({"kind": k}));
        assert!(run(s, 1.0), "{k}");
    };
    step(&mut s, "into");
    step(&mut s, "into");
    assert_eq!(pc(&s), 0x6003);
    step(&mut s, "into");
    let stack = ask(&mut s, "call_stack", json!({}));
    assert_eq!(stack.as_array().unwrap().len(), 2, "{stack:#}");
    step(&mut s, "out");
    assert_eq!(pc(&s), 0x6006);
    step(&mut s, "into");
    step(&mut s, "into");
    step(&mut s, "into");
    step(&mut s, "over");
    assert_eq!((pc(&s), s.a2.cpu.x), (0x6006, 4));
    ask(&mut s, "add_breakpoint", json!({"address": "show", "condition": "x == 2"}));
    assert!(run(&mut s, 1.0));
    assert_eq!((s.a2.cpu.x, s.a2.bus.mem[0x1003]), (2, 3));
    let at = s.a2.bus.now;
    ask(&mut s, "back", json!({"count": 4}));
    assert!(s.a2.bus.now < at && s.a2.cpu.x == 3);
    assert!(run(&mut s, 1.0) && s.a2.bus.now == at, "it goes the same way again");
    // What it writes, and going back to it.
    ask(&mut s, "delete_breakpoint", json!({"all": true}));
    ask(&mut s, "add_breakpoint", json!({"kind": "write", "address": "$1000", "length": 2}));
    assert!(run(&mut s, 1.0));
    assert!(ask(&mut s, "stop_reason", json!({}))["text"].as_str().unwrap().contains("wrote $01 to $1001"));
    let at = s.a2.bus.now;
    run(&mut s, 0.5);
    ask(&mut s, "reverse_continue", json!({}));
    assert_eq!(s.a2.bus.now, at);
    for bad in [json!({"address": "nowhere"}), json!({"address": 0, "condition": "1+"}), json!({"kind": "odd", "address": 0}), json!({"kind": "scanline", "line": 262})] {
        assert!(s.command("add_breakpoint", &bad).is_err(), "{bad}");
    }
}

#[test]
fn the_beam_interrupts_and_crashes() {
    let mut s = session();
    start(&mut s, "x: jmp x\n");
    ask(&mut s, "add_breakpoint", json!({"kind": "scanline", "line": 100}));
    assert!(run(&mut s, 0.1) && a2_core::debug::line(&s.a2) == 100);
    let first = s.a2.bus.now;
    assert!(run(&mut s, 0.1));
    assert!((s.a2.bus.now - first).abs_diff(262 * 65) < 12);
    ask(&mut s, "delete_breakpoint", json!({"all": true}));
    // The mouse's interrupt, sixty times a second, with a RAM vector.
    ask(&mut s, "add_breakpoint", json!({"kind": "interrupt", "source": "irq", "log": "at {pc} line {scanline:d}"}));
    start(&mut s, " lda $C08B\n lda $C08B\n lda #<irq\n sta $FFFE\n lda #>irq\n sta $FFFF\n sta $C0A1\n lda #9\n sta $C0A1\n lda #0\n sta $C0A0\n cli\nx: jmp x\nirq: pha\n lda #1\n sta $C0A0\n pla\n rti\n");
    assert!(!run(&mut s, 0.5));
    let l = ask(&mut s, "log", json!({}));
    assert!((29..=31).contains(&l["lines"].as_array().unwrap().len()), "{l:#}");
    ask(&mut s, "delete_breakpoint", json!({"all": true}));
    // A plain IIe's 6502 can stop dead.
    ask(&mut s, "set_machine", json!({"model": "iie"}));
    start(&mut s, " lda #1\n .byte 2\n");
    ask(&mut s, "add_breakpoint", json!({"kind": "crash"}));
    assert!(run(&mut s, 1.0) && s.a2.cpu.jammed);
}

#[test]
fn looks_inside() {
    let mut s = session();
    start(&mut s, " lda $C050\n lda $C052\n lda $C057\n sta $C00D\n lda $C05E\nx: jmp x\n");
    run(&mut s, 0.1);
    let h = ask(&mut s, "hardware", json!({}));
    assert_eq!((h["video"]["mode"].as_str(), h["drives"].as_array().map(|d| d.len())), (Some("Double hi-res"), Some(2)), "{h:#}");
    assert_eq!(h["switches"].as_array().unwrap().iter().find(|x| x["name"] == "80COL").unwrap()["on"], true);
    let d = ask(&mut s, "disassemble", json!({"address": "$6000", "count": 3}));
    assert!(d.to_string().contains("TXTCLR"), "{d:#}");
    for c in ["status", "registers", "machine", "breakpoints", "profile", "trace", "source_files", "snapshots", "timeline", "listing", "variables", "options", "log", "disc", "printer", "screen_text", "stop_reason"] {
        ask(&mut s, c, json!({}));
    }
    ask(&mut s, "poke", json!({"address": "$24000", "value": 0x5A}));
    assert_eq!(s.a2.bus.mem[0x14000], 0x5A);
    let f = ask(&mut s, "search", json!({"hex": "5a"}));
    assert!(f.to_string().contains(&0x24000.to_string()), "{f:#}");
    for m in ["rgb", "white", "green", "amber", "colour"] {
        assert_eq!(ask(&mut s, "options", json!({"monitor": m}))["monitor"], m);
    }
    assert!(s.command("nonsense", &json!({})).is_err());
    assert_eq!(lone("colours", json!({}))[9]["name"], "Orange");
}

#[test]
fn keeps_and_rewinds() {
    let mut s = session();
    start(&mut s, "x: inc $1000\n bne x\n inc $1001\n jmp x\n");
    run(&mut s, 0.2);
    ask(&mut s, "keep", json!({"name": "one"}));
    let (at, m) = (s.a2.bus.now, s.a2.bus.mem[0x1000..0x1002].to_vec());
    run(&mut s, 5.0);
    let state = s.a2.save_state();
    let now = s.a2.bus.now;
    assert!(ask(&mut s, "status", json!({}))["canRewindSeconds"].as_f64().unwrap() > 4.0);
    ask(&mut s, "rewind", json!({"seconds": 2}));
    assert!((now - s.a2.bus.now).abs_diff(2 * 1_020_484) < 100);
    let left = now - s.a2.bus.now;
    s.run(left);
    while s.a2.bus.now < now {
        s.run(now - s.a2.bus.now);
    }
    assert!(s.a2.save_state() == state, "it goes the same way again");
    ask(&mut s, "restore", json!({"name": "one"}));
    assert_eq!((s.a2.bus.now, s.a2.bus.mem[0x1000..0x1002].to_vec()), (at, m));
}

#[test]
fn floppies_go_in_floppy_drives() {
    let p = file("which", "Which.dsk", &[0; 143_360]);
    let mut s = session();
    assert_eq!(ask(&mut s, "open", json!({"path": p, "drive": 2, "start": false}))["drive"], 2);
    for d in [3, 4] {
        assert!(s.command("open", &json!({"path": p, "drive": d, "start": false})).is_err());
    }
    assert_eq!(s.a2.discs().map(|d| d.is_some()), [false, true]);
}

#[test]
fn files_on_discs() {
    let t = "discs";
    let bas = file(t, "hello.bas", b"10 PRINT \"HELLO\"\n20 GOTO 10\n");
    let pic = file(t, "PIC#062000", &[7; 8192]);
    // (An AppleSingle, of a file of $300 bytes for $0300.)
    let mut single = vec![0, 5, 0x16, 0, 0, 2, 0, 0];
    single.extend([0; 16]);
    single.extend([0, 2, 0, 0, 0, 11, 0, 0, 0, 50, 0, 0, 0, 8, 0, 0, 0, 1, 0, 0, 0, 58, 0, 0, 0, 5]);
    single.extend([0, 0xC3, 0, 6, 0, 0, 3, 0, 1, 2, 3, 4, 5]);
    let single = file(t, "code.as", &single);
    for (name, system, folder_size) in [("a.dsk", "dos", 560), ("b.do", "dos", 560), ("c.nib", "dos", 560), ("d.woz", "dos", 560), ("e.po", "prodos", 280), ("f.dsk", "prodos", 280), ("g.2mg", "prodos", 280), ("h.hdv", "prodos", 20480), ("i.woz1", "prodos", 280)] {
        // (Its extension's enough to say what's wanted, but WOZ 1's is the same as 2's.)
        let p = folder(t).join(name.replace("woz1", "woz")).to_string_lossy().into_owned();
        let mut a = json!({"path": p, "system": system, "name": "TEST", "now": 1_798_675_200u64});
        if name.ends_with("woz1") {
            a["format"] = json!("woz1");
        }
        lone("new_disc", a);
        for f in [&bas, &pic, &single] {
            lone("add", json!({"path": p, "from": f, "now": 1_798_675_200u64}));
        }
        let v = lone("look", json!({"path": p}));
        let files = v["files"].as_array().unwrap();
        assert_eq!((files.len(), v["blocks"].as_u64()), (3, Some(folder_size)), "{name} {v:#}");
        assert_eq!((files[0]["name"].as_str(), files[1]["load"].as_u64(), files[2]["load"].as_u64(), files[2]["size"].as_u64()), (Some("HELLO"), Some(0x2000), Some(0x300), Some(5)), "{name} {v:#}");
        assert_eq!(lone("extract", json!({"path": p, "file": "hello", "text": true}))["text"].as_str().unwrap().trim_end(), "10 PRINT \"HELLO\"\n20 GOTO 10", "{name}");
        let to = folder(t).join("out");
        lone("extract", json!({"path": p, "file": "pic", "to": to}));
        assert!(std::fs::read(&to).unwrap() == [7; 8192]);
        // And in the machine: changed there, saved, and looked at again.
        let mut s = session();
        let v = ask(&mut s, "open", json!({"path": p, "start": false}));
        let n = v["drive"].as_u64().unwrap();
        assert_eq!(n, if name == "h.hdv" { 3 } else { 1 });
        let w = ask(&mut s, "disc", json!({"drive": n}))["writes"].as_u64().unwrap();
        ask(&mut s, "disc", json!({"drive": n, "do": "delete", "file": "PIC"}));
        ask(&mut s, "disc", json!({"drive": n, "do": "add", "from": bas, "file": "SECOND"}));
        assert!(ask(&mut s, "disc", json!({"drive": n}))["writes"].as_u64().unwrap() > w, "{name}: an app has to know to save it");
        let out = folder(t).join(format!("out-{name}")).to_string_lossy().replace("woz1", "woz");
        ask(&mut s, "disc", json!({"drive": n, "do": "save", "path": out}));
        let v = lone("look", json!({"path": out}));
        let mut names: Vec<&str> = v["files"].as_array().unwrap().iter().map(|f| f["name"].as_str().unwrap()).collect();
        names.sort();
        assert_eq!(names.len(), 3, "{name} {v:#}");
        assert!(names.contains(&"SECOND") && names.contains(&"HELLO"), "{names:?}");
        ask(&mut s, "disc", json!({"drive": n, "do": "eject"}));
        assert!(ask(&mut s, "disc", json!({"drive": n})).is_null());
        assert!(s.command("disc", &json!({"drive": n, "do": "save", "path": out})).is_err());
    }
}

#[test]
fn says_no_politely() {
    let t = "no";
    let mut s = session();
    for (n, d) in [("odd.xyz", &b"what"[..]), ("x.dsk", &[0; 1000]), ("x.woz", b"WOZ2\xFF\n\r\n\0\0\0\0"), ("x.2mg", b"2IMGxxxx"), ("x.bin", &[1, 2, 3]), ("x.zip", b"PK\x03\x04"), ("x.bas", b"PRINT"), ("x.asm", b" what #1"), ("x.po", &[]), ("s.bin", &[0, 5, 0x16, 0, 0, 2])] {
        let p = file(t, n, d);
        assert!(s.command("open", &json!({"path": p})).is_err(), "{n}");
        assert!(n == "x.asm" || lone_command("look", &json!({"path": p})).is_err(), "{n}");
    }
}

#[test]
fn changes_the_machine() {
    let mut s = session();
    let m = ask(&mut s, "set_machine", json!({"model": "ii+", "standard": "pal", "mouse": false}));
    assert_eq!((m["model"].as_str(), m["standard"].as_str(), m["mouse"].as_bool(), m["memory"].as_u64(), m["hz"].as_u64()), (Some("ii+"), Some("PAL"), Some(false), Some(64), Some(1_015_657)));
    // A ROM of someone's own.
    let mut rom = vec![0xEAu8; 0x3000];
    rom[0x2FFC..].copy_from_slice(&[0, 0xE0, 0, 0xE0]);
    let p = file("machine", "mine.rom", &rom);
    let m = ask(&mut s, "set_machine", json!({"roms": [p]}));
    assert_eq!((m["roms"]["machine"]["bundled"].as_bool(), m["roms"]["disk"]["bundled"].as_bool()), (Some(false), Some(true)), "{m:#}");
    run(&mut s, 0.001);
    assert!(s.a2.cpu.pc > 0xE000);
    assert_eq!(ask(&mut s, "peek", json!({"address": 0x31000, "length": 2}))["hex"], "EAEA");
    // A state from it isn't for a machine without it.
    let state = s.a2.save_state();
    ask(&mut s, "set_machine", json!({"roms": []}));
    assert!(s.load_state(&state).unwrap_err().contains("machine ROM"));
    assert!(s.command("set_machine", &json!({"model": "ii"})).is_err(), "there's none of ours for that");
    assert!(s.command("set_machine", &json!({"model": "iigs"})).is_err());
    // The clock goes by the host's.
    ask(&mut s, "set_clock", json!({"seconds": 951_782_399}));
    run(&mut s, 1.5);
    assert_eq!(ask(&mut s, "hardware", json!({}))["time"], "2000-02-29T00:00:00");
}

#[test]
fn traces_and_profiles() {
    let mut s = session();
    start(&mut s, "x: inc $1000\n jmp x\n");
    ask(&mut s, "trace", json!({"on": true}));
    ask(&mut s, "profile", json!({"on": true}));
    run(&mut s, 0.1);
    let t = ask(&mut s, "trace", json!({"on": false, "count": 10}));
    assert_eq!(t["lines"].as_array().unwrap().len(), 10);
    let p = ask(&mut s, "profile", json!({"on": false}));
    assert!(p["cycles"].as_u64().unwrap() > 90_000);
    let d = ask(&mut s, "disassemble", json!({"address": "COUT", "count": 1}));
    assert_eq!(d[0]["symbol"], "COUT", "{d:#}");
    let f = ask(&mut s, "search", json!({"hex": "EE00104C0060"}));
    assert_eq!(f["addresses"], json!([0x6000]));
}
