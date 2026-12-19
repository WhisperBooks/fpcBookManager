# Books that are not whole - listed while they arrive, and after a transfer failed

The owner, 2026-12-12 20:03, after an evening with the LG TV's probe
(ReaderWebOS, its own repository) and a failed copy of books to the
Zero: "Make notes in these discoveries for fpcBookManager". 20:01:
"Anyway that's an important consideration for uploads to a server."

What was seen, what the server does today, and two proposals. NOTHING
IS BUILT, nothing is decided. What a reader sees is the link's protocol
(epubunum's notes/Link-protocol.md): section 8 below is the text for it.

## 1. What happened (2026-12-12)

- The owner copied seven large read-along books (about 1.2 GB each) to
  the second Zero 2 W (the Display HAT Mini's, bookmanagerd 0.0.66, 2.4
  GHz WiFi, its card) by SFTP - FileZilla Pro - into its book folder.
  From about 18:20; FileZilla later said "a couple" of them FAILED.
- A FAILED TRANSFER LEFT ITS FILE where it was, under the book's own
  name, as long as it had got.
- At 19:29 the LG TV's probe asked the server for /books: nine books,
  one of them at 433,651,712 bytes - the same size three seconds later
  (it was not growing then). The probe read its last 65,557 bytes by
  /book: no ZIP end record - "not a ZIP". The whole book: 21:30:00 of
  narration by its own package file, which at the 127 kbit/s of the
  owner's other .m4b books is about 1.17 GB. The server was serving the
  first third of a book as a book.
- The owner, 19:58: "A couple were incomplete including order" (the one
  the probe met); 20:00: "Filezilla Pro says they failed"; 20:02: "I
  used sftp".
- WHY the transfers failed is NOT KNOWN: FileZilla's own words for it
  were not sent; the card's free space was not looked at. The owner's
  feeling (20:01): "they uploaded while we were playing one or
  something" - section 6.

## 2. What the server does today (read in server/uLibrary.pas, build 72)

- Every name ending .epub in a book folder or below it is a book
  (Walk): no dot names, no links - and nothing else is asked of it. Its
  size is what the folder says at that look. "A book is never opened
  here" (the unit's own first lines).
- The list is at most 15 s old (LIBRARY_SECONDS): a book that begins to
  arrive is listed within 15 s of its first byte, at the size it has
  reached; each later look gives its size then.
- /book and /slice serve whatever is in the file (MayGet: an .epub that
  exists inside a book folder).
- So A BOOK THAT IS STILL ARRIVING, AND ONE WHOSE TRANSFER FAILED, ARE
  BOTH LISTED AND SERVED, the second for as long as the leftover lies
  there. Nothing says so anywhere: not the log, not the admin program,
  not the panel (its count simply goes up).

## 3. What a reader meets

- A book in the list whose end holds no ZIP directory: it cannot be
  opened. The LG probe (0.0.2) stopped at it; 0.0.3 passes it over and
  says what it looks like. What the other readers do with such a book
  has NOT been read in their code (the Delphi reader, ReaderTVOS,
  ReaderVega): a cover that never comes, an error at Open, or worse -
  to look at before saying.
- A reader that keeps copies (the cache, Download book) would take the
  part for the book, by the size the list gave; when the whole book
  comes its size differs, which the readers already take as another
  book (Link-protocol 7: a copy is dropped "when its size is no longer
  BookManager's listed size").
- Every reader meets it, on every server of the link that lists by
  name - the Delphi BookManager too (read: epubunum's uLink,
  LinkIsBookFile - an .epub, no dot name on the way, no link; no more
  is asked there either).

## 4. How a book comes to be in a book folder - and which ways are safe today

| How | While it arrives | After it failed |
|---|---|---|
| SFTP, scp, FileZilla, a network share, a copy from a USB stick | under its own name from the first byte: LISTED | the part stays, under its name: LISTED until somebody deletes or replaces it |
| rsync (as it is) | as `.Name.epub.XXXXXX` beside it, renamed when whole: a dot name, NOT listed (delivery 29's rule) | the dot file is removed, or stays unlisted |
| rsync --inplace | under its own name: LISTED | LISTED |
| into a folder that is no book folder, then `mv` into one (the same disk) | not there at all; the move is one step | nothing in the book folder |
| the link's /upload (NOT BUILT - 507 today; kickstarter.md 5.2) | as `.part`: no .epub, not listed | the .part deleted |

(rsync: seen here, 3.2.8 - `.Book.epub.lJl6Yl` while it ran, `Book.epub`
after; with --inplace the growing file under its own name. The others:
what those programs do by themselves, and what the owner's SFTP did.)

UNTIL ANYTHING IS BUILT, for the owner: copy into a folder beside the
book folder and `mv` the finished books in, or use rsync.

## 5. Proposal A - the library leaves out what is not a whole ZIP

An EPUB is a ZIP, and a ZIP's directory is its LAST part: a file that
has not all arrived has none. So:

- A file is a book when its end holds a ZIP end record that fits the
  file: the signature "PK\5\6" found in its last 65,557 bytes (22 bytes
  + the longest comment - what every reader of the family searches), the
  directory it names lying inside the file before it (offset and size
  checked one by one against the file's size, never added first), and
  the record's own end being the file's end. A ZIP64 book (4 GB and
  more: the fields all ones) is taken when the ZIP64 locator stands
  before the record - not walked further.
- ONE SMALL READ a file, and only for a file that is new or changed: the
  answer kept by path + size + modified, beside the list (a few dozen
  bytes a book; forgotten when the book goes). The walk stays as cheap
  as it is - on a Zero's card too: a look re-reads nothing that did not
  change. A book that is arriving is asked at each look until it stops
  changing: at most one 64 KiB read every 15 s for each such file.
- /book and /slice refuse what the list leaves out (MayGet asks the same
  answer): "what is listed is what MayGet serves" stays true.
- SAID ONCE a file and size, in the log: `library: Name.epub is not a
  whole book yet (413.6 MB so far) - left out`; and when it is whole:
  `library: Name.epub is whole - listed`. The admin program's Library
  tab and the panel's Library screen: "N books, M not whole" - so a
  leftover of a failed transfer is SEEN by the owner, with its name. It
  is never deleted here: it is the owner's file.
- WHAT IT DOES NOT CATCH: a whole ZIP that is no EPUB, or a damaged
  book - as today, the reader's to say. A book replaced in place by a
  longer or shorter one is left out while it is being written and
  listed again when its end is right.
- Windows: a file another program still holds open for writing may not
  be readable - then it is not whole yet (left out, asked again).
- Cost in code: uLibrary only (a function, a small map under FLock, two
  log lines), the admin state's count (notes/Admin-protocol.md), the
  panel's line. No change to the link: a book simply appears later.

Wanted before building: the owner's word - and his choice whether the
Delphi BookManager (epubunum's uLink) gets the same in the same breath.

AUDIOBOOKS (delivery 81 - they are listed and served since): the check
above is for `.epub` ONLY. An `.m4b`, `.m4a` or `.mp3` has no ZIP end: built
as written for every book, it would leave all of them out. What one that is
not whole looks like (by the formats - not tried): an `.m4b` / `.m4a` is a
row of boxes, each with its length, so one cut short ends inside a box (the
boxes' headers alone say so: a few small reads); an `.mp3` has no end to
look for - one cut short is a shorter one. The Delphi reader leaves out a
file it cannot read and tries it again after 10 minutes (epubunum's
ui-audio-only.md 6).

## 6. Serving while receiving - NOT KNOWN

- THE TIMELINE: the LG probe's first run ended at 17:58 with a book
  left playing from the Zero (its /slice), and nothing in its log stops
  it; the copy began about 18:20; the second run began at 19:24. So the
  TV was very probably streaming from the Zero through the copy.
- A stream is small - 127 kbit/s, 16 KB/s; a player reads ahead in
  bursts. The Zero has one 2.4 GHz radio and one card for both
  directions (README; download-while-playing.md).
- NOTHING SHOWS that the stream broke the transfers: not FileZilla's
  reason (a timeout would point that way; "no space" elsewhere), not
  the card's free space, not a second try. Blocks of 512 KiB read by
  the TV: 256 ms before the copy (17:57), 280 - 407 ms at 19:29 (the
  copy's state then not known) - no proof either way.
- TO FIND OUT (the owner is copying the failed ones again, 19:59): with
  nothing playing - do they all arrive? Then once more while a book
  plays. And FileZilla's line for a failure; `df -h` of the book
  folder's disk.
- IF IT IS SO: the server cannot slow somebody's SFTP. Its OWN receiver
  (proposal B) can give way to a playing reader, as the Delphi reader's
  cache copy does (epubunum zip 702: begun 10 s after the sound, at
  most 20 MB/s - on a Zero the number would be the Zero's). The Pico
  question of kickstarter.md 14.7.2 (two transfers to one reader,
  interleaved) is the same question from the other side.

## 7. Proposal B - what this adds to the upload receiver (kickstarter.md 5.2)

Nothing new in principle - the protocol has it (Link-protocol 8: the
receiver "writes <name>.part, puts it in place when whole", never past
X-Link-Size, the .part of a call that did not end whole deleted). What
today underlines:

- The .part lies IN the folder it is for (the rename is then one step
  on one disk) and is never an .epub: the library needs no rule for it.
- A .part left by a crash or a power cut is cleared at the start (older
  than its upload can be), and said in the log.
- "Receiving 2 of 5" on the panel and in the admin program (5.2 has
  it) - and "failed: Name.epub, why" kept until looked at: a failure
  the owner did not see is what today was.
- Proposal A is wanted EVEN WITH a receiver: books will still come by
  SFTP, a share, a stick.
- Giving way to a playing reader: only if section 6 says it is needed.

## 8. For epubunum's notes/Link-protocol.md (another repository - not changed here)

Section 7, under "READING A BOOK":

> A BOOK THE LIST NAMES MAY NOT BE WHOLE: a server lists by name, and a
> book still being copied onto it - or left by a copy that failed - is
> there at the size it has reached (seen 2026-12-12: bookmanagerd, a
> failed SFTP). Its end holds no ZIP directory. A reader passes such a
> book over - no cover, not opened, shown as not ready or not at all -
> and asks again when its size or its `modified` has changed; it keeps
> no copy of it. A server SHOULD leave such a file out of /books until
> its end is a ZIP's (bookmanagerd: proposed, fpcBookManager's
> notes/books-not-whole.md).

## 9. Also seen that day, of this server

The LG TV (a 2023 set, Chromium 108; a packaged web app at
"file://<app id>-webos"), ReaderWebOS's probe 0.0.1 - 0.0.2:

- BOOKMANAGERD NEEDS NOTHING FOR A WEB READER ON THAT TV: builds 46, 50
  and 66 were found by /info and read with no CORS header in any answer
  (an `OPTIONS` call gets 401 here - seen at 72; the TV's signed calls
  were read all the same, so it asked none, or took no notice).
  epubunum's notes/OtherPlatforms.md 6 (CORS for BookManager) is not
  needed for it; another TV may differ.
- THE PROTOCOL'S 6a, END TO END, for the first time said: the reader
  asked build 66 for a code (/pair with client=NAME&id=UUID - delivery
  30's reading), BOOKPANEL SHOWED IT on the Display HAT Mini ("ZeroHat
  is displaying one"), it was typed on the TV, /pair/confirm paired it;
  then link 2: /info's proof right for the address called (37 - 201
  ms), /books signed (27 - 37 ms), /book blocks signed, /slice signed in
  its address and PLAYED by the TV's own player - seeks and speeds too.
  The pairing was still good after the reader was installed anew.
- Looking round the network (254 addresses asked for /info on 47821)
  met each server at each of its addresses, and Creator on its PC
  (`"app":"EpubBuilder"`): a reader takes only `"app":"BookManager"`.
- TIMES FROM THE ZERO 2 W (build 66) to the TV (by cable; the Zero by
  WiFi): a 512 KiB block 256 - 407 ms (1.3 - 2.0 MB/s); a book's last
  64 KiB 75 - 91 ms; the first sound of a 752 MB .m4b 5.4 s and of a
  494 MB one 3.6 s (the second has its index at its END - the player
  fetches the file's end first; whether that is the wait is not shown);
  a seek to the middle about 1 s to the sound.
- The owner's .m4b books: 127 kbit/s (two of them, by size and length)
  - download-while-playing.md 1 asked.

## 10. Questions for the owner

1. Proposal A now, as its own delivery? With the admin program's and
   the panel's "M not whole" in it, or the log line first?
2. The same in the Delphi BookManager (epubunum)?
3. The second copy, with nothing playing: did they all arrive - and
   what did FileZilla say of the ones that failed?
