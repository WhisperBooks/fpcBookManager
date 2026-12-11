// hw.cpp - the displays of hw.hpp, through the kernel's own interfaces:
// the GPIO character device (v2), spidev, KMS/DRM dumb buffers, evdev.
#include "hw.hpp"

#include <dirent.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>
#include <fcntl.h>
#include <linux/gpio.h>
#include <linux/input.h>
#include <linux/spi/spidev.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <termios.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <thread>

double monotonic() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

char screenLetter(const std::string& role) {
    if (role == "UP") return 'A';
    if (role == "DOWN") return 'B';
    if (role == "OK") return 'X';
    return 'Y';
}

namespace {

// Sleeps s seconds.
void pause(double s) { std::this_thread::sleep_for(std::chrono::microseconds(static_cast<long>(s * 1e6))); }

// s lower case.
std::string lower(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

// ------------------------------------------------------------------ GPIO

// The GPIO chip of the 40-pin header: its fd (-1 = none), and why not.
int openHeaderChip(std::string& why) {
    int best = -1, bestRank = 99;
    for (int n = 0; n < 16; n++) {
        std::string path = "/dev/gpiochip" + std::to_string(n);
        int fd = open(path.c_str(), O_RDWR | O_CLOEXEC);
        if (fd < 0) {
            if (errno == EACCES) why = path + ": permission denied (the user in the group gpio?)";
            continue;
        }
        gpiochip_info info{};
        if (ioctl(fd, GPIO_GET_CHIPINFO_IOCTL, &info) < 0) {
            close(fd);
            continue;
        }
        std::string label = info.label;
        // the Pi's own, as Pimoroni's gpiodevice looks for them
        int rank = label == "pinctrl-bcm2835" || label == "pinctrl-bcm2711" || label == "pinctrl-rp1" ? 0
                   : label.compare(0, 8, "pinctrl-") == 0 && info.lines >= 28                         ? 1
                                                                                                      : 99;
        if (rank < bestRank) {
            if (best >= 0) close(best);
            best = fd;
            bestRank = rank;
        } else {
            close(fd);
        }
    }
    if (best < 0 && why.empty()) why = "no GPIO chip of the 40-pin header";
    return best;
}

// Some lines of a chip, taken: read, set, or watched for edges.
class Lines {
public:
    // offsets of chip taken with flags (GPIO_V2_LINE_FLAG_...), as consumer;
    // outputs start at values (a bit a line). Throws when they cannot be.
    Lines(int chip, const std::vector<unsigned>& offsets, uint64_t flags, const char* consumer, uint64_t values = 0)
        : n_(offsets.size()) {
        gpio_v2_line_request req{};
        for (size_t i = 0; i < offsets.size(); i++) req.offsets[i] = offsets[i];
        req.num_lines = static_cast<uint32_t>(offsets.size());
        std::strncpy(req.consumer, consumer, sizeof req.consumer - 1);
        req.config.flags = flags;
        if (flags & GPIO_V2_LINE_FLAG_OUTPUT) {
            req.config.num_attrs = 1;
            req.config.attrs[0].attr.id = GPIO_V2_LINE_ATTR_ID_OUTPUT_VALUES;
            req.config.attrs[0].attr.values = values;
            req.config.attrs[0].mask = mask();
        }
        if (ioctl(chip, GPIO_V2_GET_LINE_IOCTL, &req) < 0)
            throw std::runtime_error(std::string("GPIO lines not had (") + std::strerror(errno) + ")");
        fd_ = req.fd;
    }
    ~Lines() {
        if (fd_ >= 0) close(fd_);
    }
    Lines(const Lines&) = delete;
    Lines& operator=(const Lines&) = delete;
    // A bit for each line.
    uint64_t mask() const { return n_ >= 64 ? ~0ull : (1ull << n_) - 1; }
    // Their values now (active = 1).
    uint64_t get() const {
        gpio_v2_line_values v{0, mask()};
        if (ioctl(fd_, GPIO_V2_LINE_GET_VALUES_IOCTL, &v) < 0) return 0;
        return v.bits;
    }
    // Their values set.
    void set(uint64_t bits) const {
        gpio_v2_line_values v{bits, mask()};
        ioctl(fd_, GPIO_V2_LINE_SET_VALUES_IOCTL, &v);
    }
    // The edges seen within seconds (stops at most).
    int edges(double seconds, int most) const {
        int n = 0;
        double end = monotonic() + seconds;
        while (n < most) {
            double left = end - monotonic();
            if (left <= 0) break;
            pollfd p{fd_, POLLIN, 0};
            if (poll(&p, 1, static_cast<int>(left * 1000) + 1) <= 0) break;
            gpio_v2_line_event ev[16];
            ssize_t r = read(fd_, ev, sizeof ev);
            if (r > 0) n += static_cast<int>(r / static_cast<ssize_t>(sizeof ev[0]));
        }
        return n;
    }

private:
    // The request's fd, and how many lines.
    int fd_ = -1;
    size_t n_;
};

// ------------------------------------------------------------------ the HAT

// Pimoroni's Display HAT Mini.
//
// WHETHER IT IS THERE: no ID EEPROM, and the display cannot be read back
// (its D/C line is SPI's MISO), but the ST7789's tearing signal is wired
// to GPIO 25: turned on (TEON) it pulses at the frame rate (60 Hz). Pulses
// seen: the HAT is there; none: it is not, and everything is let go of.
class Hat : public Display {
public:
    // The HAT's pins (BCM): buttons A B X Y, the LED's red green blue (lit
    // when low), the display's D/C, backlight and tearing signal.
    static constexpr unsigned BA = 5, BB = 6, BX = 16, BY = 24, LR = 17, LG = 27, LB = 22, DC = 9, BL = 13, TE = 25;

    // Takes the HAT: flip turns the picture round; probe looks for the
    // tearing signal first (NoDisplay when there is none).
    Hat(bool flip, bool probe) : flip_(flip) {
        std::string why;
        chip_ = openHeaderChip(why);
        if (chip_ < 0) throw NoDisplay("no Display HAT Mini: " + why);
        try {
            dcbl_.reset(new Lines(chip_, {DC, BL}, GPIO_V2_LINE_FLAG_OUTPUT, "bookpanel-lcd", 0));
            spi_ = open("/dev/spidev0.1", O_RDWR | O_CLOEXEC);
            if (spi_ < 0) throw std::runtime_error(std::string("/dev/spidev0.1: ") + std::strerror(errno));
            uint8_t mode = SPI_MODE_0, bits = 8;
            uint32_t speed = 60000000;
            ioctl(spi_, SPI_IOC_WR_MODE, &mode);
            ioctl(spi_, SPI_IOC_WR_BITS_PER_WORD, &bits);
            ioctl(spi_, SPI_IOC_WR_MAX_SPEED_HZ, &speed);
            pause(0.1);
            light_ = true;
            setPins(false);
            init();
            if (probe && !answers()) {
                light_ = false;
                setPins(false);
                throw NoDisplay("no Display HAT Mini: its display does not answer (no tearing signal on GPIO 25)");
            }
            buttons_.reset(new Lines(chip_, {BA, BB, BX, BY},
                                     GPIO_V2_LINE_FLAG_INPUT | GPIO_V2_LINE_FLAG_BIAS_PULL_UP |
                                         GPIO_V2_LINE_FLAG_ACTIVE_LOW,
                                     "bookpanel-buttons"));
            leds_.reset(new Lines(chip_, {LR, LG, LB}, GPIO_V2_LINE_FLAG_OUTPUT | GPIO_V2_LINE_FLAG_ACTIVE_LOW,
                                  "bookpanel-led", 0));
        } catch (...) {
            letGo();
            throw;
        }
    }
    ~Hat() override { letGo(); }

    std::string name() const override { return "Display HAT Mini"; }

    std::set<char> pressed() override {
        uint64_t v = buttons_->get();
        std::set<char> out;
        const char letters[4] = {'A', 'B', 'X', 'Y'};
        for (int i = 0; i < 4; i++)
            if (v & (1ull << i)) out.insert(letters[i]);
        return out;
    }

    void show(const Image& frame, const Hints&, const std::set<std::string>&) override {
        // RGB565, the highest byte first; turned round (Pimoroni's 180) by
        // sending the pixels last first
        std::vector<uint8_t> buf(static_cast<size_t>(WIDTH) * HEIGHT * 2);
        size_t n = static_cast<size_t>(WIDTH) * HEIGHT;
        for (size_t i = 0; i < n; i++) {
            size_t src = flip_ ? i : n - 1 - i;
            const uint8_t* p = &frame.px[src * 3];
            uint16_t v = static_cast<uint16_t>(((p[0] & 0xF8) << 8) | ((p[1] & 0xFC) << 3) | (p[2] >> 3));
            buf[i * 2] = static_cast<uint8_t>(v >> 8);
            buf[i * 2 + 1] = static_cast<uint8_t>(v & 0xFF);
        }
        command(0x2A);  // CASET
        data({0, 0, (WIDTH - 1) >> 8, (WIDTH - 1) & 0xFF});
        command(0x2B);  // RASET
        data({0, 0, (HEIGHT - 1) >> 8, (HEIGHT - 1) & 0xFF});
        command(0x2C);  // RAMWR
        data(buf);
    }

    void backlight(bool on) override {
        light_ = on;
        setPins(dc_);
    }

    void led(bool r, bool g, bool b) override { leds_->set((r ? 1 : 0) | (g ? 2 : 0) | (b ? 4 : 0)); }

private:
    // D/C and the backlight set.
    void setPins(bool dc) {
        dc_ = dc;
        dcbl_->set((dc ? 1 : 0) | (light_ ? 2 : 0));
    }
    // One command.
    void command(uint8_t c) {
        setPins(false);
        writeAll(&c, 1);
    }
    // Its data.
    void data(const std::vector<uint8_t>& d) {
        setPins(true);
        writeAll(d.data(), d.size());
    }
    // Bytes to SPI, 4096 at a time (spidev's buffer).
    void writeAll(const uint8_t* p, size_t n) {
        for (size_t off = 0; off < n; off += 4096) {
            size_t k = std::min<size_t>(4096, n - off);
            if (write(spi_, p + off, k) < 0) return;
        }
    }
    // Pimoroni's st7789 module's start, as its displayhatmini sets it up.
    void init() {
        command(0x01);  // SWRESET
        pause(0.15);
        command(0x36);  // MADCTL
        data({0x70});
        command(0xB2);  // FRMCTR2
        data({0x0C, 0x0C, 0x00, 0x33, 0x33});
        command(0x3A);  // COLMOD: 16 bits
        data({0x05});
        command(0xB7);  // GCTRL
        data({0x14});
        command(0xBB);  // VCOMS
        data({0x37});
        command(0xC0);  // LCMCTRL
        data({0x2C});
        command(0xC2);  // VDVVRHEN
        data({0x01});
        command(0xC3);  // VRHS
        data({0x12});
        command(0xC4);  // VDVS
        data({0x20});
        command(0xD0);
        data({0xA4, 0xA1});
        command(0xC6);  // FRCTRL2: 60 Hz
        data({0x0F});
        command(0xE0);  // gamma +
        data({0xD0, 0x04, 0x0D, 0x11, 0x13, 0x2B, 0x3F, 0x54, 0x4C, 0x18, 0x0D, 0x0B, 0x1F, 0x23});
        command(0xE1);  // gamma -
        data({0xD0, 0x04, 0x0C, 0x11, 0x13, 0x2C, 0x3F, 0x44, 0x51, 0x2F, 0x1F, 0x1F, 0x20, 0x23});
        command(0x21);  // INVON
        command(0x11);  // SLPOUT
        command(0x29);  // DISPON
        pause(0.1);
    }
    // Whether the display pulses its tearing signal once told to.
    bool answers() {
        command(0x35);  // TEON, V-blank only
        data({0x00});
        int pulses = 0;
        try {
            Lines te(chip_, {TE},
                     GPIO_V2_LINE_FLAG_INPUT | GPIO_V2_LINE_FLAG_EDGE_RISING | GPIO_V2_LINE_FLAG_BIAS_PULL_DOWN,
                     "bookpanel-te");
            pulses = te.edges(0.3, 5);
        } catch (const std::exception&) {
            pulses = 0;
        }
        command(0x34);  // TEOFF
        return pulses >= 3;
    }
    // Every line and SPI given back.
    void letGo() {
        buttons_.reset();
        leds_.reset();
        dcbl_.reset();
        if (spi_ >= 0) close(spi_);
        if (chip_ >= 0) close(chip_);
        spi_ = chip_ = -1;
    }
    // The picture as Pimoroni's rotation 0 (flip) or 180.
    bool flip_;
    // The chip, SPI, D/C's state, the backlight's.
    int chip_ = -1, spi_ = -1;
    bool dc_ = false, light_ = false;
    // D/C + backlight, the buttons, the LED.
    std::unique_ptr<Lines> dcbl_, buttons_, leds_;
};

// ------------------------------------------------------------ the HyperPixel

// The HyperPixel's screen turned to lie wide, its parts.
constexpr int HP_WIDTH = 800, HP_HEIGHT = 480, HP_SIDE = (HP_WIDTH - 2 * WIDTH) / 2;

// Where a role's button is: left, top, right, bottom.
struct Box {
    int l, t, r, b;
};

// The four buttons at the sides.
const std::vector<std::pair<std::string, Box>> HP_BUTTONS = {
    {"UP", {0, 0, HP_SIDE, HP_HEIGHT / 2}},
    {"DOWN", {0, HP_HEIGHT / 2, HP_SIDE, HP_HEIGHT}},
    {"OK", {HP_WIDTH - HP_SIDE, 0, HP_WIDTH, HP_HEIGHT / 2}},
    {"BACK", {HP_WIDTH - HP_SIDE, HP_HEIGHT / 2, HP_WIDTH, HP_HEIGHT}}};

// What a touch at x, y of the wide screen is on: a button's role, or ""
// with tx, ty in the screens' coordinates.
std::string hpHit(double x, double y, double& tx, double& ty) {
    for (const auto& b : HP_BUTTONS)
        if (x >= b.second.l && x < b.second.r && y >= b.second.t && y < b.second.b) return b.first;
    tx = (x - HP_SIDE) / 2.0;
    ty = y / 2.0;
    return "";
}

// The fonts of the HyperPixel's buttons: the words at a few sizes.
struct HpFonts {
    // Largest first.
    std::vector<std::unique_ptr<Font>> words;
    HpFonts() {
        for (int n : {28, 24, 20, 17, 14})
            words.emplace_back(new Font({"DejaVuSans-Bold.ttf", "FreeSansBold.ttf"}, n));
    }
};

// The wide screen: frame (640 x 480) between the four buttons with their
// words (none: not drawn), a held one lit.
Image hpCompose(const Image& frame, const Hints& hints, const std::set<std::string>& held, HpFonts& fonts) {
    Image img(HP_WIDTH, HP_HEIGHT, colour::BG);
    img.paste(frame, HP_SIDE, 0);
    for (const auto& b : HP_BUTTONS) {
        auto it = hints.find(b.first);
        if (it == hints.end() || it->second.empty()) continue;
        const std::string& words = it->second;
        const Box& x = b.second;
        Rgb fill = held.count(b.first) ? colour::SELECT : colour::PANEL;
        roundedBox(img, x.l + 6, x.t + 6, x.r - 6, x.b - 6, 14, &fill, &colour::ACCENT, 2);
        double cx = (x.l + x.r) / 2.0, cy = (x.t + x.b) / 2.0;
        if (b.first == "UP" || b.first == "DOWN") {
            // an arrow above the words
            int tip = b.first == "UP" ? -1 : 1;
            triangle(img, cx - 18, cy - 22 - 9 * tip, cx + 18, cy - 22 - 9 * tip, cx, cy - 22 + 13 * tip,
                     colour::ACCENT);
            cy += 22;
        }
        Font* font = fonts.words.back().get();
        for (auto& f : fonts.words)
            if (f->width(words) <= x.r - x.l - 16) {
                font = f.get();
                break;
            }
        font->draw(img, cx - font->width(words) / 2, cy - font->px() * 0.6, words, colour::TEXT);
    }
    return img;
}

// The fingers on the wide screen, made into buttons held and taps.
class Fingers {
public:
    // A finger key down at x, y.
    void down(long key, double x, double y) { f_[key] = {x, y, x, y}; }
    // ... moved.
    void move(long key, double x, double y) {
        auto it = f_.find(key);
        if (it != f_.end()) {
            it->second[0] = x;
            it->second[1] = y;
        }
    }
    // ... up: a tap when it came down between the buttons and hardly moved.
    void up(long key, double x, double y) {
        auto it = f_.find(key);
        if (it == f_.end()) return;
        auto p = it->second;
        f_.erase(it);
        double tx, ty;
        if (hpHit(p[2], p[3], tx, ty).empty() && std::fabs(x - p[2]) < 24 && std::fabs(y - p[3]) < 24)
            taps_.emplace_back(tx, ty);
    }
    // The buttons a finger is on (that came down on a button).
    std::set<char> held() const {
        std::set<char> out;
        for (const auto& f : f_) {
            double tx, ty;
            std::string now = hpHit(f.second[0], f.second[1], tx, ty);
            if (!now.empty() && !hpHit(f.second[2], f.second[3], tx, ty).empty()) out.insert(screenLetter(now));
        }
        return out;
    }
    // The taps since the last look.
    std::vector<std::pair<double, double>> taps() {
        auto out = std::move(taps_);
        taps_.clear();
        return out;
    }

private:
    // key -> x, y now, x, y down.
    std::map<long, std::array<double, 4>> f_;
    // The taps not yet taken.
    std::vector<std::pair<double, double>> taps_;
};

// An ioctl of DRM's, retried when interrupted.
int drmIoctl(int fd, unsigned long req, void* arg) {
    int r;
    do r = ioctl(fd, req, arg);
    while (r < 0 && (errno == EINTR || errno == EAGAIN));
    return r;
}

// Pimoroni's HyperPixel 4 (800 x 480, touch): a KMS/DRM dumb buffer on its
// DPI output (no desktop, no SDL), the picture turned to lie wide; the
// four buttons drawn at its sides; the Goodix touch panel by evdev; the
// backlight by sysfs (else the screen black). No LED.
class HyperPixel : public Display {
public:
    // Takes the screen and the touch panel. rotate: how the wide picture is
    // turned onto the upright panel; touchrotate: the touches ("same" or
    // 0, 90, 180, 270). DisplayBusy when another program has the screen.
    HyperPixel(int rotate, const std::string& touchrotate) {
        openDrm();
        try {
            openTouch();
        } catch (...) {
            closeDrm();
            throw;
        }
        rotate = ((rotate % 360) + 360) % 360;
        bool upright = nw_ < nh_;
        if (upright && (rotate == 0 || rotate == 180)) rotate = 90;
        if (!upright && (rotate == 90 || rotate == 270)) rotate = 0;
        rotate_ = rotate;
        touchRotate_ = touchrotate == "same" ? rotate : ((std::atoi(touchrotate.c_str()) % 360) + 360) % 360;
        light_ = findBacklight();
    }
    ~HyperPixel() override {
        if (touch_ >= 0) close(touch_);
        closeDrm();
    }

    std::string name() const override { return "HyperPixel 4"; }
    int scale() const override { return 2; }
    bool hintsInFrame() const override { return false; }
    bool fixedButtons() const override { return true; }

    std::set<char> pressed() override {
        readTouch();
        return fingers_.held();
    }

    std::vector<std::pair<double, double>> taps() override { return fingers_.taps(); }

    void show(const Image& frame, const Hints& hints, const std::set<std::string>& held) override {
        if (dark_) return;
        blit(hpCompose(frame, hints, held, fonts_));
    }

    void backlight(bool on) override {
        if (!light_.empty()) {
            std::string level = "0";
            if (on) {
                std::ifstream m(light_ + "/max_brightness");
                if (!(m >> level)) level = "1";
            }
            std::ofstream b(light_ + "/brightness");
            if (b << level << "\n" && b.flush()) return;
            light_.clear();
        }
        dark_ = !on;
        if (!on) std::memset(map_, 0, size_);
    }

private:
    // The first card with a connected DPI output: its mode set on a dumb
    // buffer of its own.
    void openDrm() {
        std::string why = "no DPI screen found by KMS/DRM";
        for (int n = 0; n < 8; n++) {
            std::string path = "/dev/dri/card" + std::to_string(n);
            int fd = open(path.c_str(), O_RDWR | O_CLOEXEC);
            if (fd < 0) {
                if (errno == EACCES) why = path + ": permission denied (the user in the groups video and render?)";
                continue;
            }
            try {
                if (useCard(fd)) return;
            } catch (...) {
                if (fd_ < 0) close(fd);
                else closeDrm();
                throw;
            }
            close(fd);
        }
        throw NoDisplay("the HyperPixel 4 cannot be opened: " + why);
    }
    // Whether card fd has a connected DPI output; if so it is taken.
    bool useCard(int fd) {
        drm_mode_card_res res{};
        if (drmIoctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) < 0) return false;
        std::vector<uint32_t> crtcs(res.count_crtcs), conns(res.count_connectors), encs(res.count_encoders),
            fbs(res.count_fbs);
        res.crtc_id_ptr = reinterpret_cast<uintptr_t>(crtcs.data());
        res.connector_id_ptr = reinterpret_cast<uintptr_t>(conns.data());
        res.encoder_id_ptr = reinterpret_cast<uintptr_t>(encs.data());
        res.fb_id_ptr = reinterpret_cast<uintptr_t>(fbs.data());
        if (drmIoctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) < 0) return false;
        for (uint32_t id : conns) {
            drm_mode_get_connector c{};
            c.connector_id = id;
            if (drmIoctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c) < 0) continue;
            if (c.connector_type != DRM_MODE_CONNECTOR_DPI || c.count_modes == 0) continue;
            std::vector<drm_mode_modeinfo> modes(c.count_modes);
            std::vector<uint32_t> props(c.count_props), cencs(c.count_encoders);
            std::vector<uint64_t> vals(c.count_props);
            c.modes_ptr = reinterpret_cast<uintptr_t>(modes.data());
            c.props_ptr = reinterpret_cast<uintptr_t>(props.data());
            c.prop_values_ptr = reinterpret_cast<uintptr_t>(vals.data());
            c.encoders_ptr = reinterpret_cast<uintptr_t>(cencs.data());
            if (drmIoctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c) < 0 || c.connection != 1 || c.count_modes == 0) continue;
            drm_mode_modeinfo mode = modes[0];
            for (const auto& m : modes)
                if (m.type & DRM_MODE_TYPE_PREFERRED) mode = m;
            uint32_t crtc = 0;
            std::vector<uint32_t> tryEncs;
            if (c.encoder_id) tryEncs.push_back(c.encoder_id);
            tryEncs.insert(tryEncs.end(), cencs.begin(), cencs.end());
            for (uint32_t e : tryEncs) {
                drm_mode_get_encoder enc{};
                enc.encoder_id = e;
                if (drmIoctl(fd, DRM_IOCTL_MODE_GETENCODER, &enc) < 0) continue;
                if (enc.crtc_id) {
                    crtc = enc.crtc_id;
                    break;
                }
                for (size_t i = 0; i < crtcs.size(); i++)
                    if (enc.possible_crtcs & (1u << i)) {
                        crtc = crtcs[i];
                        break;
                    }
                if (crtc) break;
            }
            if (!crtc) continue;
            fd_ = fd;
            conn_ = id;
            crtc_ = crtc;
            mode_ = mode;
            nw_ = mode.hdisplay;
            nh_ = mode.vdisplay;
            int wide = std::max(nw_, nh_), tall = std::min(nw_, nh_);
            if (wide != HP_WIDTH || tall != HP_HEIGHT) {
                fd_ = -1;
                throw NoDisplay("the screen found is " + std::to_string(nw_) + " x " + std::to_string(nh_) +
                                ", not a HyperPixel 4's 800 x 480");
            }
            saved_.crtc_id = crtc;
            drmIoctl(fd, DRM_IOCTL_MODE_GETCRTC, &saved_);
            drm_mode_create_dumb cd{};
            cd.width = static_cast<uint32_t>(nw_);
            cd.height = static_cast<uint32_t>(nh_);
            cd.bpp = 32;
            if (drmIoctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &cd) < 0)
                throw NoDisplay(std::string("the HyperPixel 4's buffer: ") + std::strerror(errno));
            handle_ = cd.handle;
            pitch_ = cd.pitch;
            size_ = cd.size;
            drm_mode_fb_cmd fb{};
            fb.width = cd.width;
            fb.height = cd.height;
            fb.pitch = cd.pitch;
            fb.bpp = 32;
            fb.depth = 24;
            fb.handle = cd.handle;
            if (drmIoctl(fd, DRM_IOCTL_MODE_ADDFB, &fb) < 0)
                throw NoDisplay(std::string("the HyperPixel 4's frame buffer: ") + std::strerror(errno));
            fb_ = fb.fb_id;
            drm_mode_map_dumb md{};
            md.handle = cd.handle;
            if (drmIoctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &md) < 0) throw NoDisplay("the HyperPixel 4's buffer not mapped");
            void* p = mmap(nullptr, size_, PROT_READ | PROT_WRITE, MAP_SHARED, fd, static_cast<off_t>(md.offset));
            if (p == MAP_FAILED) throw NoDisplay("the HyperPixel 4's buffer not mapped");
            map_ = static_cast<uint8_t*>(p);
            std::memset(map_, 0, size_);
            drm_mode_crtc set{};
            set.crtc_id = crtc;
            set.fb_id = fb_;
            set.set_connectors_ptr = reinterpret_cast<uintptr_t>(&conn_);
            set.count_connectors = 1;
            set.mode = mode;
            set.mode_valid = 1;
            if (drmIoctl(fd, DRM_IOCTL_MODE_SETCRTC, &set) < 0) {
                int err = errno;
                throw DisplayBusy(std::string("the HyperPixel 4 is in use by another program (fpcReader?): ") +
                                  std::strerror(err));
            }
            return true;
        }
        return false;
    }
    // The screen given back as it was found.
    void closeDrm() {
        if (fd_ < 0) return;
        if (saved_.fb_id && saved_.mode_valid) {
            saved_.set_connectors_ptr = reinterpret_cast<uintptr_t>(&conn_);
            saved_.count_connectors = 1;
            drmIoctl(fd_, DRM_IOCTL_MODE_SETCRTC, &saved_);
        }
        if (map_) munmap(map_, size_);
        if (fb_) drmIoctl(fd_, DRM_IOCTL_MODE_RMFB, &fb_);
        if (handle_) {
            drm_mode_destroy_dumb dd{handle_};
            drmIoctl(fd_, DRM_IOCTL_MODE_DESTROY_DUMB, &dd);
        }
        close(fd_);
        fd_ = -1;
        map_ = nullptr;
    }
    // The wide picture turned onto the panel (XRGB8888).
    void blit(const Image& wide) {
        for (int v = 0; v < nh_; v++) {
            uint8_t* row = map_ + static_cast<size_t>(v) * pitch_;
            for (int u = 0; u < nw_; u++) {
                int x, y;
                // the panel's pixel u, v shows the wide picture's x, y
                // (Pillow's counter-clockwise turn by rotate_)
                switch (rotate_) {
                case 90: x = HP_WIDTH - 1 - v; y = u; break;
                case 180: x = HP_WIDTH - 1 - u; y = HP_HEIGHT - 1 - v; break;
                case 270: x = v; y = HP_HEIGHT - 1 - u; break;
                default: x = u; y = v;
                }
                const uint8_t* s = &wide.px[(static_cast<size_t>(y) * HP_WIDTH + x) * 3];
                uint8_t* d = row + u * 4;
                d[0] = s[2];
                d[1] = s[1];
                d[2] = s[0];
                d[3] = 0;
            }
        }
    }
    // The Goodix touch panel's event device, by its name.
    void openTouch() {
        for (int n = 0; n < 32; n++) {
            std::string path = "/dev/input/event" + std::to_string(n);
            int fd = open(path.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
            if (fd < 0) continue;
            char name[256] = "";
            ioctl(fd, EVIOCGNAME(sizeof name), name);
            if (lower(name).find("goodix") == std::string::npos) {
                close(fd);
                continue;
            }
            unsigned long bits[(ABS_MAX + 1 + 63) / 64] = {};
            ioctl(fd, EVIOCGBIT(EV_ABS, sizeof bits), bits);
            mt_ = bits[ABS_MT_POSITION_X / 64] & (1ul << (ABS_MT_POSITION_X % 64));
            input_absinfo ax{}, ay{};
            ioctl(fd, EVIOCGABS(mt_ ? ABS_MT_POSITION_X : ABS_X), &ax);
            ioctl(fd, EVIOCGABS(mt_ ? ABS_MT_POSITION_Y : ABS_Y), &ay);
            xmin_ = ax.minimum;
            xmax_ = ax.maximum > ax.minimum ? ax.maximum : ax.minimum + 1;
            ymin_ = ay.minimum;
            ymax_ = ay.maximum > ay.minimum ? ay.maximum : ay.minimum + 1;
            touch_ = fd;
            return;
        }
        throw NoDisplay("the HyperPixel 4's touch panel cannot be opened (the user in the group input?)");
    }
    // A touch at the device's x, y on the wide screen.
    void wide(int rx, int ry, double& x, double& y) const {
        double u = (rx - xmin_) / double(xmax_ - xmin_) * nw_, v = (ry - ymin_) / double(ymax_ - ymin_) * nh_;
        switch (touchRotate_) {
        case 90: x = HP_WIDTH - 1 - v; y = u; break;
        case 180: x = HP_WIDTH - 1 - u; y = HP_HEIGHT - 1 - v; break;
        case 270: x = v; y = HP_HEIGHT - 1 - u; break;
        default: x = u; y = v;
        }
    }
    // The touch panel's events taken in (multi-touch protocol B, or one
    // finger).
    void readTouch() {
        input_event ev[64];
        for (;;) {
            ssize_t r = read(touch_, ev, sizeof ev);
            if (r <= 0) break;
            for (ssize_t i = 0; i < r / static_cast<ssize_t>(sizeof ev[0]); i++) take(ev[i]);
        }
    }
    // One event.
    void take(const input_event& e) {
        if (e.type == EV_ABS) {
            if (e.code == ABS_MT_SLOT) slot_ = std::max(0, std::min(9, e.value));
            else if (e.code == ABS_MT_TRACKING_ID) slots_[slot_].id = e.value;
            else if (e.code == ABS_MT_POSITION_X || (!mt_ && e.code == ABS_X)) slots_[slot_].x = e.value;
            else if (e.code == ABS_MT_POSITION_Y || (!mt_ && e.code == ABS_Y)) slots_[slot_].y = e.value;
        } else if (e.type == EV_KEY && e.code == BTN_TOUCH && !mt_) {
            slots_[0].id = e.value ? 1 : -1;
        } else if (e.type == EV_SYN && e.code == SYN_REPORT) {
            for (int s = 0; s < 10; s++) {
                Slot& k = slots_[s];
                double x, y;
                wide(k.x, k.y, x, y);
                if (k.id >= 0 && !k.down) {
                    fingers_.down(s, x, y);
                    k.down = true;
                } else if (k.id >= 0) {
                    fingers_.move(s, x, y);
                } else if (k.down) {
                    fingers_.up(s, x, y);
                    k.down = false;
                }
            }
        }
    }
    // The first backlight whose brightness can be written ("" = none).
    static std::string findBacklight() {
        DIR* d = opendir("/sys/class/backlight");
        if (!d) return "";
        std::vector<std::string> names;
        while (dirent* e = readdir(d))
            if (e->d_name[0] != '.') names.push_back(e->d_name);
        closedir(d);
        std::sort(names.begin(), names.end());
        for (const auto& n : names) {
            std::string p = "/sys/class/backlight/" + n;
            if (access((p + "/brightness").c_str(), W_OK) == 0) return p;
        }
        if (!names.empty())
            std::fprintf(stderr,
                         "bookpanel: the backlight cannot be switched (/sys/class/backlight/%s is root's) - the "
                         "screen is made black instead; panel/README.md has the udev rule\n",
                         names[0].c_str());
        return "";
    }

    // DRM: the card, connector, CRTC, mode, buffer and its map.
    int fd_ = -1;
    uint32_t conn_ = 0, crtc_ = 0, fb_ = 0, handle_ = 0, pitch_ = 0;
    uint64_t size_ = 0;
    uint8_t* map_ = nullptr;
    drm_mode_modeinfo mode_{};
    // The CRTC as it was found, put back at the end.
    drm_mode_crtc saved_{};
    // The panel's own size (480 x 800 upright), the turns.
    int nw_ = 0, nh_ = 0, rotate_ = 90, touchRotate_ = 90;
    // The touch panel: its fd, multi-touch, the axes' ranges.
    int touch_ = -1;
    bool mt_ = true;
    int xmin_ = 0, xmax_ = 1, ymin_ = 0, ymax_ = 1;
    // A touch slot: its tracking id (-1 = none), where, and whether it is down here.
    struct Slot {
        int id = -1, x = 0, y = 0;
        bool down = false;
    };
    Slot slots_[10];
    int slot_ = 0;
    // The fingers.
    Fingers fingers_;
    // The buttons' fonts.
    HpFonts fonts_;
    // The backlight's folder ("" = none), whether the screen is made black.
    std::string light_;
    bool dark_ = false;
};

