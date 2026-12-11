// sha256.hpp - SHA-256 and HMAC-SHA256, as the link writes them: 64
// lower-case hex digits.
#pragma once

#include <string>

// The SHA-256 of data's bytes, in hex.
std::string sha256Hex(const std::string& data);

// HMAC-SHA256 of text under key (both their bytes), in hex.
std::string hmacSha256Hex(const std::string& key, const std::string& text);
