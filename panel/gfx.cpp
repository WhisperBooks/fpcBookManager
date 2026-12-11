// gfx.cpp - the pictures of gfx.hpp.
#include "gfx.hpp"

#include <ft2build.h>
#include FT_FREETYPE_H

#include <sys/stat.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <stdexcept>

namespace {

// FreeType, started once.
FT_Library library() {
    static FT_Library lib = nullptr;
    if (!lib && FT_Init_FreeType(&lib) != 0) throw std::runtime_error("FreeType could not be started");
    return lib;
}

// The folders fonts are looked for in.
const char* FONT_FOLDERS[] = {"/usr/share/fonts/truetype/dejavu", "/usr/share/fonts/TTF", "/usr/share/fonts/dejavu",
                              "/usr/share/fonts/truetype/freefont", "/usr/share/fonts"};

// A CRC-32 of PNG's over data, going on from crc.
uint32_t crc32(uint32_t crc, const uint8_t* data, size_t n) {
    static uint32_t table[256];
    static bool made = false;
    if (!made) {
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[i] = c;
        }
        made = true;
    }
    crc ^= 0xFFFFFFFFu;
    for (size_t i = 0; i < n; i++) crc = table[(crc ^ data[i]) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFFu;
}

// v as four bytes, the highest first, added to out.
void be32(std::vector<uint8_t>& out, uint32_t v) {
    for (int k = 3; k >= 0; k--) out.push_back(static_cast<uint8_t>(v >> (k * 8)));
}

// A PNG chunk added to out.
void chunk(std::vector<uint8_t>& out, const char* type, const std::vector<uint8_t>& data) {
    be32(out, static_cast<uint32_t>(data.size()));
    std::vector<uint8_t> body(type, type + 4);
    body.insert(body.end(), data.begin(), data.end());
    out.insert(out.end(), body.begin(), body.end());
    be32(out, crc32(0, body.data(), body.size()));
}

// How far a rounded box's row y is in from its sides.
double cornerInset(int y, int y0, int y1, int r) {
    double dy;
    if (y < y0 + r) dy = (y0 + r) - y - 0.5;
    else if (y > y1 - r) dy = y - (y1 - r) + 0.5;
    else return 0;
    double rr = static_cast<double>(r) * r - dy * dy;
    return r - std::sqrt(rr > 0 ? rr : 0);
}

}  // namespace

// ------------------------------------------------------------------ Image

Image::Image(int w, int h, Rgb c) : w(w), h(h), px(static_cast<size_t>(w) * h * 3) { fill(c); }

void Image::fill(Rgb c) {
    for (size_t i = 0; i < px.size(); i += 3) {
        px[i] = c.r;
        px[i + 1] = c.g;
        px[i + 2] = c.b;
    }
}

void Image::put(int x, int y, Rgb c) {
    if (x < 0 || y < 0 || x >= w || y >= h) return;
    uint8_t* p = &px[(static_cast<size_t>(y) * w + x) * 3];
    p[0] = c.r;
    p[1] = c.g;
    p[2] = c.b;
}

void Image::blend(int x, int y, Rgb c, int alpha) {
    if (x < 0 || y < 0 || x >= w || y >= h || alpha <= 0) return;
    uint8_t* p = &px[(static_cast<size_t>(y) * w + x) * 3];
    if (alpha >= 255) {
        p[0] = c.r;
        p[1] = c.g;
        p[2] = c.b;
        return;
    }
    p[0] = static_cast<uint8_t>((c.r * alpha + p[0] * (255 - alpha)) / 255);
    p[1] = static_cast<uint8_t>((c.g * alpha + p[1] * (255 - alpha)) / 255);
    p[2] = static_cast<uint8_t>((c.b * alpha + p[2] * (255 - alpha)) / 255);
}

void Image::span(int y, int x0, int x1, Rgb c) {
    if (y < 0 || y >= h) return;
    x0 = std::max(x0, 0);
    x1 = std::min(x1, w - 1);
    for (int x = x0; x <= x1; x++) put(x, y, c);
}

void Image::paste(const Image& o, int x, int y) {
    for (int r = 0; r < o.h; r++) {
        int ty = y + r;
        if (ty < 0 || ty >= h) continue;
        for (int c = 0; c < o.w; c++) {
            int tx = x + c;
            if (tx < 0 || tx >= w) continue;
            const uint8_t* s = &o.px[(static_cast<size_t>(r) * o.w + c) * 3];
            uint8_t* d = &px[(static_cast<size_t>(ty) * w + tx) * 3];
            d[0] = s[0];
            d[1] = s[1];
            d[2] = s[2];
        }
    }
}

