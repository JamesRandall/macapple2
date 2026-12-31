//! An Apple II with its debugger, its last minute, and its symbols: what an
//! app, an agent or the command line drives. Anything that isn't needed
//! every frame is a named command, in and out as JSON.

use crate::debug::{self, Breakpoint, Debugger, Goal, Kind, Reason, View, KINDS};
use crate::disc::{self, Disc, Format};
use crate::fs::{self, Sort, System, Volume};
use crate::hard::Blocks;
use crate::keys::{Keys, NO_KEYS};
use crate::machine::{Apple2, Place, Stop, AUX};
use crate::roms::{self, Model, Roms};
use crate::rewind::Rewinder;
use crate::symbols::Symbols;
use crate::{asm, basic, disasm, expr, hex, inspect, keys, unhex, video, zip};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::path::Path;

struct Kept {
    state: Vec<u8>,
    roms: Roms,
    discs: [Option<Disc>; 2],
    hard: [Option<Blocks>; 2],
    at: u64,
}

pub struct Session {
    pub a2: Apple2,
    pub debug: Debugger,
    pub rewind: Rewinder,
    pub symbols: Symbols,
    snapshots: BTreeMap<String, Kept>,
}

type Answer = Result<Value, String>;

/// Something to put in the machine, from a file.
enum Media {
    Disc(Disc),
    Hard(Blocks),
    /// One of MacApple2's own states.
    Snapshot(Vec<u8>),
    /// Where it goes, what it is, and what sort of thing.
    Program(u16, Vec<u8>, Sort),
    Source,
}

impl Default for Session {
    fn default() -> Session {
        Session::new()
    }
}

impl Session {
    pub fn new() -> Session {
        Session { a2: Apple2::new(), debug: Debugger::default(), rewind: Rewinder::default(), symbols: Symbols::default(), snapshots: BTreeMap::new() }
    }

    /// Runs for up to so many cycles, or until a frame ends or the debugger stops it.
    pub fn run(&mut self, cycles: u64) -> Stop {
        let c = &mut self.a2;
        self.rewind.truncate(c.bus.now);
        self.rewind.capture_if_due(c);
        let target = c.bus.now + cycles;
        if self.debug.active(&c.bus) {
            let stop = self.debug.run(c, target, true, &self.symbols);
            if stop == Stop::Debugger {
                // Going on from here doesn't stop here again.
                self.debug.pass = c.bus.now;
                c.bus.catch_up();
            }
            stop
        } else {
            c.run(target, true)
        }
    }

    pub fn input(&mut self, keys: Keys) {
        self.rewind.input(&mut self.a2, keys);
    }

    /// Something from outside changed the machine: the past before it still leads up to it, but doesn't lead past it.
    fn changed(&mut self) {
        self.rewind.truncate(self.a2.bus.now);
        self.rewind.capture(&mut self.a2);
        self.debug.refresh(&mut self.a2.bus);
    }
    /// It's a different machine now: there's no past.
    fn restarted(&mut self) {
        self.rewind.reset();
        self.debug.goal = None;
        self.debug.pass = u64::MAX;
        self.debug.trace.clear();
        self.debug.refresh(&mut self.a2.bus);
    }

    pub fn load_state(&mut self, data: &[u8]) -> Result<(), String> {
        self.a2.load_state(data)?;
        self.restarted();
        Ok(())
    }

    pub fn peek(&self, a: u32, out: &mut [u8]) {
        for (i, b) in out.iter_mut().enumerate() {
            let at = a.wrapping_add(i as u32);
            // (Memory as the CPU sees it goes round.)
            *b = self.a2.bus.peek_any(if a < 0x10000 { at & 0xFFFF } else { at });
        }
    }

    // MARK: Going back

    /// Steps back one instruction.
    fn back(&mut self) -> bool {
        let now = self.a2.bus.now;
        let Some(from) = self.rewind.before(now) else { return false };
        let mut last = None;
        self.rewind.replay(&mut self.a2, from, |c| {
            let there = c.bus.now >= now;
            if !there {
                last = Some(c.bus.now);
            }
            there
        });
        match last {
            Some(at) => self.go_to(at),
            None => {
                self.go_to(now);
                false
            }
        }
    }

    fn go_to(&mut self, at: u64) -> bool {
        let ok = self.rewind.go_to(&mut self.a2, at);
        if ok {
            self.debug.pass = self.a2.bus.now;
            self.debug.goal = None;
            self.debug.refresh(&mut self.a2.bus);
        }
        ok
    }

    /// Runs backwards to the last time a breakpoint would have stopped it.
    fn reverse_continue(&mut self) -> Option<Reason> {
        let now = self.a2.bus.now;
        let mut end = now;
        while let Some(from) = self.rewind.before(end) {
            let mut found = None;
            let (debug, symbols) = (&self.debug, &self.symbols);
            let mut was = (0, 0);
            self.rewind.replay(&mut self.a2, from, |c| {
                if c.bus.now >= end {
                    return true;
                }
                if let Some(hit) = debug.would_stop(c, symbols, was) {
                    found = Some((c.bus.now, hit));
                }
                was = (c.cpu.pc, debug::line(c));
                false
            });
            if let Some((at, (id, text))) = found {
                self.go_to(at);
                return Some(Reason { kind: "breakpoint".into(), text, breakpoint: Some(id) });
            }
            end = self.rewind.snapshots[from].at;
        }
        self.go_to(now);
        None
    }

    // MARK: Starting things

    /// Whether BASIC's waiting for somebody to type.
    fn ready(&self) -> bool {
        let b = &self.a2.bus;
        let at = b.word(0x28);
        b.mem[0x33] == 0xDD && b.mem[basic::CURRENT as usize + 1] == 0xFF && (0x400..0x800).contains(&at) && b.mem[at as usize] == 0xDD && b.latch & 0x80 == 0
    }
    /// Off and on, and through to BASIC's prompt. The discs stay where they are, but don't get to start.
    fn boot(&mut self) {
        let b = &mut self.a2.bus;
        let discs = [0, 1].map(|i| {
            let d = b.disk.disc(i).cloned();
            b.disk.insert(i, None);
            d
        });
        let hard = std::mem::take(&mut b.hard);
        self.a2.power_cycle();
        self.a2.set_keys(NO_KEYS);
        let hz = self.a2.bus.hz() as u64;
        // A drive with nothing in it is waited for: so people pressed CONTROL and RESET.
        for wait in [hz * 3 / 2, hz * 4] {
            let end = self.a2.bus.now + wait;
            while self.a2.bus.now < end && !self.ready() {
                self.a2.run(end, true);
            }
            if self.ready() {
                break;
            }
            self.a2.reset();
        }
        for (i, d) in discs.into_iter().enumerate() {
            self.a2.bus.disk.insert(i, d);
        }
        self.a2.bus.card.there |= hard.iter().any(|d| d.is_some());
        self.a2.bus.hard = hard;
        self.quiet();
    }
    fn quiet(&mut self) {
        self.a2.bus.catch_up();
        self.a2.bus.sound.output.clear();
    }
    /// Off and on, to start from the disc in slot 6, or whatever's first.
    fn start_disc(&mut self, floppy: bool) {
        self.a2.set_keys(NO_KEYS);
        self.a2.power_cycle();
        if floppy && self.a2.bus.card.there {
            // (The hard disc's slot is looked at first: so it isn't there until the floppy's going round.)
            self.a2.bus.card.there = false;
            let end = self.a2.bus.now + 3 * self.a2.bus.hz() as u64;
            while self.a2.bus.now < end && !self.a2.bus.disk.on {
                self.a2.run(self.a2.bus.now + 1000, false);
            }
            self.a2.bus.card.there = true;
        }
        self.quiet();
    }

    /// Puts code in memory and starts it, as CALL would.
    fn start_code(&mut self, parts: &[(u16, &[u8])], entry: u16) -> Result<(), String> {
        if parts.iter().any(|p| p.0 as usize + p.1.len() > 0xC000) {
            return Err("That program runs past the end of memory, which is at $BFFF.".into());
        }
        self.boot();
        for (at, b) in parts {
            self.a2.bus.mem[*at as usize..*at as usize + b.len()].copy_from_slice(b);
        }
        // (A program that starts with a line of BASIC to start itself wants that run.)
        let starts = parts.iter().find(|p| p.0 == basic::PROGRAM).is_some_and(|p| basic::length(p.1) > 2 && !basic::list(p.1).is_empty() && entry != basic::PROGRAM);
        if starts {
            let p = parts.iter().find(|p| p.0 == basic::PROGRAM).unwrap();
            self.set_end(p.0 as usize + p.1.len());
            self.a2.bus.type_text("RUN\n");
        } else {
            self.a2.bus.type_text(&format!("CALL {entry}\n"));
        }
        Ok(())
    }

