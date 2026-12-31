# MacApple2 on Linux

MacApple2 builds on Linux from the same package as on the Mac: the same core,
the same app logic, and a GNOME user interface (GTK 4 and libadwaita) in
place of SwiftUI and AppKit. It's developed on Ubuntu 26.04 (GTK 4.22,
libadwaita 1.9, SDL 3.4, GStreamer 1.28, Swift 6.4).

```sh
scripts/linux-deps.sh                        # the packages to build against (Ubuntu and Debian)
PROFILE=quick scripts/build-core.sh          # the core
swift build && .build/debug/MacApple2
scripts/install-linux.sh                     # builds it optimised and installs it in ~/.local (--uninstall)
```

The installed app lives in `PREFIX/lib/macapple2`, with `macapple2-mcp`,
`macapple2-cli`, the ROMs, its programs and its licences, linked from `PREFIX/bin`. Its
desktop entry, icon, file types and AppStream details are in
`PREFIX/share`. Swift's own libraries are linked in, so it runs without
Swift; GTK, libadwaita, SDL and GStreamer are the system's. Its files are in
`~/.local/share/MacApple2`, where the Mac has `~/Library/Application
Support/MacApple2`; states and saves are the same on both.

## Releases

When a release is published on GitHub, `.github/workflows/release-linux.yml`
runs `scripts/package-linux.sh VERSION` on Ubuntu 26.04, for Intel and Arm,
and attaches what it makes beside the Mac's disk image:

| File | For |
|---|---|
| `macapple2_VERSION_amd64.deb`, `_arm64.deb` | Ubuntu and Debian: apt installs what it depends on |
| `MacApple2-VERSION-linux-x86_64.tar.xz`, `-aarch64` | Other distributions: unpacked, `./install.sh` |

Run by hand (Actions ▸ Linux release ▸ Run workflow, with the tag), it makes
them again and replaces those attached. The script also runs here, into
`.build/releases/VERSION/linux`.

## How the code divides

| | |
|---|---|
| `core/`, `ffi/`, `cli/`, `Tools/` | Both |
| `Apps/A2Kit` | Both; `Linux/` has a `CGImage` of its own, a PNG encoder, LZ4 in Apple's container and the printed page in Cairo |
| `Apps/MacApple2/Services`, `Library`, and `DebuggerModel`, `Hardware` and `MemoryPicture` in `Debugger` | The app's logic: both |
| `Apps/MacApple2/UI`, `Audio`, `Rendering`, the rest of `Debugger` | The Mac's interface |
| `Apps/MacApple2/Linux` | The Linux interface |
| `Apps/System` | GTK, SDL, GStreamer, Cairo and zlib, through pkg-config |

`Package.swift` picks between them by the platform it's built on. The shared
code asks for what only the platform can do through `Platform`: files to
open and save, the clipboard, pictures, the Trash. Where a type's named by
the shared code but each has its own, it goes by the same name on both:
`Renderer`, `AudioOutput`, `VideoRecorder`, `InputCenter`, `Updates`.

In `Apps/MacApple2/Linux`:

- `App.swift`: the application, its windows, and every command and shortcut (`Commands`), which the menus are made from.
- `GTK/`: a thin Swift layer over GTK and libadwaita. GTK owns the widgets, and a wrapper just points at one. `track { … }` runs a closure again whenever the `@Observable` state it reads changes, for as long as the widget lives.
- `Services/`: the picture (the Mac's Metal shader, in GLSL), sound and controllers (SDL), recordings (GStreamer), printing, keys, and stand-ins for the few parts of Foundation that Linux hasn't got.
- `UI/`, `Debugger/`: the windows.

## What's different from the Mac

- **Shortcuts** use Alt where the Mac uses ⌘, as Ctrl is the Apple II's CONTROL: Alt+O, Alt+P, and Alt+Shift+H for Hardware. ⌥⌘ is Alt+Ctrl (menu ▸ Keyboard Shortcuts). Mute is Alt+M, as Alt+Ctrl+M releases the mouse. They're left Alt's.
- **Keys.** Open Apple is right Ctrl or F1, and Closed Apple is right Alt, where that isn't AltGr, or F2 (they're the ⌥ keys on the Mac). CONTROL is left Ctrl, and RESET is F12 or Page Up. The Debugger's window has F5 to F9 for its steps. F11 is full screen, as Esc is the Apple II's.
- **The mouse.** GTK can't hold the pointer still on Wayland, so when the Apple II has the mouse, the pointer's hidden and followed while it's over the picture; at an edge, bring it back and carry on. Alt+Ctrl+M releases it, or going to another window.
- **ROMs** are chosen as files or as a folder, with a button for each, as GTK has a dialog for each. Dropping takes either.
- **The toolbar** can't be rearranged. What isn't in it is in the menu.
- **Printing** is with GTK's print dialog, and the paper's drawn with Cairo.
- **Files and folders** are asked for separately by the library too. Copying several files off a disc asks where for one after another.
- **Updates.** There's no Sparkle, and nothing installs itself. Once a day the app asks GitHub for the latest release, and shows a notification if it's newer, which opens its page; Settings ▸ General turns that off. Check for Updates asks there and then.

## Testing it where no one sees

`scripts/linux-headless.sh` runs a private GNOME Shell with no screen:

```sh
scripts/linux-headless.sh macapple2-test &
eval "$(scripts/linux-headless.sh --env macapple2-test)"
SDL_AUDIODRIVER=dummy MACAPPLE2_SELFTEST=/tmp/out .build/debug/MacApple2
```

The app goes through its own windows, with settings and files apart from
yours, and leaves a picture of each and `results.txt` in the folder.