bool Image::savePng(const std::string& path) const {
    std::vector<uint8_t> out = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n'};
    std::vector<uint8_t> ihdr;
    be32(ihdr, static_cast<uint32_t>(w));
    be32(ihdr, static_cast<uint32_t>(h));
    ihdr.insert(ihdr.end(), {8, 2, 0, 0, 0});
    chunk(out, "IHDR", ihdr);
    // the rows, each with filter 0, in zlib's stored blocks
    std::vector<uint8_t> raw;
    raw.reserve(static_cast<size_t>(h) * (w * 3 + 1));
    for (int y = 0; y < h; y++) {
        raw.push_back(0);
        raw.insert(raw.end(), px.begin() + static_cast<long>(y) * w * 3, px.begin() + static_cast<long>(y + 1) * w * 3);
    }
    std::vector<uint8_t> z = {0x78, 0x01};
    uint32_t a = 1, b = 0;
    for (uint8_t v : raw) {
        a = (a + v) % 65521;
        b = (b + a) % 65521;
    }
    for (size_t off = 0; off < raw.size() || off == 0; off += 65535) {
        size_t n = std::min<size_t>(65535, raw.size() - off);
        z.push_back(off + n >= raw.size() ? 1 : 0);
        z.push_back(static_cast<uint8_t>(n & 0xFF));
        z.push_back(static_cast<uint8_t>(n >> 8));
        z.push_back(static_cast<uint8_t>(~n & 0xFF));
        z.push_back(static_cast<uint8_t>((~n >> 8) & 0xFF));
        z.insert(z.end(), raw.begin() + static_cast<long>(off), raw.begin() + static_cast<long>(off + n));
        if (raw.empty()) break;
    }
    be32(z, (b << 16) | a);
    chunk(out, "IDAT", z);
    chunk(out, "IEND", {});
    std::string temp = path + ".tmp";
    FILE* f = std::fopen(temp.c_str(), "wb");
    if (!f) return false;
    bool good = std::fwrite(out.data(), 1, out.size(), f) == out.size();
    good = (std::fclose(f) == 0) && good;
    return good && std::rename(temp.c_str(), path.c_str()) == 0;
}

// ------------------------------------------------------------------ text

std::vector<uint32_t> utf8Decode(const std::string& s) {
    std::vector<uint32_t> out;
    for (size_t i = 0; i < s.size();) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        uint32_t cp;
        int n;
        if (c < 0x80) { cp = c; n = 1; }
        else if ((c & 0xE0) == 0xC0) { cp = c & 0x1F; n = 2; }
        else if ((c & 0xF0) == 0xE0) { cp = c & 0x0F; n = 3; }
        else if ((c & 0xF8) == 0xF0) { cp = c & 0x07; n = 4; }
        else { out.push_back('?'); i++; continue; }
        if (i + n > s.size()) { out.push_back('?'); break; }
        for (int k = 1; k < n; k++) cp = (cp << 6) | (static_cast<unsigned char>(s[i + k]) & 0x3F);
        out.push_back(cp);
        i += static_cast<size_t>(n);
    }
    return out;
}

std::string utf8DropLast(const std::string& s) {
    if (s.empty()) return s;
    size_t i = s.size() - 1;
    while (i > 0 && (static_cast<unsigned char>(s[i]) & 0xC0) == 0x80) i--;
    return s.substr(0, i);
}

std::string utf8DropFirst(const std::string& s) {
    if (s.empty()) return s;
    size_t i = 1;
    while (i < s.size() && (static_cast<unsigned char>(s[i]) & 0xC0) == 0x80) i++;
    return s.substr(i);
}

Font::Font(const std::vector<std::string>& names, int px) : px_(px) {
    for (const auto& name : names)
        for (const char* folder : FONT_FOLDERS) {
            std::string path = std::string(folder) + "/" + name;
            struct stat st;
            if (stat(path.c_str(), &st) != 0) continue;
            FT_Face f = nullptr;
            if (FT_New_Face(library(), path.c_str(), 0, &f) != 0) continue;
            FT_Set_Pixel_Sizes(f, 0, static_cast<FT_UInt>(px));
            face_ = f;
            ascender_ = static_cast<int>((f->size->metrics.ascender + 32) >> 6);
            return;
        }
    throw std::runtime_error("no font found (" + names[0] + ") - sudo apt install fonts-dejavu-core");
}

Font::~Font() {
    if (face_) FT_Done_Face(static_cast<FT_Face>(face_));
}

