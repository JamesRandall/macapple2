//! What the assembler makes of a file, for resources/roms/place.py: a line for each instruction, with its address,
//! its bytes, and the line of the file it's from.

use a2_core::{asm, cpu::Chip, expr};

struct Nothing;
impl expr::Scope for Nothing {
    fn name(&self, _: &str) -> Option<i64> {
        None
    }
    fn read(&self, _: u32, _: u32) -> u32 {
        0
    }
}

fn main() {
    let name = std::env::args().nth(1).expect("listing FILE.asm");
    match asm::assemble_file(name.as_ref(), Chip::Nmos, &Nothing) {
        Ok(p) => {
            for l in p.lines.iter().filter(|l| !l.bytes.is_empty()) {
                println!("{:04X} {} {} {}", l.address, l.bytes.len(), l.line, p.files.get(l.file).map_or("", |f| f.rsplit('/').next().unwrap()));
            }
        }
        Err(e) => {
            eprintln!("{e}");
            std::process::exit(1);
        }
    }
}
