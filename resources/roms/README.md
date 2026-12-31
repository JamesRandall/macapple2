# The ROMs

What the core's built with: `core/src/roms.rs` takes each of these with `include_bytes!`, so changing one and building again is all it takes. They're written for MacApple2 (BASIC's from Microsoft's published source): Apple's ROMs aren't here. (Somebody's own ROMs are given with `--rom FILE`, or `set_machine`'s `roms`, and stand in for these.)

| File | Bytes | What it is |
| --- | --- | --- |
| `apple2.rom` | 16384 | $C000-$FFFF of a II+. Only $D000-$FFFF is ever seen: $C000-$CFFF is there to make the sums easy, and is zeros. |
| `apple2e.rom` | 16384 | $C000-$FFFF of a IIe, plain and Enhanced. $C100-$CFFF is the internal ROM (INTCXROM, and $C300-$C3FF and $C800-$CFFF for the 80 columns); $C000-$C0FF is never seen, and is zeros. |
| `disk2.rom` | 256 | The Disk II card's, seen at $C600-$C6FF. |
| `harddisc.rom` | 256 | The hard disc card's, seen at $C700-$C7FF. |
| `mouse.rom` | 256 | The mouse card's, seen at $C200-$C2FF. |
| `characters.rom` | 1024 | The letters. |

A file that's the wrong size stops the build.

**`apple2e.rom` is used by both IIes**, so its code has to be 6502's (the plain IIe has one; the Enhanced a 65C02). $FBB3 is $06, and $FBC0 is $E0 in the file, for the Enhanced: the core makes it $EA in the plain one, and changes nothing else.

## characters.rom

128 characters of 8 bytes, a byte a line from the top, in the order of ASCII. In a byte, bit 0 is the leftmost dot and bit 6 the rightmost (as in hi-res); 1 is lit; bit 7 is 0. Lines are 7 dots, with no gap put between characters, so a letter leaves its own.

