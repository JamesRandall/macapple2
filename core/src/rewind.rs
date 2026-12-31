//! The last minute: snapshots that share the memory that didn't change,
//! and the keys pressed between them. The machine is deterministic,
//! so replaying from a snapshot reaches any instruction exactly.

use crate::disc::Disc;
use crate::hard::Blocks;
use crate::keys::Keys;
use crate::machine::{Apple2, NTSC_HZ};
use crate::video;
use std::collections::VecDeque;
use std::sync::Arc;

const PAGE: usize = 4096;

pub struct Snapshot {
    pub at: u64,
    pages: Vec<Arc<[u8]>>,
    discs: [Option<Disc>; 2],
    hard: [Option<Blocks>; 2],
    /// A small picture: 96 x 80, RGBA.
    pub thumbnail: Vec<u32>,
}

/// Which keys are down, as the host set them.
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Input {
    pub at: u64,
    pub keys: Keys,
}

pub struct Rewinder {
    pub snapshots: VecDeque<Snapshot>,
    inputs: VecDeque<Input>,
    pub interval: u64,
    pub keep: usize,
    pub enabled: bool,
}

impl Default for Rewinder {
    fn default() -> Self {
        Rewinder { snapshots: VecDeque::new(), inputs: VecDeque::new(), interval: NTSC_HZ as u64 / 2, keep: 120, enabled: true }
    }
}

pub const THUMB: (usize, usize) = (96, 80);

impl Rewinder {
    pub fn reset(&mut self) {
        self.snapshots.clear();
        self.inputs.clear();
    }

    pub fn capture_if_due(&mut self, c: &mut Apple2) {
        let due = self.snapshots.back().is_none_or(|s| c.bus.now >= s.at + self.interval);
        if self.enabled && due {
            self.capture(c);
        }
    }

    /// Takes a snapshot now: also needed after anything from outside that isn't an input.
    pub fn capture(&mut self, c: &mut Apple2) {
        if !self.enabled {
            return;
        }
        let state = c.save_state();
        let last = self.snapshots.back();
        let pages = state
            .chunks(PAGE)
            .enumerate()
            .map(|(i, p)| match last.and_then(|l| l.pages.get(i)) {
                Some(old) if **old == *p => old.clone(),
                _ => p.into(),
            })
            .collect();
        let (w, h) = THUMB;
        let f = c.bus.video.picture();
        let thumbnail = (0..w * h).map(|i| f[i / w * video::HEIGHT / h * video::WIDTH + i % w * video::WIDTH / w + 2]).collect();
        self.snapshots.push_back(Snapshot { at: c.bus.now, pages, discs: c.discs(), hard: c.bus.hard.clone(), thumbnail });
        while self.snapshots.len() > self.keep {
            self.snapshots.pop_front();
            let first = self.snapshots[0].at;
            while self.inputs.front().is_some_and(|i| i.at < first) {
                self.inputs.pop_front();
            }
        }
    }

    /// Sets the keys, remembering when.
    pub fn input(&mut self, c: &mut Apple2, keys: Keys) {
        if c.bus.keys == keys {
            return;
        }
        c.set_keys(keys);
        if self.enabled {
            self.inputs.push_back(Input { at: c.bus.now, keys });
        }
    }

    /// The oldest moment there is to go back to.
    pub fn oldest(&self) -> Option<u64> {
        self.snapshots.front().map(|s| s.at)
    }

    fn restore(&self, c: &mut Apple2, i: usize) {
        let s = &self.snapshots[i];
        let bytes: Vec<u8> = s.pages.iter().flat_map(|p| p.iter().copied()).collect();
        for i in 0..2 {
            c.bus.disk.insert(i, s.discs[i].clone());
        }
        c.bus.hard = s.hard.clone();
        let _ = c.load_state(&bytes);
    }

    /// The snapshot to start from to be somewhere before `at`.
    pub fn before(&self, at: u64) -> Option<usize> {
        self.snapshots.iter().rposition(|s| s.at < at)
    }

    /// Restores a snapshot and replays from it, an instruction at a time,
    /// until `done` says so (it's asked before each).
    pub fn replay(&self, c: &mut Apple2, from: usize, mut done: impl FnMut(&mut Apple2) -> bool) {
        self.restore(c, from);
        let start = self.snapshots[from].at;
        let mut inputs = self.inputs.iter().filter(|i| i.at >= start).peekable();
        // (What's printed was printed the first time.)
        let (printed, total) = (std::mem::take(&mut c.bus.printer.printed), c.bus.printer.total);
        loop {
            while let Some(i) = inputs.next_if(|i| i.at <= c.bus.now) {
                c.set_keys(i.keys);
            }
            if done(c) {
                break;
            }
            c.step();
        }
        c.bus.printer.printed = printed;
        c.bus.printer.total = total;
        c.bus.catch_up();
        c.bus.sound.output.clear();
        c.bus.video.frame_ready = false;
    }

    /// Goes to a moment in the past, exactly. What came after stays until
    /// the machine runs on: see `truncate`.
    pub fn go_to(&self, c: &mut Apple2, at: u64) -> bool {
        match self.snapshots.iter().rposition(|s| s.at <= at) {
            Some(i) => {
                self.replay(c, i, |c| c.bus.now >= at);
                true
            }
            None => false,
        }
    }

    /// Forgets what was to come: the past has changed.
    pub fn truncate(&mut self, now: u64) {
        while self.snapshots.back().is_some_and(|s| s.at > now) {
            self.snapshots.pop_back();
        }
        while self.inputs.back().is_some_and(|i| i.at > now) {
            self.inputs.pop_back();
        }
    }

    /// Memory used, counting shared pages once.
    pub fn bytes(&self) -> usize {
        let mut seen = std::collections::HashSet::new();
        self.snapshots.iter().flat_map(|s| &s.pages).filter(|p| seen.insert(p.as_ptr())).map(|p| p.len()).sum()
    }
}
