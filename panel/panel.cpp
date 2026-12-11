// panel.cpp - bookpanel: bookmanagerd at your fingertips. A Raspberry Pi
// (a Zero 2 W) with one of Pimoroni's screens manages the server - the
// readers that ask to pair, the pairing code a reader asks the server for
// (shown here, as a BookManager with a window shows it), the paired
// devices, the library, pairing by the code on or off, the server's log.
//
// THE DISPLAY is looked for at every start (hw.cpp), and the program ends
// with "display not found" (exit 3) when there is neither a HyperPixel 4
// (touch) nor a Display HAT Mini. README.md beside this file has the rest.
//
// The buttons by where they are, not by their letters (--flip turns the
// HAT's round; the HyperPixel draws them at its sides):
//
//     A (top left)      Up            X (top right)     OK / Open
//     B (bottom left)   Down          Y (bottom right)  Back
//     Y held 1 s: back to the start.  Y at the start: the screen off.
//
// No Python: the kernel's own interfaces and FreeType.
#include <signal.h>
#include <sys/stat.h>
#include <termios.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <deque>
#include <cstdlib>
#include <functional>
#include <map>
#include <set>
#include <tuple>
#include <memory>
#include <mutex>
#include <thread>

#include "gfx.hpp"
#include "hw.hpp"
#include "link.hpp"

using namespace colour;

namespace {

// The panel's version: the build of the repository it came with.
const char* VERSION = "0.0.52";
// How often the server is asked how it is, s; while it is not reached.
const double POLL_SECONDS = 2.0, RETRY_SECONDS = 5.0;
// Up and Down repeat when held: after, and every, s.
const double REPEAT_AFTER = 0.45, REPEAT_EVERY = 0.12;
// How long a toast is shown, s.
const double TOAST_SECONDS = 3.0;
// The exit codes: no display, a display another program has.
const int EXIT_NO_DISPLAY = 3, EXIT_DISPLAY_BUSY = 4;
// The four places of the buttons.
const char* ROLES[4] = {"UP", "DOWN", "OK", "BACK"};
// Set by SIGTERM / SIGINT.
std::atomic<bool> g_stop(false);

// ------------------------------------------------------------------ helpers

// printf into a string.
template <typename... A>
std::string fmt(const char* f, A... a) {
    char buf[512];
    std::snprintf(buf, sizeof buf, f, a...);
    return buf;
}

// 1234567 -> "1.2 MB".
std::string humanBytes(double n) {
    if (n < 0) return "?";
    const char* units[] = {"bytes", "kB", "MB", "GB", "TB"};
    for (int u = 0; u < 5; u++) {
        if (n < 1000 || u == 4) return u == 0 ? fmt("%d bytes", static_cast<int>(n)) : fmt("%.1f %s", n, units[u]);
        n /= 1000.0;
    }
    return "?";
}

// A span, short: "12 s", "5 min", "3 h 4 min", "2 d 3 h".
std::string humanSeconds(long long s) {
    if (s < 0) return "never";
    if (s < 60) return fmt("%lld s", s);
    if (s < 3600) return fmt("%lld min", s / 60);
    if (s < 86400) return fmt("%lld h %lld min", s / 3600, s % 3600 / 60);
    return fmt("%lld d %lld h", s / 86400, s % 86400 / 3600);
}

// The server's name as readers show it.
std::string nameOf(const Json& st) {
    std::string n = st["nick"].str();
    if (n.empty()) n = st["name"].str();
    return n.empty() ? "bookmanagerd" : n;
}

// A row of a list: its words, its value, the value's colour.
struct Row {
    std::string label, value;
    Rgb colour;
};

// A line of a text: label ("" = the value over the whole width), value, colour.
struct TextLine {
    std::string label, value;
    Rgb colour;
};

class Panel;

// ------------------------------------------------------------------ screens

// One screen: a title, what the four buttons do, a body.
class Screen : public std::enable_shared_from_this<Screen> {
public:
    virtual ~Screen() = default;
    // The title shown ("" here = the server's name).
    virtual std::string title(Panel& app);
    // The buttons' words by role ("" = the button does nothing).
    virtual Hints hints(Panel&) { return {{"UP", "Up"}, {"DOWN", "Down"}, {"OK", "Open"}, {"BACK", "Back"}}; }
    // The body between top and bottom.
    virtual void draw(Panel&, Canvas&, double, double) {}
    // A button by its role. Back pops by default.
    virtual void press(Panel& app, const std::string& role);
    // The server's state changed.
    virtual void update(Panel&) {}
    // A touch at x, y (the HyperPixel), in the screens' coordinates.
    virtual void tap(Panel&, double, double) {}
};

// The panel: the screens, the buttons, the LED, the calls to the server
// (on a thread of their own, one at a time).
class Panel {
public:
    Panel(Display& hw, lc::PanelState state, const DisplayOptions& dopts, const std::string& settings, int sleepAfter,
          bool useLed, const std::string& buttons);
    // Until stopped.
    void loop();
    // The screen dark, the LED off.
    void close();

    // The screens.
    void push(std::shared_ptr<Screen> s) {
        stack.push_back(std::move(s));
        dirty = true;
    }
    void pop() {
        if (stack.size() > 1) stack.pop_back();
        dirty = true;
    }
    void home();
    void message(const std::string& title, const std::string& text);
    void toast(const std::string& text, Rgb c = TEXT) {
        toastText = text;
        toastColour = c;
        toastUntil = monotonic() + TOAST_SECONDS;
        dirty = true;
    }
    void flashGreen() { greenUntil = monotonic() + 3.0; }
    void sleep() {
        screenOn = false;
        hw.backlight(false);
    }
    void wake();
    void showCode();

    // A call the user waits for (words shown meanwhile); its answer (a state)
    // taken in; an error shown unless err takes it.
    void run(const std::string& words, std::function<Json(lc::Client&)> fn,
             std::function<void(const Json&)> ok = nullptr, std::function<void(const lc::AdminError&)> err = nullptr);
    // fn on the worker; ok or err back on this thread.
    void background(std::function<Json(lc::Client&)> fn, std::function<void(const Json&)> ok,
                    std::function<void(const lc::AdminError&)> err = nullptr);
    // Where the server is looked for.
    std::string where() const { return client ? client->where() : "?"; }

    // Its parts the screens use.
    Display& hw;
    int scale;
    Fonts fonts;
    Json status;
    double statusAt = 0;
    std::string error;
    bool notPaired = false;
    std::vector<std::shared_ptr<Screen>> stack;
    std::string busy;
    std::string ownId, clientKind;
    std::pair<std::string, std::string> hiddenCode;
    bool dirty = true;
    double nextPoll = 0;

private:
    // The worker's queues, kept alive by both threads.
    struct Shared {
        std::mutex m;
        std::condition_variable cv;
        std::deque<std::function<void()>> jobs, done;
    };
    void makeClient();
    void reloadState();
    void poll();
    void takeStatus(const Json& st);
    void noteError(const lc::AdminError& e);
    void checkCode();
    void readButtons();
    void doRole(const std::string& role);
    std::tuple<bool, bool, bool> ledNow() const;
    Image render(Hints& hints);
    double hint(Canvas& d, const std::string& role, const std::string& words, double y, bool right);
    void statusLine(Canvas& d, double left, double right, double y);
    void drawBusy(Canvas& d);

