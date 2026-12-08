# A reader keeps BookManager's token under its id - a change proposed to the link

For epubunum's `notes/Link-protocol.md`, section 6 (and the Delphi link
units, ReaderTVOS, ReaderVega). Written 2026-12-02 from this repository's
`server/uReaders.pas`, which already sends what is described here. Nothing
here breaks a reader or a BookManager of today.

## What is wrong today

Every program on the link has an id that never changes and a name that
can. BookManager keeps a reader's token under the reader's ID. A reader
keeps BookManager's token under BookManager's NAME (section 6: "the reader
finds the token for a BookManager BY ITS NAME ... A BookManager renamed
(another machine name) is not paired any more").

So a BookManager that is renamed, or moved to another machine, loses every
reader; and two BookManagers of one name (the Delphi one and a headless
one on the same computer) take each other's pairing away.

It is so only because of what the pairing call carries: BookManager POSTs
`/pair?client=<its name>`, and the name is all the reader has when it
makes the token. The newer self-pairing (section 6a) already says
"`client` MUST be the reader's id".

## The change

1. BOOKMANAGER SENDS ITS ID when it asks a reader to pair, beside the name:

       POST /pair?client=<name>&id=<id>
       POST /pair/confirm?client=<name>&id=<id>&code=NNNNNN

   `client` stays what it is (the name the reader shows: "BookManager on
   <machine> asks to pair"). `id` is the id of BookManager's /info and of
   its announcements.

2. A READER THAT IS GIVEN AN ID keeps the token under it: a line
   `token=id:<id>` in place of `token=<name>` (the prefix tells the two
   kinds of line apart; a name is never taken for an id). It may keep the
   name beside it as a label only.

3. A READER LOOKING FOR ITS TOKEN for a BookManager it hears (its id and
   name from /info or an announcement) takes the line of that ID first,
   and only when there is none the last line of that NAME - so pairings
   made before the change go on working, and a BookManager of before the
   change (no `id=`) is paired by its name as today.

4. A reader that has found its token by the name, for a BookManager whose
   id it now knows, MAY rewrite that line under the id (once, quietly):
   after that a rename does no harm.

Nothing else on the wire changes: /info and the announcements carry the id
already. LINK_VERSION stays 1 - a side that does not know `id=` ignores it.

## Who has to change

| Where | What |
|---|---|
| bookmanagerd (here) | done: `uReaders.pas` sends `id=` on both calls; its own `/pair` and `/pair/confirm` read `id=` and keep the pairing under it (delivery 30) |
| epubunum `uLink.pas` | TLinkClient.PairAsk / PairConfirm send `&id=`; TLinkServer keeps `token=id:<id>` when given one |
| epubunum `uReaderStreams.pas` | TokenFor: the id's line first, then the name's |
| epubunum `uManager.pas` | passes its id to the client |
| ReaderTVOS, ReaderVega | the same two rules (keep under the id; look up id first) |
| `notes/Link-protocol.md` | section 6, steps 1, 3, 4 and the paragraph after them |