// ------------------------------------------------------------- detection

// The "compatible" names of the device tree's nodes that are not disabled.
void compatibles(const std::string& dir, std::set<std::string>& out, int depth) {
    if (depth > 12) return;
    DIR* d = opendir(dir.c_str());
    if (!d) return;
    std::vector<std::string> subs;
    bool has = false;
    while (dirent* e = readdir(d)) {
        std::string n = e->d_name;
        if (n == "." || n == "..") continue;
        if (n == "compatible") has = true;
        if (e->d_type == DT_DIR) subs.push_back(n);
    }
    closedir(d);
    if (has) {
        std::ifstream st(dir + "/status", std::ios::binary);
        std::string status;
        if (st) std::getline(st, status, '\0');
        if (status != "disabled" && status != "fail") {
            std::ifstream f(dir + "/compatible", std::ios::binary);
            std::string c;
            while (std::getline(f, c, '\0'))
                if (!c.empty()) out.insert(c);
        }
    }
    for (const auto& s : subs) compatibles(dir + "/" + s, out, depth + 1);
}

// The names of the input devices the kernel has.
std::vector<std::string> inputNames() {
    std::vector<std::string> out;
    std::ifstream f("/proc/bus/input/devices");
    std::string line;
    while (std::getline(f, line))
        if (line.compare(0, 8, "N: Name=") == 0) out.push_back(line.substr(8));
    return out;
}

