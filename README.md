# MacApple2

An Apple II for your Mac, or for Linux: a native app in Swift for each (SwiftUI and Metal, or GTK 4 and libadwaita), around an emulator in Rust.

![The welcome screen](docs/welcome.jpg)

- **The machine.** An Apple II+, IIe or Enhanced IIe (or, with a ROM of your own, the first Apple II), NTSC or PAL, timed to the cycle: the 6502 with its undocumented instructions, or the 65C02; text in 40 and 80 columns, lo-res, hi-res and their double kinds, on a colour, RGB, white, green or amber monitor.
- **In the slots.** Two Disk II drives, two hard discs, a Mockingboard, a mouse, a printer and a clock. Joysticks and paddles are game controllers, the mouse or keys.
- **Discs and the rest.** WOZ, DSK, DO, PO, NIB, 2MG, HDV, BASIC as text or tokens, binaries, AppleSingle and 6502 source, or a ZIP of one. What's written to a disc goes into its file, and the disc window makes new ones and copies files in and out of them, for DOS 3.3 and ProDOS.
- **The Game Library.** Your own games, six programs written for MacApple2 (a game, a harp that plays Bach, and four things to watch), and a list of 25 classics to look out. No commercial games are included.
- **Rewind**, save states, screenshots and movies.
- **The debugger.** Goes forwards and backwards, through 6502, your source or BASIC. Breakpoints on code, memory, interrupts, crashes, lines of the picture and lines of BASIC, with conditions and log messages; a profiler and a trace; the hardware's insides, with voices you can silence; a graphics finder.
- **BASIC.** Edit the program in the Apple II in a window of its own, and watch its variables.
- **Agents and editors.** An MCP server and a debug adapter, for the Apple II in the window or a hidden one.

![Starlings, one of the included programs](docs/console.jpg)

![The debugger](docs/debugger.png)

MacApple2 has no connection with Apple.

## ROMs

Apple's ROMs aren't free, so they aren't here, and nor are DOS 3.3 and ProDOS. MacApple2 comes with ROMs of its own instead:

- **BASIC** starts from Microsoft's own 6502 BASIC, which they published in 2025. What Applesoft has and that hasn't (graphics, `ONERR`, the screen and more) was written for MacApple2 from Apple's manuals.
- **The Monitor**, the 80 columns and the letters were written and drawn for MacApple2. The published entry points are where they should be. The code was written from published descriptions of what they do, and hasn't been compared with Apple's.

BASIC has Applesoft's statements, functions, tokens and error numbers. Shapes and lines may be a dot different here and there, a II+ has no tape commands, and there's no self-test. A program that has code of its own from inside Apple's ROMs, or jumps into the middle of a routine, needs Apple's. If you have your own Apple II's, drop them on *Machine ▸ ROMs*, in files with any names, and MacApple2 knows them by what's in them. The first Apple II always needs yours, as there's no free Integer BASIC here.

The Disk II, hard disc and mouse cards have ROMs of their own too, so discs start by themselves and programs find the mouse. They're written from the published descriptions of the hardware and of how programs call it. They only do what's published: a disc that jumps into the middle of Apple's Disk II code needs yours, which goes in the same way as the others. There's no DOS or ProDOS here, so a new disc has nothing on it to start until you copy a system to it.

## Building

It needs macOS 26, Xcode 26 or later and Rust.

```sh
scripts/build-app.sh          # build/MacApple2.app
DEV=1 scripts/build-app.sh    # quicker to build, a little slower to run
scripts/build-wasm.sh         # the core for browsers, build/wasm/a2.wasm
```

If the build says `actool isn't working`, run `xcodebuild -runFirstLaunch` once. Until then the app has a plain icon, not a layered one.

**The Mac's app hasn't been built yet.** This version was written on Linux, where the core, the tools and the Linux app are built and tested. The Mac's windows are written, but no Mac has compiled or run them.

### On Linux

