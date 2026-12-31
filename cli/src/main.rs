//! macapple2-cli: an Apple II without a window.

use a2_core::keys::{self, NO_KEYS};
use a2_core::roms::Model;
use a2_core::session::{lone_command, Session};
use a2_core::{png, video, Stop};
use serde_json::{json, Value};
use std::process::exit;

const HELP: &str = "\
macapple2-cli: an Apple II without a window.

  macapple2-cli run [FILE] [options]     Run a disc (woz, dsk, do, po, nib, 2mg), hard disc (hdv, 2mg, po), BASIC (bas),
                                         6502 source (asm, s), program (bin, AppleSingle) or save state, or a ZIP of one
      --seconds N           Emulated seconds to run (10)
      --type TEXT           Type this when it’s ready (\\n for RETURN)
      --press AT:KEY[+KEY][:FOR]   Hold keys at a time, for so many seconds (0.1). Repeatable
      --screenshot FILE     Write the last frame, as a PNG
      --text                Print what’s on the screen at the end
      --wav FILE            Write the sound
      --state FILE          Write a save state at the end
      --from FILE           Start from a save state
      --model MODEL         ii+, iie or enhanced (which it is if you don’t say)
      --pal                 A European one, with 50 frames a second
      --monitor KIND        colour, rgb, white, green or amber
      --rom FILE            Use your own ROM instead of MacApple2’s. Repeatable
      --drive2 FILE         Put a disc in the second drive
      --save-disc FILE      Write out the disc in drive 1 at the end
      --bare                Put source straight in memory and run it, with no ROM looked at
      --log ADDRESS=TEXT    A log point: prints TEXT, with its {expressions}, each time ADDRESS runs
  macapple2-cli info FILE                What’s on a disc, or in a program
  macapple2-cli extract DISC FILE TO [--text]   Copy a file off a disc
  macapple2-cli add DISC FILE [NAME]     Copy a file on to a disc
  macapple2-cli delete DISC NAME         Delete one
  macapple2-cli new-disc FILE [SYSTEM]   A new disc: dos, prodos or none
  macapple2-cli list FILE                A BASIC program as text
  macapple2-cli assemble FILE.asm OUT [--raw]   Assemble a program, with DOS’s four bytes in front or without
  macapple2-cli rom FILE                 What a ROM is
  macapple2-cli bench [FILE] [SECONDS] [options]   How fast it runs, with its sound and pictures made";

fn fail<T>(e: impl std::fmt::Display) -> T {
    eprintln!("macapple2-cli: {e}");
    exit(1)
}