    /// Tells BASIC where its program ends.
    fn set_end(&mut self, end: usize) {
        let m = &mut self.a2.bus.mem;
        m[basic::PROGRAM as usize - 1] = 0;
        m[basic::START as usize..][..2].copy_from_slice(&basic::PROGRAM.to_le_bytes());
        for w in [basic::VARIABLES, basic::ARRAYS, basic::FREE, basic::END] {
            m[w as usize..][..2].copy_from_slice(&(end as u16).to_le_bytes());
        }
    }
    /// Makes a program the one BASIC has.
    fn set_program(&mut self, p: &[u8]) -> Result<(), String> {
        let at = basic::PROGRAM as usize;
        if at + p.len() > 0xBF00 {
            return Err("That program’s too big.".into());
        }
        self.a2.bus.mem[at..at + p.len()].copy_from_slice(p);
        self.set_end(at + p.len());
        Ok(())
    }

    /// Works out what a file is, and puts it in: starting it if asked.
    fn open(&mut self, a: &Value) -> Answer {
        let path = text(a, "path")?;
        let start = a["start"].as_bool().unwrap_or(true);
        let (name, data) = read_media(path, a["member"].as_str())?;
        let mut answer = json!({"name": name, "started": start});
        let load = if a["address"].is_null() { None } else { Some(self.number(a, "address")? as u16) };
        match recognise(&name, &data, load)? {
            Media::Disc(mut d) => {
                let i = drive(a, false)?;
                if i > 1 {
                    return Err("That’s a floppy: it goes in drive 1 or 2. Drives 3 and 4 are hard discs.".into());
                }
                d.protected |= flag(a, "protected");
                answer = merge(inspect::disc(&d), answer);
                answer["drive"] = json!(i + 1);
                self.a2.insert_disc(i, Some(d));
                if start {
                    self.start_disc(i == 0);
                    self.restarted();
                } else {
                    self.changed();
                }
            }
            Media::Hard(mut d) => {
                let i = drive(a, true)? - 2;
                d.protected |= flag(a, "protected");
                answer = merge(inspect::hard_disc(&d), answer);
                answer["drive"] = json!(i + 3);
                self.a2.insert_hard(i, Some(d));
                if start {
                    self.start_disc(false);
                    self.restarted();
                } else {
                    self.changed();
                }
            }
            Media::Snapshot(d) => {
                self.a2.load_state(&d)?;
                answer["kind"] = json!("snapshot");
                self.restarted();
            }
            Media::Program(at, p, sort) => {
                let lines = if sort == Sort::Basic { basic::list(&p).len() } else { 0 };
                if sort == Sort::Basic {
                    self.boot();
                    self.set_program(&p)?;
                    if start {
                        self.a2.bus.type_text("RUN\n");
                    }
                } else if start {
                    self.start_code(&[(at, &p)], at)?;
                } else {
                    self.boot();
                    let end = at as usize + p.len();
                    self.a2.bus.mem.get_mut(at as usize..end).filter(|_| end <= 0xC000).ok_or("That program runs past the end of memory, which is at $BFFF.")?.copy_from_slice(&p);
                }
                answer = merge(json!({"kind": if sort == Sort::Basic { "basic" } else { "binary" }, "lines": lines, "load": at, "length": p.len()}), answer);
                self.restarted();
            }
            Media::Source => {
                let p = asm::assemble_file(Path::new(path), self.a2.cpu.chip, &View { c: &self.a2, symbols: &Symbols::default() })?;
                let entry = p.entry.ok_or("There’s no code in it.")?;
                // (In one piece where it can be, so that what starts it is there to be seen.)
                let mut parts: Vec<(u16, Vec<u8>)> = vec![];
                for l in p.lines.iter().filter(|l| !l.bytes.is_empty()) {
                    match parts.last_mut() {
                        Some(x) if x.0 as usize + x.1.len() == l.address as usize => x.1.extend(&l.bytes),
                        _ => parts.push((l.address, l.bytes.clone())),
                    }
                }
                self.start_code(&parts.iter().map(|x| (x.0, &x.1[..])).collect::<Vec<_>>(), entry)?;
                self.symbols.clear();
                self.symbols.take(&p);
                answer = merge(json!({"kind": "source", "entry": entry, "symbols": p.labels.len(), "bytes": parts.iter().map(|x| x.1.len()).sum::<usize>()}), answer);
                self.restarted();
                if flag(a, "stopAtStart") {
                    self.debug.goal = Some(Goal::At { pc: entry, sp: 0 });
                }
            }
        }
        Ok(answer)
    }

    // MARK: Commands

