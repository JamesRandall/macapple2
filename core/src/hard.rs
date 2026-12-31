//! Hard discs: up to 32M of blocks, and the card in slot 7 that ProDOS reads them through.

use crate::disc::Image;
use std::sync::Arc;

const CHUNK: usize = 1 << 16;
pub const BLOCK: usize = 512;

/// A disc that's only blocks. It's kept in pieces that copies share, so that keeping an old one is cheap.
#[derive(Clone)]
pub struct Blocks {
    chunks: Vec<Arc<Vec<u8>>>,
    pub count: usize,
    pub protected: bool,
    /// Goes up whenever it's written to.
    pub writes: u64,
    /// What came before and after the blocks in its file (a 2MG's header).
    head: Vec<u8>,
    tail: Vec<u8>,
}

impl Blocks {
    /// From a file: a 2MG, or nothing but blocks, whatever it's called.
    pub fn open(d: &[u8]) -> Result<Blocks, String> {
        let (mut from, mut length, mut protected) = (0, d.len(), false);
        if let Some(i) = Image::read(d)? {
            if i.format != 1 {
                return Err("That 2MG isn’t in ProDOS’s order, so it can’t be a hard disc.".into());
            }
            (from, length, protected) = (i.from, i.length, i.protected);
        }
        let body = &d[from..from + length];
        if body.is_empty() || body.len() % BLOCK != 0 {
            return Err("A hard disc should be a whole number of 512 byte blocks.".into());
        }
        let count = body.len() / BLOCK;
        if count > 65536 {
            return Err("A hard disc can’t be bigger than 32M.".into());
        }
        Ok(Blocks { chunks: body.chunks(CHUNK).map(|c| Arc::new(c.to_vec())).collect(), count, protected, writes: 0, head: d[..from].to_vec(), tail: d[from + length..].to_vec() })
    }
    pub fn blank(count: usize) -> Blocks {
        let count = count.clamp(280, 65535);
        let empty = Arc::new(vec![0; CHUNK]);
        let size = count * BLOCK;
        let mut chunks = vec![empty; size / CHUNK];
        if size % CHUNK > 0 {
            chunks.push(Arc::new(vec![0; size % CHUNK]));
        }
        Blocks { chunks, count, protected: false, writes: 0, head: vec![], tail: vec![] }
    }
    pub fn save(&self) -> Vec<u8> {
        let mut o = self.head.clone();
        self.chunks.iter().for_each(|c| o.extend(c.iter()));
        o.extend(&self.tail);
        o
    }
    pub fn read(&self, n: usize) -> Option<&[u8]> {
        self.chunks.get(n * BLOCK / CHUNK)?.get(n * BLOCK % CHUNK..)?.get(..BLOCK)
    }
    pub fn write(&mut self, n: usize, b: &[u8]) -> bool {
        let Some(c) = self.chunks.get_mut(n * BLOCK / CHUNK) else { return false };
        let at = n * BLOCK % CHUNK;
        if at + BLOCK > c.len() || b.len() != BLOCK {
            return false;
        }
        if c[at..at + BLOCK] != *b {
            Arc::make_mut(c)[at..at + BLOCK].copy_from_slice(b);
        }
        self.writes += 1;
        true
    }
    pub fn image(&self) -> bool {
        !self.head.is_empty()
    }
}

/// The card's registers: resources/roms/README.md says what each is.
#[derive(Clone, Default)]
pub struct Card {
    pub regs: [u8; 16],
    pub answer: u8,
    pub count: u16,
    /// Whether it's plugged in, which it is once there's been a disc.
    pub there: bool,
    pub busy_until: u64,
    pub writing: bool,
}
crate::sync_fields!(Card { regs, answer, count, there, busy_until, writing });

pub const IO_ERROR: u8 = 0x27;
pub const NOTHING: u8 = 0x28;
pub const PROTECTED: u8 = 0x2B;
