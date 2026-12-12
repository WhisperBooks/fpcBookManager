# Downloading a book while it plays - a proposal

The owner, 2026-12-12 11:23: on a slow server, download the book in
blocks while it plays - the stream needs little of the link, the rest
is spare - so the reader has the whole book after a while and plays
from its own copy; a progress line at the bottom of the status bar; the
same for caching a whole book. 11:27: "mainly for Pi Pico and Zero 2W,
more powerful devices can handle better speeds anyway"; and a skip to a
chapter not yet downloaded must go back to streaming.

A proposal only. What a reader sees is the link's protocol, epubunum's
notes/Link-protocol.md, where this is decided (section 9 below is the
text for it). Nothing is built.

## 1. Where it matters

THE SLOW PART IS THE SERVER: a Pico (kickstarter.md 14) or a Zero 2 W
serving a read-along book of several hundred MB. The readers (Apple TV,
SHIELD, Fire TV, phones) are faster than either.

| Server | Its speed | 500 MB takes |
|---|---|---|
| Pico W | about 1 MB/s (kickstarter.md 14.4, an Arduino test) | about 8 min |
| Presto (RM2) | 1 - 2 MB/s expected (14.7.4) | 4 - 8 min |
| Zero 2 W | 2.5 MB/s, about 20 Mbit/s - MEASURED (below) | about 3.5 min |

