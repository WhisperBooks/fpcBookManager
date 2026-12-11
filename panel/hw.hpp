// hw.hpp - the displays: Pimoroni's Display HAT Mini (ST7789 by spidev,
// buttons and LED by the kernel's GPIO character device) and HyperPixel 4
// (KMS/DRM dumb buffer, the Goodix touch panel by evdev), each looked for
// before it is used; and a simulation that writes PNG files.
#pragma once

#include <map>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#include "gfx.hpp"

// The screens' own size.
constexpr int WIDTH = 320, HEIGHT = 240;
// How long Y is held to go back to the start, s.
constexpr double LONG_PRESS = 0.8;

// The buttons' words by role ("UP", "DOWN", "OK", "BACK"; "" = does nothing).
using Hints = std::map<std::string, std::string>;

// Neither display is here (or the one here cannot be used): the reasons,
// one a line.
class NoDisplay : public std::runtime_error {
public:
    // The reasons.
    explicit NoDisplay(const std::string& why) : std::runtime_error(why) {}
};

// The display is here but another program has it (fpcReader on the
// HyperPixel).
class DisplayBusy : public std::runtime_error {
public:
    // Why.
    explicit DisplayBusy(const std::string& why) : std::runtime_error(why) {}
};

// A display with its buttons.
class Display {
public:
    virtual ~Display() = default;
    // What it is called.
    virtual std::string name() const = 0;
    // The screens' pixels per their coordinate (1 the HAT, 2 the HyperPixel).
    virtual int scale() const { return 1; }
    // Whether the buttons' words are drawn in the picture's corners.
    virtual bool hintsInFrame() const { return true; }
    // Whether the buttons are where they are drawn (--flip does not apply).
    virtual bool fixedButtons() const { return false; }
    // The letters of the buttons held now.
    virtual std::set<char> pressed() = 0;
    // The touches between the buttons since the last look, in the screens'
    // coordinates.
    virtual std::vector<std::pair<double, double>> taps() { return {}; }
    // The picture on the screen, with what the buttons do and which are held.
    virtual void show(const Image& frame, const Hints& hints, const std::set<std::string>& held) = 0;
    // The backlight on or off.
    virtual void backlight(bool on) = 0;
    // The LED (none: nothing).
    virtual void led(bool, bool, bool) {}
};

// How the display is looked for and set.
struct DisplayOptions {
    // "auto" (looked for), "hat" or "hyperpixel" (taken without the look).
    std::string display = "auto";
    // The HAT turned round.
    bool flip = false;
    // The HyperPixel's picture turned (90 or 270), and its touches
    // ("same" or 0, 90, 180, 270).
    int rotate = 90;
    std::string touchrotate = "same";
};

// The display on this Pi: a HyperPixel 4 (its overlay in the device tree
// and its touch panel answering), else a Display HAT Mini (its display
// answering) - never the HAT's pins while the HyperPixel's overlay has
// them. Throws NoDisplay with every reason, or DisplayBusy.
std::unique_ptr<Display> findDisplay(const DisplayOptions& opts);

// A simulation: frames to png; script (empty: the keyboard) of keys and
// wait:S, shot:NAME, tap:X:Y steps; shots to frames; kind "hat" or
// "hyperpixel".
std::unique_ptr<Display> makeSimulation(const std::string& png, const std::vector<std::string>& script,
                                        bool scripted, const std::string& frames, const std::string& kind);

// The letters the roles have where the buttons are drawn (the HyperPixel).
char screenLetter(const std::string& role);
// Seconds since some start.
double monotonic();
// A script's end, as the simulation says it (a KeyboardInterrupt).
class SimulationEnd : public std::exception {};