    pub fn command(&mut self, name: &str, a: &Value) -> Answer {
        let c = &mut self.a2;
        match name {
            "status" => Ok(self.status()),
            "registers" => Ok(inspect::registers(c)),
            "hardware" => Ok(inspect::hardware(c)),
            "set_register" => {
                let v = self.number(a, "value")?;
                let n = text(a, "name")?;
                if !debug::set_register(&mut self.a2, n, v) {
                    return Err(format!("There’s no register called “{n}”."));
                }
                self.changed();
                Ok(json!({"name": n, "value": v}))
            }
            "peek" => {
                let at = self.number(a, "address")?;
                let n = (self.number_or(a, "length", 256)? as usize).min(1 << 20);
                let mut b = vec![0; n];
                self.peek(at, &mut b);
                Ok(json!({"address": at, "hex": hex(&b)}))
            }
            "poke" => {
                let at = self.number(a, "address")?;
                let b = self.bytes(a)?;
                if !self.write(at, &b) {
                    return Err("There’s no memory there that can be changed.".into());
                }
                Ok(json!({"address": at, "written": b.len()}))
            }
            "search" => self.search(a),
            "disassemble" => self.disassemble(a),
            "assemble" => {
                let at = self.number(a, "address")? as u16;
                let p = asm::assemble(text(a, "source")?, at, self.a2.cpu.chip, &View { c: &self.a2, symbols: &self.symbols })?;
                let out: Vec<Value> = p.lines.iter().map(|l| json!({"address": l.address, "hex": hex(&l.bytes), "source": l.source})).collect();
                let write = flag(a, "write");
                if write {
                    for l in &p.lines {
                        for (i, b) in l.bytes.iter().enumerate() {
                            self.a2.bus.poke(l.address.wrapping_add(i as u16), *b);
                        }
                    }
                    for (n, at) in &p.labels {
                        self.symbols.add(n, *at);
                    }
                    self.changed();
                }
                let bytes: usize = p.lines.iter().map(|l| l.bytes.len()).sum();
                Ok(json!({"lines": out, "labels": p.labels.iter().map(|l| (l.0.clone(), json!(l.1))).collect::<serde_json::Map<_, _>>(), "bytes": bytes, "written": write}))
            }
            "evaluate" => {
                let v = expr::eval(text(a, "expression")?, &View { c, symbols: &self.symbols })? as u32;
                Ok(json!({"value": v, "signed": if v < 0x10000 { v as u16 as i16 as i32 } else { v as i32 }, "symbol": if v < 0x10000 { self.symbols.describe(v as u16) } else { None }}))
            }
            "call_stack" => {
                let frames = debug::call_stack(c);
                Ok(frames.iter().map(|f| {
                    let l = self.symbols.line(f.pc);
                    json!({"pc": f.pc, "sp": f.sp, "function": f.function, "called": if f.function > 0 { self.symbols.name(f.function) } else { String::new() }, "name": self.symbols.describe(f.pc), "file": l.map(|l| l.0), "line": l.map(|l| l.1)})
                }).collect())
            }
            "breakpoints" => Ok(self.debug.breakpoints.iter().map(|b| self.describe(b)).collect()),
            "add_breakpoint" => self.add_breakpoint(a),
            "update_breakpoint" => {
                let id = a["id"].as_u64().ok_or("Which one? It needs an “id”.")? as u32;
                self.check(a)?;
                let b = self.debug.breakpoints.iter_mut().find(|b| b.id == id).ok_or(format!("There’s no breakpoint {id}."))?;
                set(b, a);
                self.debug.refresh(&mut self.a2.bus);
                let b = self.debug.breakpoints.iter().find(|b| b.id == id).unwrap();
                Ok(self.describe(b))
            }
            "delete_breakpoint" => {
                let before = self.debug.breakpoints.len();
                match a["id"].as_u64() {
                    Some(id) => self.debug.breakpoints.retain(|b| b.id != id as u32),
                    None if flag(a, "all") => self.debug.breakpoints.clear(),
                    None => return Err("Which one? It needs an “id”, or “all”.".into()),
                }
                self.debug.refresh(&mut self.a2.bus);
                Ok(json!({"deleted": before - self.debug.breakpoints.len()}))
            }
            "step" => self.step(a),
            "cancel_step" => {
                self.debug.goal = None;
                Ok(Value::Null)
            }
            "stop_reason" => Ok(self.debug.reason.as_ref().map_or(Value::Null, reason)),
            "back" => {
                let n = self.number_or(a, "count", 1)?.clamp(1, 1000);
                let mut done = 0;
                while done < n && self.back() {
                    done += 1;
                }
                if done == 0 {
                    return Err("There’s nothing further back.".into());
                }
                Ok(self.place())
            }
            "reverse_continue" => match self.reverse_continue() {
                Some(r) => {
                    let mut p = self.place();
                    p["reason"] = reason(&r);
                    Ok(p)
                }
                None => Err("None of the breakpoints was met in the time there is to go back over.".into()),
            },
            "rewind" => {
                let s = a["seconds"].as_f64().unwrap_or(1.0).max(0.0);
                let at = c.bus.now.saturating_sub((s * c.bus.hz() as f64) as u64);
                let at = at.max(self.rewind.oldest().ok_or("There’s nothing to go back to.")?);
                self.go_to(at);
                Ok(self.place())
            }
            "go_to" => {
                let at = a["at"].as_u64().ok_or("It needs a time, “at”.")?;
                if !self.go_to(at) {
                    return Err("That’s too long ago.".into());
                }
                Ok(self.place())
            }
            "timeline" => {
                let s: Vec<u64> = self.rewind.snapshots.iter().map(|s| s.at).collect();
                Ok(json!({"now": c.bus.now, "snapshots": s, "bytes": self.rewind.bytes(), "hz": c.bus.hz()}))
            }
            "trace" => self.trace(a),
            "profile" => self.profile(a),
            "log" => {
                let since = a["since"].as_u64().unwrap_or(0);
                let lines: Vec<Value> = self.debug.log.iter().filter(|l| l.number > since).map(|l| json!({"number": l.number, "seconds": l.at as f64 / c.bus.hz() as f64, "text": l.text})).collect();
                Ok(json!({"lines": lines, "last": self.debug.log_total}))
            }
            "clear_log" => {
                self.debug.log.clear();
                Ok(Value::Null)
            }
            "printer" => {
                let from = a["since"].as_u64().unwrap_or(0);
                let b = &c.bus.printer;
                let kept = b.total - b.printed.len() as u64;
                let p = &b.printed[(from.clamp(kept, b.total) - kept) as usize..];
                Ok(json!({"hex": hex(p), "text": crate::cards::printed_text(p), "total": b.total}))
            }

            // MARK: BASIC
            "screen_text" => {
                let l = inspect::screen_text(c);
                Ok(json!({"text": l.join("\n").trim_end(), "mode": inspect::mode_name(c), "columns": if c.bus.video.on.col80 { 80 } else { 40 }}))
            }
            "listing" => Ok(inspect::listing(c)),
            "set_listing" => {
                let p = basic::tokenise(text(a, "text")?)?;
                if debug::basic_line(c) != 0 || flag(a, "restart") || flag(a, "run") {
                    self.boot();
                }
                self.set_program(&p)?;
                if flag(a, "run") {
                    self.a2.bus.type_text("RUN\n");
                }
                self.changed();
                Ok(json!({"lines": basic::list(&p).len(), "bytes": p.len()}))
            }
            "variables" => Ok(basic::variables(&c.bus.mem).iter().map(|v| json!({"name": v.name, "value": v.value, "address": v.address, "kind": v.kind})).collect()),
            "type" => {
                c.bus.type_text(text(a, "text")?);
                self.changed();
                Ok(Value::Null)
            }
            "stop_typing" => {
                c.bus.stop_typing();
                self.changed();
                Ok(Value::Null)
            }
            "keys" => {
                // Held until this is next called.
                let mut k = NO_KEYS;
                for n in a["keys"].as_array().unwrap_or(&vec![]) {
                    let n = n.as_str().unwrap_or("");
                    let at = keys::named(n).ok_or(format!("There’s no “{n}” key. They’re: {}.", keys::KEYS.map(|k| k.0).join(", ")))?;
                    k[at as usize >> 4] |= 1 << (at & 7);
                }
                self.input(k);
                Ok(Value::Null)
            }

            // MARK: Symbols
            "load_symbols" => {
                if flag(a, "replace") {
                    self.symbols.clear();
                }
                let n = self.symbols.load(Path::new(text(a, "path")?))?;
                Ok(json!({"symbols": n, "total": self.symbols.len()}))
            }
            "clear_symbols" => {
                self.symbols.clear();
                Ok(Value::Null)
            }
            "add_symbol" => {
                let at = self.number(a, "address")?;
                self.symbols.add(text(a, "name")?, at as u16);
                Ok(json!({"address": at}))
            }
            "find_symbols" => {
                let max = self.number_or(a, "max", 100)? as usize;
                Ok(self.symbols.search(a["text"].as_str().unwrap_or(""), max).iter().map(|s| json!({"name": s.0, "address": s.1})).collect())
            }
            "source_line" => {
                let at = self.number(a, "address")? as u16;
                Ok(self.symbols.line(at).map_or(Value::Null, |(f, l)| json!({"file": f, "line": l})))
            }
            "line_address" => {
                let l = self.symbols.line_address(text(a, "file")?, self.number(a, "line")?);
                Ok(l.map_or(Value::Null, |(at, line)| json!({"address": at, "line": line})))
            }
            "source_files" => Ok(json!(self.symbols.files)),

            // MARK: The machine
            // Off and on: to start from a disc, or with `basic` to go straight to BASIC.
            "power_cycle" => {
                if flag(a, "basic") { self.boot() } else { self.start_disc(false) }
                self.restarted();
                Ok(self.place())
            }
            "reset" => {
                c.reset();
                self.restarted();
                Ok(self.place())
            }
            "machine" => Ok(inspect::machine(c)),
            "set_machine" => {
                let (mut h, mut r) = (c.bus.hardware.clone(), c.bus.roms.clone());
                if let Some(n) = a["model"].as_str() {
                    h.model = Model::named(n).ok_or(format!("There’s no “{n}”: it can be {}.", roms::MODELS.map(|m| m.0).join(", ")))?;
                }
                if let Some(n) = a["standard"].as_str() {
                    h.pal = match n.to_uppercase().as_str() {
                        "PAL" => true,
                        "NTSC" => false,
                        _ => return Err("It can be PAL or NTSC.".into()),
                    };
                }
                for (n, v) in [("mockingboard", &mut h.mockingboard), ("mouse", &mut h.mouse), ("printer", &mut h.printer), ("clock", &mut h.clock)] {
                    if let Some(on) = a[n].as_bool() {
                        *v = on;
                    }
                }
                // Someone's own ROMs, by their paths: MacApple2's stand in for any that aren't there.
                if let Some(l) = a["roms"].as_array() {
                    r = Roms::default();
                    for p in l {
                        let (n, m) = (p.as_str().or(p["path"].as_str()).ok_or("It needs the paths of the ROMs.")?, p["model"].as_str().and_then(Model::named).unwrap_or(h.model));
                        r.fit(&std::fs::read(n).map_err(|e| format!("{n}: {e}"))?, Some(m)).map_err(|e| format!("{n}: {e}"))?;
                    }
                }
                // (Nothing's forgotten if nothing's different.)
                if h != c.bus.hardware || r != c.bus.roms {
                    c.set_hardware(h, r)?;
                    self.restarted();
                }
                Ok(inspect::machine(&self.a2))
            }
            // What the clock in slot 5 says: seconds since 1970, by the clock on the wall.
            "set_clock" => {
                let n = a["seconds"].as_f64().filter(|n| (0.0..4e10).contains(n)).ok_or("It needs “seconds”.")?;
                (c.bus.clock.seconds, c.bus.clock.at) = (n as u64, c.bus.now);
                self.changed();
                Ok(Value::Null)
            }
            "open" => self.open(a),
            "disc" => self.disc(a),
            "save_snapshot" => {
                std::fs::write(text(a, "path")?, c.save_state()).map_err(|e| e.to_string())?;
                Ok(Value::Null)
            }
            "options" => {
                if let Some(v) = a["discSound"].as_bool() {
                    c.bus.disc_sound = v;
                }
                if let Some(v) = a["mutedChannels"].as_u64() {
                    let now = c.bus.now;
                    c.bus.sound.mute(now, v as u8 & 127);
                }
                if let Some(v) = a["monitor"].as_str() {
                    c.bus.video.monitor = video::MONITORS.iter().find(|m| m.0.eq_ignore_ascii_case(v)).map(|m| m.1).ok_or(format!("A monitor can be {}.", video::MONITORS.map(|m| m.0).join(", ")))?;
                }
                if let Some(v) = a["rewind"].as_bool() {
                    self.rewind.enabled = v;
                    if !v {
                        self.rewind.reset();
                    }
                }
                let b = &self.a2.bus;
                Ok(json!({"discSound": b.disc_sound, "mutedChannels": b.sound.muted, "monitor": inspect::monitor_name(&self.a2), "monitors": video::MONITORS.map(|m| m.0), "rewind": self.rewind.enabled}))
            }
            "keep" => {
                let n = a["name"].as_str().unwrap_or("snapshot").to_string();
                self.snapshots.insert(n.clone(), Kept { state: c.save_state(), roms: c.bus.roms.clone(), discs: c.discs(), hard: c.bus.hard.clone(), at: c.bus.now });
                Ok(json!({"name": n, "seconds": self.a2.seconds()}))
            }
            "restore" => {
                let n = a["name"].as_str().unwrap_or("snapshot");
                let k = self.snapshots.get(n).ok_or(format!("There’s no snapshot called “{n}”."))?;
                let state = k.state.clone();
                for i in 0..2 {
                    self.a2.bus.disk.insert(i, k.discs[i].clone());
                }
                (self.a2.bus.hard, self.a2.bus.roms) = (k.hard.clone(), k.roms.clone());
                self.load_state(&state)?;
                Ok(self.place())
            }
            "snapshots" => Ok(self.snapshots.iter().map(|(n, k)| json!({"name": n, "seconds": k.at as f64 / self.a2.bus.hz() as f64})).collect()),
            _ => Err(format!("There’s no “{name}” command.")),
        }
    }