const Font::Glyph& Font::glyph(uint32_t cp) {
    auto it = glyphs_.find(cp);
    if (it != glyphs_.end()) return it->second;
    Glyph g;
    FT_Face f = static_cast<FT_Face>(face_);
    FT_UInt index = FT_Get_Char_Index(f, cp);
    if (index == 0 && cp != '?') index = FT_Get_Char_Index(f, '?');
    if (FT_Load_Glyph(f, index, FT_LOAD_RENDER) == 0) {
        FT_GlyphSlot s = f->glyph;
        g.w = static_cast<int>(s->bitmap.width);
        g.h = static_cast<int>(s->bitmap.rows);
        g.left = s->bitmap_left;
        g.top = s->bitmap_top;
        g.advance = s->advance.x / 64.0;
        g.a.resize(static_cast<size_t>(g.w) * g.h);
        for (int r = 0; r < g.h; r++)
            for (int c = 0; c < g.w; c++)
                g.a[static_cast<size_t>(r) * g.w + c] = s->bitmap.buffer[r * s->bitmap.pitch + c];
    }
    return glyphs_.emplace(cp, std::move(g)).first->second;
}

double Font::width(const std::string& text) {
    double w = 0;
    for (uint32_t cp : utf8Decode(text)) w += glyph(cp).advance;
    return w;
}

void Font::draw(Image& img, double x, double y, const std::string& text, Rgb c) {
    int base = static_cast<int>(std::lround(y)) + ascender_;
    double pen = x;
    for (uint32_t cp : utf8Decode(text)) {
        const Glyph& g = glyph(cp);
        int gx = static_cast<int>(std::lround(pen)) + g.left, gy = base - g.top;
        for (int r = 0; r < g.h; r++)
            for (int k = 0; k < g.w; k++) img.blend(gx + k, gy + r, c, g.a[static_cast<size_t>(r) * g.w + k]);
        pen += g.advance;
    }
}

Fonts::Fonts(int scale) {
    std::vector<std::string> sans = {"DejaVuSans.ttf", "FreeSans.ttf"};
    std::vector<std::string> bold = {"DejaVuSans-Bold.ttf", "FreeSansBold.ttf"};
    std::vector<std::string> mono = {"DejaVuSansMono.ttf", "FreeMono.ttf"};
    std::vector<std::string> monob = {"DejaVuSansMono-Bold.ttf", "FreeMonoBold.ttf"};
    small.reset(new Font(sans, 13 * scale));
    key.reset(new Font(bold, 12 * scale));
    body.reset(new Font(sans, 16 * scale));
    value.reset(new Font(sans, 15 * scale));
    title.reset(new Font(bold, 19 * scale));
    this->mono.reset(new Font(mono, 11 * scale));
    code.reset(new Font(monob, 52 * scale));
    digit.reset(new Font(monob, 34 * scale));
}

// ------------------------------------------------------------------ shapes

void roundedBox(Image& img, int x0, int y0, int x1, int y1, int r, const Rgb* fill, const Rgb* outline, int w) {
    r = std::max(0, std::min(r, std::min((x1 - x0) / 2, (y1 - y0) / 2)));
    int ix0 = x0 + w, iy0 = y0 + w, ix1 = x1 - w, iy1 = y1 - w, ir = std::max(0, r - w);
    for (int y = y0; y <= y1; y++) {
        int d = static_cast<int>(std::lround(cornerInset(y, y0, y1, r)));
        int ox0 = x0 + d, ox1 = x1 - d;
        if (!outline) {
            if (fill) img.span(y, ox0, ox1, *fill);
            continue;
        }
        if (y < iy0 || y > iy1 || ix1 < ix0) {
            img.span(y, ox0, ox1, *outline);
            continue;
        }
        int id = static_cast<int>(std::lround(cornerInset(y, iy0, iy1, ir)));
        int in0 = ix0 + id, in1 = ix1 - id;
        img.span(y, ox0, in0 - 1, *outline);
        img.span(y, in1 + 1, ox1, *outline);
        if (fill) img.span(y, in0, in1, *fill);
    }
}

void triangle(Image& img, double ax, double ay, double bx, double by, double cx, double cy, Rgb c) {
    int top = static_cast<int>(std::floor(std::min({ay, by, cy})));
    int bottom = static_cast<int>(std::ceil(std::max({ay, by, cy})));
    double xs[3][4] = {{ax, ay, bx, by}, {bx, by, cx, cy}, {cx, cy, ax, ay}};
    for (int y = top; y <= bottom; y++) {
        double yc = y + 0.5, lo = 1e9, hi = -1e9;
        for (auto& e : xs) {
            double y0 = e[1], y1 = e[3];
            if ((yc < std::min(y0, y1)) || (yc > std::max(y0, y1)) || y0 == y1) continue;
            double x = e[0] + (yc - y0) * (e[2] - e[0]) / (y1 - y0);
            lo = std::min(lo, x);
            hi = std::max(hi, x);
        }
        if (lo <= hi) img.span(y, static_cast<int>(std::lround(lo)), static_cast<int>(std::lround(hi)) - 1, c);
    }
}