- $00-$1F: MouseText, in the order it's in on the Enhanced IIe's screen as $40-$5F.
- $20-$3F: space to `?`
- $40-$5F: `@`, capitals, `[ \ ] ^ _`
- $60-$7F: `` ` ``, small letters, `{ | } ~`, and $7F, the chequered block.

The core makes the screen's sets from those. The primary: $00-$3F inverse, $40-$7F flashing, $80-$FF normal. The alternate: $00-$3F inverse, $40-$5F MouseText (inverse capitals on a plain IIe), $60-$7F inverse small letters, $80-$FF normal. A II+ has only the 64 from space to `_`.

## The slots

| Slot | Card | Registers |
| --- | --- | --- |
| 1 | Printer | $C090. Its ROM's in the core. |
| 2 | Mouse | $C0A0 |
| 3 | 80 columns and 64K, in a IIe | |
| 4 | Mockingboard | $C400-$C4FF: no ROM |
| 5 | Clock, as a ThunderClock is to ProDOS | $C0D0. Its ROM's in the core. |
| 6 | Disk II | $C0E0 |
| 7 | Hard disc | $C0F0 |

A card's $C800 space isn't used by any of ours. An empty slot, or a card that isn't plugged in, reads as the floating bus.

### Disk II

It's the real thing: phases at $C0E0-$C0E7, motor off and on at $C0E8 and $C0E9, drives 1 and 2 at $C0EA and $C0EB, Q6 at $C0EC and $C0ED, Q7 at $C0EE and $C0EF. The disc turns, and 32 cycles go by for each byte. With no disc in there’s only noise.

### The hard disc's registers

Ours, not anybody else's. $C0F0 on, or `$C080,X` with X = $70.

| | | |
| --- | --- | --- |
| +0 | read | Does the command, and gives the answer: 0, or ProDOS's error code ($27 I/O error, $28 nothing connected, $2B protected). |
| +1 | read | The last answer again. |
| +2 | write | The command: 0 status, 1 read, 2 write, 3 format. (ProDOS's $42.) |
| +3 | write | The unit: bit 7 is the drive. (ProDOS's $43.) |
| +4, +5 | write | The buffer's address. ($44, $45.) |
| +6, +7 | write | The block. ($46, $47.) |
| +8 | read | Does a SmartPort call, and gives the answer. Before it, put the call's command in +2, and in +4 and +5 the address of its parameter list. The card reads the list, does it all, and writes what there is to write. |
| +9, +A | read | After either, low and high: the number of blocks (status), or bytes moved. They're what goes back in X and Y. |
| +B | read | How many drives have a disc in: 0, 1 or 2. So a boot can give up at once. |

The card moves the data itself, by DMA: a block goes to or comes from memory as the processor would see it then, and the processor waits 512 cycles.

### The mouse's registers

$C0A0 on, or `$C080,X` with X = $20. The card does the work, and the firmware's only its entry points.

| | | |
| --- | --- | --- |
| +0 | write | Does a function, by number: 0 SETMOUSE, 1 SERVEMOUSE, 2 READMOUSE, 3 CLEARMOUSE, 4 POSMOUSE, 5 CLAMPMOUSE, 6 HOMEMOUSE, 7 INITMOUSE. That's the order of the table at $Cn12. |
| +1 | write | A, for the ones that take something in it (SETMOUSE's mode, CLAMPMOUSE's axis). Goes first. |
| +0 | read | Bit 7 is what to put in the carry: SETMOUSE with a bad mode, or SERVEMOUSE when the interrupt wasn't the mouse's. |

It reads and writes the screen holes itself, in main memory whatever's switched in: $478+n and $578+n X, $4F8+n and $5F8+n Y, $778+n the buttons and what's happened, $7F8+n the mode. (CLAMPMOUSE takes its bounds from $478, $578, $4F8 and $5F8, as it's documented to.)

## What the core looks for in BASIC and the Monitor

So that programs start by themselves and can be debugged, it relies on these, which are where Applesoft and the Monitor have them:

- It's ready for typing when PROMPT ($33) is `]` ($DD), the line at BASL ($28) starts with one, and CURLIN's high byte ($76) is $FF.
- CURLIN ($75) is the line that's running, and its high byte's $FF when nothing is.
- Each statement goes through NEWSTT, $D7D2, with TXTPTR ($B8) at the `:` or the nought before it. That's how it steps by line and stops at them.
- TXTTAB $67, VARTAB $69, ARYTAB $6B, STREND $6D, and variables laid out as Applesoft's.
- A line's put in with GETLN from the keyboard at $C000.

## Trying one

    cargo run --profile quick -p macapple2-cli -- run --seconds 3 --text
    macapple2-cli run thing.asm --rom my.rom --type 'PRINT 2+2\n' --text --screenshot out.png
    macapple2-cli assemble rom.asm rom.bin --raw        (no address in front; from the lowest address to the highest)

    macapple2-cli run thing.asm --bare --text           (straight into memory and run, with no ROM needed)

`--rom` goes by size and by looking: 16K or 12K is the machine's (the model that's chosen), 256 bytes a card's (by its signature bytes), 1K, 2K, 4K or 8K the characters.

Someone without a disc in who opens a program (BASIC, source or binary) gets to BASIC as people did: it's turned on, and Control-Reset is pressed if there isn't a `]` within a second. BASIC text's put in at $801 as Applesoft's tokens, with TXTTAB $67, VARTAB $69, ARYTAB $6B, STREND $6D and PRGEND $AF set, and `RUN` typed; machine code's put where it goes and started with `CALL`.

## Where they come from, and making them

`resources/roms/build.sh` makes the ROMs from their source and tests them. `core/tests/roms.rs` fails if one isn't what its source makes.

| | |
| --- | --- |
| `apple2.asm`, `apple2e.asm` | What goes in each, and little else |
| `basic.asm` | BASIC, $D000-$F7FF: [Microsoft's own 6502 BASIC](https://github.com/microsoft/BASIC-M6502), under the MIT licence, with our own code for what Applesoft has and it hasn't. The licence is in `Licences/Microsoft BASIC.txt` |
| `monitor.asm` | The Monitor: ours |
| `opcodes.asm`, `names.asm` | What the disassembler and the assembler know of the opcodes, reading hex, and the paddles: ours. On a II+ they're in the Monitor, and partly in the gaps in BASIC; on a IIe in its other ROM |
| `eighty.asm` | The IIe's other ROM: 80 columns, its keyboard, and the assembler. Ours |
| `disk2.asm`, `harddisc.asm`, `mouse.asm` | The cards'. Ours |
| `characters.txt` | The letters, as pictures. Ours |
| `place.py` | Fits what can go anywhere into the gaps between what can't, and writes `apple2-places.asm` and `apple2e-places.asm` |

The Monitor, the IIe's other ROM and what's added to BASIC are written from published descriptions of the interface: what each routine's given and gives back, and where it is. Programs call them at those addresses, so those are where they have to be. A first version of the Monitor, the other ROM and some of the hi-res routines came out too close to Apple's, so those were designed and written again. They haven't been compared with Apple's ROMs.

## What works with them

- BASIC, with Applesoft's statements, functions, tokens, messages and error numbers, and the routines that programs call in it.
- The Monitor's commands and its published entry points, on a II+ and both IIes. A IIe has `!`, for assembling a line at a time.
- 80 columns, and moving things between the two memories.

- Starting from a floppy or a hard disc, and reading more sectors with $C65C, as DOS and ProDOS do.
- The hard disc's calls, as ProDOS and a SmartPort's callers make them, and the mouse's eight.

The cards' ROMs are written from published descriptions of the hardware and the interface, and haven't been compared with Apple's, or tried with DOS 3.3, ProDOS or programs that use the mouse. The Disk II's only knows about slot 6, and the mouse's has no PR# and IN# for BASIC. A program that has code of its own from inside Apple's ROMs, or jumps into the middle of a routine, needs Apple's.

What's different from Applesoft:

- Shapes and lines may be a dot different here and there, and so may what's in $EA after a shape.
- A II+ has no tape commands: `W` and `R` aren't there, and BASIC's say `ERR`. A IIe has them, and reads back what it's written, but they've never been tried with a real tape.
- Open Apple with Control-Reset starts from cold, and there's no self-test.
- In 40 columns on a IIe, small letters in INVERSE are shown as capitals.