    /// The disc in a drive: 1 and 2 are the floppies, 3 and 4 the hard discs.
    fn disc(&mut self, a: &Value) -> Answer {
        let n = drive(a, false)?;
        let floppy = n < 2;
        let now = self.a2.bus.clock.now(self.a2.bus.now, self.a2.bus.hz());
        self.a2.bus.catch_up();
        let there = if floppy { self.a2.bus.disk.disc(n).is_some() } else { self.a2.bus.hard[n - 2].is_some() };
        let act = a["do"].as_str();
        if !there && !matches!(act, None | Some("eject" | "blank")) {
            return Err("There’s no disc in the drive.".into());
        }
        let c = &mut self.a2;
        match act {
            Some("eject") => if floppy { c.insert_disc(n, None) } else { c.insert_hard(n - 2, None) },
            Some("blank") => match blank(a, !floppy, now)? {
                Media::Disc(d) if floppy => c.insert_disc(n, Some(d)),
                Media::Hard(d) if !floppy => c.insert_hard(n - 2, Some(d)),
                _ => return Err("That sort of disc doesn’t go in that drive.".into()),
            },
            Some("protect") => {
                let on = a["on"].as_bool().unwrap_or(true);
                if floppy { c.bus.disk.disc_mut(n).unwrap().protected = on } else { c.bus.hard[n - 2].as_mut().unwrap().protected = on }
            }
            Some("save") => {
                let (d, writes) = if floppy { c.bus.disk.disc(n).map(|d| (d.save(), d.writes)) } else { c.bus.hard[n - 2].as_ref().map(|d| (d.save(), d.writes)) }.unwrap();
                std::fs::write(text(a, "path")?, d).map_err(|e| e.to_string())?;
                return Ok(json!({"writes": writes}));
            }
            Some(x @ ("add" | "extract" | "delete")) => {
                let v = if floppy { Volume::floppy(c.bus.disk.disc(n).unwrap()) } else { Volume::hard(c.bus.hard[n - 2].as_ref().unwrap()) };
                let mut v = v.ok_or(NO_FILES)?;
                v.now = now;
                match x {
                    "extract" => return extract(&v, a),
                    "add" => add_file(&mut v, a)?,
                    _ => {
                        let f = v.find(text(a, "file")?).ok_or("That file isn’t on the disc.")?;
                        v.delete(&f)?;
                    }
                }
                if floppy { v.put_floppy(c.bus.disk.disc_mut(n).unwrap()) } else { c.bus.hard[n - 2] = v.take_hard() }
            }
            Some(x) => return Err(format!("A disc can’t “{x}”: eject, blank, protect, save, add, extract or delete.")),
            None => {}
        }
        if act.is_some() {
            self.a2.bus.disk.settle();
            self.changed();
        }
        let b = &self.a2.bus;
        let (v, writes) = if floppy { (b.disk.disc(n).map(inspect::disc), b.disk.disc(n).map(|d| d.writes)) } else { (b.hard[n - 2].as_ref().map(inspect::hard_disc), b.hard[n - 2].as_ref().map(|d| d.writes)) };
        Ok(v.map_or(Value::Null, |v| merge(v, json!({"drive": n + 1, "writes": writes}))))
    }

    fn status(&self) -> Value {
        let c = &self.a2;
        json!({
            "seconds": c.seconds(), "cycles": c.bus.now, "frame": c.bus.video.frames, "pc": c.cpu.pc, "place": self.symbols.describe(c.cpu.pc), "mode": inspect::mode_name(c),
            "machine": inspect::machine(c), "typing": c.bus.is_typing(), "printed": c.bus.printer.total, "basicLine": debug::basic_line(c),
            "discs": (0..2).map(|i| c.bus.disk.disc(i).is_some()).chain(c.bus.hard.iter().map(|d| d.is_some())).collect::<Vec<_>>(),
            "breakpoints": self.debug.breakpoints.len(), "symbols": self.symbols.len(),
            "canRewindSeconds": self.rewind.oldest().map_or(0.0, |o| (c.bus.now.saturating_sub(o)) as f64 / c.bus.hz() as f64),
        })
    }

    fn instruction(&self, at: u16) -> disasm::Instruction {
        disasm::disassemble(self.a2.cpu.chip, at, &|a| self.a2.bus.peek(a), &|a| self.symbols.exact(a).map(String::from))
    }

    /// Where it's stopped, for the ends of steps.
    fn place(&self) -> Value {
        let c = &self.a2;
        let pc = c.cpu.pc;
        let l = self.symbols.line(pc);
        json!({"pc": pc, "place": self.symbols.describe(pc), "instruction": self.instruction(pc).text, "seconds": c.seconds(), "cycles": c.bus.now, "frame": c.bus.video.frames, "basicLine": debug::basic_line(c), "file": l.map(|l| l.0), "line": l.map(|l| l.1)})
    }

    /// A number, or an expression that makes one.
    fn number(&self, a: &Value, key: &str) -> Result<u32, String> {
        match &a[key] {
            Value::Number(n) => n.as_i64().map(|v| v as u32).ok_or(format!("“{key}” should be a whole number.")),
            Value::String(s) => Ok(expr::eval(s, &View { c: &self.a2, symbols: &self.symbols })? as u32),
            _ => Err(format!("It needs “{key}”.")),
        }
    }
    fn number_or(&self, a: &Value, key: &str, or: u32) -> Result<u32, String> {
        if a[key].is_null() { Ok(or) } else { self.number(a, key) }
    }

