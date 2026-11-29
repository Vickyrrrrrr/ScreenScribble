CXX ?= c++
PKGS = cairo-xlib x11 xext xrender
XFLAGS ?= $(shell pkg-config --cflags $(PKGS))
XLIBS ?= $(shell pkg-config --libs $(PKGS))
CXXFLAGS ?= -O2 -DNDEBUG
WARN = -std=c++20 -Wall -Wextra -Wpedantic
OUT ?= build

.PHONY: all check clean
all: $(OUT)/screenscribble
$(OUT):
	mkdir -p "$@"
$(OUT)/screenscribble: main.cpp ink.hpp | $(OUT)
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) $(WARN) $(XFLAGS) main.cpp $(LDFLAGS) $(XLIBS) -o "$@"
$(OUT)/check: check.cpp ink.hpp | $(OUT)
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) $(WARN) check.cpp $(LDFLAGS) -o "$@"
check: $(OUT)/check
	$(OUT)/check
clean:
	rm -rf "$(OUT)"
