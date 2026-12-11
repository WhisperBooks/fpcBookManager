# bookpanel, the C++ build: one program, FreeType its only library.
#   make            builds ./bookpanel
#   make clean
# Needs g++ (C++17), make, pkg-config and libfreetype-dev; the kernel's
# own headers (linux-libc-dev) give GPIO, SPI, DRM and evdev.

CXX ?= g++
CXXFLAGS ?= -O2
CXXFLAGS += -std=c++17 -Wall -Wextra $(shell pkg-config --cflags freetype2)
LDLIBS += $(shell pkg-config --libs freetype2) -pthread

OBJS = panel.o link.o json.o sha256.o gfx.o hw.o

bookpanel: $(OBJS)
	$(CXX) $(CXXFLAGS) -o $@ $(OBJS) $(LDLIBS)

%.o: %.cpp *.hpp
	$(CXX) $(CXXFLAGS) -c -o $@ $<

clean:
	rm -f bookpanel $(OBJS)

.PHONY: clean
