# Ending a pairing from either end - a proposal

The owner, 2026-12-08 06:21, after the case below: "readers should be
able to unlink as well as link and that server should handle it
properly". A proposal only: what a reader sees is the link's protocol,
epubunum's notes/Link-protocol.md, where this is decided. Nothing is
built yet.

## 1. What happened (2026-12-08, seen)

- 05:49:56 the admin program ended the NVIDIA SHIELD's pairing with the
  Mac's bookmanagerd ("admin: BookManager Admin on MONSTER ended the
  pairing of 5f458d09-..."). The server dropped the token. Nothing told
  the reader.
- The reader kept the token and went on listing the Mac's books. After a
  restart it showed "Mac mini library - paired - could not be checked":
  the server's /info for its id answers "paired": false and gives no
  proof. Its books were "Unavailable".
- It never paired again: not by ticket (both were in the account by then,
  05:53), and it showed no pairing dialog, so it announced nothing and the
  server could not ask it either (a server asks only readers it hears).
- The only way back was the reader's storage cleared on the SHIELD (every
  pairing and every cached book gone); it then paired with the Pi and the
  Mac by itself, through the account. "Everything fine again" (06:21).

## 2. A reader ends its pairing

A reader can ask to pair; it cannot ask to stop. Proposed:

- The reader offers "Forget this BookManager" (its list of BookManagers).
- It calls the server, signed like any call of the pairing (link 2: the
  session; link 1: X-Link-Token):

      POST /pair/end

  The server drops the pairing the call was made with - that one, never
  another: the token names it, nothing in the call does. Answer
  {"ok":true}; logged ("pairing: <name> (<id>) ended its pairing").
- The reader drops its token whatever the answer: a server that is off,
  gone or no longer knows it has nothing to keep. The server's side of a
  pairing it was not told of stays until the owner ends it (the Devices
  tab shows when each last called).
- An admin program may end its own pairing the same way.
- Not /bye: this server answers /bye "ok" and does nothing (README,
  "Not yet known": no reader has called it). What /bye means in the
  protocol decides whether it could carry this; a call of its own says
  what it does.

## 3. A server ends a pairing - the reader finds out

The server cannot tell a reader: it hears a reader only while its link
panel is open, and a reader takes calls only then. So the reader learns
it at its next call, and must act on it:

- /info?client=ID&nonce=N answers "paired": false, or a call answers 401
  "not paired" (the token is not the server's any more): the reader drops
  the token, shows that server's books as not available, and pairs again
  - by ticket when it and the server are in the same account (the server
  checks the ticket with the link site), else by its pairing dialog,
  which announces it, so the owner can ask it from the Devices tab.
- "Could not be checked" is for a proof that is wrong or missing while
  the server says "paired": true - not for "paired": false.
- Never in a loop: a ticket refused, or a server that keeps saying "not
  paired" right after a pairing, stops at the dialog.

## 4. Signing out of the account

A reader that signs out of the link site (the Steam reader did, 2026-12-06,
and forgot its Pi pairing with it): which pairings go with it - those made
by ticket only, or all? notes/code-only.md 7, question 3, asks the same of
a reader removed from the account on the site.

## 5. This server's part

- POST /pair/end (once the protocol has it): the calling pairing dropped;
  never an admin token's own (ADMIN_TOKEN_ID) or the command line's
  (LOCAL_CONTROL_ID) - those are ended by --no-admin-token and by nothing.
- 401 "not paired" and /info "paired": false as today (they are what the
  reader acts on).
- The admin program's "End its pairing": its confirmation says the reader
  is not told, and will show the server's books as not available until it
  pairs again.

## 6. Open

1. The call's name and form - epubunum's to decide (Link-protocol.md).
2. Which reader was on the SHIELD (epubunum's Android reader?), and which
   readers get section 3 first.
3. Section 4's question.