    /// Bytes as `hex`, `text`, or a `value` of a `size`.
    fn bytes(&self, a: &Value) -> Result<Vec<u8>, String> {
        if let Some(h) = a["hex"].as_str() {
            return unhex(h).ok_or("That isn’t hex bytes.".into());
        }
        if let Some(t) = a["text"].as_str() {
            // As plain ASCII, or as the screen and COUT have it.
            let top = if flag(a, "screen") { 0x80 } else { 0 };
            return t.chars().map(|c| keys::ascii(c).map(|c| c | top).ok_or(format!("An Apple II has no “{c}”."))).collect();
        }
        let v = self.number(a, "value").map_err(|_| "It needs “hex”, “text” or a “value”.")?;
        let n = self.number_or(a, "size", if v > 255 { 2 } else { 1 })?;
        if !matches!(n, 1 | 2) {
            return Err("The size can be 1 or 2 bytes.".into());
        }
        Ok(v.to_le_bytes()[..n as usize].to_vec())
    }

    pub fn write(&mut self, at: u32, b: &[u8]) -> bool {
        let ok = b.iter().enumerate().all(|(i, v)| self.a2.bus.poke_any(at.wrapping_add(i as u32), *v));
        self.changed();
        ok
    }

    /// Looks through all the RAM. Addresses from $20000 are auxiliary memory's.
    fn search(&self, a: &Value) -> Answer {
        let want = self.bytes(a)?;
        if want.is_empty() {
            return Err("What for?".into());
        }
        let max = self.number_or(a, "max", 100)? as usize;
        let b = &self.a2.bus;
        let areas = [(0usize, &b.mem[..AUX]), (0x20000, if b.is_e() { &b.mem[AUX..AUX * 2] } else { &[][..] })];
        let mut found = Vec::new();
        if let Some(l) = a["within"].as_array() {
            // Narrowing down an earlier search.
            for x in l.iter().filter_map(|x| x.as_u64()) {
                let x = x as usize;
                if areas.iter().any(|(at, m)| x >= *at && m.get(x - at..x - at + want.len()) == Some(&want)) {
                    found.push(x);
                }
            }
        } else {
            for (at, m) in areas {
                found.extend(m.windows(want.len()).enumerate().filter(|w| w.1[0] == want[0] && *w.1 == want[..]).map(|w| at + w.0));
            }
        }
        let total = found.len();
        found.truncate(max);
        Ok(json!({"addresses": found, "total": total}))
    }

    fn disassemble(&self, a: &Value) -> Answer {
        let c = &self.a2;
        let mut at = self.number_or(a, "address", c.cpu.pc as u32)? as u16;
        let before = self.number_or(a, "before", 0)?.min(4096) as usize;
        let count = self.number_or(a, "count", 32)?.min(4096) as usize;
        if before > 0 {
            // Instructions are of any length: start well before, and it falls into step.
            let mut starts = vec![];
            let mut p = at.wrapping_sub(before as u16 * 3 + 12);
            while (at.wrapping_sub(p) as i16) > 0 {
                starts.push(p);
                p = p.wrapping_add(self.instruction(p).bytes.len() as u16);
            }
            at = starts[starts.len().saturating_sub(before)];
        }
        let target = self.number_or(a, "address", c.cpu.pc as u32)? as u16;
        let mut last = None;
        let mut out: Vec<Value> = vec![];
        for _ in 0..count {
            let i = self.instruction(at);
            let mut n = i.bytes.len() as u16;
            // (If it never fell into step, make it.)
            let short = target.wrapping_sub(at);
            let mut v = json!({"address": at, "hex": hex(&i.bytes), "current": at == c.cpu.pc, "text": i.text});
            if before > 0 && short > 0 && short < n {
                n = short;
                v["text"] = json!(format!(".byte {}", i.bytes[..n as usize].iter().map(|b| format!("${b:02X}")).collect::<Vec<_>>().join(",")));
                v["hex"] = json!(hex(&i.bytes[..n as usize]));
            }
            if c.bus.place(at) != Place::Main {
                v["rom"] = json!(inspect::place_name(c.bus.place(at)));
            }
            if let Some(s) = self.symbols.exact(at) {
                v["symbol"] = json!(s);
            }
            if let Some(l) = self.symbols.line(at) {
                if last != Some(l) {
                    v["file"] = json!(l.0);
                    v["line"] = json!(l.1);
                }
                last = Some(l);
            }
            if let Some(t) = i.target {
                v["target"] = json!(t);
            }
            if let Some(b) = self.debug.breakpoints.iter().find(|b| b.kind == Kind::Execute && (at as u32).wrapping_sub(b.address) < b.length) {
                v["breakpoint"] = json!(b.id);
                v["breakpointEnabled"] = json!(b.enabled);
            }
            if self.debug.counts.get(at as usize).is_some_and(|n| *n > 0) {
                v["count"] = json!(self.debug.counts[at as usize]);
                v["cycles"] = json!(self.debug.cycles[at as usize]);
            }
            if at == c.cpu.pc {
                if let Some(n) = self.note(at) {
                    v["note"] = json!(n);
                }
            }
            out.push(v);
            at = at.wrapping_add(n);
        }
        Ok(json!(out))
    }

    /// What's in the memory an instruction's about to use.
    fn note(&self, at: u16) -> Option<String> {
        use disasm::Mode::*;
        let (b, z) = (&self.a2.bus, &self.a2.cpu);
        let peek = |a: u16| b.peek(a) as u16;
        let (one, two) = (peek(at.wrapping_add(1)), peek(at.wrapping_add(1)) | peek(at.wrapping_add(2)) << 8);
        let pair = |a: u16| peek(a & 0xFF) | peek(a.wrapping_add(1) & 0xFF) << 8;
        let op = b.peek(at);
        let a = match disasm::look(op, z.chip).1 {
            Zp => one,
            ZpX => one.wrapping_add(z.x as u16) & 0xFF,
            ZpY => one.wrapping_add(z.y as u16) & 0xFF,
            Abs if !matches!(op, 0x20 | 0x4C) => two,
            AbsX => two.wrapping_add(z.x as u16),
            AbsY => two.wrapping_add(z.y as u16),
            IndX => pair(one.wrapping_add(z.x as u16)),
            IndY => pair(one).wrapping_add(z.y as u16),
            ZpInd => pair(one),
            Ind => return Some(format!("to ${:04X}", peek(two) | peek(two & 0xFF00 | two.wrapping_add(1) & 0xFF) << 8)),
            _ => return None,
        };
        Some(format!("${a:04X} = ${:02X}", b.peek(a)))
    }

    /// Conditions are tried once, so mistakes show now and not later.
    fn check(&self, a: &Value) -> Result<(), String> {
        match a["condition"].as_str() {
            Some(s) if !s.is_empty() => {
                let r = expr::eval(s, &View { c: &self.a2, symbols: &self.symbols });
                r.map(|_| ()).or_else(|e| if e.contains("zero") { Ok(()) } else { Err(e) })
            }
            _ => Ok(()),
        }
    }

    fn add_breakpoint(&mut self, a: &Value) -> Answer {
        let k = a["kind"].as_str().unwrap_or("execute");
        let kind = KINDS.iter().find(|x| x.0 == k).map(|x| x.1).ok_or(format!("“{k}” isn’t a kind of breakpoint: {}.", KINDS.map(|k| k.0).join(", ")))?;
        self.check(a)?;
        let address = match kind {
            Kind::Interrupt => match a["source"].as_str() {
                Some(s) => debug::SOURCES.iter().position(|x| x.eq_ignore_ascii_case(s)).ok_or(format!("It can be {}.", debug::SOURCES.join(", ")))? as u32,
                None => self.number_or(a, "address", 0)?.min(2),
            },
            Kind::Crash => 0,
            Kind::Scanline => {
                let n = self.number(a, if a["address"].is_null() { "line" } else { "address" })?;
                if n >= self.a2.bus.video.lines() as u32 {
                    return Err(format!("The beam’s lines go from 0 to {}.", self.a2.bus.video.lines() - 1));
                }
                n
            }
            Kind::Basic => {
                let n = self.number(a, if a["address"].is_null() { "line" } else { "address" })?;
                if n == 0 || n > 0xFFFF {
                    return Err("Which line?".into());
                }
                n
            }
            _ => match (a["file"].as_str(), a["line"].as_u64()) {
                (Some(f), Some(l)) => self.symbols.line_address(f, l as u32).ok_or(format!("No code came from line {l} of {f}."))?.0 as u32,
                _ => self.number(a, "address")?,
            },
        };
        if address > 0xFFFF {
            return Err("Addresses go up to $FFFF.".into());
        }
        let length = self.number_or(a, "length", 1)?;
        let id = {
            let b = self.debug.add(kind, address, length);
            set(b, a);
            b.id
        };
        self.debug.refresh(&mut self.a2.bus);
        let b = self.debug.breakpoints.iter().find(|b| b.id == id).unwrap();
        Ok(self.describe(b))
    }

