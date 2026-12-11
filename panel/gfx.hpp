// gfx.hpp - pictures: an RGB image, shapes, text by FreeType (the DejaVu
// fonts), a canvas in the screens' own 320 x 240 coordinates drawn at a
// scale (2 on the HyperPixel: sharp, not blown up), and PNG files (the
// simulation).
#pragma once

#include <cstdint>
#include <map>
#include <memory>
#include <string>
#include <vector>

// A colour.
struct Rgb {
    uint8_t r = 0, g = 0, b = 0;
};

// The panel's colours.
namespace colour {
const Rgb BG{14, 16, 22};
const Rgb PANEL{30, 34, 44};
const Rgb SELECT{40, 92, 160};
const Rgb TEXT{236, 238, 243};
const Rgb DIM{140, 146, 162};
const Rgb ACCENT{96, 172, 255};
const Rgb GREEN{84, 204, 124};
const Rgb RED{238, 92, 92};
const Rgb AMBER{244, 184, 64};
const Rgb BLACK{0, 0, 0};
}  // namespace colour

// Whether two colours are the same.
inline bool operator==(Rgb a, Rgb b) { return a.r == b.r && a.g == b.g && a.b == b.b; }

// A picture: w x h pixels, three bytes each, row by row.
struct Image {
    // Its size.
    int w = 0, h = 0;
    // Its pixels.
    std::vector<uint8_t> px;
    // An image of w x h in c.
    Image(int w = 0, int h = 0, Rgb c = colour::BG);
    // Every pixel c.
    void fill(Rgb c);
    // One pixel (nothing outside).
    void put(int x, int y, Rgb c);
    // One pixel c laid over at alpha (0 - 255).
    void blend(int x, int y, Rgb c, int alpha);
    // The pixels of row y from x0 to x1 (both in) c.
    void span(int y, int x0, int x1, Rgb c);
    // other copied in at x, y.
    void paste(const Image& other, int x, int y);
    // Written as a PNG (stored, not compressed). False when it was not.
    bool savePng(const std::string& path) const;
};

// A font at a size in pixels: FreeType's face, its glyphs kept.
class Font {
public:
    // The first of the files found at px pixels; throws when none is.
    Font(const std::vector<std::string>& names, int px);
    ~Font();
    Font(const Font&) = delete;
    Font& operator=(const Font&) = delete;
    // How wide text is, in pixels.
    double width(const std::string& text);
    // text drawn on img with its top (the ascender line) at x, y.
    void draw(Image& img, double x, double y, const std::string& text, Rgb c);
    // Its size in pixels.
    int px() const { return px_; }

private:
    // One glyph's coverage and where it goes.
    struct Glyph {
        int w = 0, h = 0, left = 0, top = 0;
        double advance = 0;
        std::vector<uint8_t> a;
    };
    // The glyph of code point cp (made once).
    const Glyph& glyph(uint32_t cp);
    // FreeType's face.
    void* face_ = nullptr;
    // The size, and the ascender in pixels.
    int px_ = 0, ascender_ = 0;
    // The glyphs made.
    std::map<uint32_t, Glyph> glyphs_;
};

// The code points of a UTF-8 text.
std::vector<uint32_t> utf8Decode(const std::string& s);
// text without its last character (a whole UTF-8 sequence).
std::string utf8DropLast(const std::string& s);
// text without its first character.
std::string utf8DropFirst(const std::string& s);

// The fonts the screens use, at a scale.
struct Fonts {
    // Loads them for drawing at scale (the sizes are the screens' own).
    explicit Fonts(int scale);
    // Button hints and small print; the letters in the button circles; list
    // rows and text; a row's value; titles; the log; a pairing code; a digit.
    std::unique_ptr<Font> small, key, body, value, title, mono, code, digit;
};

// Drawing in the screens' own coordinates (320 x 240) at scale.
class Canvas {
public:
    // Draws on img (320 * scale x 240 * scale).
    Canvas(Image& img, int scale) : img_(img), s_(scale) {}
    // Text with its top at x, y.
    void text(double x, double y, const std::string& t, Font& f, Rgb c);
    // How wide text is, in the screens' coordinates.
    double textlength(const std::string& t, Font& f) const;
    // A box, both corners in.
    void rectangle(double x0, double y0, double x1, double y1, Rgb fill);
    // A rounded box: filled (when hasFill), its outline (when hasOutline).
    void roundedRectangle(double x0, double y0, double x1, double y1, double radius, const Rgb* fill,
                          const Rgb* outline = nullptr, double width = 1);
    // A level line.
    void hline(double x0, double x1, double y, Rgb c, double width = 1);
    // A filled ellipse in the box.
    void ellipse(double x0, double y0, double x1, double y1, Rgb c);
    // The scale.
    int scale() const { return s_; }

private:
    // The image, the scale.
    Image& img_;
    int s_;
};

// A rounded box in pixels: filled, and an outline width w pixels.
void roundedBox(Image& img, int x0, int y0, int x1, int y1, int r, const Rgb* fill, const Rgb* outline, int w);
// A filled triangle in pixels.
void triangle(Image& img, double ax, double ay, double bx, double by, double cx, double cy, Rgb c);
// text cut to width with "..." (from the left for a path).
std::string fitText(const Canvas& d, const std::string& text, Font& f, double width, bool fromLeft = false);
// text broken into lines that fit width.
std::vector<std::string> wrapText(const Canvas& d, const std::string& text, Font& f, double width);
