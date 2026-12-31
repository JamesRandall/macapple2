// The emulator core (Rust) as C: see ffi/src/lib.rs.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/// An Apple II with its debugger and rewind. Use it from one thread at a time.
typedef struct A2Session A2Session;

#define A2_WIDTH 608
#define A2_HEIGHT 216
#define A2_THUMB_WIDTH 96
#define A2_THUMB_HEIGHT 80

/// An Enhanced IIe, with MacApple2's own ROMs, which are inside. (Somebody's own go in with the command "set_machine".)
A2Session *a2_new(void);
void a2_free(A2Session *s);
void a2_string_free(char *s);
void a2_bytes_free(uint8_t *p, size_t length);

/// Runs for at most `cycles`: 0 it did, 1 a frame ended, 2 the debugger stopped it.
int32_t a2_run(A2Session *s, uint64_t cycles);
uint64_t a2_now(const A2Session *s);
/// Cycles a second, and in a frame: they're different for PAL and NTSC.
uint32_t a2_hz(const A2Session *s);
uint32_t a2_frame_cycles(const A2Session *s);
/// The last whole frame: 608 x 216, RGBA, until it next runs. A pixel's half of one of the 280 across, so show it about 521 x 432.
const uint32_t *a2_frame(A2Session *s, uint64_t *number);
/// Takes the sound made since last time: 44.1 kHz, left and right in turn. Says how many numbers.
size_t a2_audio(A2Session *s, int16_t *out, size_t max);
/// How loud each of the seven voices (the speaker, then the Mockingboard's two threes) has been since last time, 0 to 1.
void a2_levels(A2Session *s, float *out);

/// What's held down, in 20 bytes: ten of keys and buttons (a bit set is one down: core/src/keys.rs says which), two spare,
/// paddles 0 to 3 (127 in the middle, which is what a joystick's at rest), then the mouse's X and Y: 16 bit numbers, low byte
/// first, that go up and down with its movement and wrap round.
void a2_keys(A2Session *s, const uint8_t *keys);
/// Bits: 0 drive 1 busy, 1 drive 2, 2 a hard disc, 4 writing, 5 typing, 6 a drive's motor, 7 loading.
uint32_t a2_lights(const A2Session *s);
/// Goes up whenever the disc in drive 0 or 1 is written to, or for 2 and 3 the hard discs.
uint64_t a2_disc_writes(const A2Session *s, uint32_t drive);
/// How many bytes have ever been printed.
uint64_t a2_printed(const A2Session *s);

/// Everything else, as JSON: {"ok": …} or {"error": "…"}. With no session, the few that don't need one.
char *a2_command(A2Session *s, const char *name, const char *arguments);
void a2_peek(const A2Session *s, uint32_t address, uint8_t *out, size_t length);
bool a2_poke(A2Session *s, uint32_t address, const uint8_t *data, size_t length);

uint8_t *a2_save_state(A2Session *s, size_t *length);
/// NULL if it worked, or why not.
char *a2_load_state(A2Session *s, const uint8_t *data, size_t length);

/// A rewind snapshot's picture, and when it was.
uint64_t a2_thumbnail(const A2Session *s, size_t index, uint32_t *out);
char *a2_screen_text(const A2Session *s);