    lc::PanelState state_;
    DisplayOptions dopts_;
    std::string settings_;
    int sleepAfter_;
    bool useLed_;
    std::shared_ptr<lc::Client> client;
    time_t stateMtime_ = 0;
    std::shared_ptr<Shared> shared_;
    std::string toastText;
    Rgb toastColour = TEXT;
    double toastUntil = 0, greenUntil = 0;
    std::string shownClient_, shownCode_, shownName_;
    bool polling_ = false;
    bool screenOn = true;
    double lastInput;
    std::map<char, double> held_, repeat_;
    std::set<char> longDone_;
    std::map<std::string, char> letter_;
    std::map<char, std::string> role_;
    std::vector<uint8_t> lastImage_;
    std::string lastExtra_;
    friend class HomeScreen;
};

std::string Screen::title(Panel& app) { return nameOf(app.status); }

void Screen::press(Panel& app, const std::string& role) {
    if (role == "BACK") app.pop();
}

// A list of rows; Up and Down move, OK opens.
class ListScreen : public Screen {
public:
    // A row's height.
    static constexpr int ROW = 26;
    // The rows.
    virtual std::vector<Row> rows(Panel&) { return {}; }
    // Shown when there are none.
    virtual std::string emptyText(Panel&) { return "Nothing here."; }
    // OK on row i.
    virtual void open(Panel&, size_t) {}

    Hints hints(Panel& app) override {
        size_t n = rows(app).size();
        return {{"UP", n > 1 ? "Up" : ""}, {"DOWN", n > 1 ? "Down" : ""}, {"OK", n ? "Open" : ""}, {"BACK", "Back"}};
    }
    void press(Panel& app, const std::string& role) override {
        size_t n = rows(app).size();
        if (role == "UP" && n) sel = (sel + n - 1) % n;
        else if (role == "DOWN" && n) sel = (sel + 1) % n;
        else if (role == "OK" && n) open(app, sel);
        else Screen::press(app, role);
    }
    void tap(Panel& app, double, double y) override {
        if (top_ < 0 || y < top_) return;
        size_t i = first + static_cast<size_t>((y - top_) / ROW);
        if (i >= first && i < std::min(rows(app).size(), first + shown_)) {
            sel = i;
            open(app, i);
        }
    }
    void draw(Panel& app, Canvas& d, double top, double bottom) override {
        auto rs = rows(app);
        if (rs.empty()) {
            double y = top + 8;
            for (const auto& line : wrapText(d, emptyText(app), *app.fonts.body, WIDTH - 24)) {
                d.text(12, y, line, *app.fonts.body, DIM);
                y += 21;
            }
            return;
        }
        sel = std::min(sel, rs.size() - 1);
        size_t shown = std::max<size_t>(1, static_cast<size_t>((bottom - top) / ROW));
        if (sel < first) first = sel;
        if (sel >= first + shown) first = sel - shown + 1;
        first = std::min(first, rs.size() > shown ? rs.size() - shown : 0);
        top_ = top;
        shown_ = shown;
        double y = top;
        for (size_t i = first; i < std::min(rs.size(), first + shown); i++) {
            const Row& r = rs[i];
            if (i == sel) d.roundedRectangle(4, y, WIDTH - 9, y + ROW - 3, 6, &SELECT);
            double vw = r.value.empty() ? 0 : d.textlength(r.value, *app.fonts.value);
            d.text(12, y + 3, fitText(d, r.label, *app.fonts.body, WIDTH - 36 - vw), *app.fonts.body, TEXT);
            if (!r.value.empty())
                d.text(WIDTH - 16 - vw, y + 4, r.value, *app.fonts.value, i == sel && r.colour == DIM ? TEXT : r.colour);
            y += ROW;
        }
        if (rs.size() > shown) {
            double h = bottom - top - 4;
            double bar = std::max(12.0, std::floor(h * shown / rs.size()));
            double pos = top + 2 + std::floor((h - bar) * first / std::max<size_t>(1, rs.size() - shown));
            d.roundedRectangle(WIDTH - 5, pos, WIDTH - 2, pos + bar, 2, &DIM);
        }
    }

    // The row chosen, the first shown; where they were drawn.
    size_t sel = 0, first = 0;

private:
    double top_ = -1;
    size_t shown_ = 1;
};

// Lines of text to read; Up and Down scroll.
class TextScreen : public Screen {
public:
    // The lines.
    virtual std::vector<TextLine> lines(Panel&) { return {}; }

