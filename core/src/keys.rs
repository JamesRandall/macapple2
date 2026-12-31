//! The keyboard, the joystick and the mouse, as the host sets them.

/// Each key: which byte of what's held it's in (high digits), and which bit. The II+ has only some of them.
pub const KEYS: [(&str, u8); 72] = [
    ("esc", 0x00), ("1", 0x01), ("2", 0x02), ("3", 0x03), ("4", 0x04), ("5", 0x05), ("6", 0x06), ("7", 0x07),
    ("8", 0x10), ("9", 0x11), ("0", 0x12), ("-", 0x13), ("=", 0x14), ("delete", 0x15), ("tab", 0x16), ("q", 0x17),
    ("w", 0x20), ("e", 0x21), ("r", 0x22), ("t", 0x23), ("y", 0x24), ("u", 0x25), ("i", 0x26), ("o", 0x27),
    ("p", 0x30), ("[", 0x31), ("]", 0x32), ("\\", 0x33), ("a", 0x34), ("s", 0x35), ("d", 0x36), ("f", 0x37),
    ("g", 0x40), ("h", 0x41), ("j", 0x42), ("k", 0x43), ("l", 0x44), (";", 0x45), ("'", 0x46), ("return", 0x47),
    ("z", 0x50), ("x", 0x51), ("c", 0x52), ("v", 0x53), ("b", 0x54), ("n", 0x55), ("m", 0x56), (",", 0x57),
    (".", 0x60), ("/", 0x61), ("`", 0x62), ("space", 0x63), ("left", 0x64), ("right", 0x65), ("down", 0x66), ("up", 0x67),
    ("shift", 0x70), ("control", 0x71), ("caps lock", 0x72), ("open apple", 0x73), ("closed apple", 0x74), ("reset", 0x75),
    ("button 0", 0x80), ("button 1", 0x81), ("button 2", 0x82), ("mouse button", 0x83),
    ("joy left", 0x90), ("joy right", 0x91), ("joy up", 0x92), ("joy down", 0x93), ("joy fire", 0x94), ("joy fire 2", 0x95),
];
pub const SHIFT: u8 = 0x70;
pub const CONTROL: u8 = 0x71;
pub const CAPS: u8 = 0x72;

/// What the host sets, a bit for each key down in the first ten bytes. Caps lock's held for as long as it's on.
/// Bytes 12 to 15 are the paddles, 0 to 255 (a joystick's two of them, and rests at 127), and 16 to 19 are where the
/// mouse is, across and then down, low bytes first: it's how far that moves that counts, and it can go round.
pub type Keys = [u8; 20];
pub const NO_KEYS: Keys = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 127, 127, 127, 127, 0, 0, 0, 0];

pub fn held(k: &Keys, key: u8) -> bool {
    k[key as usize >> 4] >> (key & 7) & 1 != 0
}

/// What each key types, by itself and with SHIFT.
const TYPES: &[u8; 112] = b"\x1b\x1b1!2@3#4$5%6^7&8*9(0)-_=+\x7f\x7f\t\tqQwWeErRtTyYuUiIoOpP[{]}\\|aAsSdDfFgGhHjJkKlL;:'\"\r\rzZxXcCvVbBnNmM,<.>/?`~  \x08\x08\x15\x15\x0a\x0a\x0b\x0b";
/// The II+'s has some of them elsewhere, and no small letters.
const OLD: &[u8; 112] = b"\x1b\x1b1!2\"3#4$5%6&7'8(9)00-=:*\0\0\0\0QQWWEERRTTYYUUIIOOP@\0\0\0\0\0\0AASSDDFFGGHHJJKKLL;+\0\0\r\rZZXXCCVVBBN^M],<.>/?\0\0  \x08\x08\x15\x15\0\0\0\0";

/// The code a key puts at $C000 (without its top bit), or none.
pub fn code(key: u8, shift: bool, control: bool, caps: bool, old: bool) -> Option<u8> {
    let i = (key as usize >> 4) * 8 + (key as usize & 7);
    let c = *(if old { OLD } else { TYPES }).get(i * 2 + shift as usize)?;
    let c = if caps { c.to_ascii_uppercase() } else { c };
    let c = if control && c >= 0x40 && c != 0x7F { c & 0x1F } else { c };
    // (Control's nought, too.)
    (c != 0 || control).then_some(c)
}

