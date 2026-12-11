// json.cpp - the JSON value of json.hpp.
#include "json.hpp"

#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace {

// The null looked-for members and items are when they are not there.
const Json kNull;

// A recursive-descent reader of one text.
struct Reader {
    // The text, and where the reader is.
    const std::string& t;
    size_t i = 0;
    // Set when something is not JSON.
    bool bad = false;

    // Blanks passed over.
    void blanks() {
        while (i < t.size() && (t[i] == ' ' || t[i] == '\t' || t[i] == '\n' || t[i] == '\r')) i++;
    }

    // Four hex digits as a number (-1 = not).
    long hex4() {
        if (i + 4 > t.size()) return -1;
        long v = 0;
        for (int k = 0; k < 4; k++) {
            char c = t[i + k];
            v <<= 4;
            if (c >= '0' && c <= '9') v |= c - '0';
            else if (c >= 'a' && c <= 'f') v |= c - 'a' + 10;
            else if (c >= 'A' && c <= 'F') v |= c - 'A' + 10;
            else return -1;
        }
        i += 4;
        return v;
    }

    // A code point added to out as UTF-8.
    static void utf8(std::string& out, unsigned long cp) {
        if (cp < 0x80) {
            out += static_cast<char>(cp);
        } else if (cp < 0x800) {
            out += static_cast<char>(0xC0 | (cp >> 6));
            out += static_cast<char>(0x80 | (cp & 0x3F));
        } else if (cp < 0x10000) {
            out += static_cast<char>(0xE0 | (cp >> 12));
            out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
            out += static_cast<char>(0x80 | (cp & 0x3F));
        } else {
            out += static_cast<char>(0xF0 | (cp >> 18));
            out += static_cast<char>(0x80 | ((cp >> 12) & 0x3F));
            out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
            out += static_cast<char>(0x80 | (cp & 0x3F));
        }
    }

    // A string (the reader at its opening quote).
    std::string string() {
        std::string out;
        i++;
        while (i < t.size()) {
            char c = t[i++];
            if (c == '"') return out;
            if (c != '\\') {
                out += c;
                continue;
            }
            if (i >= t.size()) break;
            char e = t[i++];
            switch (e) {
            case '"': out += '"'; break;
            case '\\': out += '\\'; break;
            case '/': out += '/'; break;
            case 'b': out += '\b'; break;
            case 'f': out += '\f'; break;
            case 'n': out += '\n'; break;
            case 'r': out += '\r'; break;
            case 't': out += '\t'; break;
            case 'u': {
                long cp = hex4();
                if (cp < 0) { bad = true; return out; }
                if (cp >= 0xD800 && cp < 0xDC00 && i + 6 <= t.size() && t[i] == '\\' && t[i + 1] == 'u') {
                    i += 2;
                    long lo = hex4();
                    if (lo >= 0xDC00 && lo < 0xE000) cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                    else { bad = true; return out; }
                }
                utf8(out, static_cast<unsigned long>(cp));
                break;
            }
            default: bad = true; return out;
            }
        }
        bad = true;
        return out;
    }

    // One value.
    Json value(int depth) {
        if (depth > 64) { bad = true; return Json(); }
        blanks();
        if (i >= t.size()) { bad = true; return Json(); }
        char c = t[i];
        if (c == '{') {
            Json o = Json::object();
            i++;
            blanks();
            if (i < t.size() && t[i] == '}') { i++; return o; }
            while (!bad) {
                blanks();
                if (i >= t.size() || t[i] != '"') { bad = true; break; }
                std::string k = string();
                blanks();
                if (i >= t.size() || t[i] != ':') { bad = true; break; }
                i++;
                o.set(k, value(depth + 1));
                blanks();
                if (i < t.size() && t[i] == ',') { i++; continue; }
                if (i < t.size() && t[i] == '}') { i++; break; }
                bad = true;
            }
            return o;
        }
        if (c == '[') {
            Json a = Json::array();
            i++;
            blanks();
            if (i < t.size() && t[i] == ']') { i++; return a; }
            while (!bad) {
                a.push(value(depth + 1));
                blanks();
                if (i < t.size() && t[i] == ',') { i++; continue; }
                if (i < t.size() && t[i] == ']') { i++; break; }
                bad = true;
            }
            return a;
        }
        if (c == '"') return Json(string());
        if (t.compare(i, 4, "true") == 0) { i += 4; return Json(true); }
        if (t.compare(i, 5, "false") == 0) { i += 5; return Json(false); }
        if (t.compare(i, 4, "null") == 0) { i += 4; return Json(); }
        if (c == '-' || (c >= '0' && c <= '9')) {
            const char* start = t.c_str() + i;
            char* end = nullptr;
            double v = std::strtod(start, &end);
            if (end == start) { bad = true; return Json(); }
            i += static_cast<size_t>(end - start);
            return Json(v);
        }
        bad = true;
        return Json();
    }
};

