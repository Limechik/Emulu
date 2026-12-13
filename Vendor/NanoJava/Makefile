HOST_CC ?= cc
HOST_CFLAGS ?= -O2 -g
CORE := $(wildcard src/vm/*.c src/util/*.c src/midp/*.c src/audio/*.c)
HOST := $(CORE) $(wildcard platform/host/*.c) ../../App/EMSocket.c
HEADERS := $(wildcard src/*/*.h platform/host/*.h) ../../App/EMSocket.h

.PHONY: host test

host: build/host/nanojava

build/host/nanojava: $(HOST) $(HEADERS)
	@mkdir -p $(@D)
	$(HOST_CC) $(HOST_CFLAGS) -std=c99 -D_POSIX_C_SOURCE=200809L -D_DEFAULT_SOURCE -fwrapv -pthread -Isrc -I../../App $(HOST) -lm -o $@

test: host
	@mkdir -p build
	cp ../../Resources/classlib.jar build/classlib.jar
	sh tests/run.sh