// ------------------------------------------------------------------ Canvas

void Canvas::text(double x, double y, const std::string& t, Font& f, Rgb c) { f.draw(img_, x * s_, y * s_, t, c); }

double Canvas::textlength(const std::string& t, Font& f) const { return f.width(t) / s_; }

void Canvas::rectangle(double x0, double y0, double x1, double y1, Rgb fill) {
    int a = static_cast<int>(std::lround(x0 * s_)), b = static_cast<int>(std::lround(x1 * s_));
    for (int y = static_cast<int>(std::lround(y0 * s_)); y <= static_cast<int>(std::lround(y1 * s_)); y++)
        img_.span(y, a, b, fill);
}

void Canvas::roundedRectangle(double x0, double y0, double x1, double y1, double radius, const Rgb* fill,
                              const Rgb* outline, double width) {
    roundedBox(img_, static_cast<int>(std::lround(x0 * s_)), static_cast<int>(std::lround(y0 * s_)),
               static_cast<int>(std::lround(x1 * s_)), static_cast<int>(std::lround(y1 * s_)),
               static_cast<int>(std::lround(radius * s_)), fill, outline,
               std::max(1, static_cast<int>(std::lround(width * s_))));
}

void Canvas::hline(double x0, double x1, double y, Rgb c, double width) {
    int w = std::max(1, static_cast<int>(std::lround(width * s_)));
    int yy = static_cast<int>(std::lround(y * s_));
    for (int k = 0; k < w; k++)
        img_.span(yy + k, static_cast<int>(std::lround(x0 * s_)), static_cast<int>(std::lround(x1 * s_)), c);
}

void Canvas::ellipse(double x0, double y0, double x1, double y1, Rgb c) {
    double X0 = x0 * s_, Y0 = y0 * s_, X1 = x1 * s_, Y1 = y1 * s_;
    double cx = (X0 + X1) / 2, cy = (Y0 + Y1) / 2, rx = (X1 - X0) / 2 + 0.5, ry = (Y1 - Y0) / 2 + 0.5;
    for (int y = static_cast<int>(std::floor(Y0)); y <= static_cast<int>(std::ceil(Y1)); y++) {
        double dy = (y - cy) / ry;
        if (dy * dy > 1) continue;
        double dx = rx * std::sqrt(1 - dy * dy);
        img_.span(y, static_cast<int>(std::lround(cx - dx)), static_cast<int>(std::lround(cx + dx)) - 1, c);
    }
}

// ------------------------------------------------------------------ helpers

std::string fitText(const Canvas& d, const std::string& textIn, Font& f, double width, bool fromLeft) {
    std::string text = textIn;
    if (d.textlength(text, f) <= width) return text;
    while (!text.empty() && d.textlength(fromLeft ? "..." + text : text + "...", f) > width)
        text = fromLeft ? utf8DropFirst(text) : utf8DropLast(text);
    return fromLeft ? "..." + text : text + "...";
}

std::vector<std::string> wrapText(const Canvas& d, const std::string& text, Font& f, double width) {
    std::vector<std::string> lines;
    size_t start = 0;
    for (;;) {
        size_t nl = text.find('\n', start);
        std::string para = text.substr(start, nl == std::string::npos ? std::string::npos : nl - start);
        std::string line;
        size_t p = 0;
        for (;;) {
            size_t sp = para.find(' ', p);
            std::string word = para.substr(p, sp == std::string::npos ? std::string::npos : sp - p);
            std::string cand = line.empty() ? word : line + " " + word;
            if (d.textlength(cand, f) <= width) {
                line = cand;
            } else {
                if (!line.empty()) lines.push_back(line);
                while (d.textlength(word, f) > width && !word.empty()) {
                    std::string cut = word;
                    while (utf8Decode(cut).size() > 1 && d.textlength(cut, f) > width) cut = utf8DropLast(cut);
                    lines.push_back(cut);
                    word = word.substr(cut.size());
                }
                line = word;
            }
            if (sp == std::string::npos) break;
            p = sp + 1;
        }
        lines.push_back(line);
        if (nl == std::string::npos) break;
        start = nl + 1;
    }
    return lines;
}