// ------------------------------------------------------------ simulation

// No display: each new frame written to a PNG, the buttons from the
// keyboard (a b x y; Y = Y held) or from a script.
class Simulation : public Display {
public:
    // As makeSimulation.
    Simulation(const std::string& png, const std::vector<std::string>& script, bool scripted,
               const std::string& frames, const std::string& kind)
        : png_(png), script_(script), scripted_(scripted), frames_(frames), hp_(kind == "hyperpixel") {
        if (hp_) fonts_.reset(new HpFonts());
        next_ = monotonic() + 1.0;
        if (!scripted_ && isatty(0)) {
            tcgetattr(0, &term_);
            termios raw = term_;
            raw.c_lflag &= ~static_cast<tcflag_t>(ICANON | ECHO);
            tcsetattr(0, TCSANOW, &raw);
            restore_ = true;
        }
    }
    ~Simulation() override {
        if (restore_) tcsetattr(0, TCSANOW, &term_);
    }
    std::string name() const override {
        return hp_ ? "HyperPixel 4 (simulated)" : "Display HAT Mini (simulated)";
    }
    int scale() const override { return hp_ ? 2 : 1; }
    bool hintsInFrame() const override { return !hp_; }
    bool fixedButtons() const override { return hp_; }

    std::set<char> pressed() override {
        double now = monotonic();
        if (held_ && now >= until_) {
            held_ = 0;
            return {};
        }
        if (held_) return {held_};
        if (scripted_) {
            if (script_.empty() || now < next_) return {};
            std::string step = script_.front();
            script_.erase(script_.begin());
            next_ = now + 0.25;
            if (step.compare(0, 5, "wait:") == 0) {
                next_ = now + std::atof(step.c_str() + 5);
            } else if (step.compare(0, 5, "shot:") == 0) {
                shot(step.substr(5));
            } else if (step.compare(0, 4, "tap:") == 0) {
                double x = 0, y = 0, tx, ty;
                std::sscanf(step.c_str() + 4, "%lf:%lf", &x, &y);
                std::string role = hpHit(x, y, tx, ty);
                if (!role.empty()) press(screenLetter(role), 0.06);
                else taps_.emplace_back(tx, ty);
            } else if (step == "Y!") {
                press('Y', LONG_PRESS + 0.3);
                next_ = now + LONG_PRESS + 0.6;
            } else if (step.size() == 1 && std::strchr("ABXY", step[0])) {
                press(step[0], 0.06);
            } else if (step == "quit") {
                throw SimulationEnd();
            }
            return {};
        }
        pollfd p{0, POLLIN, 0};
        if (poll(&p, 1, 0) > 0) {
            char ch = 0;
            if (read(0, &ch, 1) == 1) {
                if (std::strchr("abxy", ch)) press(static_cast<char>(std::toupper(ch)), 0.06);
                else if (ch == 'Y') press('Y', LONG_PRESS + 0.3);
                else if (ch == 'q') throw SimulationEnd();
            }
        }
        return {};
    }