    Hints hints(Panel&) override {
        bool more = count_ > shown_;
        return {{"UP", more ? "Up" : ""}, {"DOWN", more ? "Down" : ""}, {"OK", ""}, {"BACK", "Back"}};
    }
    void press(Panel& app, const std::string& role) override {
        if (role == "UP") first_ = first_ > 0 ? first_ - 1 : 0;
        else if (role == "DOWN") first_ = std::min(count_ > shown_ ? count_ - shown_ : 0, first_ + 1);
        else Screen::press(app, role);
    }
    void draw(Panel& app, Canvas& d, double top, double bottom) override {
        struct Out {
            std::string label, value;
            Rgb colour;
            bool cont;
        };
        std::vector<Out> out;
        for (const auto& l : lines(app)) {
            if (!l.label.empty()) {
                auto parts = wrapText(d, l.value, *app.fonts.value, WIDTH - 24 - 104);
                if (parts.empty()) parts.push_back("");
                out.push_back({l.label, parts[0], l.colour, false});
                for (size_t k = 1; k < parts.size(); k++) out.push_back({"", parts[k], l.colour, true});
            } else {
                for (const auto& p : wrapText(d, l.value, *app.fonts.value, WIDTH - 24))
                    out.push_back({"", p, l.colour, false});
            }
        }
        count_ = out.size();
        shown_ = std::max<size_t>(1, static_cast<size_t>((bottom - top) / 21));
        first_ = std::min(first_, count_ > shown_ ? count_ - shown_ : 0);
        double y = top + 2;
        for (size_t i = first_; i < std::min(out.size(), first_ + shown_); i++) {
            const Out& r = out[i];
            if (!r.label.empty() || r.cont) {
                d.text(12, y, r.label, *app.fonts.small, DIM);
                d.text(116, y, r.value, *app.fonts.value, r.colour);
            } else {
                d.text(12, y, r.value, *app.fonts.value, r.colour);
            }
            y += 21;
        }
    }

protected:
    size_t first_ = 0, count_ = 0, shown_ = 1;
};

// A question: OK yes, Back no.
class ConfirmScreen : public Screen {
public:
    ConfirmScreen(const std::string& q, const std::string& text, std::function<void()> yes)
        : q_(q), text_(text), yes_(std::move(yes)) {}
    std::string title(Panel&) override { return q_; }
    Hints hints(Panel&) override { return {{"UP", ""}, {"DOWN", ""}, {"OK", "Yes"}, {"BACK", "No"}}; }
    void press(Panel& app, const std::string& role) override {
        if (role == "OK") {
            auto yes = yes_;
            app.pop();
            yes();
        } else if (role == "BACK") {
            app.pop();
        }
    }
    void draw(Panel& app, Canvas& d, double top, double) override {
        double y = top + 6;
        for (const auto& line : wrapText(d, text_, *app.fonts.body, WIDTH - 24)) {
            d.text(12, y, line, *app.fonts.body, TEXT);
            y += 21;
        }
    }

private:
    std::string q_, text_;
    std::function<void()> yes_;
};

// Something to read: OK closes it.
class MessageScreen : public Screen {
public:
    MessageScreen(const std::string& t, const std::string& text) : t_(t), text_(text) {}
    std::string title(Panel&) override { return t_; }
    Hints hints(Panel&) override { return {{"UP", ""}, {"DOWN", ""}, {"OK", "OK"}, {"BACK", ""}}; }
    void press(Panel& app, const std::string& role) override {
        if (role == "OK" || role == "BACK") app.pop();
    }
    void draw(Panel& app, Canvas& d, double top, double bottom) override {
        double y = top + 4;
        auto lines = wrapText(d, text_, *app.fonts.body, WIDTH - 24);
        for (size_t i = 0; i < lines.size() && i < static_cast<size_t>((bottom - top) / 21); i++) {
            d.text(12, y, lines[i], *app.fonts.body, TEXT);
            y += 21;
        }
    }

private:
    std::string t_, text_;
};

// The code a reader asked the server for (6a), as a BookManager with a
// window shows it: typed on the reader.
class CodeScreen : public Screen {
public:
    explicit CodeScreen(const Json& p)
        : client(lc::cleanId(p["client"].str())), name(p["name"].str().empty() ? "A reader" : p["name"].str()),
          code(p["code"].str()) {}
    std::string title(Panel&) override { return "Pairing code"; }
    Hints hints(Panel&) override { return {{"UP", ""}, {"DOWN", ""}, {"OK", "Hide"}, {"BACK", "Refuse"}}; }
    void press(Panel& app, const std::string& role) override {
        if (role == "OK") {
            app.hiddenCode = {client, code};
            app.pop();
        } else if (role == "BACK") {
            Panel* a = &app;
            app.push(std::make_shared<ConfirmScreen>("Refuse the code?", name + " will not be paired by this code.", [a]() {
                a->run("Refusing...", [](lc::Client& c) { return c.call("POST", "/admin/pair/refuse"); },
                       [a](const Json&) { a->toast("Refused"); });
            }));
        }
    }
    void draw(Panel& app, Canvas& d, double top, double) override {
        d.text(12, top, fitText(d, name + " asks to pair.", *app.fonts.body, WIDTH - 24), *app.fonts.body, TEXT);
        d.text(12, top + 22, "Type this code on it:", *app.fonts.body, DIM);
        std::string c = code.size() == 6 ? code.substr(0, 3) + " " + code.substr(3) : code;
        double cw = d.textlength(c, *app.fonts.code);
        d.roundedRectangle(16, top + 50, WIDTH - 16, top + 120, 10, &PANEL);
        d.text((WIDTH - cw) / 2, top + 54, c, *app.fonts.code, AMBER);
        long long left = app.status["pairing"]["seconds"].integer(0) - static_cast<long long>(monotonic() - app.statusAt);
        if (left > 0) d.text(12, top + 128, fmt("%lld s left", left), *app.fonts.small, DIM);
    }
    std::string client, name, code;
};

// The six digits a reader shows, typed with Up and Down.
class CodeEntryScreen : public Screen {
public:
    CodeEntryScreen(const std::string& rid, const std::string& name) : rid_(rid), name_(name) {}
    std::string title(Panel&) override { return "Type the reader's code"; }
    Hints hints(Panel&) override {
        return {{"UP", "+1"}, {"DOWN", "-1"}, {"OK", pos_ == 5 ? "Send" : "Next"}, {"BACK", pos_ == 0 ? "Cancel" : "Prev"}};
    }
    void press(Panel& app, const std::string& role) override {
        if (role == "UP") digits_[pos_] = (digits_[pos_] + 1) % 10;
        else if (role == "DOWN") digits_[pos_] = (digits_[pos_] + 9) % 10;
        else if (role == "OK") {
            if (pos_ < 5) {
                pos_++;
                return;
            }
            std::string code;
            for (int n : digits_) code += static_cast<char>('0' + n);
            std::string path = "/admin/reader/confirm?id=" + lc::urlEncode(rid_) + "&code=" + code;
            std::string name = name_;
            Panel* a = &app;
            app.run("Sending the code to " + name + "...",
                    [path](lc::Client& c) { return c.call("POST", path, nullptr, lc::TIMEOUT_READER); },
                    [a, name](const Json&) {
                        a->pop();
                        a->toast(name + " is paired", GREEN);
                        a->flashGreen();
                    },
                    [a](const lc::AdminError& e) { a->message("Not paired", e.what()); });
        } else if (role == "BACK") {
            if (pos_ > 0) pos_--;
            else app.pop();
        }
    }
    void tap(Panel&, double x, double y) override {
        const int box = 40, gap = 8, x0 = (WIDTH - (6 * box + 5 * gap + 10)) / 2;
        if (y < 100 || y > 156) return;
        for (int i = 0; i < 6; i++) {
            int left = x0 + i * (box + gap) + (i >= 3 ? 10 : 0);
            if (x >= left && x <= left + box) {
                if (i == pos_) digits_[i] = (digits_[i] + 1) % 10;
                else pos_ = i;
                return;
            }
        }
    }
    void draw(Panel& app, Canvas& d, double top, double) override {
        d.text(12, top + 2, fitText(d, "The code " + name_ + " shows:", *app.fonts.body, WIDTH - 24), *app.fonts.body,
               DIM);
        const int box = 40, gap = 8, x0 = (WIDTH - (6 * box + 5 * gap + 10)) / 2;
        double y = top + 44;
        for (int i = 0; i < 6; i++) {
            double x = x0 + i * (box + gap) + (i >= 3 ? 10 : 0);
            bool cur = i == pos_;
            d.roundedRectangle(x, y, x + box, y + 56, 7, cur ? &SELECT : &PANEL, cur ? &ACCENT : nullptr, 2);
            std::string t(1, static_cast<char>('0' + digits_[i]));
            double tw = d.textlength(t, *app.fonts.digit);
            d.text(x + (box - tw) / 2, y + 8, t, *app.fonts.digit, i <= pos_ ? TEXT : DIM);
        }
        d.text(12, y + 72, fmt("Digit %d of 6", pos_ + 1), *app.fonts.small, DIM);
    }

private:
    std::string rid_, name_;
    int digits_[6] = {0, 0, 0, 0, 0, 0};
    int pos_ = 0;
};

// The readers whose link panel is open now: they show a code.
class ReadersScreen : public ListScreen {
public:
    std::string title(Panel&) override { return "Readers nearby"; }
    std::vector<Row> rows(Panel& app) override {
        std::vector<Row> out;
        for (const auto& r : app.status["readers"].items()) {
            std::string n = r["name"].str();
            out.push_back({n.empty() ? r["id"].str("?") : n, r["paired"].boolean() ? "paired" : "", GREEN});
        }
        return out;
    }
    std::string emptyText(Panel&) override {
        return "No reader is heard. Open a reader's link panel (\"Get books from BookManager\") and it appears here.";
    }
    Hints hints(Panel& app) override {
        Hints h = ListScreen::hints(app);
        if (!h["OK"].empty()) h["OK"] = "Pair";
        return h;
    }
    void open(Panel& app, size_t i) override {
        const Json& r = app.status["readers"][i];
        std::string rid = r["id"].str(), name = r["name"].str().empty() ? rid : r["name"].str();
        std::string path = "/admin/reader/pair?id=" + lc::urlEncode(rid);
        Panel* a = &app;
        app.run("Asking " + name + " to pair...",
                [path](lc::Client& c) { return c.call("POST", path, nullptr, lc::TIMEOUT_READER); },
                [a, rid, name](const Json&) { a->push(std::make_shared<CodeEntryScreen>(rid, name)); });
    }
};

// One pairing, and ending it.
class PairingScreen : public TextScreen {
public:
    explicit PairingScreen(const std::string& pid) : pid_(pid) {}
    std::string title(Panel&) override { return "Paired device"; }
    const Json* pairing(Panel& app) {
        for (const auto& p : app.status["paired"].items())
            if (lc::cleanId(p["id"].str()) == pid_) return &p;
        return nullptr;
    }
    bool mine(Panel& app) const { return !app.ownId.empty() && pid_ == app.ownId; }
    std::vector<TextLine> lines(Panel& app) override {
        const Json* p = pairing(app);
        if (!p) return {{"", "It is no longer paired.", DIM}};
        long long idle = (*p)["idle"].integer(-1);
        std::string since = (*p)["since"].str();
        std::replace(since.begin(), since.end(), 'T', ' ');
        if (!since.empty() && since.back() == 'Z') since.pop_back();
        return {{"Name", (*p)["name"].str(), TEXT},
                {"Role", (*p)["role"].str() + (mine(app) ? " (this panel)" : ""), TEXT},
                {"Paired by", (*p)["how"].str(), TEXT},
                {"Since", since.substr(0, 16), TEXT},
                {"Last call", idle < 0 ? "none since the start" : humanSeconds(idle) + " ago", TEXT},
                {"From", (*p)["from"].str().empty() ? "-" : (*p)["from"].str(), TEXT}};
    }
    Hints hints(Panel& app) override {
        Hints h = TextScreen::hints(app);
        h["OK"] = pairing(app) && !mine(app) ? "End it" : "";
        return h;
    }
    void press(Panel& app, const std::string& role) override {
        const Json* p = pairing(app);
        if (role == "OK" && p && !mine(app)) {
            std::string name = (*p)["name"].str().empty() ? pid_ : (*p)["name"].str();
            std::string path = "/admin/unpair?id=" + lc::urlEncode(pid_);
            Panel* a = &app;
            app.push(std::make_shared<ConfirmScreen>(
                "End the pairing?", name + " will have to pair again to read books from the server.", [a, path, name]() {
                    a->run("Ending the pairing...", [path](lc::Client& c) { return c.call("POST", path); },
                           [a, name](const Json&) {
                               a->pop();
                               a->toast(name + " is no longer paired");
                           });
                }));
            return;
        }
        TextScreen::press(app, role);
    }

private:
    std::string pid_;
};

// Who is paired with the server.
class PairedScreen : public ListScreen {
public:
    std::string title(Panel&) override { return "Paired devices"; }
    std::vector<Row> rows(Panel& app) override {
        std::vector<Row> out;
        for (const auto& p : app.status["paired"].items()) {
            bool mine = !app.ownId.empty() && lc::cleanId(p["id"].str()) == app.ownId;
            std::string n = p["name"].str();
            out.push_back({n.empty() ? p["id"].str("?") : n, mine ? "this panel" : p["role"].str(),
                           p["role"].str() == "admin" ? ACCENT : DIM});
        }
        return out;
    }
    std::string emptyText(Panel&) override { return "Nothing is paired yet. Readers nearby asks a reader to pair."; }
    void open(Panel& app, size_t i) override {
        app.push(std::make_shared<PairingScreen>(lc::cleanId(app.status["paired"][i]["id"].str())));
    }
};

// The book folders, and looking through them again.
class LibraryScreen : public TextScreen {
public:
    std::string title(Panel&) override { return "Library"; }
    std::vector<TextLine> lines(Panel& app) override {
        const Json& st = app.status;
        std::vector<TextLine> out = {
            {"Books", st["books"].str("?") + " (" + humanBytes(st["bytes"].num(-1)) + ")", TEXT}};
        if (st["folders"].size() == 0)
            out.push_back({"", "No book folder yet: bookmanagerd --add-folder, or the admin program.", AMBER});
        for (const auto& f : st["folders"].items()) {
            out.push_back({"", f["path"].str(), TEXT});
            if (!f["exists"].boolean()) out.push_back({"", "    not there", RED});
            else if (f["free"].num(-1) >= 0) out.push_back({"", "    " + humanBytes(f["free"].num()) + " free", DIM});
        }
        return out;
    }
    Hints hints(Panel& app) override {
        Hints h = TextScreen::hints(app);
        h["OK"] = "Rescan";
        return h;
    }
    void press(Panel& app, const std::string& role) override {
        if (role == "OK") {
            Panel* a = &app;
            app.run("Looking through the folders...", [](lc::Client& c) { return c.call("POST", "/admin/rescan"); },
                    [a](const Json& st) { a->toast(st["books"].str("?") + " books"); });
            return;
        }
        TextScreen::press(app, role);
    }
};

// The server itself.
class ServerScreen : public TextScreen {
public:
    std::string title(Panel&) override { return "Server"; }
    std::vector<TextLine> lines(Panel& app) override {
        const Json& st = app.status;
        const Json& site = st["site"];
        std::string account = site["claimed"].boolean()      ? "in your account"
                              : site["registered"].boolean() ? "registered, in no account"
                                                             : "not activated";
        bool hearing = st["hearing"].boolean();
        return {{"Name", st["name"].str(), TEXT},
                {"Shown as", st["nick"].str().empty() ? "(its name)" : st["nick"].str(), TEXT},
                {"Version", st["version"].str(), TEXT},
                {"Address", st["address"].str("?") + ":" + st["port"].str("?"), TEXT},
                {"Up for", humanSeconds(st["uptime"].integer(0)), TEXT},
                {"System", st["os"].str(), TEXT},
                {"Link site", account, site["claimed"].boolean() ? TEXT : AMBER},
                {"Readers", hearing ? "heard" : "NOT heard (UDP 47820)", hearing ? TEXT : RED},
                {"Panel", std::string(VERSION) + " (C++), " + app.clientKind, DIM}};
    }
};

// The server's log, newest at the bottom; it follows while shown.
class LogScreen : public Screen {
public:
    std::string title(Panel&) override { return "Log"; }
    Hints hints(Panel&) override {
        return {{"UP", "Up"}, {"DOWN", "Down"}, {"OK", back_ ? "End" : ""}, {"BACK", "Back"}};
    }
    void press(Panel& app, const std::string& role) override {
        if (role == "UP") back_ = std::min(count_ > shown_ ? count_ - shown_ : 0, back_ + 3);
        else if (role == "DOWN") back_ = back_ > 3 ? back_ - 3 : 0;
        else if (role == "OK") back_ = 0;
        else Screen::press(app, role);
    }
    void update(Panel& app) override {
        if (!app.busy.empty() || monotonic() - asked_ < POLL_SECONDS) return;
        asked_ = monotonic();
        long long start = next_;
        std::weak_ptr<Screen> me = shared_from_this();
        Panel* a = &app;
        app.background([start](lc::Client& c) { return c.call("GET", "/admin/log?from=" + std::to_string(start)); },
                       [me, a](const Json& ans) {
                           auto s = std::static_pointer_cast<LogScreen>(me.lock());
                           if (!s) return;
                           for (const auto& l : ans["lines"].items()) s->lines_.push_back(l.str());
                           while (s->lines_.size() > 300) s->lines_.erase(s->lines_.begin());
                           s->next_ = ans["next"].integer(s->next_);
                           a->dirty = true;
                       });
    }
    void draw(Panel& app, Canvas& d, double top, double bottom) override {
        std::vector<std::string> wrapped;
        for (std::string line : lines_) {
            // "2026-12-11 02:34:00  admin: ..." -> "02:34:00 admin: ..."
            if (line.size() > 20 && line[4] == '-' && line[10] == ' ') {
                std::string rest = line.substr(19);
                rest.erase(0, rest.find_first_not_of(' '));
                line = line.substr(11, 8) + " " + rest;
            }
            for (const auto& w : wrapText(d, line, *app.fonts.mono, WIDTH - 16)) wrapped.push_back(w);
        }
        count_ = wrapped.size();
        shown_ = std::max<size_t>(1, static_cast<size_t>((bottom - top) / 13));
        size_t end = wrapped.size() > back_ ? wrapped.size() - back_ : 0;
        double y = top;
        if (wrapped.empty()) d.text(8, y, "(asking...)", *app.fonts.mono, DIM);
        for (size_t i = end > shown_ ? end - shown_ : 0; i < end; i++) {
            d.text(8, y, wrapped[i], *app.fonts.mono, TEXT);
            y += 13;
        }
    }

private:
    std::vector<std::string> lines_;
    long long next_ = 0;
    size_t back_ = 0, count_ = 0, shown_ = 1;
    double asked_ = 0;
};

// The server not reached, or the panel not paired with it.
class OfflineScreen : public Screen {
public:
    std::string title(Panel& app) override { return app.notPaired ? "Not paired" : "Server not reached"; }
    Hints hints(Panel&) override { return {{"UP", ""}, {"DOWN", ""}, {"OK", "Retry"}, {"BACK", "Sleep"}}; }
    void press(Panel& app, const std::string& role) override {
        if (role == "OK") app.nextPoll = 0;
        else if (role == "BACK") app.sleep();
    }
    void draw(Panel& app, Canvas& d, double top, double bottom) override {
        std::string text;
        if (app.notPaired) {
            text = "This panel is not paired with the server. On the server run:\n  bookmanagerd --admin-token\nthen "
                   "on this Pi:\n  bookpanel --adopt";
        } else {
            text = app.error.empty() ? "Looking for the server..." : app.error;
            text += "\n\nWhere: " + app.where();
        }
        double y = top + 4;
        auto lines = wrapText(d, text, *app.fonts.value, WIDTH - 24);
        for (size_t i = 0; i < lines.size() && i < static_cast<size_t>((bottom - top) / 20); i++) {
            d.text(12, y, lines[i], *app.fonts.value, app.notPaired ? TEXT : AMBER);
            y += 20;
        }
    }
};

// The start: what there is, with its count.
class HomeScreen : public ListScreen {
public:
    struct Item {
        std::string key;
        Row row;
    };
    std::vector<Item> items(Panel& app) {
        const Json& st = app.status;
        std::vector<Item> out;
        const Json& code = st["pairing"];
        if (code.isObject()) {
            std::string n = code["name"].str();
            out.push_back({"code", {"Code for " + (n.empty() ? std::string("a reader") : n), "show", AMBER}});
        }
        size_t readers = st["readers"].size();
        out.push_back({"readers", {"Readers nearby", std::to_string(readers), readers ? ACCENT : DIM}});
        out.push_back({"paired", {"Paired devices", std::to_string(st["paired"].size()), DIM}});
        out.push_back({"library", {"Library", st["books"].str("?") + " books", DIM}});
        const Json& cp = st["codePairing"];
        out.push_back({"codepairing",
                       {"Pairing by the code", cp.isBool() ? (cp.boolean() ? "on" : "off") : "?",
                        cp.boolean() ? GREEN : AMBER}});
        out.push_back({"server", {"Server", st["version"].str(), DIM}});
        out.push_back({"log", {"Log", "", DIM}});
        return out;
    }
    std::vector<Row> rows(Panel& app) override {
        std::vector<Row> out;
        for (auto& i : items(app)) out.push_back(i.row);
        return out;
    }
    Hints hints(Panel& app) override {
        Hints h = ListScreen::hints(app);
        auto it = items(app);
        std::string key = it.empty() ? "" : it[std::min(sel, it.size() - 1)].key;
        h["OK"] = key == "codepairing" ? "Change" : "Open";
        h["BACK"] = "Sleep";
        return h;
    }
    void press(Panel& app, const std::string& role) override {
        if (role == "BACK") {
            app.sleep();
            return;
        }
        ListScreen::press(app, role);
    }
    void open(Panel& app, size_t i) override {
        std::string key = items(app)[i].key;
        if (key == "code") app.showCode();
        else if (key == "readers") app.push(std::make_shared<ReadersScreen>());
        else if (key == "paired") app.push(std::make_shared<PairedScreen>());
        else if (key == "library") app.push(std::make_shared<LibraryScreen>());
        else if (key == "server") app.push(std::make_shared<ServerScreen>());
        else if (key == "log") app.push(std::make_shared<LogScreen>());
        else if (key == "codepairing") {
            bool on = !app.status["codePairing"].boolean();
            Panel* a = &app;
            app.run(std::string("Pairing by the code ") + (on ? "on..." : "off..."),
                    [on](lc::Client& c) {
                        Json body = Json::object();
                        body.set("codePairing", on);
                        return c.call("POST", "/admin/config", &body);
                    },
                    [a](const Json& st) {
                        a->toast(std::string("Code pairing: ") + (st["codePairing"].boolean() ? "on" : "off"));
                    });
        }
    }
};

// ---------------------------------------------------------------- the panel

// The name the server shows this panel by.
std::string clientName() {
    char host[256] = "";
    gethostname(host, sizeof host - 1);
    std::string h = host;
    return "Display HAT panel on " + h.substr(0, h.find('.'));
}

// The client for the state's "server": (client, what it is, own id).
std::tuple<std::shared_ptr<lc::Client>, std::string, std::string> makeClientFor(const lc::PanelState& state,
                                                                               const std::string& settings) {
    std::string where = state.text("server");
    struct stat st;
    if (where == "local" || (where.empty() && !settings.empty() && stat(settings.c_str(), &st) == 0))
        return {std::make_shared<lc::LocalClient>(settings, clientName()), "on this computer", ""};
    return {std::make_shared<lc::RemoteClient>(state, clientName()), "over the network", state.clientId()};
}

// The modification time of path (0 = none).
time_t mtimeOf(const std::string& path) {
    struct stat st;
    return stat(path.c_str(), &st) == 0 ? st.st_mtime : 0;
}

Panel::Panel(Display& hw, lc::PanelState state, const DisplayOptions& dopts, const std::string& settings,
             int sleepAfter, bool useLed, const std::string& buttons)
    : hw(hw), scale(hw.scale()), fonts(hw.scale()), state_(std::move(state)), dopts_(dopts), settings_(settings),
      sleepAfter_(sleepAfter), useLed_(useLed), shared_(std::make_shared<Shared>()), lastInput(monotonic()) {
    makeClient();
    stack.push_back(std::make_shared<HomeScreen>());
    // the worker: the calls one after another
    std::shared_ptr<Shared> sh = shared_;
    std::thread([sh]() {
        for (;;) {
            std::function<void()> job;
            {
                std::unique_lock<std::mutex> g(sh->m);
                sh->cv.wait(g, [&] { return !sh->jobs.empty(); });
                job = std::move(sh->jobs.front());
                sh->jobs.pop_front();
            }
            job();
        }
    }).detach();
    // letter -> role, by where the buttons are
    std::vector<char> order;
    for (char c : buttons)
        if (std::strchr("ABXY", c)) order.push_back(c);
    if (order.size() != 4 || std::set<char>(order.begin(), order.end()).size() != 4) order = {'A', 'B', 'X', 'Y'};
    if (hw.fixedButtons()) order = {'A', 'B', 'X', 'Y'};
    else if (dopts.flip) order = {order[3], order[2], order[1], order[0]};
    for (int i = 0; i < 4; i++) {
        letter_[ROLES[i]] = order[i];
        role_[order[i]] = ROLES[i];
    }
}

void Panel::makeClient() {
    stateMtime_ = mtimeOf(state_.path());
    auto t = makeClientFor(state_, settings_);
    client = std::get<0>(t);
    clientKind = std::get<1>(t);
    ownId = std::get<2>(t);
}

void Panel::reloadState() {
    time_t m = mtimeOf(state_.path());
    if (m && m != stateMtime_) {
        state_ = lc::PanelState(state_.path());
        makeClient();
        notPaired = false;
    }
}

void Panel::background(std::function<Json(lc::Client&)> fn, std::function<void(const Json&)> ok,
                       std::function<void(const lc::AdminError&)> err) {
    std::shared_ptr<lc::Client> c = client;
    std::shared_ptr<Shared> sh = shared_;
    std::lock_guard<std::mutex> g(sh->m);
    sh->jobs.push_back([sh, c, fn, ok, err]() {
        std::function<void()> back;
        try {
            Json r = fn(*c);
            back = [ok, r]() {
                if (ok) ok(r);
            };
        } catch (const lc::AdminError& e) {
            back = [err, e]() {
                if (err) err(e);
            };
        } catch (const std::exception& e) {
            lc::AdminError a(0, e.what());
            back = [err, a]() {
                if (err) err(a);
            };
        }
        std::lock_guard<std::mutex> g2(sh->m);
        sh->done.push_back(back);
    });
    sh->cv.notify_one();
}

void Panel::run(const std::string& words, std::function<Json(lc::Client&)> fn, std::function<void(const Json&)> ok,
                std::function<void(const lc::AdminError&)> err) {
    busy = words;
    dirty = true;
    background(
        fn,
        [this, ok](const Json& r) {
            busy.clear();
            takeStatus(r);
            if (ok) ok(r);
        },
        [this, err](const lc::AdminError& e) {
            busy.clear();
            dirty = true;
            if (e.notPaired) noteError(e);  // (not reached: the next look says so)
            else if (err) err(e);
            else message("Did not work", e.what());
        });
}

void Panel::poll() {
    if (polling_) return;
    polling_ = true;
    reloadState();
    background([](lc::Client& c) { return c.call("GET", "/admin/status"); },
               [this](const Json& st) {
                   polling_ = false;
                   nextPoll = monotonic() + POLL_SECONDS;
                   takeStatus(st);
               },
               [this](const lc::AdminError& e) {
                   polling_ = false;
                   nextPoll = monotonic() + RETRY_SECONDS;
                   noteError(e);
               });
}

void Panel::takeStatus(const Json& st) {
    if (!st.isObject() || !st.has("paired")) return;
    status = st;
    statusAt = monotonic();
    if (!error.empty() || notPaired) {
        error.clear();
        notPaired = false;
        if (dynamic_cast<OfflineScreen*>(stack.back().get())) stack = {std::make_shared<HomeScreen>()};
    }
    checkCode();
    auto copy = stack;
    for (auto& s : copy) s->update(*this);
    dirty = true;
}

void Panel::noteError(const lc::AdminError& e) {
    if (e.notPaired) {
        notPaired = true;
        error = e.what();
    } else if (e.status == 0) {
        error = e.what();
    } else {
        return;
    }
    if (!dynamic_cast<OfflineScreen*>(stack.back().get()))
        stack = {std::make_shared<HomeScreen>(), std::make_shared<OfflineScreen>()};
    dirty = true;
}

void Panel::home() {
    if (!dynamic_cast<OfflineScreen*>(stack.back().get())) stack.resize(1);
    dirty = true;
}

void Panel::message(const std::string& title, const std::string& text) {
    push(std::make_shared<MessageScreen>(title, text));
}

void Panel::wake() {
    lastInput = monotonic();
    if (!screenOn) {
        screenOn = true;
        dirty = true;
        lastImage_.clear();
        hw.backlight(true);
    }
}

void Panel::showCode() {
    if (status["pairing"].isObject()) {
        hiddenCode = {};
        push(std::make_shared<CodeScreen>(status["pairing"]));
    }
}

void Panel::checkCode() {
    const Json& p = status["pairing"];
    auto dropCodes = [this]() {
        std::vector<std::shared_ptr<Screen>> keep;
        for (auto& s : stack)
            if (!dynamic_cast<CodeScreen*>(s.get())) keep.push_back(s);
        stack = keep.empty() ? std::vector<std::shared_ptr<Screen>>{std::make_shared<HomeScreen>()} : keep;
    };
    if (!p.isObject()) {
        if (!shownClient_.empty()) {
            bool paired = false;
            for (const auto& x : status["paired"].items())
                if (lc::cleanId(x["id"].str()) == shownClient_) paired = true;
            dropCodes();
            if (paired) {
                toast(shownName_ + " is paired", GREEN);
                flashGreen();
            } else {
                toast("The code is no longer offered");
            }
            shownClient_.clear();
            shownCode_.clear();
        }
        return;
    }
    std::string client = lc::cleanId(p["client"].str()), code = p["code"].str();
    if (!shownClient_.empty() && (shownClient_ != client || shownCode_ != code)) dropCodes();
    shownClient_ = client;
    shownCode_ = code;
    shownName_ = p["name"].str().empty() ? "The reader" : p["name"].str();
    bool showing = false;
    for (auto& s : stack)
        if (dynamic_cast<CodeScreen*>(s.get())) showing = true;
    if (std::make_pair(client, code) != hiddenCode && !showing) {
        wake();
        if (!dynamic_cast<ConfirmScreen*>(stack.back().get())) push(std::make_shared<CodeScreen>(p));
    }
}

void Panel::doRole(const std::string& role) {
    if (!busy.empty()) return;
    auto s = stack.back();
    Hints h = s->hints(*this);
    if (h[role].empty()) return;
    s->press(*this, role);
    dirty = true;
}

void Panel::readButtons() {
    double now = monotonic();
    std::set<char> held = hw.pressed();
    std::set<char> before;
    for (auto& h : held_) before.insert(h.first);
    if (held != before) dirty = true;  // (the HyperPixel lights the button held)
    for (auto& t : hw.taps()) {
        if (!screenOn) {
            wake();
        } else if (busy.empty()) {
            wake();
            auto s = stack.back();
            s->tap(*this, t.first, t.second);
            dirty = true;
        }
    }
    for (char l : held) {
        if (held_.count(l)) continue;
        held_[l] = now;
        repeat_[l] = now;
        if (!screenOn) {
            // the press that wakes does nothing else
            longDone_.insert(l);
            wake();
            continue;
        }
        wake();
        std::string r = role_[l];
        if (r == "UP" || r == "DOWN" || r == "OK") doRole(r);
    }
    for (auto it = held_.begin(); it != held_.end();) {
        char l = it->first;
        std::string r = role_[l];
        if (!held.count(l)) {
            if (r == "BACK" && !longDone_.count(l) && now - it->second < LONG_PRESS) doRole("BACK");
            longDone_.erase(l);
            it = held_.erase(it);
            continue;
        }
        if (!longDone_.count(l)) {
            if (r == "BACK" && now - it->second >= LONG_PRESS) {
                longDone_.insert(l);
                if (busy.empty()) home();
            } else if ((r == "UP" || r == "DOWN") && now - it->second >= REPEAT_AFTER &&
                       now - repeat_[l] >= REPEAT_EVERY) {
                repeat_[l] = now;
                doRole(r);
            }
        }
        ++it;
    }
}

std::tuple<bool, bool, bool> Panel::ledNow() const {
    double now = monotonic();
    if (status["pairing"].isObject() && error.empty()) return {false, false, static_cast<long>(now * 2) % 2 == 0};
    if (!error.empty() || notPaired) return {true, false, false};
    if (now < greenUntil) return {false, true, false};
    return {false, false, false};
}

double Panel::hint(Canvas& d, const std::string& role, const std::string& words, double y, bool right) {
    if (words.empty()) return right ? WIDTH : 0;
    std::string letter(1, letter_[role]);
    double tw = d.textlength(words, *fonts.small);
    double cx = right ? WIDTH - 13 : 13, tx = right ? cx - 13 - tw : cx + 13;
    d.ellipse(cx - 10, y, cx + 10, y + 20, ACCENT);
    double lw = d.textlength(letter, *fonts.key);
    d.text(cx - lw / 2, y + 3, letter, *fonts.key, BG);
    d.text(tx, y + 2, words, *fonts.small, TEXT);
    return right ? tx : tx + tw;
}

void Panel::statusLine(Canvas& d, double left, double right, double y) {
    double now = monotonic();
    std::string text;
    Rgb c = DIM;
    if (!toastText.empty() && now < toastUntil) {
        text = toastText;
        c = toastColour;
    } else if (!error.empty() || notPaired) {
        text = notPaired ? "not paired" : "not reached";
        c = RED;
    } else if (status["pairing"].isObject() && !dynamic_cast<CodeScreen*>(stack.back().get())) {
        text = "a code is waiting";
        c = AMBER;
    } else if (status.isObject()) {
        text = status["address"].str("?") + ":" + status["port"].str("?");
    }
    if (text.empty()) return;
    // centred when it fits there, else in the room between the two
    double room = right - left - 16;
    text = fitText(d, text, *fonts.small, room);
    double tw = d.textlength(text, *fonts.small);
    double x = (WIDTH - tw) / 2;
    if (x < left + 8 || x + tw > right - 8) x = left + 8 + (room - tw) / 2;
    d.text(x, y, text, *fonts.small, c);
}

void Panel::drawBusy(Canvas& d) {
    d.roundedRectangle(20, 80, WIDTH - 20, 170, 10, &PANEL, &ACCENT, 2);
    auto lines = wrapText(d, busy, *fonts.body, WIDTH - 60);
    double y = 92;
    for (size_t i = 0; i < lines.size() && i < 2; i++) {
        double tw = d.textlength(lines[i], *fonts.body);
        d.text((WIDTH - tw) / 2, y, lines[i], *fonts.body, TEXT);
        y += 22;
    }
    int n = static_cast<int>(monotonic() * 6) % 8;
    for (int i = 0; i < 8; i++) {
        double x = WIDTH / 2 - 42 + i * 12;
        d.ellipse(x, 148, x + 7, 155, i == n ? ACCENT : DIM);
    }
}

Image Panel::render(Hints& hints) {
    Image img(WIDTH * scale, HEIGHT * scale, BG);
    Canvas d(img, scale);
    auto screen = stack.back();
    hints = screen->hints(*this);
    if (!busy.empty()) hints = {{"UP", ""}, {"DOWN", ""}, {"OK", ""}, {"BACK", ""}};
    bool corners = hw.hintsInFrame();
    if (corners) {
        hint(d, "UP", hints["UP"], 3, false);
        hint(d, "OK", hints["OK"], 3, true);
    }
    d.text(10, 25, fitText(d, screen->title(*this), *fonts.title, WIDTH - 20), *fonts.title, TEXT);
    d.hline(10, WIDTH - 10, 50, PANEL);
    screen->draw(*this, d, 56, corners ? HEIGHT - 28 : HEIGHT - 6);
    if (corners) {
        d.rectangle(0, HEIGHT - 26, WIDTH, HEIGHT, BG);
        double left = hint(d, "DOWN", hints["DOWN"], HEIGHT - 23, false);
        double right = hint(d, "BACK", hints["BACK"], HEIGHT - 23, true);
        statusLine(d, left, right, HEIGHT - 21);
    } else {
        statusLine(d, 0, WIDTH, 5);
    }
    if (!busy.empty()) drawBusy(d);
    return img;
}

void Panel::loop() {
    std::tuple<bool, bool, bool> lastLed{true, true, true};
    long lastTick = 0;
    bool ledSet = false;
    while (!g_stop) {
        double now = monotonic();
        readButtons();
        for (;;) {
            std::function<void()> back;
            {
                std::lock_guard<std::mutex> g(shared_->m);
                if (shared_->done.empty()) break;
                back = std::move(shared_->done.front());
                shared_->done.pop_front();
            }
            back();
            dirty = true;
        }
        if (now >= nextPoll && busy.empty()) poll();
        if (screenOn && sleepAfter_ > 0 && now - lastInput > sleepAfter_ && !status["pairing"].isObject()) sleep();
        // what changes with time: the code's seconds, the busy mark, a toast
        long tick = static_cast<long>(now * 4);
        if (tick != lastTick) {
            lastTick = tick;
            if (!busy.empty() || dynamic_cast<CodeScreen*>(stack.back().get()) || !toastText.empty()) dirty = true;
            if (!toastText.empty() && now >= toastUntil) toastText.clear();
        }
        if (dirty && screenOn) {
            dirty = false;
            Hints hints;
            Image img = render(hints);
            std::set<std::string> heldRoles;
            for (auto& h : held_) heldRoles.insert(role_[h.first]);
            std::string extra;
            for (auto& h : hints) extra += h.first + "=" + h.second + ";";
            for (auto& r : heldRoles) extra += r + ",";
            if (img.px != lastImage_ || extra != lastExtra_) {
                lastImage_ = img.px;
                lastExtra_ = extra;
                hw.show(img, hints, heldRoles);
            }
        }
        auto led = useLed_ ? ledNow() : std::make_tuple(false, false, false);
        if (!ledSet || led != lastLed) {
            ledSet = true;
            lastLed = led;
            hw.led(std::get<0>(led), std::get<1>(led), std::get<2>(led));
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
    }
}

void Panel::close() {
    try {
        hw.show(Image(WIDTH * scale, HEIGHT * scale, BLACK), {}, {});
        hw.backlight(false);
        hw.led(false, false, false);
    } catch (...) {
    }
}

// ------------------------------------------------------------------ main

// ~/.config (or $XDG_CONFIG_HOME) + rest.
std::string configPath(const std::string& rest) {
    const char* x = std::getenv("XDG_CONFIG_HOME");
    std::string base = x && *x ? x : std::string(std::getenv("HOME") ? std::getenv("HOME") : ".") + "/.config";
    return base + "/" + rest;
}

// A line read from the terminal without showing it.
std::string readSecret(const char* prompt) {
    std::fprintf(stderr, "%s", prompt);
    std::fflush(stderr);
    termios old{};
    bool tty = isatty(0) && tcgetattr(0, &old) == 0;
    if (tty) {
        termios quiet = old;
        quiet.c_lflag &= ~static_cast<tcflag_t>(ECHO);
        tcsetattr(0, TCSANOW, &quiet);
    }
    char buf[256] = "";
    if (!std::fgets(buf, sizeof buf, stdin)) buf[0] = '\0';
    if (tty) {
        tcsetattr(0, TCSANOW, &old);
        std::fprintf(stderr, "\n");
    }
    std::string s = buf;
    while (!s.empty() && (s.back() == '\n' || s.back() == '\r' || s.back() == ' ')) s.pop_back();
    while (!s.empty() && s.front() == ' ') s.erase(0, 1);
    return s;
}

const char* USAGE =
    "bookpanel - bookmanagerd on a Display HAT Mini or a HyperPixel 4 (the C++ build)\n"
    "\n"
    "  bookpanel                          run (as a service: install.sh)\n"
    "  bookpanel --adopt [ADDRESS]        pair with a server on the network by its admin token\n"
    "                                     (asked for, never shown); ADDRESS: its address, else the one heard\n"
    "  bookpanel --check                  ask the server once and say how it is\n"
    "  bookpanel --forget                 forget the pairing with the server\n"
    "Kept in ~/.config/bookpanel/panel.json:\n"
    "  --server local|auto|ADDRESS        where the server is\n"
    "  --settings FILE                    the server's settings (local)\n"
    "  --display auto|hat|hyperpixel      looked for (auto), or taken as named\n"
    "  --flip on|off                      the HAT turned the other way round\n"
    "  --rotate 90|270                    the HyperPixel's picture turned\n"
    "  --touchrotate same|0|90|180|270    its touches\n"
    "  --sleep SECONDS                    the screen off after that long untouched, 0 never (120)\n"
    "  --led on|off                       the HAT's LED used\n"
    "Other:\n"
    "  --state FILE                       the panel's own settings file\n"
    "  --sim [PNG]                        no display: the screen to PNG, keys a b x y (Y: Y held), q\n"
    "  --sim-display hat|hyperpixel       which display --sim stands for\n"
    "  --version\n";

}  // namespace

int main(int argc, char** argv) {
    std::map<std::string, std::string> opt;
    bool adopt = false, check = false, forget = false, sim = false;
    std::string adoptAddress, simPng = "/tmp/bookpanel.png";
    const std::set<std::string> valued = {"--server", "--settings", "--display", "--flip", "--rotate", "--touchrotate",
                                          "--sleep", "--led", "--state", "--sim-display", "--sim-script", "--sim-frames"};
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        auto next = [&]() -> std::string {
            if (i + 1 >= argc) {
                std::fprintf(stderr, "bookpanel: %s wants a value\n", a.c_str());
                std::exit(2);
            }
            return argv[++i];
        };
        if (a == "-h" || a == "--help") {
            std::printf("%s", USAGE);
            return 0;
        } else if (a == "--version") {
            std::printf("bookpanel %s (C++)\n", VERSION);
            return 0;
        } else if (a == "--adopt") {
            adopt = true;
            if (i + 1 < argc && argv[i + 1][0] != '-') adoptAddress = argv[++i];
        } else if (a == "--check") {
            check = true;
        } else if (a == "--forget") {
            forget = true;
        } else if (a == "--sim") {
            sim = true;
            if (i + 1 < argc && argv[i + 1][0] != '-') simPng = argv[++i];
        } else if (valued.count(a)) {
            opt[a] = next();
        } else {
            std::fprintf(stderr, "bookpanel: %s is not an option (--help)\n", a.c_str());
            return 2;
        }
    }
    auto bad = [](const std::string& o, const std::string& v, std::initializer_list<const char*> ok) {
        for (const char* k : ok)
            if (v == k) return false;
        std::fprintf(stderr, "bookpanel: %s %s - not one of its values (--help)\n", o.c_str(), v.c_str());
        return true;
    };
    if ((opt.count("--display") && bad("--display", opt["--display"], {"auto", "hat", "hyperpixel"})) ||
        (opt.count("--flip") && bad("--flip", opt["--flip"], {"on", "off"})) ||
        (opt.count("--led") && bad("--led", opt["--led"], {"on", "off"})) ||
        (opt.count("--rotate") && bad("--rotate", opt["--rotate"], {"90", "270"})) ||
        (opt.count("--touchrotate") && bad("--touchrotate", opt["--touchrotate"], {"same", "0", "90", "180", "270"})) ||
        (opt.count("--sim-display") && bad("--sim-display", opt["--sim-display"], {"hat", "hyperpixel"})))
        return 2;

