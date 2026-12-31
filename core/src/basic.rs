//! Applesoft's programs: listing them, and making them from text.
//!
//! In text, characters that can't be typed as themselves are spelt out in curly brackets, as in {^D} (which DOS looks for)
//! and {$8D}.

use crate::keys;

pub const PROGRAM: u16 = 0x0801;
/// Where BASIC keeps its places: the program, its variables, its arrays, what's free after them, and the program's end.
pub const START: u16 = 0x67;
pub const VARIABLES: u16 = 0x69;
pub const ARRAYS: u16 = 0x6B;
pub const FREE: u16 = 0x6D;
pub const END: u16 = 0xAF;
/// The line it's running, with 255 for its high byte if it's none.
pub const CURRENT: u16 = 0x75;
/// Where in the program it is.
pub const TEXT: u16 = 0xB8;
/// Where it goes before each statement.
pub const STATEMENT: u16 = 0xD7D2;

const WORDS: [&str; 107] = [
    "END", "FOR", "NEXT", "DATA", "INPUT", "DEL", "DIM", "READ", "GR", "TEXT", "PR#", "IN#", "CALL", "PLOT", "HLIN", "VLIN",
    "HGR2", "HGR", "HCOLOR=", "HPLOT", "DRAW", "XDRAW", "HTAB", "HOME", "ROT=", "SCALE=", "SHLOAD", "TRACE", "NOTRACE", "NORMAL", "INVERSE", "FLASH",
    "COLOR=", "POP", "VTAB", "HIMEM:", "LOMEM:", "ONERR", "RESUME", "RECALL", "STORE", "SPEED=", "LET", "GOTO", "RUN", "IF", "RESTORE", "&",
    "GOSUB", "RETURN", "REM", "STOP", "ON", "WAIT", "LOAD", "SAVE", "DEF", "POKE", "PRINT", "CONT", "LIST", "CLEAR", "GET", "NEW",
    "TAB(", "TO", "FN", "SPC(", "THEN", "AT", "NOT", "STEP", "+", "-", "*", "/", "^", "AND", "OR", ">",
    "=", "<", "SGN", "INT", "ABS", "USR", "FRE", "SCRN(", "PDL", "POS", "SQR", "RND", "LOG", "EXP", "COS", "SIN",
    "TAN", "ATN", "PEEK", "LEN", "STR$", "VAL", "ASC", "CHR$", "LEFT$", "RIGHT$", "MID$",
];
const DATA: u8 = 0x83;
const REM: u8 = 0xB2;
const PRINT: u8 = 0xBA;

/// A 5 byte number.
pub fn real(b: &[u8]) -> f64 {
    if b[0] == 0 {
        return 0.0;
    }
    let m = u32::from_be_bytes([b[1], b[2], b[3], b[4]]);
    let v = (m | 0x8000_0000) as f64 / 4294967296.0 * 2f64.powi(b[0] as i32 - 128);
    if m & 0x8000_0000 != 0 { -v } else { v }
}

/// As PRINT shows them: nine figures.
pub fn show(v: f64) -> String {
    if v == 0.0 {
        return "0".into();
    }
    let e = v.abs().log10().floor() as i32;
    if (-2..9).contains(&e) {
        let s = format!("{:.*}", (8 - e).max(0) as usize, v);
        let s = if s.contains('.') { s.trim_end_matches('0').trim_end_matches('.').to_string() } else { s };
        return s.replacen("0.", ".", (v.abs() < 1.0) as usize);
    }
    let s = format!("{v:.8E}");
    let (m, x) = s.split_once('E').unwrap();
    let x: i32 = x.parse().unwrap();
    format!("{}E{}{:02}", if m.contains('.') { m.trim_end_matches('0').trim_end_matches('.') } else { m }, if x < 0 { '-' } else { '+' }, x.abs())
}

pub struct Variable {
    pub name: String,
    pub value: String,
    /// Where its value is.
    pub address: u16,
    pub kind: &'static str,
}

