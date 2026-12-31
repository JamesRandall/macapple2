//! What's inside the machine, for the debugger's windows and for agents: as JSON, and as the text on the screen.

use crate::disc::{Disc, Format};
use crate::fs::{Sort, Volume};
use crate::hard::Blocks;
use crate::machine::{Apple2, Place};
use crate::roms::{self, Model};
use crate::{basic, debug, hex, keys, video};
use serde_json::{json, Value};

pub fn registers(c: &Apple2) -> Value {
    let z = &c.cpu;
    let flags: String = "NV-BDIZC".chars().enumerate().map(|(i, n)| if z.p & 0x80 >> i != 0 { n } else { '·' }).collect();
    json!({"pc": z.pc, "a": z.a, "x": z.x, "y": z.y, "sp": z.s, "p": z.p, "flags": flags, "jammed": z.jammed, "chip": if c.bus.hardware.model == Model::Enhanced { "65C02" } else { "6502" }})
}

pub fn colour(n: u8) -> Value {
    let n = n as usize & 15;
    json!({"number": n, "name": video::COLOURS[n], "rgb": video::palette()[n].to_le_bytes()[..3].iter().fold(0u32, |v, b| v << 8 | *b as u32)})
}

pub const MODES: [&str; 7] = ["Text, 40 columns", "Text, 80 columns", "Lo-res", "Double lo-res", "Hi-res", "Double hi-res", "Hi-res, 80 columns off"];
/// What's being shown, by the switches as they are.
pub fn mode(c: &Apple2) -> usize {
    let on = &c.bus.video.on;
    (match (on.text, on.hires) {
        (true, _) => if on.col80 { video::TEXT80 } else { video::TEXT40 },
        (_, false) => if on.col80 && on.dhires { video::DLORES } else { video::LORES },
        _ => if on.dhires { if on.col80 { video::DHIRES } else { video::HIRES_PLAIN } } else { video::HIRES },
    }) as usize
}
pub fn mode_name(c: &Apple2) -> String {
    let mixed = c.bus.video.on.mixed && !c.bus.video.on.text;
    format!("{}{}", MODES[mode(c)], if mixed { ", with text" } else { "" })
}

/// Each switch, whether it's on, and where to look.
fn switches(c: &Apple2) -> Value {
    let (b, on) = (&c.bus.banks, &c.bus.video.on);
    let mut l = vec![
        ("TEXT", on.text, 0xC050, "Text, not graphics"), ("MIXED", on.mixed, 0xC052, "Four lines of text under graphics"), ("PAGE2", on.page2, 0xC054, "The second page"), ("HIRES", on.hires, 0xC056, "Hi-res, not lo-res"),
        ("LCRAM", b.lcread, 0xC080, "RAM read at $D000, not ROM"), ("LCWRITE", b.lcwrite, 0xC081, "RAM can be written at $D000"), ("LCBANK2", b.bank2, 0xC080, "The language card’s second bank"),
    ];
    if c.bus.is_e() {
        l.extend([
            ("80STORE", on.store80, 0xC000, "PAGE2 chooses the memory, not the page"), ("RAMRD", b.ramrd, 0xC002, "Auxiliary memory’s read"), ("RAMWRT", b.ramwrt, 0xC004, "Auxiliary memory’s written"), ("INTCXROM", b.intcxrom, 0xC006, "The internal ROM at $C100"), ("ALTZP", b.altzp, 0xC008, "Auxiliary page zero, stack and language card"),
            ("SLOTC3ROM", b.slotc3rom, 0xC00A, "Slot 3’s ROM, not the 80 columns’"), ("INTC8ROM", b.intc8rom, 0xC300, "The internal ROM at $C800"), ("80COL", on.col80, 0xC00C, "80 columns"), ("ALTCHARSET", on.alt, 0xC00E, "The alternate characters"), ("DHIRES", on.dhires, 0xC05E, "Double hi-res"), ("IOUDIS", b.ioudis, 0xC07E, "The annunciators are only that"),
        ]);
    }
    l.iter().map(|(n, v, a, t)| json!({"name": n, "on": v, "address": a, "text": t})).collect()
}