    std::string why = lc::selfTest();
    if (!why.empty()) {
        std::fprintf(stderr, "bookpanel: the link's hashes are wrong here (%s) - nothing is sent\n", why.c_str());
        return 2;
    }

    lc::PanelState state(opt.count("--state") ? opt["--state"] : configPath("bookpanel/panel.json"));
    bool changed = false;
    // (looked for with find: operator[] would add what is not there)
    auto keep = [&](const char* o, const char* name, char kind) {
        auto it = opt.find(o);
        if (it == opt.end()) return;
        const std::string& v = it->second;
        if (kind == 'b') state.set(name, Json(v == "on"));
        else if (kind == 'i') state.set(name, Json(std::atoi(v.c_str())));
        else state.set(name, Json(v));
        changed = true;
    };
    keep("--server", "server", 's');
    keep("--settings", "settings", 's');
    keep("--display", "display", 's');
    keep("--flip", "flip", 'b');
    keep("--rotate", "rotate", 'i');
    keep("--touchrotate", "touchrotate", 's');
    keep("--sleep", "sleep", 'i');
    keep("--led", "led", 'b');
    if (forget) {
        state.erase("token");
        state.erase("serverId");
        changed = true;
        std::printf("the pairing is forgotten here (the server keeps it until it is ended there)\n");
    }
    if (changed) {
        try {
            state.save();
        } catch (const std::exception& e) {
            std::fprintf(stderr, "bookpanel: %s\n", e.what());
            return 1;
        }
    }
    DisplayOptions dopts;
    dopts.display = state.text("display").empty() ? "auto" : state.text("display");
    dopts.flip = state.get("flip").boolean(false);
    dopts.rotate = static_cast<int>(state.get("rotate").integer(90));
    dopts.touchrotate = state.text("touchrotate").empty() ? "same" : state.text("touchrotate");
    int sleepAfter = static_cast<int>(state.get("sleep").integer(120));
    bool useLed = state.get("led").boolean(true);
    std::string settings = state.text("settings").empty() ? configPath("bookmanagerd/bookmanagerd.json")
                                                          : state.text("settings");