pub fn variables(ram: &[u8]) -> Vec<Variable> {
    let byte = |a: usize| ram[a & 0xFFFF];
    let word = |a: usize| u16::from_le_bytes([byte(a), byte(a + 1)]) as usize;
    let mut out = vec![];
    let value = |kind: &str, at: usize| match kind {
        "Integer" => i16::from_be_bytes([byte(at), byte(at + 1)]).to_string(),
        "String" => format!("\"{}\"", (0..byte(at) as usize).map(|i| quoted(byte(word(at + 1) + i))).collect::<String>()),
        _ => show(real(&[0, 1, 2, 3, 4].map(|i| byte(at + i)))),
    };
    for (from, to, array) in [(VARIABLES, ARRAYS, false), (ARRAYS, FREE, true)] {
        let (mut at, end) = (word(from as usize), word(to as usize));
        while at + 7 <= end && out.len() < 1000 {
            let (a, b) = (byte(at), byte(at + 1));
            let mut name: String = [a, b].iter().map(|c| c & 0x7F).filter(|c| *c > 32).map(|c| c as char).collect();
            let (suffix, kind, size) = match (a & 0x80, b & 0x80) {
                (0, 0) => ("", "Real", 5),
                (0, _) => ("$", "String", 3),
                (_, 0) => ("", "", 5),
                _ => ("%", "Integer", 2),
            };
            name += suffix;
            if array {
                let (length, n) = (word(at + 2), byte(at + 4) as usize);
                let mut d: Vec<String> = (0..n).map(|i| (u16::from_be_bytes([byte(at + 5 + i * 2), byte(at + 6 + i * 2)]) as i32 - 1).to_string()).collect();
                d.reverse();
                let first = at + 5 + n * 2;
                let mut v: Vec<String> = (first..at + length).step_by(size).take(17).map(|k| value(kind, k)).collect();
                if v.len() > 16 {
                    v[16] = "…".into();
                }
                out.push(Variable { name: format!("{name}({})", d.join(",")), value: v.join(", "), address: first as u16, kind: "Array" });
                if length < 7 {
                    break;
                }
                at += length;
            } else {
                // (One kind's a function that's been defined.)
                if !kind.is_empty() {
                    out.push(Variable { name, value: value(kind, at + 2), address: at as u16 + 2, kind });
                }
                at += 7;
            }
        }
    }
    out
}

pub struct Line {
    pub number: u16,
    /// Where it is, from the start of the program.
    pub at: usize,
    pub text: String,
}

/// Each line's number, where it is, and what's in it.
fn lines(d: &[u8]) -> Vec<(u16, usize, &[u8])> {
    let mut out = vec![];
    let mut at = 0;
    // (Each starts with where the next is, but only whether that's 0 matters: it might not be where it was made.)
    while at + 4 < d.len() && d[at + 1] != 0 {
        let Some(n) = d[at + 4..].iter().take(256).position(|b| *b == 0) else { break };
        out.push((u16::from_le_bytes([d[at + 2], d[at + 3]]), at, &d[at + 4..at + 4 + n]));
        at += n + 5;
    }
    out
}

/// A tokenised program's lines.
pub fn list(d: &[u8]) -> Vec<Line> {
    lines(d).into_iter().map(|(number, at, b)| Line { number, at, text: line_text(b) }).collect()
}

/// How long it is, with the two noughts at its end.
pub fn length(d: &[u8]) -> usize {
    lines(d).last().map_or(0, |l| l.1 + l.2.len() + 5) + 2
}

pub fn text(d: &[u8]) -> String {
    list(d).iter().map(|l| format!("{} {}\n", l.number, l.text)).collect()
}

/// A character that isn't a keyword.
fn quoted(c: u8) -> String {
    match c {
        0x20..=0x7A | 0x7C | 0x7E => (c as char).into(),
        1..=26 => format!("{{^{}}}", (c + 64) as char),
        _ => format!("{{${c:02X}}}"),
    }
}

fn line_text(d: &[u8]) -> String {
    let (mut o, mut quote, mut plain, mut gap) = (String::new(), false, false, false);
    for (i, &c) in d.iter().enumerate() {
        if c >= 0x80 && !quote && !plain {
            let Some(w) = WORDS.get(c as usize - 0x80) else {
                o += &quoted(c);
                continue;
            };
            // (Spaces round it, but where they'd look odd.)
            let word = w.as_bytes()[0].is_ascii_alphabetic();
            if (word || gap) && !o.is_empty() && !o.ends_with([' ', '(']) {
                o.push(' ');
            }
            o += w;
            plain = c == REM || c == DATA;
            let next = d.get(i + 1).copied().unwrap_or(0);
            gap = word && !w.ends_with(['(', '=', ':', '#']) && !matches!(next, b'(' | b' ' | b':' | 0) && !(plain && next == b' ');
            continue;
        }
        if gap {
            o.push(' ');
            gap = false;
        }
        if c == b'"' {
            quote = !quote;
        }
        if c == b':' && !quote && plain && !o.contains("REM") {
            plain = false;
        }
        o += &quoted(c);
    }
    o
}

/// What's in brackets.
fn named(n: &str) -> Option<u8> {
    let n = n.trim();
    if let Some(h) = n.strip_prefix('$') {
        return u8::from_str_radix(h, 16).ok();
    }
    match n.strip_prefix('^')?.as_bytes() {
        [c] if c.is_ascii_alphabetic() => Some(c & 0x1F),
        _ => None,
    }
}

