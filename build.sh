#!/bin/sh
# Builds dist/{lightcycles,pong,eyes,diver}.nes inside a throwaway container with Debian trixie's cc65
# (2.19), which is what the carts Couch Plays serves were built with. Extra arguments go to make
# (./build.sh clean). Without Docker: install cc65 and run make.
#   NES_CARTS_IMAGE=<tag>   the builder image's tag (default nes-carts-cc65)
set -eu
cd "$(dirname "$0")"
img=${NES_CARTS_IMAGE:-nes-carts-cc65}
docker build -q -t "$img" . >/dev/null
docker run --rm ${NES_CARTS_NAME:+--name "$NES_CARTS_NAME"} --user "$(id -u):$(id -g)" \
  -v "$PWD:/roms" -w /roms "$img" make "$@"