pub fn hardware(c: &Apple2) -> Value {
    let b = &c.bus;
    let (v, on) = (&b.video, &b.video.on);
    let hz = b.hz() as f64;
    let p = v.position(b.now);
    let page2 = on.page2 && !on.store80;
    json!({
        "video": {
            "mode": mode_name(c), "modeNumber": mode(c), "mixed": on.mixed && !on.text, "line": p / video::LINE, "cycle": p % video::LINE, "lines": v.lines(), "cyclesPerLine": video::LINE, "blanking": v.blanking(b.now), "columns": if on.col80 { 80 } else { 40 },
            "text": if page2 { 0x800 } else { 0x400 }, "graphics": if page2 { 0x4000 } else { 0x2000 }, "reading": v.floating(b.now, !b.is_e()), "monitor": monitor_name(c),
        },
        "switches": switches(c), "annunciators": b.annunciators,
        "memory": (0..16u16).map(|i| place_name(b.place(if i == 12 { 0xC100 } else { i << 12 }))).collect::<Vec<_>>(),
        "speaker": {"on": b.sound.speaker},
        "mockingboard": b.hardware.mockingboard.then(|| json!({
            "chips": b.sound.psg.iter().map(|p| json!({
                "registers": p.regs, "selected": p.selected, "noise": p.regs[6], "noiseHertz": hz / 16.0 / p.regs[6].max(1) as f64, "envelopePeriod": u16::from_le_bytes([p.regs[11], p.regs[12]]), "envelopeShape": p.regs[13], "envelope": p.envelope(),
                "voices": (0..3).map(|i| json!({"period": p.period(i), "hertz": hz / 16.0 / p.period(i).max(1) as f64, "volume": p.regs[8 + i] & 15, "envelope": p.regs[8 + i] & 16 != 0, "tone": p.regs[7] >> i & 1 == 0, "noise": p.regs[7] >> i & 8 == 0})).collect::<Vec<_>>(),
            })).collect::<Vec<_>>(),
            "vias": b.board.via.iter().map(|v| json!({
                "timer1": {"value": v.t1, "latch": v.latch1, "repeats": v.acr & 0x40 != 0}, "timer2": {"value": v.t2, "latch": v.latch2, "repeats": false}, "portA": v.port_a(), "portB": v.port_b(), "directionA": v.ddra, "directionB": v.ddrb,
                "control": v.acr, "peripheral": v.pcr, "flags": v.ifr, "enabled": v.ier, "interrupt": v.irq(),
            })).collect::<Vec<_>>(),
        })),
        "mouse": b.hardware.mouse.then(|| json!({"slot": crate::cards::MOUSE_SLOT, "x": b.mouse.x, "y": b.mouse.y, "button": b.mouse.button, "on": b.mouse.mode & 1 != 0, "mode": b.mouse.mode, "interrupt": b.mouse.waiting != 0})),
        "keyboard": {"key": b.latch & 0x7F, "waiting": b.latch & 0x80 != 0, "held": hex(&b.keys[..12])}, "paddles": (0..4).map(|i| b.paddle(i)).collect::<Vec<_>>(),
        "mutedChannels": b.sound.muted, "time": time(c),
        "drives": (0..2).map(|i| drive(c, i)).collect::<Vec<_>>(), "hardDiscs": (0..2).map(|i| hard_drive(c, i)).collect::<Vec<_>>(),
        "machine": machine(c),
    })
}

/// By the clock in slot 5.
fn time(c: &Apple2) -> String {
    let d = crate::cards::date(c.bus.clock.now(c.bus.now, c.bus.hz()));
    format!("{:04}-{:02}-{:02}T{:02}:{:02}:{:02}", d[0], d[1], d[2], d[3], d[4], d[5])
}

