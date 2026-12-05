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
  { "link" in /info and in the announcements. }
  LINK_VERSION = 1;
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

{ A new id: a GUID, lower case, with its hyphens, without braces - as
  epubunum's Delphi programs write theirs, and as the link site wants an
  install id. }
function NewLinkId: string;

{ A new token: 32 hex digits, lower case - 16 bytes of the system's
  random source (Unix: /dev/urandom, delivery 24; Windows: a GUID, which
  is its random source's). }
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

{ A JSON object out of a text: nil when the text is not one. The caller
  frees it. }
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

implementation

uses
  jsonparser;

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

{$ifdef unix}
{ ACount bytes of the system's random source into ABuffer. Raises when it
  cannot be read: a secret is never made of anything else (off Linux,
  Free Pascal 3.2.2's CreateGUID falls back on Random - delivery 24). }
procedure SystemRandom(out ABuffer; ACount: Integer);
var
  F: TFileStream;
begin
  try
    F := TFileStream.Create('/dev/urandom', fmOpenRead or fmShareDenyNone);
    try
      F.ReadBuffer(ABuffer, ACount);
    finally
      F.Free;
    end;
  except
    on E: Exception do
      raise Exception.Create('no random bytes could be read (/dev/urandom): ' + E.Message);
  end;
end;
{$endif}

function NewToken: string;
{$ifdef unix}
var
  B: array[0..15] of Byte;
  I: Integer;
{$endif}
begin
  {$ifdef unix}
  SystemRandom(B, SizeOf(B));
  Result := '';
  for I := Low(B) to High(B) do
    Result := Result + LowerCase(IntToHex(B[I], 2));
  {$else}
  Result := StringReplace(NewLinkId, '-', '', [rfReplaceAll]);
  {$endif}
end;

function Tidy(const AText: string): string;
var
  I: Integer;
begin
  Result := Trim(AText);
  for I := 1 to Length(Result) do
    if Result[I] < ' ' then
      Result[I] := ' ';
  if Length(Result) > 80 then
    SetLength(Result, 80);
end;

function NewPairCode: string;
{$ifdef unix}
var
  N: LongWord;
{$else}
var
  G: TGUID;
{$endif}
begin
  {$ifdef unix}
  SystemRandom(N, SizeOf(N));
  Result := Format('%.6d', [Integer(N mod 1000000)]);
  {$else}
  if CreateGUID(G) <> 0 then
    raise Exception.Create('no code could be made');
  // the first 32 bits of a random GUID are all random
  Result := Format('%.6d', [Integer(G.D1 mod 1000000)]);
  {$endif}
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

function ParseJsonObject(const AText: string): TJSONObject;
var
  Data: TJSONData;
begin
  Result := nil;
  if Trim(AText) = '' then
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
    // the last N bytes
    AFirst := ALength - StrToInt64Def(B, 0);
    if AFirst < 0 then
      AFirst := 0;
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
  {$endif}
end;

end.
