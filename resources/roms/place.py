#!/usr/bin/env python3
"""Finds room for the parts of the ROMs that can go anywhere, between the ones that can't. build.sh runs it.

Most of what's in them has to be where programs call it, and what's left over is in odd bits between. What can go
anywhere starts with ".org at_something", and where they went is in apple2-places.asm and apple2e-places.asm.

    place.py LISTING        LISTING is what runs core/examples/listing.rs
"""
import math, random, re, subprocess, sys
from pathlib import Path

here = Path(__file__).parent
listing = sys.argv[1:]
# What of a II+'s Monitor can go in what BASIC's left over, as there isn't room above for all of its disassembler.
LOW = {"at_decode", "at_instdsp", "at_forms", "at_masks", "at_rules"}
APART = 0x400, 0x118
WHERE = {"basic.asm": (0xD000, 0xF800), "monitor.asm": (0xF800, 0x10000), "eighty.asm": (0xC100, 0xD000)}


def assemble(name):
    """(address, how many bytes, line, file) for each instruction."""
    r = subprocess.run([*listing, str(here / name)], capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"{name}: {r.stderr}")
    rows = [l.split() for l in r.stdout.splitlines()]
    return [(int(a, 16), int(n), int(line), file) for a, n, line, file in rows]


def gaps(used, low, high):
    found, x = [], low
    while x < high:
        y = x
        while y < high and y not in used:
            y += 1
        if y > x:
            found.append([x, y - x])
        x = y + 1
    return found


def fit(sizes, free, may=lambda name, address: True):
    """Where each goes. They start anywhere, and are moved and swapped, as metal is cooled: less and less often for the
    worse, until nothing's over the end of its gap."""
    luck = random.Random(1)
    room = [g for g in free if g[1] >= min(sizes.values(), default=1)]
    names = sorted(sizes)
    can = {n: [i for i, g in enumerate(room) if g[1] >= sizes[n] and may(n, g[0])] for n in names}
    for n in names:
        if not can[n]:
            sys.exit(f"There's no gap as big as {n} ({sizes[n]} bytes)")
    for turn in range(40):
        put = {n: luck.choice(can[n]) for n in names}
        used = [0] * len(room)
        for n in names:
            used[put[n]] += sizes[n]
        over = lambda i: max(0, used[i] - room[i][1])
        cost, steps = sum(map(over, range(len(room)))), 600000
        for step in range(steps):
            if not cost:
                break
            heat = 6 * (1 - step / steps) + 0.05
            a = luck.choice(names)
            i, j = put[a], luck.choice(can[a])
            if i == j:
                continue
            # By itself, or for one of those that are there.
            there = [n for n in names if put[n] == j and i in can[n]] if luck.random() < 0.5 else []
            b = luck.choice(there) if there else None
            by = sizes[a] - (sizes[b] if b else 0)
            was = over(i) + over(j)
            used[i] -= by
            used[j] += by
            more = over(i) + over(j) - was
            if more <= 0 or luck.random() < math.exp(-more / heat):
                put[a] = j
                if b:
                    put[b] = i
                cost += more
            else:
                used[i] += by
                used[j] -= by
        if not cost:
            at = [g[0] for g in room]
            where = {}
            for n in names:
                where[n] = at[put[n]]
                at[put[n]] += sizes[n]
            return where
    sys.exit(f"There's no room for it all: {sum(sizes.values())} bytes, in {sum(g[1] for g in room)}")


def places(top):
    """Finds them for one ROM. First they're all put a long way apart, to see how long each is."""
    names = {}
    for f in [f for f in re.findall(r'include "([^"]+)"', (here / f"{top}.asm").read_text()) if f in WHERE] + ["opcodes.asm"]:
        for name in re.findall(r"^\s+\.org (at_\w+)", (here / f).read_text(), re.M):
            names[name] = f if f in WHERE else "eighty.asm" if top == "apple2e" else "monitor.asm"
    write(top, {n: APART[0] + i * APART[1] for i, n in enumerate(names)})
    used, sizes = set(), dict.fromkeys(names, 0)
    for a, n, line, file in assemble(f"{top}.asm"):
        if a < 0xC000:
            sizes[list(names)[(a - APART[0]) // APART[1]]] += n
            continue
        again = used & set(range(a, a + n))
        if again:
            sys.exit(f"{file}: line {line} runs into something at ${min(again):04X}")
        used |= set(range(a, a + n))

    def may(name, address):
        low, high = WHERE[names[name]]
        return low <= address < high or top == "apple2" and name in LOW and 0xD000 <= address < high

    write(top, dict.fromkeys(names, 0) | fit({n: s for n, s in sizes.items() if s}, sum((gaps(used, *w) for w in WHERE.values()), []), may))


def write(top, places):
    (here / f"{top}-places.asm").write_text("; Where place.py put what can go anywhere.\n" + "".join(f"{n} = ${a:04X}\n" for n, a in places.items()))


places("apple2")
places("apple2e")
