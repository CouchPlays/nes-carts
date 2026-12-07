# Build image for the Couch Plays demo carts (ca65/ld65 from cc65).
FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends cc65 make \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /roms
