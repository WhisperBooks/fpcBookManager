# Code only: a reader paired through the link site

A PROPOSAL (the owner's question, 2026-12-02): a TV, or any other reader,
shows one code; its owner enters it at link.epubunum.com; the reader is
then paired with every BookManager of the account, with nothing typed on
the reader and no visit to BookManager or to the admin program.

Nothing here is decided and nothing is built. What exists today is said
to exist; everything else is "would".

## 1. What the owner sees

1. On the reader: "Get books from BookManager". The screen shows a code
   (`ABCD-EFGH`), the site's address, and a QR code of an address that
   has the code in it.
2. On a phone or a computer: link.epubunum.com, signed in, the code
   entered (or the QR code scanned), "Yes, add it".
3. On the reader: the screen closes by itself; the books of every
   BookManager of the account that is on this network are there.

Later, a BookManager added to the account, or met on another network of
the same owner, is paired without anything shown at all.

Today, for comparison: a 6-digit code for each reader and each
BookManager, shown on one and typed on the other - on a TV with a remote,
or from the admin program's Devices tab.

## 2. Why it needs an account

The site answers one question: "are these two installations of the same
owner?" It can only answer for installations an account has. So:

- the owner has an account at the link site;
- each BookManager is in it (a server without a screen: an activation
  key; a program with a screen: its own code) - as now;
- each reader joins it by the code of step 1.

## 3. The calls - all of them exist

The link site (epubunum's web/link/api, POST with JSON):

| Call | Who | What |
|---|---|---|
| register.php | the reader, once | makes its install id known (the id it uses on the link); gets its key, once |
| code.php | the reader | a code to show, `url` for the QR code, `site`, `expires_in`, `interval` |
| status.php | the reader, every `interval` s | `claimed` true once the owner entered the code; then `installs`: the account's other installations (install_id, app, label, os) |
| ticket.php | the reader | a ticket for ONE of those installations (`server` = its install id); once only, short-lived |
| check.php | BookManager | shows the ticket; the site says who the client is, or refuses |
| release.php | the reader | "Sign out": leaves the account |

BookManager, on the network:

    POST /pair/ticket?client=<the reader's id>&ticket=<the ticket>
      -> {"ok":true,"token":"<32 hex>"}

/info says whether a BookManager takes tickets: `"ticket":true`.

The order, once the reader is claimed:

1. `status.php` - the account's installations.
2. For each BookManager the reader hears on the network (Bonjour, UDP or
   a typed address - section 5) whose id is among them, whose /info says
   `"ticket":true`, and for which it has no token: `ticket.php`, then
   that BookManager's `/pair/ticket`.
3. The token is kept under the BookManager's ID
   (`notes/Link-id-proposal.md`), and used as any token is. From here on
   neither side needs the site.

Step 2 is done again whenever a BookManager without a token is heard: no
screen, no code.

## 4. What changes where

**This server (bookmanagerd): nothing.** /pair/ticket is built and is how
the admin program pairs (seen working). The role comes from the site's
word for the client's app: `BookManagerAdmin` manages, anything else
reads books and nothing more. A reader therefore gets the reader's role
whatever it says of itself.

**Each reader** (ReaderTVOS, ReaderVega, the Delphi EpubReader on
Android, iOS and the desktop):
- an install id and the site's key, kept (the key is a secret: with the
  tokens, never in a log);
- the code screen: code, site, QR code, the waiting, "Cancel";
- the calls of section 3, over HTTPS;
- "Sign out of the link site" somewhere in its settings;
- the present panel kept as the other way in (section 6).

**The Delphi BookManager:** epubunum's protocol note gives its
/pair/ticket as "EpubBuilder only; 404 elsewhere". It would take a
ticket from a reader too, and give it the reader's rights.

**The link site:** nothing for the above. Perhaps: what the page says
when the code is a reader's ("This Apple TV will read the books of your
BookManagers"); the app names of the readers in its list.

**The protocol** (epubunum's notes/Link-protocol.md): a section for this,
beside 6 (the code) and 6a (the reader that asks).

## 5. What the site does not do

- **It does not say where a BookManager is.** The reader still finds it
  on the network: Bonjour (Apple), UDP announcements (Android, desktop),
  a typed address (Vega). The site knows ids, not addresses. It COULD
  carry a last address for each BookManager - a new call, a new column,
  and a question of what an owner wants a site to know of his network.
  It would spare Vega the typed address. Not part of this proposal.
- **It is not in the path of a book.** Once paired, the books go from
  BookManager to the reader on the local network, as now.
- **It does not pair across accounts.** A guest's reader is paired by
  the 6-digit code.

## 6. What stays

The 6-digit code, both ways round (the protocol's 6 and 6a), stays:

- a network without internet, or a day the site is down;
- an owner who wants no account;
- a guest's device.

A reader would offer the site's code first and "pair by a code on this
network" second - or the other way round for an owner with no account:
his choice, to be asked.

## 7. Open questions

1. A reader with no account that hears a BookManager: which way in does
   its screen offer first?
2. tvOS, Vega and Android TV: is a QR code enough, with the code beside
   it for a computer?
3. A reader released from the account ("Sign out", or removed on the
   site): do its tokens end? Today a token lives until BookManager ends
   the pairing. The site could be asked by BookManager now and then
   (status.php lists the account's installations) and a pairing made by
   ticket ended when its client has left. Not built anywhere.
4. Rate limits: ticket.php and code.php answer 429 when asked too often.
   A reader that hears six BookManagers asks for six tickets at once.
5. Vega: a React Native app's HTTPS to the site - not looked at.
6. How much of this is one delivery: ReaderTVOS first (it is the one
   with the remote and no keyboard), the others after?
