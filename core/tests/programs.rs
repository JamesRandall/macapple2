//! The programs that come with MacApple2 start, show what they should, and stop when they're asked.

use a2_core::session::Session;
use a2_core::{asm, expr};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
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
fn path(name: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../resources/programs").join(name)
}
fn ask(s: &mut Session, n: &str, a: Value) -> Value {
    s.command(n, &a).unwrap_or_else(|e| panic!("{n} {a}: {e}"))
}
fn run(s: &mut Session, seconds: f64) {
    let end = s.a2.bus.now + (seconds * s.a2.bus.hz() as f64) as u64;
    while s.a2.bus.now < end {
        s.run(end - s.a2.bus.now);
    }
}
fn open(name: &str, model: &str) -> Session {
    let mut s = Session::new();
    ask(&mut s, "set_machine", json!({"model": model}));
    ask(&mut s, "power_cycle", json!({"basic": true}));
    ask(&mut s, "open", json!({"path": path(name).to_str().unwrap()}));
    s
}
fn screen(s: &mut Session) -> String {
    ask(s, "screen_text", json!({}))["text"].as_str().unwrap().to_string()
}
/// How many colours there are, and how much of the picture isn't its commonest.
fn picture(s: &mut Session) -> (usize, f64) {
    let mut n: HashMap<u32, usize> = HashMap::new();
    let p = s.a2.bus.video.picture();
    for c in p.iter() {
        *n.entry(*c).or_default() += 1;
    }
    (n.len(), 1.0 - *n.values().max().unwrap() as f64 / p.len() as f64)
}
/// Where a program's labels are.
fn labels(name: &str) -> HashMap<String, usize> {
    asm::assemble_file(&path(name), a2_core::cpu::Chip::Nmos, &Nothing).unwrap().labels.into_iter().map(|(n, a)| (n.to_lowercase(), a as usize)).collect()
}

#[test]
fn each_starts_goes_on_and_stops() {
    // How long each takes to have something to look at, and how much of the screen that has something on it.
    for (name, seconds, colours, full) in [("Patchwork.bas", 18.0, 4, 0.5), ("Pendulum.bas", 40.0, 2, 0.02), ("Starlings.asm", 8.0, 4, 0.5), ("Lanterns.asm", 10.0, 7, 0.5), ("Harp.asm", 5.0, 5, 0.1), ("Magpie.asm", 9.0, 5, 0.5)] {
        for model in ["ii+", "iie", "enhanced"] {
            let mut s = open(name, model);
            run(&mut s, seconds);
            if name == "Lanterns.asm" && model == "ii+" {
                assert!(screen(&mut s).contains("NEEDS A IIE"), "{}", screen(&mut s));
                continue;
            }
            let (c, f) = picture(&mut s);
            assert!(c >= colours && f > full, "{name} on a {model}: {c} colours, and {f:.2} of it");
            // Something moves.
            let seen: HashSet<Vec<u32>> = (0..5).map(|_| {
                run(&mut s, 0.4);
                s.a2.bus.video.picture().to_vec()
            }).collect();
            assert!(seen.len() > 3, "{name} on a {model} has stopped");
            // ESC goes back to BASIC, which still works.
            s.a2.bus.type_text("\u{1b}");
            run(&mut s, 6.0);
            s.a2.bus.type_text("PRINT 6*7;\"!\"\n");
            run(&mut s, 1.0);
            assert!(screen(&mut s).contains("42!"), "{name} on a {model}:\n{}", screen(&mut s));
        }
    }
}

/// Every one of the harp's notes, from what the Mockingboard's told, against the prelude's first four bars.
#[test]
fn the_harp_plays_bach() {
    let mut s = open("Harp.asm", "ii+");
    let at = labels("Harp.asm");
    let (note, voice, low, high) = (at["note"], 0xCF, at["pitchlo"], at["pitchhi"]);
    let mut heard = vec![];
    let mut was = 0xFF;
    while heard.len() < 64 {
        run(&mut s, 0.005);
        let m = &s.a2.bus.mem;
        if s.a2.bus.now > 40_000_000 {
            panic!("it's only played {heard:?}");
        }
        let v = m[voice] as usize;
        // VOICE is the next to play, so the last's the one before.
        if v < 6 && v as u8 != was && m[note + (v + 5) % 6] != 0 {
            if was != 0xFF || v == 1 {
                let n = m[note + (v + 5) % 6] as usize - 1;
                let wave = m[low + n] as f64 + m[high + n] as f64 * 256.0;
                heard.push((69.0 + 12.0 * (1_020_484.0 / 16.0 / wave / 440.0).log2()).round() as i32);
            }
            was = v as u8;
        }
    }
    let bars = [[60, 64, 67, 72, 76], [60, 62, 69, 74, 77], [59, 62, 67, 74, 77], [60, 64, 67, 72, 76]];
    let want: Vec<i32> = bars.iter().flat_map(|b| [0, 1, 2, 3, 4, 2, 3, 4, 0, 1, 2, 3, 4, 2, 3, 4].map(|i| b[i])).collect();
    assert_eq!(heard, want);
}

