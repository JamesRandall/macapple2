//! The C API: see include/a2.h.
//!
//! A session isn't thread-safe: whoever has it uses it from one thread at a time.

use a2_core::rewind::THUMB;
use a2_core::session::{lone_command, Session};
use a2_core::video::{HEIGHT, LINE, WIDTH};
use a2_core::{inspect, Stop};
use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};
use std::slice;

fn string(s: String) -> *mut c_char {
    CString::new(s.replace('\0', "")).unwrap().into_raw()
}

unsafe fn bytes<'a>(p: *const u8, n: usize) -> &'a [u8] {
    if p.is_null() || n == 0 { &[] } else { unsafe { slice::from_raw_parts(p, n) } }
}

/// (MacApple2's own ROMs are inside, so this can't fail.)
#[unsafe(no_mangle)]
pub extern "C" fn a2_new() -> *mut Session {
    Box::into_raw(Box::new(Session::new()))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_free(s: *mut Session) {
    if !s.is_null() {
        drop(unsafe { Box::from_raw(s) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(unsafe { CString::from_raw(s) });
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn a2_run(s: &mut Session, cycles: u64) -> i32 {
    match s.run(cycles) {
        Stop::Done => 0,
        Stop::Frame => 1,
        Stop::Debugger => 2,
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn a2_now(s: &Session) -> u64 {
    s.a2.bus.now
}

#[unsafe(no_mangle)]
pub extern "C" fn a2_hz(s: &Session) -> u32 {
    s.a2.bus.hz()
}

#[unsafe(no_mangle)]
pub extern "C" fn a2_frame_cycles(s: &Session) -> u32 {
    s.a2.bus.video.lines() * LINE
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_frame(s: &mut Session, number: *mut u64) -> *const u32 {
    const { assert!(WIDTH == 608 && HEIGHT == 216) };
    unsafe { *number = s.a2.bus.video.frames as u64 };
    s.a2.bus.video.picture().as_ptr()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_audio(s: &mut Session, out: *mut i16, max: usize) -> usize {
    s.a2.bus.catch_up();
    let o = &mut s.a2.bus.sound.output;
    let n = o.len().min(max & !1);
    if n > 0 {
        unsafe { slice::from_raw_parts_mut(out, n) }.copy_from_slice(&o[..n]);
    }
    o.clear();
    n
}

/// How loud each voice has been since last asked, 0 to 1.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_levels(s: &mut Session, out: *mut f32) {
    let l = std::mem::take(&mut s.a2.bus.sound.peaks);
    unsafe { std::ptr::copy_nonoverlapping(l.as_ptr(), out, 7) };
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_keys(s: &mut Session, keys: *const u8) {
    if let Ok(k) = unsafe { bytes(keys, 20) }.try_into() {
        s.input(k);
    }
}

/// Bits: 0 drive 1, 1 drive 2, 2 a hard disc, 4 something's writing, 5 typing, 6 a drive's motor, 7 something's loading.
#[unsafe(no_mangle)]
pub extern "C" fn a2_lights(s: &Session) -> u32 {
    let (c, b) = (&s.a2, &s.a2.bus);
    let d = [0, 1].map(|i| b.disk.lights(i, b.now));
    let hard = b.now < b.card.busy_until;
    d[0].0 as u32
        | (d[1].0 as u32) << 1
        | (hard as u32) << 2
        | ((d[0].2 || d[1].2 || hard && b.card.writing) as u32) << 4
        | (b.is_typing() as u32) << 5
        | ((d[0].1 || d[1].1) as u32) << 6
        | (c.is_loading() as u32) << 7
}

#[unsafe(no_mangle)]
pub extern "C" fn a2_disc_writes(s: &Session, drive: u32) -> u64 {
    let b = &s.a2.bus;
    match drive {
        0 | 1 => b.disk.disc(drive as usize).map_or(0, |d| d.writes as u64),
        2 | 3 => b.hard[drive as usize - 2].as_ref().map_or(0, |d| d.writes as u64),
        _ => 0,
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn a2_printed(s: &Session) -> u64 {
    s.a2.bus.printer.total
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_command(s: *mut Session, name: *const c_char, arguments: *const c_char) -> *mut c_char {
    let word = |p: *const c_char| if p.is_null() { String::new() } else { unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned() };
    let a: Value = serde_json::from_str(&word(arguments)).unwrap_or(Value::Null);
    let r = match unsafe { s.as_mut() } {
        Some(s) => s.command(&word(name), &a),
        None => lone_command(&word(name), &a),
    };
    string(match r {
        Ok(v) => json!({"ok": v}).to_string(),
        Err(e) => json!({"error": e}).to_string(),
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_peek(s: &Session, address: u32, out: *mut u8, length: usize) {
    s.peek(address, unsafe { slice::from_raw_parts_mut(out, length) });
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_poke(s: &mut Session, address: u32, data: *const u8, length: usize) -> bool {
    s.write(address, unsafe { bytes(data, length) })
}

fn give(v: Vec<u8>, length: &mut usize) -> *mut u8 {
    *length = v.len();
    Box::into_raw(v.into_boxed_slice()) as *mut u8
}

#[unsafe(no_mangle)]
pub extern "C" fn a2_save_state(s: &mut Session, length: &mut usize) -> *mut u8 {
    give(s.a2.save_state(), length)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_bytes_free(p: *mut u8, length: usize) {
    if !p.is_null() {
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(p, length)) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_load_state(s: &mut Session, data: *const u8, length: usize) -> *mut c_char {
    match s.load_state(unsafe { bytes(data, length) }) {
        Ok(()) => std::ptr::null_mut(),
        Err(e) => string(e),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn a2_thumbnail(s: &Session, index: usize, out: *mut u32) -> u64 {
    match s.rewind.snapshots.get(index) {
        Some(p) => {
            unsafe { std::ptr::copy_nonoverlapping(p.thumbnail.as_ptr(), out, THUMB.0 * THUMB.1) };
            p.at
        }
        None => 0,
    }
}

/// The screen as text. Free it with a2_string_free.
#[unsafe(no_mangle)]
pub extern "C" fn a2_screen_text(s: &Session) -> *mut c_char {
    string(inspect::screen_text(&s.a2).join("\n"))
}