    std::vector<std::pair<double, double>> taps() override {
        auto out = std::move(taps_);
        taps_.clear();
        return out;
    }

    void show(const Image& frame, const Hints& hints, const std::set<std::string>& held) override {
        last_ = hp_ ? hpCompose(frame, hints, held, *fonts_) : frame;
        last_.savePng(png_);
    }

    void backlight(bool) override {}

private:
    // key held for seconds.
    void press(char key, double seconds) {
        held_ = key;
        until_ = monotonic() + seconds;
    }
    // The screen as it is now, to frames/NAME.png.
    void shot(const std::string& name) {
        if (frames_.empty() || last_.w == 0) return;
        mkdir(frames_.c_str(), 0755);
        last_.savePng(frames_ + "/" + name + ".png");
    }
    // Where the screen goes; the script; whether there is one; where shots go.
    std::string png_;
    std::vector<std::string> script_;
    bool scripted_;
    std::string frames_;
    // Whether it stands for the HyperPixel; its buttons' fonts.
    bool hp_;
    std::unique_ptr<HpFonts> fonts_;
    // The letter held (0 = none), until when; the next step's time.
    char held_ = 0;
    double until_ = 0, next_ = 0;
    // Touches between the buttons; the last picture.
    std::vector<std::pair<double, double>> taps_;
    Image last_;
    // The terminal as it was.
    termios term_{};
    bool restore_ = false;
};

}  // namespace