    fn describe(&self, b: &Breakpoint) -> Value {
        let kind = KINDS.iter().find(|k| k.1 == b.kind).unwrap().0;
        let at = b.address as u16;
        let place = match b.kind {
            Kind::Interrupt => ["any interrupt", "an IRQ", "an NMI"][b.address as usize % 3].into(),
            Kind::Crash => "a JAM or a BRK".into(),
            Kind::Scanline => format!("the beam’s line {}", b.address),
            Kind::Basic => format!("line {}", b.address),
            _ => self.symbols.name(at),
        };
        let l = if b.kind == Kind::Execute { self.symbols.line(at) } else { None };
        json!({
            "id": b.id, "kind": kind, "address": b.address, "length": b.length, "place": place, "condition": b.condition, "log": b.log, "ignore": b.ignore,
            "hits": b.hits, "enabled": b.enabled, "file": l.map(|l| l.0), "line": l.map(|l| l.1),
        })
    }

    /// Sets what to run to. The machine then has to be run: it stops when it's there.
    fn step(&mut self, a: &Value) -> Answer {
        let c = &self.a2;
        let (pc, sp) = (c.cpu.pc, c.cpu.s);
        let n = self.number_or(a, "count", 1)?.max(1) as u64;
        let line = self.symbols.line(pc).map(|(f, l)| (f.to_string(), l));
        let i = self.instruction(pc);
        let goal = match a["kind"].as_str().unwrap_or("into") {
            "into" => Goal::Instructions(n),
            "over" if i.is_call => Goal::At { pc: pc.wrapping_add(i.bytes.len() as u16), sp },
            "over" => Goal::Instructions(1),
            "out" => {
                let stack = debug::call_stack(c);
                let f = stack.get(1).ok_or("It’s not clear where this returns to.")?;
                Goal::Out(f.sp)
            }
            "frame" => Goal::Frame(c.bus.video.frames as u64 + n),
            "scanline" => {
                let lines = c.bus.video.lines() as u64;
                let line = a["line"].as_u64().unwrap_or(debug::line(c) as u64 + n);
                Goal::Scanline((line % lines) as u16, c.bus.now)
            }
            "interrupt" => Goal::Interrupt,
            "basic" => match debug::basic_line(c) {
                0 => return Err("BASIC isn’t running a program.".into()),
                l => Goal::Basic { line: l, at: debug::statement(c).map_or(u16::from_le_bytes([c.bus.mem[basic::TEXT as usize], c.bus.mem[basic::TEXT as usize + 1]]), |s| s.1) },
            },
            "to" => Goal::At { pc: self.number(a, "address")? as u16, sp: 0 },
            k @ ("line" | "line_over") => match line {
                Some((file, line)) => Goal::Line { file, line, over: k == "line_over", away: None },
                None => return self.step(&json!({"kind": if k == "line" { "into" } else { "over" }})),
            },
            k => return Err(format!("“{k}” isn’t a kind of step.")),
        };
        self.debug.goal = Some(goal);
        self.debug.pass = self.a2.bus.now;
        Ok(Value::Null)
    }

    fn trace(&mut self, a: &Value) -> Answer {
        if let Some(on) = a["on"].as_bool() {
            if on && !self.debug.trace_on {
                self.debug.trace.clear();
            }
            self.debug.trace_on = on;
        }
        let n = self.number_or(a, "count", 100)? as usize;
        let d = &self.debug;
        let lines: Vec<Value> = d.trace.iter().skip(d.trace.len().saturating_sub(n)).map(|t| {
            let i = disasm::disassemble(self.a2.cpu.chip, t.pc, &|a| t.op[a.wrapping_sub(t.pc) as usize % 3], &|a| self.symbols.exact(a).map(String::from));
            json!({"address": t.pc, "hex": hex(&i.bytes), "cycle": t.at, "text": i.text, "place": self.symbols.describe(t.pc), "registers": format!("A {:02X}  X {:02X}  Y {:02X}  P {:02X}  SP {:02X}", t.a, t.x, t.y, t.p, t.s)})
        }).collect();
        Ok(json!({"on": d.trace_on, "lines": lines, "kept": d.trace.len()}))
    }

    fn profile(&mut self, a: &Value) -> Answer {
        if flag(a, "clear") {
            self.debug.clear_profile();
        }
        if let Some(on) = a["on"].as_bool() {
            self.debug.set_profile(on);
        }
        let d = &self.debug;
        let total: u64 = d.cycles.iter().sum();
        let max = self.number_or(a, "max", 40)? as usize;
        // By routine: each symbol's, or without symbols, each 256 bytes.
        let mut by: BTreeMap<u16, (u64, u64, String)> = BTreeMap::new();
        for (i, &n) in d.cycles.iter().enumerate().filter(|(_, n)| **n > 0) {
            let at = i as u16;
            let (key, name) = match self.symbols.at(at) {
                Some((s, off)) => (at - off, s.to_string()),
                None => (at & 0xFF00, format!("${:04X}", at & 0xFF00)),
            };
            let e = by.entry(key).or_insert((0, 0, name));
            e.0 += n;
            e.1 += d.counts[i] as u64;
        }
        let mut v: Vec<_> = by.into_iter().collect();
        v.sort_by_key(|x| std::cmp::Reverse(x.1 .0));
        let functions: Vec<Value> = v.iter().take(max).map(|(at, (n, count, name))| json!({
            "address": at, "name": name, "cycles": n, "instructions": count, "percent": *n as f64 * 100.0 / total.max(1) as f64,
        })).collect();
        Ok(json!({"on": d.profile_on, "cycles": total, "functions": functions}))
    }
}

const NO_FILES: &str = "That disc hasn’t DOS 3.3’s files on it, or ProDOS’s.";

/// Reads a file; from a ZIP, the thing in it that's for an Apple II.
fn read_media(path: &str, member: Option<&str>) -> Result<(String, Vec<u8>), String> {
    let d = std::fs::read(path).map_err(|e| e.to_string())?;
    let name = Path::new(path).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    if !zip::is(&d) {
        return Ok((name, d));
    }
    let files = zip::files(&d)?;
    let sort = |n: &str, d: &[u8]| match extension(n).as_str() {
        _ if Disc::is(d) || d.starts_with(b"2IMG") => 0,
        "dsk" | "do" | "po" | "nib" | "hdv" => 0,
        _ if single(d).is_some() || typed_name(n).is_some() => 1,
        "bin" => 1,
        "bas" => 2,
        _ => 9,
    };
    let f = match member {
        Some(m) => files.into_iter().find(|f| f.0 == m),
        None => files.into_iter().filter(|f| sort(&f.0, &f.1) < 9).min_by_key(|f| sort(&f.0, &f.1)),
    };
    f.map(|(n, d)| (n.rsplit('/').next().unwrap_or("").to_string(), d)).ok_or("There’s nothing for an Apple II in that ZIP file.".into())
}

fn extension(n: &str) -> String {
    n.rsplit_once('.').map_or(String::new(), |e| e.1.to_lowercase())
}

/// What's in an AppleSingle: its name, type, auxiliary type and data.
fn single(d: &[u8]) -> Option<(Option<String>, u8, u16, &[u8])> {
    if !d.starts_with(&[0, 5, 0x16, 0, 0]) {
        return None;
    }
    let long = |at: usize| d.get(at..at + 4).map(|b| u32::from_be_bytes(b.try_into().unwrap()) as usize);
    let n = u16::from_be_bytes([*d.get(24)?, *d.get(25)?]) as usize;
    let (mut name, mut kind, mut aux, mut data) = (None, 6, 0, None);
    for i in 0..n.min(64) {
        let e = 26 + i * 12;
        let (from, length) = (long(e + 4)?, long(e + 8)?);
        let body = d.get(from..from.checked_add(length)?)?;
        match long(e)? {
            1 => data = Some(body),
            3 => name = Some(String::from_utf8_lossy(body).into_owned()),
            11 if body.len() >= 8 => (kind, aux) = (body[3], u16::from_be_bytes([body[6], body[7]])),
            _ => {}
        }
    }
    Some((name, kind, aux, data?))
}
/// `NAME#062000`: a type and auxiliary type in a name, as CiderPress writes them.
fn typed_name(n: &str) -> Option<(&str, u8, u16)> {
    let (name, t) = n.rsplit_once('#')?;
    if t.len() != 6 || !t.is_ascii() {
        return None;
    }
    Some((name, u8::from_str_radix(&t[..2], 16).ok()?, u16::from_str_radix(&t[2..], 16).ok()?))
}