fn machine() -> Session {
    Session::new()
}
fn command(s: &mut Session, name: &str, a: Value) -> Value {
    s.command(name, &a).unwrap_or_else(fail)
}

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let arg = |i: usize| a.get(i).map(|s| s.as_str()).unwrap_or_else(|| { println!("{HELP}"); exit(2) });
    let print = |v: Result<Value, String>| println!("{}", serde_json::to_string_pretty(&v.unwrap_or_else(fail)).unwrap());
    match arg(0) {
        "run" => run(&a[1..], None),
        "bench" => run(&[&a[1..2.min(a.len())], &a[3.min(a.len())..]].concat(), Some(a.get(2).and_then(|s| s.parse().ok()).unwrap_or(60.0))),
        "info" => print(lone_command("look", &json!({"path": arg(1)}))),
        "list" => println!("{}", lone_command("look", &json!({"path": arg(1)})).unwrap_or_else(fail)["text"].as_str().unwrap_or("That isn’t a BASIC program.")),
        "rom" => print(lone_command("rom", &json!({"path": arg(1)}))),
        "extract" => print(lone_command("extract", &json!({"path": arg(1), "file": arg(2), "to": arg(3), "text": a[4..].iter().any(|x| x == "--text")}))),
        "add" => print(lone_command("add", &json!({"path": arg(1), "from": arg(2), "file": a.get(3)}))),
        "delete" => print(lone_command("delete", &json!({"path": arg(1), "file": arg(2)}))),
        "new-disc" => print(lone_command("new_disc", &json!({"path": arg(1), "system": a.get(2)}))),
        "assemble" => {
            let s = machine();
            let v = a2_core::debug::View { c: &s.a2, symbols: &s.symbols };
            let p = a2_core::asm::assemble_file(std::path::Path::new(arg(1)), s.a2.cpu.chip, &v).unwrap_or_else(fail);
            let code: Vec<_> = p.lines.iter().filter(|l| !l.bytes.is_empty()).collect();
            let from = code.iter().map(|l| l.address).min().unwrap_or_else(|| fail("There’s no code in it."));
            let end = code.iter().map(|l| l.address as usize + l.bytes.len()).max().unwrap();
            let mut b = vec![0u8; end - from as usize];
            for l in code {
                b[(l.address - from) as usize..][..l.bytes.len()].copy_from_slice(&l.bytes);
            }
            let entry = p.entry.unwrap_or(from);
            let head = if a.iter().any(|x| x == "--raw") { vec![] } else { [from.to_le_bytes(), (b.len() as u16).to_le_bytes()].concat() };
            std::fs::write(arg(2), [&head[..], &b].concat()).unwrap_or_else(fail);
            println!("{} bytes at ${from:04X}, starting at ${entry:04X}", b.len());
        }
        "help" | "--help" | "-h" => println!("{HELP}"),
        c => fail(format!("There’s no “{c}” command. Try “macapple2-cli help”.")),
    }
}