THE ZERO 2 W, MEASURED (the owner, 2026-12-12): an 842 MB book, a plain
download (nothing playing), from bookmanagerd build 69 on the second
Zero (the Display HAT Mini's, 2.4 GHz WiFi) to the NVIDIA SHIELD TV
(player 756): 14:43:02 to 14:48:43 by the clock - 341 s, 2.47 MB/s
(842 MB taken as decimal; 2.59 MB/s if MiB), about 20 Mbit/s. About
twice a Pico W. Build 71 logs such a download itself ("book: ... MB in
... s"), when the reader fetches the whole book in one /book.

An audiobook's stream is small beside that: 64 - 128 kbps AAC is
8 - 16 KB/s, 29 - 58 MB an hour - about 1 % of a Pico's link. (The
owner's own .m4b books: 127 kbit/s, 16 KB/s, 57 MB an hour - two of
them, by their size and length as an LG TV's player gave it,
2026-12-12; books-not-whole.md 9.)

## 2. What the server has already

Nothing new is needed on bookmanagerd for any of this:

- `GET /book?path=...&offset=...&length=...` answers exactly those bytes,
  up to 16 MB (LINK_RANGE_MAX), with `X-Link-Size` - uServer's DoBook,
  "a block of a streamed book". A download in blocks IS this call.
- Each call stands alone: the server has no "streaming" or "downloading"
  mode to switch. A skip changes which bytes the reader asks for, nothing
  else - the server never knows.
- It is threaded (fphttpserver, 64 connections may queue): a block and
  the playing bytes are answered side by side on a Pi.
- `/books` gives each book's `size` and `modified`: path + size +
  modified says whether a half-done copy is still of the same file.

ONE SMALL ADDITION, OPTIONAL (not built): `X-Link-Modified` on every
`/book` answer (the file's time, as `/books` gives it). A block taken
from a file replaced half-way through is then caught on that block, not
at the end by the CRCs (5).

## 3. The reader: one source for the player

The player is given ONE source and never switched. A loader in front of
it answers every range the player asks for:

- the bytes are in the local copy: from the copy;
- they are not: fetched from the server at once (`/book` with offset and
  length, signed as the reader's calls are), handed to the player, AND
  WRITTEN INTO THE COPY - a byte streamed is a byte downloaded; nothing
  is fetched twice.

So "back to streaming" after a skip is not a switch: the loader finds
the bytes missing and fetches them, as at the very start. And "playing
from the copy" is the loader finding them there. The hooks:

- tvOS, iOS: AVAssetResourceLoader (a URL of the reader's own scheme);
- Android, Fire TV on Android: a Media3 / ExoPlayer DataSource;
- Fire TV on Vega, the Delphi readers: their players' own way in - to be
  looked up, not assumed.

A player given a /slice address today (the token in the address, no
headers) keeps working beside this; the loader is the reader's change.

## 4. The downloader

Runs while the book plays (and alone, for caching - 6).

- PRIORITY: the player's fetches first, always. The downloader pauses
  while the player has less than 30 s of audio in hand, and goes on when
  it has more. On a Pico that is what keeps the stream alive.
- ORDER: from the playhead - the rest of the audio file being played,
  then the audio files after it in reading order, then round to the start
  of the book for what is still missing, then what is not audio (text,
  pictures, the zip's central directory). The reader knows where each
  audio file lies in the EPUB (it asks /slice for them by offset and
  length).
- BLOCKS OF 1 MB (2 - 4 MB at most), not 16: a block sent from a Pico at
  1 MB/s holds its one WiFi wire for a second, not 16 (8). Small blocks
  also re-order quickly after a skip, and a dropped connection loses
  little.
- TWO CONNECTIONS per reader at most: one for the player's fetches, one
  for the downloader - a Pico has few sockets (14.4).
- When the playhead's file is whole in the copy, the stream has stopped
  by itself (the loader reads the copy), and the download has the whole
  link: it speeds up as it goes.

## 5. A skip

The listener jumps to a chapter. Three cases, by where the new place is:

1. IN THE COPY (the file's bytes from there for the next 30 s): played
   from the copy at once.
2. JUST AHEAD OF WHAT IS DOWNLOADED (it will be there within about 2 s at
   the speed being seen): the player waits for it - no second transfer.
3. ANYWHERE ELSE: streamed - the loader fetches from the new place - and
   THE DOWNLOADER STARTS AGAIN FROM THE NEW PLACE (4's order, from there).
   What it had downloaded stays; the gaps behind are filled when the
   order comes round to them.

When the downloader overtakes the playhead by 30 s in the new place,
playing is from the copy again - by itself, the loader's rule (3). A
skip back into a part downloaded before is case 1.

Many skips leave a copy in pieces; the order fills it in the end.

## 6. Caching a whole book

The same downloader with nothing playing: from the start, the audio in
reading order, then the rest. It goes on until the book is whole, and
after an interruption from where it stopped (7). The copy, whole, is the
same file a plain `/book` gives - nothing else to keep.

ON AN APPLE TV a copy may not stay: as far as is known here, tvOS gives
an app no lasting storage of its own, and the system may clear its
caches when space runs short. There a whole book is a cache, never the
library. The other readers keep it.

## 7. Keeping the copy

- A sparse file the book's size, and beside it a map of the blocks done
  (a bit per MB block: 64 bytes for a 500 MB book), written as blocks
  finish.
- Kept under the server's id + path + size + modified. Another size or
  time in /books (or X-Link-Modified, 2): the copy is of another file -
  thrown away and begun again.
- Resumed after the app is closed, the reader restarted, the server
  restarted or out of reach.
- CHECKED WHEN WHOLE BY THE EPUB'S OWN CRCs: every zip entry carries a
  CRC32 in the central directory. An entry that does not match has its
  blocks fetched again. No hash from the server - a SHA-256 of 500 MB on
  a Pico or a Zero would cost minutes.

## 8. What a Pico server must do (kickstarter.md 14)

The firmware is to be written (14.5), so this is a requirement for it,
not a change:

- `/book` with offset and length, answered exactly (as bookmanagerd);
- two transfers to one reader INTERLEAVED, not one after the other - else
  the player's fetch waits behind a block and the stream stalls (a block
  of 1 MB, 4, keeps it short even then);
- `size` and `modified` in `/books` as bookmanagerd gives them.

The spike (14.7.2) can try it: a /slice playing while 1 MB blocks of the
same book go out on a second connection - does the audio stall?

## 9. For epubunum's notes/Link-protocol.md (to paste)

> **Downloading while playing.** A reader may download a book in blocks
> while it plays it, and play from its copy once the bytes are there.
> The server needs nothing new: blocks are `GET /book` with `offset` and
> `length` (a block at most LINK_RANGE_MAX; readers ask 1 MB), and
> `path`, `size` and `modified` in `/books` say which file a copy is of.
> The player's own fetches go first; the downloader pauses while the
> player has less than 30 s in hand, and takes at most one connection
> beside the player's. The order is from the playhead: the audio files
> in reading order, then the rest; a skip starts it again from the new
> place, and the bytes there are streamed until it has them. A copy is
> checked whole by its zip entries' CRC32. (Optional: `X-Link-Modified`
> on each `/book` answer, the file's time as in `/books`.)

## 10. Open

- Which reader first. (The Boox is the reader the Pico spike names,
  14.7.3.)
- The bitrate of the owner's books (1).
- Whether the Delphi BookManager answers `/book` with offset and length
  as this server does (the protocol has it; not checked here).
- X-Link-Modified: wanted or not (2).