pub fn place_name(p: Place) -> String {
    match p {
        Place::Main => "RAM".into(),
        Place::Aux => "Auxiliary RAM".into(),
        Place::MainCard => "Language card".into(),
        Place::AuxCard => "Auxiliary language card".into(),
        Place::Rom => "ROM".into(),
        Place::Io => "I/O".into(),
        Place::Slot(n) => format!("Slot {n}"),
        Place::Nothing => "Nothing".into(),
    }
}

fn drive(c: &Apple2, i: usize) -> Value {
    let d = &c.bus.disk;
    let (light, motor, writing) = d.lights(i, c.bus.now);
    json!({"number": i + 1, "slot": 6, "track": d.drives[i].quarter as f64 / 4.0, "motor": motor, "light": light, "writing": writing, "disc": d.disc(i).is_some(), "writes": d.disc(i).map(|d| d.writes)})
}
fn hard_drive(c: &Apple2, i: usize) -> Value {
    let (d, busy) = (&c.bus.hard[i], c.bus.now < c.bus.card.busy_until);
    json!({"number": i + 1, "slot": 7, "light": busy && d.is_some() && (c.bus.card.regs[3] >> 7) as usize == i, "writing": busy && c.bus.card.writing, "disc": d.is_some(), "writes": d.as_ref().map(|d| d.writes)})
}

pub fn monitor_name(c: &Apple2) -> &'static str {
    video::MONITORS.iter().find(|m| m.1 == c.bus.video.monitor).unwrap().0
}

pub fn machine(c: &Apple2) -> Value {
    let (h, b) = (&c.bus.hardware, &c.bus);
    let own = roms::Roms::default();
    let one = |d: &std::sync::Arc<Vec<u8>>, o: &std::sync::Arc<Vec<u8>>| {
        let r = roms::identify(d);
        let ours = d == o;
        json!({"name": if ours { "MacApple2’s own" } else { &r.name }, "bundled": ours, "known": r.known, "crc": r.crc})
    };
    let (m, k) = (h.model as usize, h.model.is_e() as usize);
    json!({
        "model": h.model.key(), "name": h.model.title(), "standard": if h.pal { "PAL" } else { "NTSC" }, "hz": b.hz(), "memory": if h.model.is_e() { 128 } else { 64 },
        "mockingboard": h.mockingboard, "mouse": h.mouse, "printer": h.printer, "clock": h.clock,
        "models": roms::MODELS.iter().map(|(k, n, m)| json!({"model": k, "name": n, "there": b.roms.machine[*m as usize].len() == 0x4000})).collect::<Vec<_>>(),
        "roms": {"machine": one(&b.roms.machine[m], &own.machine[m]), "characters": one(&b.roms.characters[k], &own.characters[k]), "disk": one(&b.roms.disk, &own.disk), "hardDisc": one(&b.roms.hard, &own.hard), "mouse": one(&b.roms.mouse, &own.mouse)},
        "slots": (1..8).map(|s| json!({"slot": s, "card": match s {
            1 if h.printer => "Printer",
            2 if h.mouse => "Mouse",
            3 if h.model.is_e() => "80 columns",
            4 if h.mockingboard => "Mockingboard",
            5 if h.clock => "Clock",
            6 => "Disk II",
            7 if b.card.there => "Hard disc",
            _ => "",
        }})).collect::<Vec<_>>(),
    })
}

fn files(v: Option<Volume>) -> Value {
    let Some(v) = v else { return json!({"system": null, "title": null, "free": null, "files": []}) };
    let (free, total) = v.free();
    json!({
        "system": v.system.name(), "title": v.title(), "free": free, "blocks": total,
        "files": v.files().iter().map(|f| json!({"name": f.name, "kind": f.kind, "folder": f.sort == Sort::Folder, "basic": f.sort == Sort::Basic, "text": f.sort == Sort::Text, "blocks": f.blocks, "size": f.size, "readOnly": f.locked, "load": f.load})).collect::<Vec<_>>(),
    })
}