// s written as a JSON string into out.
void quote(std::string& out, const std::string& s) {
    out += '"';
    for (unsigned char c : s) {
        switch (c) {
        case '"': out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\n': out += "\\n"; break;
        case '\r': out += "\\r"; break;
        case '\t': out += "\\t"; break;
        default:
            if (c < 0x20) {
                char buf[8];
                std::snprintf(buf, sizeof buf, "\\u%04x", c);
                out += buf;
            } else {
                out += static_cast<char>(c);
            }
        }
    }
    out += '"';
}

}  // namespace

Json Json::object() {
    Json j;
    j.type_ = Object;
    return j;
}

Json Json::array() {
    Json j;
    j.type_ = Array;
    return j;
}

Json Json::parse(const std::string& text, bool* ok) {
    Reader r{text};
    Json v = r.value(0);
    r.blanks();
    bool good = !r.bad && r.i == text.size();
    if (ok) *ok = good;
    return good ? v : Json();
}

const Json& Json::operator[](const std::string& key) const {
    if (type_ == Object)
        for (const auto& m : o_)
            if (m.first == key) return m.second;
    return kNull;
}

const Json& Json::operator[](size_t i) const {
    if (type_ == Array && i < a_.size()) return a_[i];
    return kNull;
}

bool Json::has(const std::string& key) const {
    if (type_ == Object)
        for (const auto& m : o_)
            if (m.first == key) return true;
    return false;
}

size_t Json::size() const {
    return type_ == Array ? a_.size() : type_ == Object ? o_.size() : 0;
}

std::string Json::str(const std::string& def) const {
    if (type_ == String) return s_;
    if (type_ == Number) {
        std::string out;
        write(out, -1, 0);
        return out;
    }
    return def;
}

double Json::num(double def) const {
    if (type_ == Number) return n_;
    if (type_ == String && !s_.empty()) {
        char* end = nullptr;
        double v = std::strtod(s_.c_str(), &end);
        if (end && *end == '\0') return v;
    }
    return def;
}

long long Json::integer(long long def) const {
    double v = num(static_cast<double>(def));
    if (!std::isfinite(v)) return def;
    return static_cast<long long>(v);
}

bool Json::boolean(bool def) const {
    return type_ == Bool ? b_ : def;
}

bool Json::truthy() const {
    switch (type_) {
    case Null: return false;
    case Bool: return b_;
    case Number: return n_ != 0;
    case String: return !s_.empty();
    case Array: return !a_.empty();
    case Object: return !o_.empty();
    }
    return false;
}

Json& Json::set(const std::string& key, const Json& v) {
    if (type_ != Object) {
        *this = object();
    }
    for (auto& m : o_)
        if (m.first == key) {
            m.second = v;
            return m.second;
        }
    o_.emplace_back(key, v);
    return o_.back().second;
}

void Json::erase(const std::string& key) {
    for (size_t k = 0; k < o_.size(); k++)
        if (o_[k].first == key) {
            o_.erase(o_.begin() + static_cast<long>(k));
            return;
        }
}

Json& Json::push(const Json& v) {
    if (type_ != Array) *this = array();
    a_.push_back(v);
    return a_.back();
}

std::string Json::dump(int indent) const {
    std::string out;
    write(out, indent, 0);
    return out;
}

void Json::write(std::string& out, int indent, int depth) const {
    auto newline = [&](int d) {
        if (indent < 0) return;
        out += '\n';
        out.append(static_cast<size_t>(indent * d), ' ');
    };
    switch (type_) {
    case Null: out += "null"; break;
    case Bool: out += b_ ? "true" : "false"; break;
    case Number: {
        char buf[40];
        if (std::isfinite(n_) && std::fabs(n_) < 9e15 && n_ == std::floor(n_))
            std::snprintf(buf, sizeof buf, "%lld", static_cast<long long>(n_));
        else
            std::snprintf(buf, sizeof buf, "%.17g", n_);
        out += buf;
        break;
    }
    case String: quote(out, s_); break;
    case Array:
        out += '[';
        for (size_t k = 0; k < a_.size(); k++) {
            if (k) out += indent < 0 ? "," : ",";
            newline(depth + 1);
            a_[k].write(out, indent, depth + 1);
        }
        if (!a_.empty()) newline(depth);
        out += ']';
        break;
    case Object:
        out += '{';
        for (size_t k = 0; k < o_.size(); k++) {
            if (k) out += ",";
            newline(depth + 1);
            quote(out, o_[k].first);
            out += indent < 0 ? ":" : ": ";
            o_[k].second.write(out, indent, depth + 1);
        }
        if (!o_.empty()) newline(depth);
        out += '}';
        break;
    }
}
