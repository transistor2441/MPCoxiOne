#!/bin/sh
# Usage: tests/run.sh /path/to/OXI-ONE-MK1-SDK   (needs gcc and liblua5.4-dev)
set -e
cd "$(dirname "$0")/.."
gcc -std=gnu11 -g -O1 -Wall -Wextra -fsanitize=address,undefined -fno-sanitize-recover=undefined \
    -Ifirmware -I"$1/bsp/include" $(pkg-config --cflags lua5.4) tests/sim.c firmware/app.c firmware/gfx.c \
    -o /tmp/oxi_sim $(pkg-config --libs lua5.4)
ASAN_OPTIONS=detect_leaks=0 /tmp/oxi_sim tests/run.lua
