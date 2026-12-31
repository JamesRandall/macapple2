#!/bin/bash
# Makes the ROMs from their source: finds room for everything, assembles them, and checks them.
set -e
cd "$(dirname "$0")/../.."
python3 resources/roms/place.py cargo run -q --profile quick -p a2-core --example listing --
MACAPPLE2_WRITE_ROM=1 cargo test -q --profile quick -p a2-core --test roms the_roms_are_their_source
# (Again, since the core has them built in.)
cargo test -q --profile quick -p a2-core --test roms