    if (adopt) {
        std::string token = readSecret("The server's admin token (bookmanagerd --admin-token shows it): ");
        if (!lc::isNonce(token)) {
            std::fprintf(stderr, "that is not an admin token (32 hex digits)\n");
            return 1;
        }
        std::string srv = state.text("server");
        if (srv == "local" || (adoptAddress.empty() && srv.empty())) state.set("server", "auto");
        lc::RemoteClient client(state, clientName());
        try {
            std::string name = client.adopt(token, adoptAddress);
            std::printf("paired with %s (%s) - the panel manages it now\n", name.c_str(), client.where().c_str());
        } catch (const lc::AdminError& e) {
            std::fprintf(stderr, "not paired: %s\n", e.what());
            return 1;
        }
        return 0;
    }

    if (check) {
        auto t = makeClientFor(state, settings);
        try {
            Json st = std::get<0>(t)->call("GET", "/admin/status");
            std::printf("%s (%s) at %s, %s - %s books, %zu paired, %zu readers heard, pairing by the code %s\n",
                        nameOf(st).c_str(), st["version"].str().c_str(), std::get<0>(t)->where().c_str(),
                        std::get<1>(t).c_str(), st["books"].str("?").c_str(), st["paired"].size(),
                        st["readers"].size(), st["codePairing"].boolean() ? "on" : "off");
        } catch (const lc::AdminError& e) {
            std::printf("%s: %s\n", e.notPaired ? "not paired" : "not reached", e.what());
            return 1;
        }
        return 0;
    }

