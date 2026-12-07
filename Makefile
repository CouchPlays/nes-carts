# Builds the demo carts. Run ./build.sh on the host (builds inside docker);
# this Makefile is what runs inside the container.
CARTS := lightcycles pong eyes diver
COMMON := $(wildcard src/common/*.s src/common/*.inc) src/common/nrom.cfg

all: $(CARTS:%=build/%.o) $(CARTS:%=dist/%.nes)

build/%.o: src/%/main.s $(wildcard src/*/*.s) $(COMMON)
	@mkdir -p build
	ca65 -I src/common -I src/$* -g -o $@ $<

dist/%.nes: build/%.o src/common/nrom.cfg
	@mkdir -p dist
	ld65 -C src/common/nrom.cfg -o $@ --dbgfile build/$*.dbg -m build/$*.map -Ln build/$*.lbl $<

clean:
	rm -rf build

.PHONY: all clean