fn run(a: &[String], bench: Option<f64>) {
    let (mut file, mut seconds) = (None, bench.unwrap_or(10.0));
    let (mut shot, mut wav, mut state, mut from, mut typed) = (None, None, None, None, None);
    let (mut second, mut save, mut bare, mut monitor) = (None, None, false, None);
    let (mut presses, mut logs, mut text, mut hardware) = (Vec::new(), Vec::new(), false, json!({}));
    let mut roms = Vec::new();
    let mut it = a.iter();
    while let Some(x) = it.next() {
        let mut next = || it.next().cloned().unwrap_or_else(|| fail(format!("{x} needs something after it.")));
        match x.as_str() {
            "--seconds" => seconds = next().parse().unwrap_or_else(fail),
            "--screenshot" => shot = Some(next()),
            "--wav" => wav = Some(next()),
            "--state" => state = Some(next()),
            "--from" => from = Some(next()),
            "--type" => typed = Some(next().replace("\\n", "\n")),
            "--log" => logs.push(next()),
            "--text" => text = true,
            "--pal" => hardware["standard"] = json!("PAL"),
            "--model" => hardware["model"] = json!(next()),
            "--monitor" => monitor = Some(next()),
            "--drive2" => second = Some(next()),
            "--save-disc" => save = Some(next()),
            "--bare" => bare = true,
            "--rom" => roms.push(next()),
            "--press" => {
                let p = next();
                let w: Vec<&str> = p.split(':').collect();
                let at: f64 = w[0].parse().unwrap_or_else(fail);
                let keys: Vec<u8> = w.get(1).copied().unwrap_or("").split('+').map(|k| keys::named(k).unwrap_or_else(|| fail(format!("There’s no “{k}” key.")))).collect();
                presses.push((at, at + w.get(2).map_or(0.1, |s| s.parse().unwrap_or_else(fail)), keys));
            }
            o if o.starts_with("--") => fail(format!("There’s no {o} option.")),
            f => file = Some(f.to_string()),
        }
    }
    let mut s = machine();
    s.rewind.enabled = false;
    if !roms.is_empty() {
        hardware["roms"] = json!(roms);
    }
    command(&mut s, "set_machine", hardware);
    if let Some(m) = monitor {
        command(&mut s, "options", json!({"monitor": m}));
    }
    if let Some(f) = second {
        command(&mut s, "open", json!({"path": f, "drive": 2, "start": false}));
    }
    match (&file, from) {
        (Some(f), _) if bare => {
            let v = a2_core::debug::View { c: &s.a2, symbols: &s.symbols };
            let p = a2_core::asm::assemble_file(std::path::Path::new(f), s.a2.cpu.chip, &v).unwrap_or_else(fail);
            for l in &p.lines {
                s.a2.bus.mem[l.address as usize..][..l.bytes.len()].copy_from_slice(&l.bytes);
            }
            // (It'd be about to look for where RESET goes.)
            s.a2.cpu.next = Default::default();
            s.a2.cpu.pc = p.entry.unwrap_or_else(|| fail("There’s no code in it."));
        }
        (_, Some(f)) => s.load_state(&std::fs::read(f).unwrap_or_else(fail)).unwrap_or_else(fail),
        (Some(f), _) => {
            command(&mut s, "open", json!({"path": f}));
        }
        // (With nothing in the drive it'd wait for ever: so it's reset, to BASIC.)
        _ if s.a2.bus.hardware.model == Model::Original => s.a2.power_cycle(),
        _ => command_boot(&mut s),
    }
    if let Some(t) = typed {
        command(&mut s, "type", json!({"text": t}));
    }
    for l in logs {
        let (at, text) = l.split_once('=').unwrap_or_else(|| fail("A log point is ADDRESS=TEXT."));
        command(&mut s, "add_breakpoint", json!({"address": at, "log": text}));
    }
    let begin = s.a2.seconds();
    let start = std::time::Instant::now();
    let (mut sound, mut logged) = (Vec::new(), 0);
    while s.a2.seconds() < begin + seconds {
        let t = s.a2.seconds() - begin;
        let mut rows = NO_KEYS;
        for k in presses.iter().filter(|p| t >= p.0 && t < p.1).flat_map(|p| &p.2) {
            rows[*k as usize >> 4] |= 1 << (k & 7);
        }
        s.input(rows);
        if s.run(100_000) == Stop::Debugger {
            break;
        }
        s.a2.bus.catch_up();
        // (What an app would do with each frame.)
        if bench.is_some() {
            std::hint::black_box(s.a2.bus.video.picture());
        }
        if wav.is_some() {
            sound.append(&mut s.a2.bus.sound.output);
        } else {
            s.a2.bus.sound.output.clear();
        }
        for l in s.debug.log.iter().filter(|l| l.number > logged) {
            println!("{:10.4}  {}", l.at as f64 / s.a2.bus.hz() as f64, l.text);
        }
        logged = s.debug.log_total;
    }
    let took = start.elapsed().as_secs_f64();
    if bench.is_some() {
        println!("{seconds:.0} emulated seconds in {took:.2}: {:.1} times a real one’s speed.", seconds / took);
    }
    if let Some(p) = shot {
        std::fs::write(p, png::encode(s.a2.bus.video.picture(), video::WIDTH, 1, 2)).unwrap_or_else(fail);
    }
    if text {
        println!("{}", command(&mut s, "screen_text", json!({}))["text"].as_str().unwrap());
    }
    if let Some(p) = wav {
        let n = sound.len() as u32 * 2;
        let mut o = b"RIFF".to_vec();
        o.extend((n + 36).to_le_bytes());
        o.extend(b"WAVEfmt \x10\0\0\0\x01\0\x02\0\x44\xAC\0\0\x10\xB1\x02\0\x04\0\x10\0data");
        o.extend(n.to_le_bytes());
        o.extend(sound.iter().flat_map(|v| v.to_le_bytes()));
        std::fs::write(p, o).unwrap_or_else(fail);
    }
    if let Some(p) = state {
        std::fs::write(p, s.a2.save_state()).unwrap_or_else(fail);
    }
    if let Some(p) = save {
        command(&mut s, "disc", json!({"do": "save", "path": p}));
    }
}

fn command_boot(s: &mut Session) {
    command(s, "power_cycle", json!({"basic": true}));
}