pub fn format_name(d: &Disc) -> &'static str {
    match d.format {
        _ if d.is_image() => "2MG",
        Format::Dsk => "DSK",
        Format::Po => "PO",
        Format::Nib => "NIB",
        Format::Woz1 => "WOZ 1",
        Format::Woz2 => "WOZ 2",
    }
}
pub fn disc(d: &Disc) -> Value {
    let v = Volume::floppy(d);
    let mut j = files(v);
    let (_, missing, _) = d.sectors(false);
    let o = j.as_object_mut().unwrap();
    o.extend([("kind", json!("disc")), ("format", json!(format_name(d))), ("tracks", json!(d.used())), ("protected", json!(d.protected)), ("unreadable", json!(missing))].map(|(k, v)| (k.to_string(), v)));
    j
}
pub fn hard_disc(d: &Blocks) -> Value {
    let mut j = files(Volume::hard(d));
    let o = j.as_object_mut().unwrap();
    o.extend([("kind", json!("hard disc")), ("format", json!(if d.image() { "2MG" } else { "HDV" })), ("size", json!(d.count / 2)), ("protected", json!(d.protected))].map(|(k, v)| (k.to_string(), v)));
    j
}

/// The characters on the screen: by their codes, or in hi-res by looking for the shapes of letters where they'd be.
pub fn screen_text(c: &Apple2) -> Vec<String> {
    let (b, on) = (&c.bus, &c.bus.video.on);
    let (e, mouse) = (b.is_e(), b.hardware.model == Model::Enhanced);
    let page2 = on.page2 && !on.store80;
    let m = mode(c) as u8;
    let row_at = |y: usize| (y & 7) << 7 | (y >> 3) * 40;
    let one = |code: u8| keys::shown(code, on.alt && e, mouse, !e);
    (0..24).map(|y| {
        let words = on.text || on.mixed && y >= 20;
        let t = row_at(y) + if page2 { 0x800 } else { 0x400 };
        let line: String = if words && on.col80 && e {
            (0..40).flat_map(|x| [one(b.mem[crate::machine::AUX + t + x]), one(b.mem[t + x])]).collect()
        } else if words {
            (0..40).map(|x| one(b.mem[t + x])).collect()
        } else if m == video::HIRES || m == video::HIRES_PLAIN {
            let g = row_at(y) + if page2 { 0x4000 } else { 0x2000 };
            (0..40).map(|x| {
                let s: [u8; 8] = std::array::from_fn(|i| b.mem[g + x + (i << 10)] & 0x7F);
                let find = |s: &[u8; 8]| (0x20..0x7Fu8).find(|a| b.video.glyphs[*a as usize | 0x80] == *s).map(|a| a as char);
                if s == [0; 8] || s == [0x7F; 8] { ' ' } else { find(&s).or(find(&s.map(|b| b ^ 0x7F))).unwrap_or('▒') }
            }).collect()
        } else {
            String::new()
        };
        line.trim_end().to_string()
    }).collect()
}

/// BASIC's program, wherever it's been put.
pub fn program(c: &Apple2) -> (u16, Vec<basic::Line>) {
    let at = c.bus.word(basic::START);
    // (Before BASIC's started, that's nothing.)
    let at = if (0x300..0xBF00).contains(&at) { at } else { basic::PROGRAM };
    (at, basic::list(&c.bus.mem[at as usize..0xC000]))
}

pub fn listing(c: &Apple2) -> Value {
    let (at, lines) = program(c);
    json!({"lines": lines.iter().map(|l| json!({"number": l.number, "address": at as usize + l.at, "text": l.text})).collect::<Vec<_>>(), "current": debug::basic_line(c)})
}
