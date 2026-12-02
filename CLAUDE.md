# CLAUDE.md - working rules for this repository

Read README.md first, then this file. Keep both up to date with every
change. The rules follow epubunum's CLAUDE.md (same owner, same
conventions); where this file is silent, that one applies.

## What this is

A headless BookManager in Free Pascal (`server/`, bookmanagerd) and its
Lazarus admin program (`admin/`, BookManagerAdmin); `common/` is shared.
The server speaks epubunum's link (its notes/Link-protocol.md is the
reference; the Delphi code there - demos/common/uLink.pas, uLinkSite.pas -
is what these units were ported from) and the admin calls of
notes/Admin-protocol.md.

## Rules

- NOTHING IS COMPILED HERE unless Free Pascal is set up: say in every
  delivery what is not known until it runs.
- Free Pascal 3.2.2 is the floor: nothing newer in the code without
  saying so. No package beyond what comes with FPC (server) and the LCL
  (admin). {$mode objfpc}{$H+} everywhere; strings are UTF-8.
- In objfpc mode a local variable or parameter must not have the name of
  a member of its class or an ancestor (in a form: Name, Text, Caption,
  Left, Top, Width, Height, Tag, Hint, Color, Font, Cursor ...).
- A unit that uses Windows writes SysUtils.FindClose (and DeleteFile ...)
  qualified.
- ASCII-only sources; a comment on every declaration; NEVER a closing
  brace inside a brace comment.
- A change to /admin/... changes notes/Admin-protocol.md in the same
  delivery; a change to what a reader sees is a change to the link and
  belongs in epubunum's notes/Link-protocol.md too.
- A form's .lfm and its class go together: every object in the .lfm is a
  published field of the same type, every event named there a method.
- SECRETS: a token, the link site's key, a pairing code or an activation
  key is never logged, never printed (but --admin-token's own line) and
  never in an answer other than the one that hands it over.
- WHAT A CALLER SAYS IS CHECKED BEFORE IT IS USED: two numbers of a
  caller are never added before they are checked; a path is served only
  when it is an .epub inside a book folder; a role comes from the link
  site's word or the admin token, never from the caller.
- No absolute paths, user names, machine names or e-mail addresses in
  tracked files.
- VERSIONS: every delivery sets VERSION_BUILD in common/uVersion.pas.

## Where things stand

Delivery 1 (2026-12-02): everything, never compiled. README "Not built
yet" and "Not yet known" are the list of what is open.

Last number used: 1
