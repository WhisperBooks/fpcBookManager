// json.hpp - a small JSON value: parsed, looked into, written. Enough for
// the server's answers, its settings file and the panel's own state; keys
// keep their order.
#pragma once

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

// One JSON value.
class Json {
public:
    // What it is.
    enum Type { Null, Bool, Number, String, Array, Object };

    // null.
    Json() = default;
    // true or false.
    Json(bool v) : type_(Bool), b_(v) {}
    // A number.
    Json(double v) : type_(Number), n_(v) {}
    // A number.
    Json(int v) : type_(Number), n_(v) {}
    // A number.
    Json(long long v) : type_(Number), n_(static_cast<double>(v)) {}
    // A string.
    Json(const std::string& v) : type_(String), s_(v) {}
    // A string.
    Json(const char* v) : type_(String), s_(v) {}

    // An empty object.
    static Json object();
    // An empty array.
    static Json array();
    // text parsed; ok false (and null) when it is not JSON.
    static Json parse(const std::string& text, bool* ok = nullptr);

    // What it is.
    Type type() const { return type_; }
    // Whether it is null.
    bool isNull() const { return type_ == Null; }
    // Whether it is an object.
    bool isObject() const { return type_ == Object; }
    // Whether it is an array.
    bool isArray() const { return type_ == Array; }
    // Whether it is a string.
    bool isString() const { return type_ == String; }
    // Whether it is a number.
    bool isNumber() const { return type_ == Number; }
    // Whether it is a boolean.
    bool isBool() const { return type_ == Bool; }

    // The member key of an object (a null when there is none).
    const Json& operator[](const std::string& key) const;
    // The item i of an array (a null when there is none).
    const Json& operator[](size_t i) const;
    // Whether an object has key.
    bool has(const std::string& key) const;
    // How many items or members.
    size_t size() const;
    // The array's items.
    const std::vector<Json>& items() const { return a_; }
    // The object's members.
    const std::vector<std::pair<std::string, Json>>& members() const { return o_; }

    // The value as text: a string itself, a number written, else def.
    std::string str(const std::string& def = "") const;
    // The value as a number (a number, or a string of one), else def.
    double num(double def = 0) const;
    // The value as an integer, else def.
    long long integer(long long def = 0) const;
    // The value as a boolean (only a boolean), else def.
    bool boolean(bool def = false) const;
    // Whether it is "true" as a value is in a condition: not null, not
    // false, not 0, not "", not empty.
    bool truthy() const;

    // An object's member key set to v (added at the end when new).
    Json& set(const std::string& key, const Json& v);
    // An object's member key taken away.
    void erase(const std::string& key);
    // v added to an array.
    Json& push(const Json& v);

    // Written: compact (indent < 0) or indented by that many blanks.
    std::string dump(int indent = -1) const;

private:
    // What it is.
    Type type_ = Null;
    // Its value, by what it is.
    bool b_ = false;
    double n_ = 0;
    std::string s_;
    std::vector<Json> a_;
    std::vector<std::pair<std::string, Json>> o_;

    // Written into out at depth.
    void write(std::string& out, int indent, int depth) const;
};