fn recognise(name: &str, d: &[u8], load: Option<u16>) -> Result<Media, String> {
    if d.starts_with(b"MACA2") {
        return Ok(Media::Snapshot(d.to_vec()));
    }
    let ext = extension(name);
    let floppy = |n: usize| (35..=40).any(|t| n == t * disc::TRACK || n == t * 6656);
    if Disc::is(d) {
        return Disc::open(d, false).map(Media::Disc);
    }
    if let Some(i) = disc::Image::read(d)? {
        return if floppy(i.length) { Disc::open(d, false).map(Media::Disc) } else { Blocks::open(d).map(Media::Hard) };
    }
    let program = |kind: u8, aux: u16, d: &[u8]| match fs::sort_numbered(kind) {
        Sort::Basic => Ok(Media::Program(basic::PROGRAM, d.to_vec(), Sort::Basic)),
        Sort::Binary => Ok(Media::Program(load.unwrap_or(aux), d.to_vec(), Sort::Binary)),
        Sort::System => Ok(Media::Program(0x2000, d.to_vec(), Sort::System)),
        _ => Err(format!("MacApple2 can’t start a file of type ${kind:02X}.")),
    };
    if let Some((_, kind, aux, d)) = single(d) {
        return program(kind, aux, d);
    }
    if let Some((_, kind, aux)) = typed_name(name) {
        return program(kind, aux, d);
    }
    if matches!(ext.as_str(), "dsk" | "do" | "po" | "nib" | "img" | "hdv" | "d13") {
        if !floppy(d.len()) || ext == "hdv" {
            return Blocks::open(d).map(Media::Hard).map_err(|e| if ext == "dsk" { "It isn’t the size of an Apple II’s disc.".into() } else { e });
        }
        let one = Disc::open(d, ext == "po")?;
        // (Names are often wrong about which order it's in: what's on it says.)
        if Volume::floppy(&one).is_none() && one.format != Format::Nib && ext != "do" {
            let other = Disc::open(d, ext != "po")?;
            if Volume::floppy(&other).is_some() {
                return Ok(Media::Disc(other));
            }
        }
        return Ok(Media::Disc(one));
    }
    match ext.as_str() {
        "asm" | "s" | "a65" | "a" => Ok(Media::Source),
        "bas" | "txt" => {
            // (It might be tokenised already, perhaps with its length in front as DOS has it.)
            let whole = |d: &[u8]| d.len() > 6 && d[1] == 8 && !basic::list(d).is_empty();
            let p = if whole(d) { d.to_vec() } else if d.len() > 8 && whole(&d[2..]) { d[2..].to_vec() } else { from_text(d)? };
            Ok(Media::Program(basic::PROGRAM, p, Sort::Basic))
        }
        "bin" | "b" | "obj" => match (load, d) {
            (Some(at), _) => Ok(Media::Program(at, d.to_vec(), Sort::Binary)),
            // Where it goes and how long it is, as DOS has it.
            (_, [l, h, m, n, rest @ ..]) if u16::from_le_bytes([*m, *n]) as usize <= rest.len() && *m as usize + *n as usize > 0 && rest.len() < u16::from_le_bytes([*m, *n]) as usize + 256 => {
                Ok(Media::Program(u16::from_le_bytes([*l, *h]), rest[..u16::from_le_bytes([*m, *n]) as usize].to_vec(), Sort::Binary))
            }
            _ => Err("That doesn’t say where in memory it goes: give an address, or name it like NAME#062000.".into()),
        },
        "sys" | "system" => Ok(Media::Program(0x2000, d.to_vec(), Sort::System)),
        _ => Err("MacApple2 doesn’t know that sort of file. It can open discs (WOZ, DSK, DO, PO, NIB, 2MG), hard discs (HDV, PO, 2MG), BASIC (BAS), programs (BIN, AppleSingle), 6502 source (ASM, S) and its own states, and ZIPs of them.".into()),
    }
}
fn from_text(d: &[u8]) -> Result<Vec<u8>, String> {
    basic::tokenise(&match std::str::from_utf8(d) {
        Ok(s) => s.to_string(),
        // (An Apple's own text has its top bits set.)
        Err(_) => d.iter().map(|b| (*b & 0x7F) as char).collect(),
    })
}

/// A new disc: what sort of file, whose files it has on it, and what it's called.
fn blank(a: &Value, hard: bool, now: u64) -> Result<Media, String> {
    let f = a["format"].as_str().unwrap_or(if hard { "hdv" } else { "dsk" }).to_lowercase().replace(' ', "");
    let name = a["name"].as_str().unwrap_or("BLANK");
    let system = a["system"].as_str().unwrap_or(if hard || f == "po" { "prodos" } else { "dos" }).to_lowercase();
    let kilobytes = a["size"].as_u64().unwrap_or(if hard { 10240 } else { 140 }) as usize;
    if hard || f == "hdv" || kilobytes > 140 {
        if !(140..=32768).contains(&kilobytes) {
            return Err("A hard disc can be from 140K to 32768K.".into());
        }
        let blocks = (kilobytes * 2).min(65535);
        let d = match system.as_str() {
            "none" => Blocks::blank(blocks),
            _ => Volume::new_prodos(name, blocks, true, now)?.take_hard().unwrap(),
        };
        return Ok(Media::Hard(if f == "2mg" { Blocks::open(&[disc::Image::header(1, d.count * 512), d.save()].concat())? } else { d }));
    }
    let po = system.starts_with("prodos");
    let (format, image) = match f.as_str() {
        "dsk" | "do" => (Format::Dsk, false),
        "po" => (Format::Po, false),
        "nib" => (Format::Nib, false),
        "woz" | "woz2" => (Format::Woz2, false),
        "woz1" => (Format::Woz1, false),
        "2mg" => (if po { Format::Po } else { Format::Dsk }, true),
        _ => return Err("A new disc can be a DSK, PO, NIB, WOZ, 2MG or HDV.".into()),
    };
    let volume = a["volume"].as_u64().unwrap_or(254).clamp(1, 254) as u8;
    let mut d = match system.as_str() {
        "none" => Disc::unformatted(format),
        "dos" | "dos3.3" | "dos 3.3" => Disc::with(&Volume::new_dos(volume).flat(), false, volume, format),
        _ if po => Disc::with(&Volume::new_prodos(name, 280, false, now)?.flat(), true, volume, format),
        _ => return Err("A disc can have DOS or ProDOS on it, or none.".into()),
    };
    if image {
        d.image_header(po as u32);
    }
    Ok(Media::Disc(d))
}

fn describe_rom(i: &roms::Info) -> Value {
    json!({"kind": i.kind.name(), "name": i.name, "crc": i.crc, "known": i.known, "valid": i.kind != roms::Kind::Unknown})
}