/// How it goes is up to when it's started, and the player's a bad one: it gets a day done about one time in twelve.
#[test]
fn a_magpie_can_bring_things_home() {
    let mut best = (0, 0);
    for late in [0.91, 0.0, 0.29, 1.31, 0.13, 1.87, 0.73, 0.41, 2.03, 1.07, 0.57, 1.61, 2.29, 2.51, 2.77, 3.01, 3.23, 3.49, 3.71, 3.97] {
        let (most, worst, days) = plays_magpie(late);
        assert!(worst < 3, "nothing ever hurt it");
        best = best.max((days, most));
        if days >= 2 && most >= 6 {
            return;
        }
    }
    panic!("{:X}0 points, day {}", best.1, best.0);
}
/// Plays it, by the keys: up to what's shiny, and back to the nest with it. The most points, fewest lives and days.
fn plays_magpie(late: f64) -> (i32, i32, i32) {
    let at = labels("Magpie.asm");
    let mut s = open("Magpie.asm", "ii+");
    run(&mut s, 7.0 + late);
    s.a2.bus.type_text(" ");
    run(&mut s, 2.0);
    let get = |s: &Session, n: &str| s.a2.bus.mem[at[n]] as i32;
    let (mut most, mut worst, mut days, mut games) = (0, 3, 1, 1);
    for _ in 0..30 * 240 {
        run(&mut s, 1.0 / 30.0);
        let (x, y) = (get(&s, "birdx"), get(&s, "birdy"));
        most = most.max(get(&s, "score") + get(&s, "scorehi") * 256);
        days = days.max(get(&s, "day"));
        let lives = get(&s, "lives");
        worst = worst.min(lives);
        if lives == 0 {
            games += 1;
            if games > 6 {
                break;
            }
            run(&mut s, 6.0);
            s.a2.bus.type_text(" ");
            run(&mut s, 2.0);
            s.a2.bus.type_text(" ");
            run(&mut s, 1.5);
            continue;
        }
        let to = if get(&s, "carrying") != 0 {
            (34, 62)
        } else {
            let m = &s.a2.bus.mem;
            // (Not one that the cat's by, if there's another.)
            let cat = m[at["catx"]] as i32;
            let cost = |i: &usize| {
                let i = m[at["spot"] + i] as usize;
                let (px, py) = (m[at["spotx"] + i] as i32, m[at["spoty"] + i] as i32);
                (px - x).abs() + if py > 110 && (px - cat).abs() < 60 { 1000 } else { 0 }
            };
            let Some(i) = (0..3).filter(|i| m[at["thing"] + i] != 0).min_by_key(cost) else { continue };
            if cost(&i) >= 1000 {
                (x, 70)
            } else {
                let i = m[at["spot"] + i] as usize;
                (m[at["spotx"] + i] as i32, m[at["spoty"] + i] as i32)
            }
        };
        // Over or under the hawk, if it's near.
        let (hx, hy) = (get(&s, "hawkx"), get(&s, "hawky"));
        let to = if get(&s, "hawkon") != 0 && (hx - x).abs() < 70 && (hy - y).abs() < 45 { (to.0, if y <= hy && y > 14 { (hy - 60).max(14) } else { hy + 50 }) } else { to };
        let falling = get(&s, "birdvyh") < 128;
        let going = s.a2.bus.mem[at["birdvxh"]] as i8 as i32;
        let away = to.0 - x;
        if !s.a2.bus.is_typing() && falling && (y > to.1 + 2 || away.abs() > 30 && y > 40 && y > to.1 - 12) {
            // Slows down when it's nearly there.
            s.a2.bus.type_text(if away.abs() < 12 && going == 0 { " " } else if away - going * 12 > 0 { "\u{15}" } else { "\u{8}" });
        }
    }
    println!("{most:X}0 points, day {days}, {games} games");
    (most, worst, days)
}

#[test]
fn lanterns_leave_the_picture_alone() {
    let mut s = open("Lanterns.asm", "enhanced");
    run(&mut s, 30.0);
    let at = labels("Lanterns.asm");
    // Under a column with no lantern in it, it's the picture that was kept.
    let m = &s.a2.bus.mem;
    let mut n = 0;
    for c in (0..20).filter(|c| m[at["alive"] + c] == 0) {
        n += 1;
        for y in 0..192 {
            let row = (y & 7) * 1024 + (y >> 3 & 7) * 128 + (y >> 6) * 40 + c * 2;
            for i in 0..2 {
                assert_eq!((m[0x2000 + row + i], m[a2_core::machine::AUX + 0x2000 + row + i]), (m[0x6000 + row + i], m[0x4000 + row + i]), "column {c}, line {y}");
            }
        }
    }
    assert!((4..18).contains(&n), "{} lanterns", 20 - n);
}
