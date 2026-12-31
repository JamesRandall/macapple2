//! An Apple II, in cycles.
//!
//! No UI, no clocks and no threads: the same inputs give the same result,
//! which is what makes going back in time and save states exact.

#![recursion_limit = "256"]

pub mod asm;
pub mod basic;
pub mod cards;
pub mod cpu;
pub mod disc;
pub mod disk2;
pub mod fs;
pub mod hard;
pub mod debug;
pub mod disasm;
pub mod expr;
pub mod inspect;
pub mod keys;
pub mod machine;
pub mod png;
pub mod rewind;
pub mod roms;
pub mod session;
pub mod sound;
pub mod state;
pub mod symbols;
pub mod via;
pub mod video;
pub mod zip;

pub use machine::Stop;

pub fn hex(b: &[u8]) -> String {
    b.iter().map(|b| format!("{b:02X}")).collect()
}
pub fn unhex(s: &str) -> Option<Vec<u8>> {
    let d: Vec<u8> = s.chars().filter(|c| !c.is_whitespace()).map(|c| c.to_digit(16).map(|d| d as u8)).collect::<Option<_>>()?;
    (d.len() % 2 == 0).then(|| d.chunks(2).map(|p| p[0] << 4 | p[1]).collect())
}