MacApple2 is a GNOME app on Linux, with the same core, library, debugger and agent tools. Releases have a `.deb` for Ubuntu and Debian (26.04's libraries or later) and a `.tar.xz` with an installer for others, for Intel and Arm. To build it you need Swift 6.2, Rust, GTK 4 and libadwaita:

```sh
scripts/linux-deps.sh           # what it builds against
scripts/install-linux.sh        # builds it, and installs it in ~/.local
```

Shortcuts use Alt where this page has ⌘, as Ctrl is the Apple II's. [docs/linux.md](docs/linux.md) has the rest.

## Keys

Type as you always do; or, in Settings, have each key where it was on an Apple II. The left ⌥ is Open Apple and the right is Closed Apple, or F1 and F2. RESET is F12 or Page Up, with Control on most models; ⌘R does both. Backspace is ←, as that's how an Apple II rubs out, and its DELETE key is Forward Delete. ⌘J makes the cursor keys, Space and Tab a joystick; game controllers need nothing done. ⌘V types what's on the clipboard, and ⌘C copies the words on the screen.

On Linux, Open Apple is right Ctrl, Closed Apple is right Alt (where that isn't AltGr), and left Alt does what ⌘ does here.

## Agents, and VS Code

```sh
claude mcp add macapple2 -- /Applications/MacApple2.app/Contents/MacOS/macapple2-mcp --attach
```

*MCP ▸ Connect an AI Agent…* has this with the right path. Without `--attach`, the server has a hidden Apple II of its own. The VS Code extension is in [Tools/vscode](Tools/vscode).

## What's where

| | |
|---|---|
| `core` | The emulator, debugger, assembler and file formats. No clocks, threads or windows: the same input always gives the same result |
| `ffi`, `Apps/A2Kit` | The core for C, and that for Swift |
| `cli` | `macapple2-cli`, for scripts: runs things, takes pictures, lists BASIC, looks in discs |
| `Apps/MacApple2` | The app; its Linux interface is in `Linux/` |
| `Apps/System` | The libraries it uses on Linux |
| `Tools/A2Agent`, `Tools/macapple2-mcp` | The MCP server and debug adapter |
| `resources/programs` | The included programs |
| `resources/roms` | The free ROMs, with their source |

## Testing

```sh
cargo test --release --workspace
swift test
Tests/scripts/agents.py mcp .build/debug/macapple2-mcp resources/programs/Starlings.asm    # and dap
MACAPPLE2_SELFTEST=/tmp/test build/MacApple2.app/Contents/MacOS/MacApple2    # results.txt, and a picture of each window
Tests/scripts/wasm.mjs ../website    # the browser's build, with the website's own loader
```

The core's tests include two public suites:

- [SingleStepTests' 65x02 tests](https://github.com/SingleStepTests/65x02), for the 6502 and the 65C02. Twelve cases for each instruction are included, and pass; `MACAPPLE2_SINGLESTEP` says where the rest are.
- [Klaus Dormann's functional and 65C02 tests](https://github.com/Klaus2m5/6502_65C02_functional_tests), which are included, pass.

## What it doesn't do yet

- **No commercial software has been tried on it.** There was none to test with, so there's no saying yet what works.
- **The free ROMs for the cards are new.** They start discs of every format here, and answer when they're called as documented, but they haven't been tried with DOS 3.3, ProDOS or a program that uses the mouse. Nor has a real Disk II ROM.
- There's no IIc or IIGS, and no serial card or cassette deck.
- 13-sector discs in plain files can't be read.
- States can't be swapped with other emulators.

## Licensing

This project is publicly distributed under the GNU General Public License, version 3 or later.

James Randall, as copyright holder, retains the right to distribute and license his original code under alternative terms, including incorporation into proprietary commercial products published under the Playable Things brand.

Third-party components remain subject to their respective licences. This statement does not alter the rights granted to recipients under the GNU General Public License.

GPL 3. BASIC is © Microsoft, under the MIT licence, with MacApple2's changes: see [Licences](Licences). “Apple” is Apple's trademark, used here only to say what this emulates.