/// Commands that don't need a machine.
pub fn lone_command(name: &str, a: &Value) -> Answer {
    match name {
        // What a file is, and what's in it.
        "look" => {
            let (n, d) = read_media(text(a, "path")?, a["member"].as_str())?;
            let load = a["address"].as_u64().map(|n| n as u16);
            let v = match recognise(&n, &d, load)? {
                Media::Disc(d) => inspect::disc(&d),
                Media::Hard(d) => inspect::hard_disc(&d),
                Media::Snapshot(_) => json!({"kind": "snapshot"}),
                Media::Program(_, p, Sort::Basic) => json!({"kind": "basic", "lines": basic::list(&p).len(), "text": basic::text(&p)}),
                Media::Program(at, p, _) => json!({"kind": "binary", "load": at, "length": p.len()}),
                Media::Source => json!({"kind": "source"}),
            };
            Ok(merge(v, json!({"name": n})))
        }
        "new_disc" => {
            let p = text(a, "path")?;
            let mut a = a.clone();
            if a["format"].is_null() && !extension(p).is_empty() {
                a["format"] = json!(extension(p));
            }
            let hard = a["format"].as_str().is_some_and(|f| f.eq_ignore_ascii_case("hdv"));
            let d = match blank(&a, hard, a["now"].as_u64().unwrap_or(0))? {
                Media::Disc(d) => d.save(),
                Media::Hard(d) => d.save(),
                _ => vec![],
            };
            std::fs::write(p, d).map_err(|e| e.to_string())?;
            Ok(Value::Null)
        }
        "extract" => {
            let (n, d) = read_media(text(a, "path")?, None)?;
            let v = match recognise(&n, &d, None)? {
                Media::Disc(d) => Volume::floppy(&d),
                Media::Hard(d) => Volume::hard(&d),
                _ => None,
            };
            extract(&v.ok_or(NO_FILES)?, a)
        }
        "add" | "delete" => {
            let p = text(a, "path")?;
            let act = |v: Option<Volume>| -> Result<Volume, String> {
                let mut v = v.ok_or(NO_FILES)?;
                v.now = a["now"].as_u64().unwrap_or(0);
                if name == "add" {
                    add_file(&mut v, a)?;
                } else {
                    let f = v.find(text(a, "file")?).ok_or("That file isn’t on the disc.")?;
                    v.delete(&f)?;
                }
                Ok(v)
            };
            let (out, v) = match recognise(p, &std::fs::read(p).map_err(|e| e.to_string())?, None)? {
                Media::Disc(mut d) => {
                    act(Volume::floppy(&d))?.put_floppy(&mut d);
                    (d.save(), inspect::disc(&d))
                }
                Media::Hard(d) => {
                    let d = act(Volume::hard(&d))?.take_hard().unwrap();
                    (d.save(), inspect::hard_disc(&d))
                }
                _ => return Err(NO_FILES.into()),
            };
            std::fs::write(p, out).map_err(|e| e.to_string())?;
            Ok(v)
        }
        "rom" => Ok(describe_rom(&roms::identify(&std::fs::read(text(a, "path")?).map_err(|e| e.to_string())?))),
        // Finds ROMs in files, folders and ZIPs, and copies them into a folder.
        "add_roms" => {
            let paths: Vec<String> = a["paths"].as_array().map(|l| l.iter().filter_map(|p| p.as_str().map(String::from)).collect()).unwrap_or_default();
            let r = roms::add(&paths, Path::new(text(a, "folder")?))?;
            Ok(json!({"found": r.found.iter().map(|f| merge(describe_rom(&f.info), json!({"origin": f.origin, "file": f.file, "had": f.had}))).collect::<Vec<_>>(),
                "rejected": r.rejected.iter().map(|(n, w)| json!({"name": n, "why": w})).collect::<Vec<_>>()}))
        }
        "keys" => Ok(keys::KEYS.iter().map(|k| json!({"name": k.0, "code": k.1})).collect::<Value>()),
        "character" => Ok(json!(text(a, "text")?.chars().map(|c| keys::for_character(c, flag(a, "old")).map(|k| json!({"code": k.0, "shift": k.1}))).collect::<Vec<_>>())),
        // What each screen code looks like: in the primary set, and the alternate with MouseText.
        "characters" => Ok(json!([false, true].map(|alt| (0..=255).map(|c| keys::shown(c, alt, true, false)).collect::<String>()))),
        "colours" => Ok((0..16).map(inspect::colour).collect()),
        _ => Err(format!("There’s no “{name}” command.")),
    }
}

/// Puts a Mac's file on a disc: BASIC's text as a program, and what's in an AppleSingle as what it says it is.
fn add_file(v: &mut Volume, a: &Value) -> Result<(), String> {
    let from = text(a, "from")?;
    let b = std::fs::read(from).map_err(|e| e.to_string())?;
    let file = Path::new(from).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let ext = extension(&file);
    let stem = file.rsplit_once('.').map_or(&file[..], |n| n.0);
    let (mut name, mut sort, mut load, mut data) = (stem.to_string(), Sort::Binary, 0, b.clone());
    let mut plain = true;
    if let Some((n, kind, aux, d)) = single(&b) {
        (name, sort, load, data, plain) = (n.unwrap_or(name), fs::sort_numbered(kind), aux, d.to_vec(), false);
    } else if let Some((n, kind, aux)) = typed_name(&file) {
        (name, sort, load, plain) = (n.into(), fs::sort_numbered(kind), aux, false);
    } else {
        match ext.as_str() {
            "bas" => sort = Sort::Basic,
            "txt" | "text" => sort = Sort::Text,
            "sys" | "system" => sort = Sort::System,
            "asm" | "s" => sort = Sort::Text,
            "bin" => if let Ok(Media::Program(at, d, _)) = recognise(&file, &b, None) {
                (load, data) = (at, d);
            },
            _ => {}
        }
    }
    if let Some(k) = a["kind"].as_str() {
        sort = fs::sort_named(k, v.system).ok_or(format!("There’s no “{k}” kind of file on {}.", v.system.name()))?;
    }
    if let Some(n) = a["load"].as_u64() {
        load = n as u16;
    }
    if plain && sort == Sort::Basic {
        let Media::Program(_, p, _) = recognise("x.bas", &b, None)? else { unreachable!() };
        data = p;
    } else if plain && sort == Sort::Text {
        let top = if v.system == System::Dos { 0x80 } else { 0 };
        data = String::from_utf8_lossy(&b).replace("\r\n", "\n").chars().filter_map(keys::ascii).map(|c| c | top).collect();
    }
    if let Some(n) = a["file"].as_str() {
        name = n.into();
    }
    v.write(&name, sort, load, &data)
}

/// A file from a disc to the Mac: BASIC, or text, as text if asked.
fn extract(v: &Volume, a: &Value) -> Answer {
    let f = v.find(text(a, "file")?).ok_or("That file isn’t on the disc.")?;
    if f.sort == Sort::Folder {
        return Err("That’s a folder.".into());
    }
    let b = v.read(&f);
    let out = match f.sort {
        Sort::Basic if flag(a, "text") => basic::text(&b).into_bytes(),
        _ if flag(a, "text") => b.iter().map(|c| c & 0x7F).filter(|c| matches!(c, 9 | 13 | 32..=126)).map(|c| if c == 13 { b'\n' } else { c }).collect(),
        _ => b,
    };
    let about = json!({"size": out.len(), "kind": f.kind, "load": f.load});
    match a["to"].as_str() {
        Some(to) => {
            std::fs::write(to, &out).map_err(|e| e.to_string())?;
            Ok(about)
        }
        None => Ok(merge(about, json!({"text": String::from_utf8_lossy(&out)}))),
    }
}

/// Which drive, from nought: 1 and 2 are the floppies, 3 and 4 the hard discs. If it's not said it's the first.
fn drive(a: &Value, hard: bool) -> Result<usize, String> {
    let n = match &a["drive"] {
        Value::Null => return Ok(if hard { 2 } else { 0 }),
        Value::String(s) => s.trim().parse().unwrap_or(0),
        v => v.as_u64().unwrap_or(0),
    };
    match n {
        // (Drive 2, for a hard disc, can only be the second of those.)
        1 | 2 if hard => Ok(n as usize + 1),
        1..=4 => Ok(n as usize - 1),
        _ => Err("The drives are 1 and 2, and 3 and 4 for hard discs.".into()),
    }
}
fn merge(mut a: Value, b: Value) -> Value {
    if let (Some(a), Value::Object(b)) = (a.as_object_mut(), b) {
        a.extend(b);
    }
    a
}
fn set(b: &mut Breakpoint, a: &Value) {
    if let Some(s) = a["condition"].as_str() {
        b.condition = s.trim().into();
    }
    if let Some(s) = a["log"].as_str() {
        b.log = s.into();
    }
    if let Some(n) = a["ignore"].as_u64() {
        b.ignore = n as u32;
    }
    if let Some(v) = a["enabled"].as_bool() {
        b.enabled = v;
    }
    if let Some(v) = a["hits"].as_u64() {
        b.hits = v as u32;
    }
}
fn reason(r: &Reason) -> Value {
    json!({"kind": r.kind, "text": r.text, "breakpoint": r.breakpoint})
}
fn text<'a>(a: &'a Value, key: &str) -> Result<&'a str, String> {
    a[key].as_str().ok_or(format!("It needs “{key}”."))
}
fn flag(a: &Value, key: &str) -> bool {
    a[key].as_bool().unwrap_or(false)
}