std::unique_ptr<Display> findDisplay(const DisplayOptions& opts) {
    std::vector<std::string> why;
    std::set<std::string> compat;
    for (const char* base : {"/sys/firmware/devicetree/base", "/proc/device-tree"}) {
        struct stat st;
        if (stat(base, &st) == 0) {
            compatibles(base, compat, 0);
            break;
        }
    }
    const std::string& want = opts.display;
    if (want == "auto" || want == "hyperpixel") {
        if (compat.count("pimoroni,hyperpixel4") || want == "hyperpixel") {
            bool touch = false;
            for (const auto& n : inputNames())
                if (lower(n).find("goodix") != std::string::npos) touch = true;
            if (touch || want == "hyperpixel")
                return std::unique_ptr<Display>(new HyperPixel(opts.rotate, opts.touchrotate));
            throw NoDisplay("a HyperPixel 4 is set up (dtoverlay=vc4-kms-dpi-hyperpixel4) but its touch panel does "
                            "not answer: the board is not on, or it is the one without touch");
        }
        if (compat.count("pimoroni,hyperpixel4square"))
            throw NoDisplay("a HyperPixel 4 Square is set up: bookpanel draws for the 800 x 480 one only");
        why.push_back("no HyperPixel 4: its overlay is not in the device tree (dtoverlay=vc4-kms-dpi-hyperpixel4 "
                      "in /boot/firmware/config.txt)");
    }
    if (want == "auto" || want == "hat") {
        struct stat st;
        if (stat("/dev/spidev0.1", &st) != 0) {
            why.push_back("no Display HAT Mini: SPI is off (/dev/spidev0.1 is not there - sudo raspi-config nonint "
                          "do_spi 0, then a reboot)");
        } else {
            try {
                return std::unique_ptr<Display>(new Hat(opts.flip, want == "auto"));
            } catch (const NoDisplay& e) {
                why.push_back(e.what());
            } catch (const std::exception& e) {
                why.push_back(std::string("no Display HAT Mini: ") + e.what());
            }
        }
    }
    std::string all;
    for (const auto& w : why) all += (all.empty() ? "" : "\n") + w;
    throw NoDisplay(all);
}

std::unique_ptr<Display> makeSimulation(const std::string& png, const std::vector<std::string>& script,
                                        bool scripted, const std::string& frames, const std::string& kind) {
    return std::unique_ptr<Display>(new Simulation(png, script, scripted, frames, kind));
}