/// A key by its name, forgivingly.
pub fn named(n: &str) -> Option<u8> {
    let l = n.trim().to_lowercase();
    let l = match l.as_str() {
        "" if n == " " => "space",
        "" if n.contains('\n') => "return",
        "spacebar" => "space",
        "enter" => "return",
        "escape" => "esc",
        "ctrl" => "control",
        "del" | "backspace" => "delete",
        "caps" | "capslock" => "caps lock",
        "left shift" | "right shift" | "lshift" | "rshift" => "shift",
        "apple" | "open-apple" | "command" => "open apple",
        "option" | "solid apple" | "closed-apple" => "closed apple",
        "left arrow" | "arrow left" | "cursor left" | "←" => "left",
        "right arrow" | "arrow right" | "cursor right" | "→" => "right",
        "up arrow" | "arrow up" | "cursor up" | "↑" => "up",
        "down arrow" | "arrow down" | "cursor down" | "↓" => "down",
        "joystick left" => "joy left",
        "joystick right" => "joy right",
        "joystick up" => "joy up",
        "joystick down" => "joy down",
        "fire" | "joystick fire" => "joy fire",
        "mouse" => "mouse button",
        s => s,
    };
    KEYS.iter().find(|k| k.0 == l).map(|k| k.1)
}

/// The key that types a character, and the one to hold with it, if any.
pub fn for_character(c: char, old: bool) -> Option<(u8, Option<u8>)> {
    let c = match ascii(c)? {
        c if old => c.to_ascii_uppercase(),
        c => c,
    };
    let i = (if old { OLD } else { TYPES }).iter().position(|x| *x == c)?;
    let key = (i / 16 * 16 + i / 2 % 8) as u8;
    Some((key, (i & 1 != 0).then_some(SHIFT)))
}

/// An Apple II's character for one of the host's.
pub fn ascii(c: char) -> Option<u8> {
    Some(match c {
        '\n' | '\r' => 13,
        '“' | '”' => b'"',
        '‘' | '’' => b'\'',
        '–' | '—' => b'-',
        '\u{a0}' => b' ',
        '←' => 8,
        '→' => 21,
        '↓' => 10,
        '↑' => 11,
        c if c.is_ascii() => c as u8,
        _ => return None,
    })
}

/// MouseText, as near as Unicode has it.
pub const MOUSETEXT: &str = "🍎🍏⌃⧗✓✔↵▤←…↓↑▔↲█⇤⇥⤓⤒─⌞→▒░🗀🗁▕◆═╬⊡▏";

/// A character on the screen by its code, and how it's shown: normal, inverse or flashing.
pub fn shown(code: u8, alternate: bool, mousetext: bool, old: bool) -> char {
    match code {
        0x40..=0x5F if alternate && mousetext => MOUSETEXT.chars().nth(code as usize - 0x40).unwrap_or('?'),
        0x60..=0x7F if alternate => code as char,
        0xE0..=0xFE if !old => (code & 0x7F) as char,
        0xFF if !old => '▒',
        // (Sixty-four of them, over and over.)
        _ => match code & 0x3F {
            c if c < 32 => (c + 64) as char,
            c => c as char,
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn characters() {
        assert_eq!(MOUSETEXT.chars().count(), 32);
        assert_eq!(for_character('"', false), Some((0x46, Some(SHIFT))));
        assert_eq!(for_character('"', true), Some((0x02, Some(SHIFT))));
        assert_eq!(for_character('a', true).and_then(|k| code(k.0, false, false, false, true)), Some(b'A'));
        for c in (32..127).chain([8, 9, 11, 13, 21, 27]) {
            let k = for_character(c as char, false).unwrap_or_else(|| panic!("{c}"));
            assert_eq!(code(k.0, k.1.is_some(), false, false, false), Some(c));
        }
        // (A Mac's 10 ends a line, so the down arrow has to be asked for.)
        assert_eq!(for_character('↓', false).and_then(|k| code(k.0, false, false, false, false)), Some(10));
        assert_eq!((code(0x52, false, true, false, false), code(0x34, false, false, true, false)), (Some(3), Some(b'A')));
        assert_eq!((shown(0xC1, false, false, false), shown(0x01, false, false, false), shown(0xE1, false, false, false), shown(0xE1, false, false, true)), ('A', 'A', 'a', '!'));
        assert_eq!((named("Ctrl"), named(" "), named("Open-Apple")), (Some(CONTROL), Some(0x63), Some(0x73)));
    }
}
