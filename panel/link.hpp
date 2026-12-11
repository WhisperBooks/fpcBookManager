// link.hpp - the panel's calls to bookmanagerd: /info and everything under
// /admin/ (notes/Admin-protocol.md), as the admin program and the command
// line make them:
//
// - LOCAL (the server on this computer, as its user): the command line's
//   token from the server's settings file, sent as X-Link-Token to
//   127.0.0.1 only - after /info?control=N answered the proof only that
//   server can make.
// - REMOTE: link 2. Paired once by the admin token, proved and never sent
//   (POST /admin/adopt); the server proves the pairing, bound to the
//   address called, before every session; each call is signed, a body
//   named in the address.
//
// No token, admin token or pairing code is ever logged or printed here.
#pragma once

#include <map>
#include <mutex>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#include "json.hpp"

namespace lc {

// The link's ports.
constexpr int LINK_HTTP_PORT = 47821;
// How many ports from LINK_HTTP_PORT a server may listen on.
constexpr int LINK_HTTP_PORTS = 10;
// The UDP port of the announcements.
constexpr int LINK_DISCOVERY_PORT = 47820;
// The first build of bookmanagerd that proves itself (delivery 28).
constexpr int SERVER_BUILD_MIN = 28;
// How long a call may take, s.
constexpr double TIMEOUT = 4.0;
// ... one that makes the server ask a reader.
constexpr double TIMEOUT_READER = 12.0;

// A call that did not work: the server's words, or what went wrong.
class AdminError : public std::runtime_error {
public:
    // An error with its HTTP status (0 = the server was not reached).
    AdminError(int status, const std::string& text) : std::runtime_error(text), status(status) {}
    // 0 not reached, 401 not paired, 403 not allowed, 404 no such thing.
    int status;
    // Whether it says the panel is not paired.
    bool notPaired = false;
};

// An AdminError saying the server holds no pairing with the panel.
AdminError notPaired(const std::string& text);

// HMAC-SHA256 as the link writes it.
std::string hmacHex(const std::string& key, const std::string& text);
// A nonce or token: 32 lower-case hex digits of the system's randomness.
std::string newNonce();
// A new install id (a UUID, version 4).
std::string newUuid();
// Whether text is 32 hex digits.
bool isNonce(const std::string& text);
// An id as it is kept and compared: lower case, no braces, trimmed.
std::string cleanId(const std::string& text);
// A value for an address's query, as uLinkCommon.UrlEncode makes it.
std::string urlEncode(const std::string& text);
// A call's target as both ends sign it: %XX made its byte, '+' kept.
std::string linkUnescape(const std::string& target);
// /info's proof (12a).
std::string serverProof(const std::string& token, const std::string& sid, const std::string& cid,
                        const std::string& nonce, const std::string& address);
// A link 2 call's proof (12b).
std::string callProof(const std::string& token, const std::string& session, const std::string& nonce,
                      const std::string& method, const std::string& target);
// What /admin/adopt answers (12c).
std::string pairedProof(const std::string& token, const std::string& nonce);
// The proof that the admin token is held.
std::string adminProof(const std::string& adminToken, const std::string& sid, const std::string& cid,
                       const std::string& nonce);
// The pairing's token both ends make from the admin token.
std::string adminPairingToken(const std::string& adminToken, const std::string& sid, const std::string& cid);
// The command line's proof of the server on 127.0.0.1.
std::string controlProof(const std::string& localToken, const std::string& sid, const std::string& nonce,
                         const std::string& address);
// The proofs against the protocol's test vectors: "" when right, else what failed.
std::string selfTest();
// The build of "0.0.28" (-1 = not one).
int buildOf(const std::string& version);
// Why /info's answer is not a server the panel can manage ("" = it is).
std::string fits(const Json& info, const std::string& serverId = "");

// One HTTP call's answer.
struct Answer {
    // Its status.
    int status = 0;
    // Its JSON object (null when it was none).
    Json obj;
};

// One call as it is. Throws AdminError(0) when nothing answered.
Answer httpCall(const std::string& host, int port, const std::string& method, const std::string& target,
                const std::vector<std::pair<std::string, std::string>>& headers, const std::string* body,
                double timeout = TIMEOUT);
// The answer as a call takes it: the object when 200 and not ok false.
Json checked(const std::string& host, int port, const Answer& a);
// host as an IPv4 address in digits ("" = not found).
std::string resolveIpv4(const std::string& host);
// "host[:port]" taken apart (port 0 = none).
std::pair<std::string, int> splitAddress(const std::string& text);

// A server heard announcing itself.
struct Heard {
    // Its address, HTTP port and name.
    std::string address;
    int port = 0;
    std::string name;
};
// The announcements on UDP 47820 for a while: id -> where. Stops at once
// when wantId is heard.
std::map<std::string, Heard> listenForServers(double seconds, const std::string& wantId = "");
// A BookManager at host (port, else 47821 - 47830): its port (0 = none),
// and its /info into info.
int findServerPort(const std::string& host, int port, const std::string& clientName, Json& info);

// The panel's own settings and pairing: one JSON file, its owner's only,
// written beside itself and renamed over it.
class PanelState {
public:
    // The state at path (read when it is there; an id made once).
    explicit PanelState(const std::string& path);
    // Where it is kept.
    const std::string& path() const { return path_; }
    // This panel's install id.
    std::string clientId() const;
    // A value.
    const Json& get(const std::string& name) const { return data_[name]; }
    // A value as text ("" when none).
    std::string text(const std::string& name) const { return data_[name].str(); }
    // A value changed (saved by save).
    void set(const std::string& name, const Json& value) { data_.set(name, value); }
    // A value taken away.
    void erase(const std::string& name) { data_.erase(name); }
    // Written, mode 600.
    void save() const;

private:
    // Where it is kept, and its values.
    std::string path_;
    Json data_ = Json::object();
};

// A way to the server.
class Client {
public:
    virtual ~Client() = default;
    // One /admin/ call; the answer's object. Throws AdminError.
    virtual Json call(const std::string& method, const std::string& path, const Json* body = nullptr,
                      double timeout = TIMEOUT) = 0;
    // Where the server is, for the screen.
    virtual std::string where() const = 0;
};

// The server on this computer, by the command line's token.
class LocalClient : public Client {
public:
    // A client for the server whose settings are at settingsPath.
    LocalClient(const std::string& settingsPath, const std::string& clientName);
    Json call(const std::string& method, const std::string& path, const Json* body = nullptr,
              double timeout = TIMEOUT) override;
    std::string where() const override;
    // Finds the server and has it prove it is the one of the settings.
    Json connect();

private:
    // The settings read again.
    void read();
    // The settings file, the name sent.
    std::string settings_, name_;
    // The settings' id, token and ports.
    std::string id_, token_;
    std::vector<int> ports_;
    // The port the server proved itself on (0 = not found yet).
    int port_ = 0;
    // Guards port_ (where() is asked from the screen's thread).
    mutable std::mutex lock_;
};

// A server on the network, by a pairing made from its admin token.
class RemoteClient : public Client {
public:
    // A client for the server named in state.
    RemoteClient(PanelState state, const std::string& clientName);
    Json call(const std::string& method, const std::string& path, const Json* body = nullptr,
              double timeout = TIMEOUT) override;
    std::string where() const override;
    // Pairs the panel as admin by the admin token (never sent); the
    // server's name. The state is saved. Throws AdminError.
    std::string adopt(const std::string& adminToken, const std::string& address);

private:
    // The server's address found (configured, else heard): its /info when
    // that was asked on the way.
    Json locate();
    // The server proves our pairing; the session kept.
    Json prove();
    // One signed call as it is.
    Answer send(const std::string& method, const std::string& target, const std::string* body, double timeout);
    // The panel's state, the name sent.
    PanelState state_;
    std::string name_;
    // The address called (IPv4 digits, "" = not found) and port; the session.
    std::string host_;
    int port_ = 0;
    std::string session_;
    // Guards host_ and port_.
    mutable std::mutex lock_;
};

}  // namespace lc
