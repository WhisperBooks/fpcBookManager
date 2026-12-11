(* What the headless BookManager and its admin program share of the link:
  the constants of epubunum's notes/Link-protocol.md, ids, codes, the
  encoding of an address's values and small JSON helpers.

  Free Pascal only (fpjson); nothing here needs the LCL. Strings are
  UTF-8. *)
unit uLinkCommon;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

const
  { UDP announcements. }
  LINK_DISCOVERY_PORT = 47820;
  { The first HTTP port tried. }
  LINK_HTTP_PORT = 47821;
  { How many ports are tried, from LINK_HTTP_PORT up. }
  LINK_HTTP_PORTS = 10;
  { "link" in /info and in the announcements: 2 since delivery 26 - /info
    proves a pairing, calls carry proofs, a ticket's pairing sends no
    token (epubunum's notes/Link-protocol.md 12). A reader of link 2 sends
    a server of link 1 nothing. }
  LINK_VERSION = 2;
  { How long a link 2 session lasts unused, s (12b): each call that uses
    it gives it this long again. }
  LINK_SESSION_LASTS = 600;
  { The sessions kept per caller (the newest). }
  LINK_SESSIONS_PER_CLIENT = 4;
  { The nonces one session takes: then it is gone (proved again). }
  LINK_SESSION_NONCES_MAX = 100000;
  { A pairing code's life, minutes. }
  LINK_PAIR_MINUTES = 5;
  { Wrong codes that end a code. }
  LINK_PAIR_TRIES = 5;
  { After a code was ended by wrong codes no code is offered this long
    (s), doubled each time it happens again, up to LINK_PAIR_WAIT_MAX. }
  LINK_PAIR_WAIT = 30;
  { The longest such wait, s. }
  LINK_PAIR_WAIT_MAX = 3600;
  { Tickets refused in a minute before none is looked at. }
  LINK_TICKET_TRIES = 5;
  { Most bytes one /book call with a length gives. }
  LINK_RANGE_MAX = 16 * 1024 * 1024;
  { A program not heard this long is gone, s. }
  LINK_GONE_SECONDS = 10;
  { Seconds between two announcements. }
  LINK_ANNOUNCE_SECONDS = 2;

  { What the server calls itself on the link and at the link site: the
    readers take only "BookManager" as a place to get books from. }
  APP_SERVER = 'BookManager';
  { What a reader calls itself on the link. }
  APP_READER = 'EpubReader';
  { What the admin program calls itself at the link site: a ticket of an
    installation of this name gives the right to manage the server. }
  APP_ADMIN = 'BookManagerAdmin';

  { A pairing that may only read books. }
  ROLE_READER = 'reader';
  { A pairing that may also manage the server. }
  ROLE_ADMIN = 'admin';

  { How deep the arrays and objects of a JSON text may be nested before
    ParseJsonObject refuses it (delivery 29): fpjson's parser calls itself
    once a level and has no limit of its own - a megabyte of "[" from a
    stranger ended the thread's stack, and the program. }
  JSON_DEPTH_MOST = 64;
  { Most bytes read of an answer of a program that has proved nothing yet (a
    reader asked to pair - delivery 29). }
  ANSWER_MOST_STRANGER = 64 * 1024;
  { Most bytes read of any other answer (the server's state, its log). }
  ANSWER_MOST = 4 * 1024 * 1024;

type
  { A stream that takes so many bytes and no more (delivery 29): what
    somebody else answers is written into one, so that an answer without
    end is an error and not all the memory there is. }
  TCappedStream = class(TMemoryStream)
  private
    { Most bytes taken. }
    FMost: Int64;
  public
    { A stream of AMost bytes at most.
      @param(AMost  the most bytes it takes) }
    constructor Create(AMost: Int64);
    { Takes the bytes, or raises EStreamError when they would be more than
      the stream takes. }
    function Write(const Buffer; Count: LongInt): LongInt; override;
    { What was written, as text.
      @returns(the bytes as a string) }
    function AsText: string;
  end;

{ A new id: a GUID, lower case, with its hyphens, without braces - as
  epubunum's Delphi programs write theirs, and as the link site wants an
  install id. }
function NewLinkId: string;

{ A new token: 32 hex digits, lower case - 16 bytes of the system's
  random source (Unix: /dev/urandom, delivery 24; Windows: BCryptGenRandom,
  delivery 29 - a GUID has 122 random bits and is promised to be unique,
  not to be a secret). }
function NewToken: string;

{ A name or an id somebody else gave, safe to keep, to show and to log:
  one line (a control character is a blank), at most 80 characters. }
function Tidy(const AText: string): string;

{ An id as it is kept and compared: lower case, no braces, no blanks
  around it. }
function CleanId(const AId: string): string;

{ A 6-digit pairing code. }
function NewPairCode: string;

{ Whether two secrets are the same, in a time that does not tell where
  they differ. }
function SameSecret(const A, B: string): Boolean;

{ A value for an address's query: everything but letters, digits and
  '-', '_', '.', '~' as %XX. }
function UrlEncode(const S: string): string;

{ A query value back: %XX, and '+' as a blank (as BookManager's own
  server takes it). }
function UrlDecode(const S: string): string;

{ The value of AName in a query ('a=1&b=2'), decoded; '' when it is not
  there. }
function QueryValue(const AQuery, AName: string): string;

{ Whether the arrays and objects of the JSON text AText are nested deeper
  than AMost (delivery 29). Counted without parsing: brackets outside
  strings.
  @param(AText  the text)
  @param(AMost  the deepest that is taken)
  @returns(True when it goes deeper) }
function JsonTooDeep(const AText: string; AMost: Integer): Boolean;

{ A JSON object out of a text: nil when the text is not one, or is nested
  deeper than JSON_DEPTH_MOST. The caller frees it. }
function ParseJsonObject(const AText: string): TJSONObject;

{ A string of a JSON object; ADefault when it is not there or not a
  string (null). }
function JStr(AObject: TJSONObject; const AName: string; const ADefault: string = ''): string;

{ A whole number of a JSON object; ADefault when it is not there, is not
  whole or does not fit (1e30 - delivery 24: such a number of a stranger
  raised a floating point error on x86). Never raises. }
function JInt(AObject: TJSONObject; const AName: string; ADefault: Int64 = 0): Int64;

{ A boolean of a JSON object; ADefault when it is not there. }
function JBool(AObject: TJSONObject; const AName: string; ADefault: Boolean = False): Boolean;

{ One byte range of a Range header ('bytes=a-b', 'a-', '-n') within
  ALength bytes: False when there is none that fits. }
function ParseByteRange(const ARange: string; ALength: Int64; out AFirst, ALast: Int64): Boolean;

{ What the machine is - never what it is called: 'Raspbian GNU/Linux 12
  (bookworm) (aarch64)', 'Windows (x86_64)'. }
function MachineOs: string;

{ The machine's name ('' = not known). }
function MachineName: string;

{ Whether AText is a nonce of the link (32 hex digits; delivery 26).
  @param(AText  what a caller sent)
  @returns(the answer) }
function LinkIsNonce(const AText: string): Boolean;

{ Whether AText is a program's id as the link writes them (delivery 30;
  epubunum's uLink.LinkIsId): a UUID - 32 hex digits, or its 36 signs
  with '-' as the 9th, 14th, 19th and 24th. No braces.
  @param(AText  what a caller sent)
  @returns(the answer) }
function LinkIsId(const AText: string): Boolean;

{ HMAC-SHA256 as the link writes it (12): 64 lower-case hex digits.
  @param(AKey  the key's text)
  @param(AText  what is signed)
  @returns(the HMAC) }
function LinkHmac(const AKey, AText: string): string;

{ The proof /info gives (12a): HMAC(token, "link2 server <server id>
  <caller id> <nonce> <address:port the call came in on>"), the ids,
  nonce and token lower case.
  @param(AToken  the pairing's token)
  @param(AServerId  this server's id)
  @param(AClientId  the caller's id)
  @param(ANonce  the caller's nonce)
  @param(AAddress  "192.168.1.20:47821" as this server's socket has it)
  @returns(the proof) }
function LinkServerProof(const AToken, AServerId, AClientId, ANonce, AAddress: string): string;

{ A call's target as both ends sign it (12b, as built in epubunum's zip
  692): each %XX made its byte, '+' left as it is.
  @param(AText  the path and query as sent)
  @returns(the text signed) }
function LinkUnescape(const AText: string): string;

{ A link 2 call's proof (12b): HMAC(token, "link2 call <session> <nonce>
  <METHOD> <target un-escaped>").
  @param(AToken  the pairing's token)
  @param(ASession  the session)
  @param(ANonce  the call's nonce)
  @param(AMethod  GET, POST)
  @param(ATarget  the path and query as sent)
  @returns(the proof) }
function LinkCallProof(const AToken, ASession, ANonce, AMethod, ATarget: string): string;

{ A /slice address's proof (12b): HMAC(token, "link2 slice <session>
  <path> <offset> <length>") - the path as the address gives it once
  decoded, the numbers as written there.
  @param(AToken  the pairing's token)
  @param(ASession  the session)
  @param(APath  the book's path)
  @param(AOffset  the offset, as in the address)
  @param(ALength  the length, as in the address)
  @returns(the proof) }
function LinkSliceProof(const AToken, ASession, APath, AOffset, ALength: string): string;

{ A ticket's pairing's token (12c): the first 32 hex digits of
  HMAC(secret, "link2 token <server id> <client id>"), the ids lower case
  - both ends make it, it is never sent.
  @param(ASecret  the ticket's secret, as the link site gave it)
  @param(AServerId  the server's id)
  @param(AClientId  the client's install id)
  @returns(the token) }
function LinkTicketToken(const ASecret, AServerId, AClientId: string): string;

{ What /pair/ticket answers a link 2 caller (12c): HMAC(token, "link2
  paired <nonce>").
  @param(AToken  the token made)
  @param(ANonce  the caller's nonce)
  @returns(the proof) }
function LinkPairedProof(const AToken, ANonce: string): string;

{ The proof the admin program gives that it holds the server's admin
  token, the token itself never sent (POST /admin/adopt, delivery 28):
  HMAC(admin token, "bookmanagerd admin <server id> <client id> <nonce>"),
  all lower case.
  @param(AAdminToken  the admin token, as bookmanagerd --admin-token showed it)
  @param(AServerId  the server's id)
  @param(AClientId  the admin program's id)
  @param(ANonce  the admin program's nonce)
  @returns(the proof) }
function LinkAdminProof(const AAdminToken, AServerId, AClientId, ANonce: string): string;

{ The pairing's token both ends make from the admin token (delivery 28):
  the first 32 hex digits of HMAC(admin token, "bookmanagerd admin token
  <server id> <client id>") - never sent.
  @param(AAdminToken  the admin token)
  @param(AServerId  the server's id)
  @param(AClientId  the admin program's id)
  @returns(the token) }
function LinkAdminToken(const AAdminToken, AServerId, AClientId: string): string;

{ The answer that proves the server on 127.0.0.1 is the command line's
  own before it is sent the command line's token (delivery 28):
  HMAC(local token, "bookmanagerd control <server id> <nonce> <address:port
  the call came in on>") - the port in it, so that a program on another
  port cannot pass the question on to the real server and its answer back.
  @param(ALocalToken  the settings' command line token)
  @param(AServerId  the server's id)
  @param(ANonce  the command line's nonce)
  @param(AAddress  "127.0.0.1:47821" as the server's socket has it)
  @returns(the proof) }
function LinkControlProof(const ALocalToken, AServerId, ANonce, AAddress: string): string;

{ What stands for a call's body in its address (delivery 29): the SHA-256
  of its bytes, 64 lower-case hex digits. A signed /admin/ call that has a
  body carries it as body=<this> - the address is what the proof signs, so
  the body cannot be changed on the way.
  @param(ABody  the body as it is sent)
  @returns(the digest) }
function LinkBodyDigest(const ABody: string): string;

{ A signed /admin/ call's address with what pins it added (delivery 65):
  raw=<SHA-256 of the address as it is sent, up to this value>, as its last
  value. The link's proof signs the address UN-ESCAPED (12b), so one proof
  fits every other escaping of it - "a=1%26b%3D2" and "a=1&b=2" - which the
  server reads as other values; with the bytes sent named in the address
  itself, only the address the caller wrote is taken.
  @param(ATarget  the path and query, as they will be sent)
  @returns(the address to send, and to sign) }
function LinkPinTarget(const ATarget: string): string;

{ Whether an address ends with raw=<the SHA-256 of all that is before it>
  (LinkPinTarget) - looked at as the bytes that came, never decoded.
  @param(ATarget  the path and query as they came)
  @returns(True when it is pinned, and to these bytes) }
function LinkTargetPinned(const ATarget: string): Boolean;

{ A secret sealed for a signed /admin/ call or its answer (delivery 65): the
  link signs a call and hides nothing, and a pairing code, a join code, an
  activation key or an admin token is read by whoever listens on the
  network. The text's bytes XOR HMAC(token, "bookmanagerd seal key <session>
  <nonce> <what> <block>") (32 bytes a block, counted from 0), as hex; a
  dot; and the first 32 hex digits of HMAC(token, "bookmanagerd seal tag
  <session> <nonce> <what> <that hex>"). The call's nonce is used once and
  AWhat says which value of the call it is ("ask.key", "answer.code"), so no
  key is made twice.
  @param(AToken  the pairing's token)
  @param(ASession  the call's session)
  @param(ANonce  the call's nonce)
  @param(AWhat  which value: no blanks in it)
  @param(AText  the secret)
  @returns(the sealed text: hex digits, a dot, hex digits) }
function LinkSeal(const AToken, ASession, ANonce, AWhat, AText: string): string;

{ A sealed text opened (LinkSeal): False when it is not one, or was not
  sealed with this token for this call and this value.
  @param(AToken  the pairing's token)
  @param(ASession  the call's session)
  @param(ANonce  the call's nonce)
  @param(AWhat  which value)
  @param(ASealed  what came)
  @param(AText  the secret ('' when the answer is False))
  @returns(True when it was opened) }
function LinkUnseal(const AToken, ASession, ANonce, AWhat, ASealed: string; out AText: string): Boolean;

{ Checks the link's HMACs against epubunum's notes/Link-protocol.md test
  vectors (12a, 12c), after uSha256's own - and the admin calls' seal and
  pin (delivery 65) against theirs, in notes/Admin-protocol.md.
  @param(AWhy  the first that failed)
  @returns(True when all are right) }
function LinkSelfTest(out AWhy: string): Boolean;

implementation

uses
  {$ifdef unix} BaseUnix, {$endif}
  jsonparser, uSha256;

function CleanId(const AId: string): string;
begin
  Result := LowerCase(Trim(AId));
  Result := StringReplace(Result, '{', '', [rfReplaceAll]);
  Result := StringReplace(Result, '}', '', [rfReplaceAll]);
end;

function NewLinkId: string;
var
  G: TGUID;
begin
  if CreateGUID(G) <> 0 then
    raise Exception.Create('no id could be made');
  Result := CleanId(GUIDToString(G));
end;

{$ifdef windows}
{ bcrypt.dll's BCryptGenRandom, under a name of its own (delivery 29):
  ACount random bytes into ABuffer; 0 = done. With AFlags 2
  (BCRYPT_USE_SYSTEM_PREFERRED_RNG) it wants no algorithm (nil). Windows 7
  and later. }
function WinRandom(AAlgorithm: Pointer; ABuffer: PByte; ACount, AFlags: LongWord): Longint; stdcall;
  external 'bcrypt' name 'BCryptGenRandom';
{$endif}

{ ACount bytes of the system's random source into ABuffer. Raises when it
  gives none: a secret is never made of anything else (off Linux, Free
  Pascal 3.2.2's CreateGUID falls back on Random - delivery 24). Unix:
  /dev/urandom. Windows: BCryptGenRandom (delivery 29). Any other system:
  a GUID's bytes, as before. }
procedure SystemRandom(out ABuffer; ACount: Integer);
{$ifdef unix}
var
  F: TFileStream;
{$else}
{$ifndef windows}
var
  G: TGUID;
  P: PByte;
  I: Integer;
{$endif}
{$endif}
begin
  {$ifdef unix}
  try
    F := TFileStream.Create('/dev/urandom', fmOpenRead or fmShareDenyNone);
    try
      // by its address: ABuffer is an out parameter, ReadBuffer's a var,
      // and FPC hinted that it was not set
      F.ReadBuffer(PByte(@ABuffer)^, ACount);
    finally
      F.Free;
    end;
  except
    on E: Exception do
      raise Exception.Create('no random bytes could be read (/dev/urandom): ' + E.Message);
  end;
  {$else}
  {$ifdef windows}
  if WinRandom(nil, PByte(@ABuffer), LongWord(ACount), 2) <> 0 then
    raise Exception.Create('no random bytes could be had (BCryptGenRandom)');
  {$else}
  P := PByte(@ABuffer);
  I := 0;
  while I < ACount do
  begin
    if CreateGUID(G) <> 0 then
      raise Exception.Create('no random bytes could be had');
    if ACount - I >= SizeOf(G) then
      Move(G, P[I], SizeOf(G))
    else
      Move(G, P[I], ACount - I);
    Inc(I, SizeOf(G));
  end;
  {$endif}
  {$endif}
end;

function NewToken: string;
var
  B: array[0..15] of Byte;
  I: Integer;
begin
  SystemRandom(B, SizeOf(B));
  Result := '';
  for I := Low(B) to High(B) do
    Result := Result + LowerCase(IntToHex(B[I], 2));
end;

function Tidy(const AText: string): string;
var
  I, L: Integer;
begin
  Result := Trim(AText);
  for I := 1 to Length(Result) do
    if Result[I] < ' ' then
      Result[I] := ' ';
  if Length(Result) > 80 then
  begin
    // never half a character (delivery 28): a UTF-8 continuation byte
    // (10xxxxxx) just after the cut takes its lead byte with it - else a
    // long name in Greek, Russian or Japanese made the announcements and
    // /info invalid UTF-8, which Swift's JSON refuses whole
    L := 80;
    while (L > 0) and ((Byte(Result[L + 1]) and $C0) = $80) do
      Dec(L);
    SetLength(Result, L);
  end;
end;

function NewPairCode: string;
var
  N: LongWord;
begin
  SystemRandom(N, SizeOf(N));
  Result := Format('%.6d', [Integer(N mod 1000000)]);
end;

function SameSecret(const A, B: string): Boolean;
var
  I, Diff: Integer;
begin
  if (Length(A) <> Length(B)) or (A = '') then
    Exit(False);
  Diff := 0;
  for I := 1 to Length(A) do
    Diff := Diff or (Ord(A[I]) xor Ord(B[I]));
  Result := Diff = 0;
end;

function UrlEncode(const S: string): string;
const
  PLAIN = ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'];
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    if S[I] in PLAIN then
      Result := Result + S[I]
    else
      Result := Result + '%' + IntToHex(Ord(S[I]), 2);
end;

function UrlDecode(const S: string): string;
var
  I, V: Integer;
begin
  Result := '';
  I := 1;
  while I <= Length(S) do
  begin
    if (S[I] = '%') and (I + 2 <= Length(S)) and TryStrToInt('$' + Copy(S, I + 1, 2), V) then
    begin
      Result := Result + Chr(V);
      Inc(I, 3);
    end
    else
    begin
      if S[I] = '+' then
        Result := Result + ' '
      else
        Result := Result + S[I];
      Inc(I);
    end;
  end;
end;

function QueryValue(const AQuery, AName: string): string;
var
  Rest, Pair: string;
  P: Integer;
begin
  Result := '';
  Rest := AQuery;
  while Rest <> '' do
  begin
    P := Pos('&', Rest);
    if P > 0 then
    begin
      Pair := Copy(Rest, 1, P - 1);
      Delete(Rest, 1, P);
    end
    else
    begin
      Pair := Rest;
      Rest := '';
    end;
    P := Pos('=', Pair);
    if (P > 0) and SameText(Copy(Pair, 1, P - 1), AName) then
      Exit(UrlDecode(Copy(Pair, P + 1, MaxInt)));
  end;
end;

function JsonTooDeep(const AText: string; AMost: Integer): Boolean;
var
  I, Depth: Integer;
  InText: Boolean;
begin
  Result := False;
  Depth := 0;
  InText := False;
  I := 1;
  while I <= Length(AText) do
  begin
    if InText then
    begin
      // (a backslash takes the character after it with it: \" is no end)
      if AText[I] = '\' then
        Inc(I)
      else if AText[I] = '"' then
        InText := False;
    end
    else
      case AText[I] of
        '"':
          InText := True;
        '[', '{':
          begin
            Inc(Depth);
            if Depth > AMost then
              Exit(True);
          end;
        ']', '}':
          if Depth > 0 then
            Dec(Depth);
      end;
    Inc(I);
  end;
end;

function ParseJsonObject(const AText: string): TJSONObject;
var
  Data: TJSONData;
begin
  Result := nil;
  if Trim(AText) = '' then
    Exit;
  // never handed to the parser when it would go too deep (delivery 29)
  if JsonTooDeep(AText, JSON_DEPTH_MOST) then
    Exit;
  Data := nil;
  try
    Data := GetJSON(AText);
  except
    Data := nil;
  end;
  if Data is TJSONObject then
    Result := TJSONObject(Data)
  else
    Data.Free;
end;

function JStr(AObject: TJSONObject; const AName: string; const ADefault: string): string;
var
  V: TJSONData;
begin
  Result := ADefault;
  if AObject = nil then
    Exit;
  V := AObject.Find(AName, jtString);
  if V <> nil then
    Result := V.AsString;
end;

function JInt(AObject: TJSONObject; const AName: string; ADefault: Int64): Int64;
var
  V: TJSONData;
  F: Double;
begin
  Result := ADefault;
  if AObject = nil then
    Exit;
  V := AObject.Find(AName, jtNumber);
  if not (V is TJSONNumber) then
    Exit;
  case TJSONNumber(V).NumberType of
    ntInteger, ntInt64:
      Result := V.AsInt64;
    ntQWord:
      if V.AsQWord <= QWord(High(Int64)) then
        Result := Int64(V.AsQWord);
    ntFloat:
      begin
        // never rounded before it is known to fit
        F := V.AsFloat;
        if (F >= -9.0e15) and (F <= 9.0e15) and (Frac(F) = 0) then
          Result := Trunc(F);
      end;
  end;
end;

function JBool(AObject: TJSONObject; const AName: string; ADefault: Boolean): Boolean;
var
  V: TJSONData;
begin
  Result := ADefault;
  if AObject = nil then
    Exit;
  V := AObject.Find(AName, jtBoolean);
  if V <> nil then
    Result := V.AsBoolean;
end;

function ParseByteRange(const ARange: string; ALength: Int64; out AFirst, ALast: Int64): Boolean;
var
  S, A, B: string;
  P: Integer;
  N: Int64;
begin
  Result := False;
  AFirst := 0;
  ALast := ALength - 1;
  S := Trim(ARange);
  if (ALength <= 0) or not SameText(Copy(S, 1, 6), 'bytes=') then
    Exit;
  S := Trim(Copy(S, 7, MaxInt));
  // one range only (a player asks for one)
  P := Pos(',', S);
  if P > 0 then
    S := Copy(S, 1, P - 1);
  P := Pos('-', S);
  if P = 0 then
    Exit;
  A := Trim(Copy(S, 1, P - 1));
  B := Trim(Copy(S, P + 1, MaxInt));
  if A = '' then
  begin
    // the last N bytes - N looked at before anything is taken from the
    // length with it (delivery 29: a caller's number is checked first)
    N := StrToInt64Def(B, 0);
    if N <= 0 then
      Exit;
    if N >= ALength then
      AFirst := 0
    else
      AFirst := ALength - N;
  end
  else
  begin
    AFirst := StrToInt64Def(A, -1);
    if B <> '' then
      ALast := StrToInt64Def(B, -1);
  end;
  if ALast > ALength - 1 then
    ALast := ALength - 1;
  Result := (AFirst >= 0) and (AFirst <= ALast);
end;

{$ifdef darwin}
{ macOS's version ("15.2"; '' when not found): ProductVersion of
  /System/Library/CoreServices/SystemVersion.plist, an XML property list. }
function MacVersion: string;
var
  L: TStringList;
  T: string;
  P, Q: Integer;
begin
  Result := '';
  L := TStringList.Create;
  try
    try
      L.LoadFromFile('/System/Library/CoreServices/SystemVersion.plist');
      T := L.Text;
      P := Pos('<key>ProductVersion</key>', T);
      if P = 0 then
        Exit;
      Delete(T, 1, P);
      P := Pos('<string>', T);
      Q := Pos('</string>', T);
      if (P > 0) and (Q > P) then
        Result := Trim(Copy(T, P + 8, Q - P - 8));
    except
      Result := '';
    end;
  finally
    L.Free;
  end;
end;
{$endif}

function MachineOs: string;
{$ifdef unix}
var
  L: TStringList;
  V: string;
{$endif}
begin
  {$ifdef windows}
  Result := 'Windows';
  {$else}
  Result := {$I %FPCTARGETOS%};
  {$endif}
  {$ifdef darwin}
  // "macOS 15.2" (delivery 34): its version is in a property list
  V := MacVersion;
  if V <> '' then
    Result := 'macOS ' + V;
  {$endif}
  {$ifdef unix}
  if FileExists('/etc/os-release') then
  begin
    L := TStringList.Create;
    try
      try
        L.LoadFromFile('/etc/os-release');
        V := Trim(L.Values['PRETTY_NAME']);
        if (Length(V) >= 2) and (V[1] in ['"', '''']) and (V[Length(V)] = V[1]) then
          V := Copy(V, 2, Length(V) - 2);
        if V <> '' then
          Result := V;
      except
        // not readable: the system's plain name stays
      end;
    finally
      L.Free;
    end;
  end;
  {$endif}
  Result := Result + ' (' + {$I %FPCTARGETCPU%} + ')';
end;

function MachineName: string;
{$ifdef unix}
var
  L: TStringList;
  Node: TUtsName;
{$endif}
begin
  Result := Trim(GetEnvironmentVariable('COMPUTERNAME'));
  if Result = '' then
    Result := Trim(GetEnvironmentVariable('HOSTNAME'));
  {$ifdef unix}
  if (Result = '') and FileExists('/etc/hostname') then
  begin
    L := TStringList.Create;
    try
      try
        L.LoadFromFile('/etc/hostname');
        if L.Count > 0 then
          Result := Trim(L[0]);
      except
        Result := '';
      end;
    finally
      L.Free;
    end;
  end;
  // macOS has no /etc/hostname and no HOSTNAME (delivery 34): the
  // kernel's node name, "Simons-Mac-mini-2.local", without its domain
  if Result = '' then
  begin
    Node := Default(TUtsName);
    if fpUname(Node) = 0 then
    begin
      Result := Trim(StrPas(PChar(@Node.Nodename[0])));
      if Pos('.', Result) > 1 then
        Result := Copy(Result, 1, Pos('.', Result) - 1);
    end;
  end;
  {$endif}
end;

function LinkIsNonce(const AText: string): Boolean;
var
  I: Integer;
begin
  Result := Length(AText) = 32;
  if Result then
    for I := 1 to Length(AText) do
      if not (AText[I] in ['0'..'9', 'a'..'f', 'A'..'F']) then
        Exit(False);
end;

function LinkIsId(const AText: string): Boolean;
begin
  if Length(AText) = 36 then
    Result := (AText[9] = '-') and (AText[14] = '-') and (AText[19] = '-') and (AText[24] = '-') and
      LinkIsNonce(StringReplace(AText, '-', '', [rfReplaceAll]))
  else
    Result := LinkIsNonce(AText);
end;

function LinkHmac(const AKey, AText: string): string;
begin
  Result := HmacSha256Hex(AKey, AText);
end;

function LinkServerProof(const AToken, AServerId, AClientId, ANonce, AAddress: string): string;
begin
  Result := LinkHmac(LowerCase(AToken), 'link2 server ' + LowerCase(AServerId) + ' ' + LowerCase(AClientId) +
    ' ' + LowerCase(ANonce) + ' ' + AAddress);
end;

function LinkUnescape(const AText: string): string;
var
  I, V: Integer;
begin
  // byte by byte (strings are UTF-8 bytes): %XX is one byte of them
  Result := '';
  I := 1;
  while I <= Length(AText) do
  begin
    if (AText[I] = '%') and (I + 2 <= Length(AText)) and TryStrToInt('$' + Copy(AText, I + 1, 2), V) then
    begin
      Result := Result + Chr(V);
      Inc(I, 3);
    end
    else
    begin
      Result := Result + AText[I];
      Inc(I);
    end;
  end;
end;

function LinkCallProof(const AToken, ASession, ANonce, AMethod, ATarget: string): string;
begin
  Result := LinkHmac(LowerCase(AToken), 'link2 call ' + LowerCase(ASession) + ' ' + LowerCase(ANonce) + ' ' +
    UpperCase(AMethod) + ' ' + LinkUnescape(ATarget));
end;

function LinkSliceProof(const AToken, ASession, APath, AOffset, ALength: string): string;
begin
  Result := LinkHmac(LowerCase(AToken), 'link2 slice ' + LowerCase(ASession) + ' ' + APath + ' ' + AOffset +
    ' ' + ALength);
end;

function LinkTicketToken(const ASecret, AServerId, AClientId: string): string;
begin
  Result := Copy(LinkHmac(LowerCase(ASecret), 'link2 token ' + LowerCase(AServerId) + ' ' +
    LowerCase(AClientId)), 1, 32);
end;

function LinkPairedProof(const AToken, ANonce: string): string;
begin
  Result := LinkHmac(LowerCase(AToken), 'link2 paired ' + LowerCase(ANonce));
end;

function LinkAdminProof(const AAdminToken, AServerId, AClientId, ANonce: string): string;
begin
  Result := LinkHmac(LowerCase(Trim(AAdminToken)), 'bookmanagerd admin ' + LowerCase(AServerId) + ' ' +
    LowerCase(AClientId) + ' ' + LowerCase(ANonce));
end;

function LinkAdminToken(const AAdminToken, AServerId, AClientId: string): string;
begin
  Result := Copy(LinkHmac(LowerCase(Trim(AAdminToken)), 'bookmanagerd admin token ' + LowerCase(AServerId) + ' ' +
    LowerCase(AClientId)), 1, 32);
end;

function LinkControlProof(const ALocalToken, AServerId, ANonce, AAddress: string): string;
begin
  Result := LinkHmac(LowerCase(Trim(ALocalToken)), 'bookmanagerd control ' + LowerCase(AServerId) + ' ' +
    LowerCase(ANonce) + ' ' + AAddress);
end;

function LinkBodyDigest(const ABody: string): string;
begin
  Result := Sha256Hex(ABody);
end;

const
  { What pins an address is its last value: this name, '=', 64 hex digits. }
  PIN_NAME = 'raw=';
  { How many characters that is, with the '?' or '&' before it. }
  PIN_LENGTH = 1 + 4 + 64;

function LinkPinTarget(const ATarget: string): string;
begin
  if Pos('?', ATarget) > 0 then
    Result := ATarget + '&' + PIN_NAME + Sha256Hex(ATarget)
  else
    Result := ATarget + '?' + PIN_NAME + Sha256Hex(ATarget);
end;

function LinkTargetPinned(const ATarget: string): Boolean;
var
  Before: Integer;
begin
  Result := False;
  Before := Length(ATarget) - PIN_LENGTH;
  if Before < 1 then
    Exit;
  if not (ATarget[Before + 1] in ['?', '&']) or (Copy(ATarget, Before + 2, Length(PIN_NAME)) <> PIN_NAME) then
    Exit;
  // (the '?' is the address's first one: what is before it is the path)
  if (ATarget[Before + 1] = '?') and (Pos('?', ATarget) <> Before + 1) then
    Exit;
  Result := SameSecret(LowerCase(Copy(ATarget, Length(ATarget) - 63, 64)), Sha256Hex(Copy(ATarget, 1, Before)));
end;

{ The bytes a text of hex digits stands for; False when it is not one (an
  odd length, another character). }
function HexToBytes(const AHex: string; out ABytes: string): Boolean;
var
  I, V: Integer;
begin
  Result := False;
  ABytes := '';
  if Odd(Length(AHex)) then
    Exit;
  SetLength(ABytes, Length(AHex) div 2);
  for I := 1 to Length(ABytes) do
  begin
    if not (AHex[I * 2 - 1] in ['0'..'9', 'a'..'f', 'A'..'F']) or
      not (AHex[I * 2] in ['0'..'9', 'a'..'f', 'A'..'F']) or not TryStrToInt('$' + Copy(AHex, I * 2 - 1, 2), V) then
    begin
      ABytes := '';
      Exit;
    end;
    ABytes[I] := Chr(V);
  end;
  Result := True;
end;

{ AText's bytes XOR the seal's key for this call and this value (LinkSeal):
  the same call seals and opens. }
function SealXor(const AToken, ASession, ANonce, AWhat, AText: string): string;
var
  I, Block: Integer;
  Key: string;
begin
  Result := AText;
  Key := '';
  for I := 1 to Length(AText) do
  begin
    if (I - 1) mod 32 = 0 then
    begin
      Block := (I - 1) div 32;
      // (a hash's 64 hex digits always are 32 bytes)
      HexToBytes(LinkHmac(LowerCase(AToken), 'bookmanagerd seal key ' + LowerCase(ASession) + ' ' +
        LowerCase(ANonce) + ' ' + AWhat + ' ' + IntToStr(Block)), Key);
    end;
    Result[I] := Chr(Ord(AText[I]) xor Ord(Key[(I - 1) mod 32 + 1]));
  end;
end;

{ The seal's tag over the hex of what was sealed (LinkSeal). }
function SealTag(const AToken, ASession, ANonce, AWhat, AHex: string): string;
begin
  Result := Copy(LinkHmac(LowerCase(AToken), 'bookmanagerd seal tag ' + LowerCase(ASession) + ' ' +
    LowerCase(ANonce) + ' ' + AWhat + ' ' + AHex), 1, 32);
end;

function LinkSeal(const AToken, ASession, ANonce, AWhat, AText: string): string;
var
  Hex: string;
begin
  Hex := BytesToHex(SealXor(AToken, ASession, ANonce, AWhat, AText));
  Result := Hex + '.' + SealTag(AToken, ASession, ANonce, AWhat, Hex);
end;

function LinkUnseal(const AToken, ASession, ANonce, AWhat, ASealed: string; out AText: string): Boolean;
var
  P: Integer;
  Hex, Bytes: string;
begin
  Result := False;
  AText := '';
  P := Pos('.', ASealed);
  if (AToken = '') or (P = 0) then
    Exit;
  Hex := LowerCase(Copy(ASealed, 1, P - 1));
  // the tag first: nothing is made of a text that is not the caller's
  if not SameSecret(LowerCase(Copy(ASealed, P + 1, MaxInt)), SealTag(AToken, ASession, ANonce, AWhat, Hex)) then
    Exit;
  if not HexToBytes(Hex, Bytes) then
    Exit;
  AText := SealXor(AToken, ASession, ANonce, AWhat, Bytes);
  Result := True;
end;

{ TCappedStream }

constructor TCappedStream.Create(AMost: Int64);
begin
  inherited Create;
  FMost := AMost;
end;

function TCappedStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  if (Count > 0) and (Position + Count > FMost) then
    raise EStreamError.CreateFmt('an answer of more than %d bytes', [FMost]);
  Result := inherited Write(Buffer, Count);
end;

function TCappedStream.AsText: string;
begin
  Result := '';
  SetLength(Result, Size);
  if Size > 0 then
    Move(Memory^, Result[1], Size);
end;

function LinkSelfTest(out AWhy: string): Boolean;
var
  Token: string;
begin
  if not Sha256SelfTest(AWhy) then
    Exit(False);
  Result := False;
  // epubunum's notes/Link-protocol.md 12a
  if LinkServerProof('0123456789abcdef0123456789abcdef', '6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab',
    '9e8d7c6b-1111-4222-8333-444455556666', '00112233445566778899aabbccddeeff', '192.168.1.20:47821') <>
    '7915ec905401e944dcb83a1d635d4e8951dd68c0920099a72f935adbe37e1099' then
  begin
    AWhy := 'the link''s server proof (Link-protocol 12a) is not its test vector';
    Exit;
  end;
  // ... and 12c
  Token := LinkTicketToken('00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff',
    '6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab', '9e8d7c6b-1111-4222-8333-444455556666');
  if Token <> 'd84d1dbd54a5a108ed1afd1f24a88a6e' then
  begin
    AWhy := 'the link''s ticket token (Link-protocol 12c) is not its test vector';
    Exit;
  end;
  if LinkPairedProof(Token, '00112233445566778899aabbccddeeff') <>
    '7a3591828e83e390705c261ccb03383deac9cbced6f1044789b8ab12915b8ccf' then
  begin
    AWhy := 'the link''s pairing proof (Link-protocol 12c) is not its test vector';
    Exit;
  end;
  // the admin calls' own (notes/Admin-protocol.md, delivery 65): a seal of
  // one block and one of two, opened again, and an address pinned
  if (LinkSeal('0123456789abcdef0123456789abcdef', '00112233445566778899aabbccddeeff',
    'ffeeddccbbaa99887766554433221100', 'ask.key', 'ABCD-EFGH-JKMN') <>
    'f249d28439ad1740e7b45917f313.7949835746578fc094cf101a6af2d638') or
    (LinkSeal('0123456789abcdef0123456789abcdef', '00112233445566778899aabbccddeeff',
    'ffeeddccbbaa99887766554433221100', 'answer.url', 'https://link.epubunum.com/?code=ABCD-EFGH') <>
    '82d43dc10faf02888c536231f6c418787f166d77bac9d61486a8c33d6ce7e250c57835dd8f3dd47a35.' +
    'adc4bfa34f928ef35a671c22d37c8d3b') then
  begin
    AWhy := 'a sealed value (Admin-protocol) is not its test vector';
    Exit;
  end;
  if not LinkUnseal('0123456789abcdef0123456789abcdef', '00112233445566778899aabbccddeeff',
    'ffeeddccbbaa99887766554433221100', 'ask.key', 'f249d28439ad1740e7b45917f313.7949835746578fc094cf101a6af2d638',
    Token) or (Token <> 'ABCD-EFGH-JKMN') or
    LinkUnseal('0123456789abcdef0123456789abcdef', '00112233445566778899aabbccddeeff',
    'ffeeddccbbaa99887766554433221100', 'ask.code', 'f249d28439ad1740e7b45917f313.7949835746578fc094cf101a6af2d638',
    Token) then
  begin
    AWhy := 'a sealed value (Admin-protocol) does not open as it should';
    Exit;
  end;
  if (LinkPinTarget('/admin/browse?path=%2Fetc') <>
    '/admin/browse?path=%2Fetc&raw=81ec2f8878ab12db742b3a8e68d0a46a45c144830160affcafeb63f20bf18256') or
    not LinkTargetPinned(LinkPinTarget('/admin/status')) or
    LinkTargetPinned('/admin/browse?path=/etc&raw=' +
    '81ec2f8878ab12db742b3a8e68d0a46a45c144830160affcafeb63f20bf18256') then
  begin
    AWhy := 'a pinned address (Admin-protocol) is not its test vector';
    Exit;
  end;
  AWhy := '';
  Result := True;
end;

end.