/// Makes a program from text, as if each line were typed.
pub fn tokenise(text: &str) -> Result<Vec<u8>, String> {
    let mut lines = std::collections::BTreeMap::new();
    // (Text off an Apple's own disc has only returns.)
    let text = text.replace("\r\n", "\n").replace('\r', "\n");
    for (i, l) in text.lines().enumerate() {
        let l = l.trim_start();
        if l.trim().is_empty() || l.starts_with('\x1A') {
            continue;
        }
        let digits = l.bytes().take_while(|c| c.is_ascii_digit()).count();
        let n: u32 = l[..digits].parse().map_err(|_| format!("Line {} of the text has no line number.", i + 1))?;
        if n > 63999 {
            return Err(format!("There can’t be a line {n}: they go up to 63999."));
        }
        let body = tokenise_line(l[digits..].trim_start()).map_err(|e| format!("Line {n}: {e}"))?;
        if body.len() > 250 {
            return Err(format!("Line {n} is too long."));
        }
        // (Typing just a number takes the line out.)
        if body.is_empty() {
            lines.remove(&(n as u16));
        } else {
            lines.insert(n as u16, body);
        }
    }
    let mut out = vec![];
    for (n, b) in lines {
        let next = PROGRAM as usize + out.len() + b.len() + 5;
        if next > 0x95F0 {
            return Err("That program’s too big.".into());
        }
        out.extend((next as u16).to_le_bytes());
        out.extend(n.to_le_bytes());
        out.extend(b);
        out.push(0);
    }
    out.extend([0, 0]);
    Ok(out)
}

fn tokenise_line(text: &str) -> Result<Vec<u8>, String> {
    let mut s: Vec<u8> = vec![];
    let mut it = text.chars();
    while let Some(c) = it.next() {
        if c == '{' {
            let n: String = it.by_ref().take_while(|c| *c != '}').collect();
            s.push(named(&n).filter(|c| *c != 0).ok_or(format!("there’s no “{{{n}}}”."))?);
        } else {
            s.push(keys::ascii(if c == '\t' { ' ' } else { c }).ok_or(format!("an Apple II has no “{c}”."))?);
        }
    }
    while s.last() == Some(&b' ') {
        s.pop();
    }
    // Whether a word's here, whatever spaces there are in it: how much it takes.
    let word = |from: usize, w: &str| {
        let mut i = from;
        for c in w.bytes() {
            while s.get(i) == Some(&b' ') {
                i += 1;
            }
            if s.get(i)?.to_ascii_uppercase() != c {
                return None;
            }
            i += 1;
        }
        Some(i)
    };
    let after = |mut i: usize| {
        while s.get(i) == Some(&b' ') {
            i += 1;
        }
        s.get(i).map_or(0, |c| c.to_ascii_uppercase())
    };
    let (mut o, mut i) = (vec![], 0);
    let (mut quote, mut data, mut rem) = (false, false, false);
    while i < s.len() {
        let c = s[i];
        if c == b'"' && !rem {
            quote = !quote;
        }
        if c == b':' && !quote {
            data = false;
        }
        if quote || rem || data || c == b'"' {
            o.push(c);
            i += 1;
        } else if c == b' ' {
            i += 1;
        } else if c.is_ascii_digit() || matches!(c, b':' | b';') {
            o.push(c);
            i += 1;
        } else if c == b'?' {
            o.push(PRINT);
            i += 1;
        } else if let Some((t, end)) = WORDS.iter().enumerate().find_map(|(t, w)| {
            let end = word(i, w)?;
            // (`A TO B` hasn't an AT in it, and neither has ATN.)
            (*w != "AT" || !matches!(after(end), b'N' | b'O')).then_some((t, end))
        }) {
            let k = t as u8 | 0x80;
            o.push(k);
            i = end;
            (rem, data) = (k == REM, k == DATA);
        } else {
            o.push(c.to_ascii_uppercase());
            i += 1;
        }
    }
    Ok(o)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn there_and_back() {
        let t = "10 HOME : HGR2 : HCOLOR=3\n20 FOR I=0 TO 10 STEP 2: PRINT CHR$(4);\"PR#3, {^D}hi\";I: NEXT I\n30 IF A=ATN(B) THEN 10\n40 DATA a, \"b:c\", TO : REM as it is: \"yes\n50 FOR J=A TO B: HPLOT I,J TO 5,6: PLOT 5,6: HLIN 1,2 AT 3\n60 & \n";
        let p = tokenise(t).unwrap();
        assert_eq!(&p[..9], [9, 8, 10, 0, 0x97, b':', 0x90, b':', 0x92].map(|b| if b == 9 { p[0] } else { b }));
        let back = text(&p);
        assert_eq!(tokenise(&back).unwrap(), p, "{back}");
        assert!(back.contains("50 FOR J=A TO B: HPLOT I,J TO 5,6"), "{back}");
        assert_eq!(length(&p), p.len());
        // Spaces make no difference, and neither do small letters.
        assert_eq!(tokenise("10 fori=atob:pr int\"x\"").unwrap(), tokenise("10 FOR I = A TO B : PRINT \"x\"").unwrap());
        assert!(tokenise("PRINT").is_err() && tokenise("10 PRINT \"£\"").is_err() && tokenise("64000 END").is_err());
    }
}