    std::unique_ptr<Display> hw;
    try {
        if (sim) {
            std::vector<std::string> script;
            bool scripted = opt.count("--sim-script") > 0;
            std::string s = scripted ? opt.at("--sim-script") : "";
            for (size_t p = 0; scripted && p <= s.size();) {
                size_t c = s.find(',', p);
                script.push_back(s.substr(p, c == std::string::npos ? std::string::npos : c - p));
                if (c == std::string::npos) break;
                p = c + 1;
            }
            hw = makeSimulation(simPng, script, scripted, opt.count("--sim-frames") ? opt.at("--sim-frames") : "",
                                opt.count("--sim-display") ? opt["--sim-display"] : "hat");
            if (!scripted)
                std::printf("bookpanel: the screen is in %s; keys a b x y (Y: Y held), q quits\n", simPng.c_str());
        } else {
            hw = findDisplay(dopts);
        }
    } catch (const NoDisplay& e) {
        std::string w = e.what();
        size_t p = 0;
        while ((p = w.find('\n', p)) != std::string::npos) {
            w.replace(p, 1, "\n  ");
            p += 3;
        }
        std::fprintf(stderr,
                     "bookpanel: display not found - neither a Display HAT Mini nor a HyperPixel 4 can be used "
                     "here:\n  %s\n",
                     w.c_str());
        return EXIT_NO_DISPLAY;
    } catch (const DisplayBusy& e) {
        std::fprintf(stderr, "bookpanel: %s\n", e.what());
        return EXIT_DISPLAY_BUSY;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "bookpanel: %s\n", e.what());
        return 1;
    }
    if (!sim) {
        std::string where = state.text("server");
        struct stat st;
        bool local = where == "local" || (where.empty() && stat(settings.c_str(), &st) == 0);
        std::printf("bookpanel %s (C++): %s, the server %s\n", VERSION, hw->name().c_str(),
                    local ? "on this computer" : "over the network");
        std::fflush(stdout);
    }

    struct sigaction sa {};
    sa.sa_handler = [](int) { g_stop = true; };
    sigaction(SIGTERM, &sa, nullptr);
    sigaction(SIGINT, &sa, nullptr);
    signal(SIGPIPE, SIG_IGN);

    int code = 0;
    try {
        Panel panel(*hw, state, dopts, settings, sleepAfter, useLed, state.text("buttons"));
        try {
            panel.loop();
        } catch (const SimulationEnd&) {
        } catch (const DisplayBusy& e) {
            std::fprintf(stderr, "bookpanel: %s\n", e.what());
            code = EXIT_DISPLAY_BUSY;
        }
        panel.close();
    } catch (const std::exception& e) {
        std::fprintf(stderr, "bookpanel: %s\n", e.what());
        code = 1;
    }
    hw.reset();
    // (the worker may be inside a call: it is not waited for)
    std::fflush(stdout);
    std::_Exit(code);
}
