(* The server's HTTP side: the link as a reader sees a BookManager
  (epubunum's notes/Link-protocol.md, section 5 - /info, pairing, /books,
  /book, /slice) and the calls of the admin program (/admin/...,
  notes/Admin-protocol.md here).

  fphttpserver, which comes with Free Pascal: a thread a connection, one
  request a connection. Every answer is JSON except /book and /slice;
  errors are ok false with an "error" text and a fitting status.

  WHO MAY CALL WHAT
  - /info, /pair, /pair/confirm, /pair/ticket: anybody on the network
    (the pairing calls are limited for everybody together).
  - everything else: a token (X-Link-Token, or token= in the address) -
    or, link 2 (delivery 26, epubunum's Link-protocol 12b), a session
    /info gave with its proof: X-Link-Id / -Session / -Nonce / -Proof, a
    /slice's id / session / proof in its address. The token is then never
    sent; the session stands for the pairing's token from the check on.
  - /admin/...: a pairing with the role "admin" - a ticket of the link
    site handed over by an installation called BookManagerAdmin of the
    same account, or the settings' admin token. Signed with a session as
    above (the admin program since delivery 28: it proves the server
    first and never sends a token), or X-Link-Token - never token= in the
    address, which is kept and shown in too many places (delivery 24).
  - /admin/adopt: anybody - it takes a proof of the admin token, never
    the token, and pairs the caller as admin (delivery 28). A proof is
    taken ONCE (delivery 65): its nonce is kept with the admin token.
  - A signed /admin/ call that has a body carries body=<SHA-256 of it> in
    its address (delivery 29): the proof signs the address, not the body,
    so without it whoever sat between the two could send other settings
    under a good proof.
  - A signed /admin/ call's address ends with raw=<SHA-256 of the address
    before it> (delivery 65): the proof signs the address un-escaped, so it
    fitted the same address escaped another way, which reads as other
    values. And what is secret in such a call or its answer - a pairing
    code, the link site's key and code, the admin token - is SEALED with the
    pairing's token (uLinkCommon.LinkSeal): the link signs, it hides
    nothing. A call with X-Link-Token (the command line, on this computer)
    pins and seals nothing.

  A BODY: JSON, 1 MB at most. A form with files in it (multipart) is
  refused before it is read (delivery 29): fphttpserver takes a body
  apart before this unit sees the request and writes each file of such a
  form to the temp folder - where Free Pascal 3.2.2 leaves it for ever.
  Anybody on the network could fill the disk so, a megabyte a call.

  PAIRING WITHOUT A SCREEN
  - a reader that shows a code (most of them): uReaders - the server asks
    it, the code is typed into the admin program;
  - by a ticket of the link site (/pair/ticket), when an account has the
    server;
  - by the 6-digit code (/pair, /pair/confirm - a reader that asks the
    server, the protocol's section 6a): the code is never printed or
    logged, it is shown by the admin program, which asks /admin/status. *)
unit uServer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, fphttpserver, httpdefs, fpjson, uSettings, uLibrary, uReaders;

const
  { Link 2's errors, the 401's "error" a caller acts on (12b). }
  LINK_SESSION_GONE = 'session gone';
  { ... the proof is not the pairing's. }
  LINK_NOT_PAIRED = 'not paired';
  { ... a nonce used before with the session. }
  LINK_USED_AGAIN = 'used again';

type
  { What a request is, read once. }
  TCall = record
    { GET, POST. }
    Method: string;
    { The path, lower case: '/books'. }
    Doc: string;
    { The address's query, still encoded. }
    Query: string;
    { The body (a POST's JSON). }
    Body: string;
    { The token sent ('' = none). }
    Token: string;
    { X-Link-Client, decoded: the caller's name. }
    ClientName: string;
    { The address it came from. }
    From: string;
    { The Range header. }
    Range: string;
    { Whether Token is a pairing's. }
    Paired: Boolean;
    { That pairing. }
    Who: TPairing;
    { /info only: the address and port the call came in on, as this
      server's socket has it ('' = not known; delivery 26). }
    Here: string;
    { Why a link 2 call was refused ('' = it was not, or none). }
    LinkError: string;
    { The call was signed with a link 2 session in its headers (its proof
      was good): no token came with it. Not a /slice signed in its address,
      which has no nonce. }
    Signed: Boolean;
    { A signed call's session and nonce ('' = not signed): what a secret of
      the call or of its answer is sealed with (delivery 65). }
    Session: string;
    Nonce: string;
  end;

  { A link 2 session this server gave with an /info proof (delivery 26). }
  TLinkSession = class
  public
    { The session (32 hex digits). }
    Session: string;
    { Whose: the caller's id. }
    Client: string;
    { When it was last used (GetTickCount64). }
    Tick: QWord;
    { The nonces used with it (sorted). }
    Nonces: TStringList;
    { A call signed with it was good: its caller holds the pairing's token.
      Until then it is anybody's /info, and counts apart (delivery 28). }
    Proved: Boolean;
    { An empty one. }
    constructor Create;
    { Frees the nonces. }
    destructor Destroy; override;
  end;

  { The tickets of one address the link site refused in the minute
    counted. }
  TTicketFrom = record
    { The address. }
    From: string;
    { How many. }
    Wrong: Integer;
  end;

  { The HTTP server. }
  TBookServer = class
  private
    { Who the server is, and who is paired. }
    FSettings: TSettings;
    { The books. }
    FLibrary: TLibrary;
    { The readers that show a code. }
    FReaders: TReaders;
    { fphttpserver's server. }
    FHttp: TFPHTTPServer;
    { The thread it accepts in. }
    FThread: TThread;
    { Backing field of Port. }
    FPort: Integer;
    { When it started (GetTickCount64 - delivery 65: the times this unit
      counts by are the system's steady clock, not the wall's, which a Pi
      without a clock of its own sets forward after its start and summer
      time moves by an hour - a code ran out at once, or lasted an hour). }
    FStarted: QWord;
    { Guards the pairing fields below. }
    FLock: TCriticalSection;
    { The code offered ('' = none). }
    FPairCode: string;
    { Who asked for it: what its pairing is kept under - the id it gave
      (FPairHasId), else its client= (a reader's id, 6a; a name). }
    FPairClient: string;
    { Whether FPairClient is the `id` /pair was given (delivery 30): the
      pairing is kept under it whatever /pair/confirm's client= says. }
    FPairHasId: Boolean;
    { Who asked for it: its name. }
    FPairName: string;
    { The code works until then (GetTickCount64). }
    FPairUntil: QWord;
    { Wrong codes so far. }
    FPairWrong: Integer;
    { Refused in the admin program. }
    FPairRefused: Boolean;
    { No code is offered until then (GetTickCount64; 0 = no wait). }
    FPairBlockedUntil: QWord;
    { How often a code was ended by wrong codes in a row. }
    FPairBurnt: Integer;
    { The minute the refused tickets are counted in began then
      (GetTickCount64; 0 = none yet). }
    FTicketSince: QWord;
    { Tickets refused in it, whoever sent them. }
    FTicketWrong: Integer;
    { ... and by the address they came from. }
    FTicketFrom: array of TTicketFrom;
    { The link 2 sessions given (TLinkSession; under FLock). }
    FSessions: TFPList;
    { The link's hashes passed their self-test at the start: link 2 is
      spoken (else link 1, and the log says why). }
    FLink2: Boolean;
    { The tickets of AFrom counted in this minute, ADelta (+1, -1 or 0)
      added first; the lock is held. }
    function TicketWrongOf(const AFrom: string; ADelta: Integer): Integer;
    { fphttpserver's event: a request. }
    procedure HandleRequest(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
      var AResponse: TFPHTTPConnectionResponse);
    { fphttpserver's event: a connection went wrong (a player that hung
      up in the middle of a slice). }
    procedure HandleError(Sender: TObject; E: Exception);
    { Whether a ticket of the link site is taken now. }
    function TakesTickets: Boolean;
    { GET /info. }
    procedure DoInfo(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { POST /pair. }
    procedure DoPair(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { POST /pair/confirm. }
    procedure DoPairConfirm(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { POST /pair/ticket. }
    procedure DoPairTicket(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { POST /admin/adopt: the admin token proved, the caller paired as admin
      (delivery 28). }
    procedure DoAdopt(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { GET /space. }
    procedure DoSpace(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { GET /book. }
    procedure DoBook(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { GET /slice. }
    procedure DoSlice(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { Everything under /admin/. }
    procedure DoAdmin(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { GET /admin/status' answer, for ACall: the pairing code in it is sealed
      for a signed call (delivery 65). }
    function StatusJson(const ACall: TCall): TJSONObject;
    { POST /admin/config: the settings a JSON body names. }
    procedure ApplyConfig(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { GET /admin/browse. }
    procedure DoBrowse(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
    { A new link 2 session for AClient: kept; those unused for
      LINK_SESSION_LASTS forgotten, and the caller's oldest not yet proved
      beyond SESSIONS_PENDING - an /info is anybody's to ask, so it never
      pushes out a session the caller has used (delivery 28). }
    function NewSession(const AClient: string): string;
    { The pairing's token ASession stands for when it is AClient's and
      still lasts - nothing changed: the proof is checked first. AErr: why
      not. }
    function SessionToken(const ASession, AClient: string; out AErr: string): string;
    { A call signed with ASession had a good proof: ANonce ('' = none, a
      /slice address) taken as used - checked and kept in ONE step (delivery
      28: two at once both passed) - the session lasts again and is proved.
      False, AErr why, when it is gone or the nonce was used. }
    function SessionUse(const ASession, AClient, ANonce: string; out AErr: string): Boolean;
    { The token a link 2 call stands for ('' = it carries no proof, or
      AErr why it is refused). }
    function CallToken(ARequest: TFPHTTPConnectionRequest; const ACall: TCall; out AErr: string;
      out ASession, ANonce: string): string;
    { A secret AText for the answer to ACall, under the name AName of
      AObject (delivery 65): sealed, as AName + 'Sealed', when the call was
      signed - the admin program, a panel on another computer - and as it is
      when it came with a token (the command line, on this computer). AWhat:
      the value's place in the answer ("code", "pairing.code"). }
    procedure AddSecret(const ACall: TCall; AObject: TJSONObject; const AName, AWhat, AText: string);
    { A secret of ACall's address (delivery 65): the value AName + 'Sealed'
      opened when the call was signed, the value AName as it is when it came
      with a token. False: a signed call that sent it unsealed, or sealed for
      another call. }
    function SecretOf(const ACall: TCall; const AName: string; out AValue: string): Boolean;
  public
    { A server for ASettings' identity, ALibrary's books and AReaders'
      pairings; not started. }
    constructor Create(ASettings: TSettings; ALibrary: TLibrary; AReaders: TReaders);
    { Frees what is the server's own; the HTTP server is left to the
      process's end (fphttpserver's accept does not come back by itself). }
    destructor Destroy; override;
    { Starts listening on the settings' port or the next free of the nine
      after it: the port. Raises when none is free. }
    function Start: Integer;
    { Whether it still listens. }
    function Running: Boolean;
    { The port listened on (0 = not started). }
    property Port: Integer read FPort;
  end;

implementation

uses
  // the connection's own address (/info's proof, delivery 26) - first, so
  // that no name of theirs hides one of the units after them
  sockets, ssockets,
  Math, Types, httpprotocol, uLinkCommon, uLinkSite, uNet, uLog, uVersion, uActivate;

const
  { Tickets refused in a minute, whoever sent them, before none is looked
    at: each one looked at is a call to the link site. One address has
    LINK_TICKET_TRIES of them. }
  TICKET_TRIES_ALL = 30;
  { Addresses the refused tickets are counted for apart. }
  TICKET_ADDRESSES = 64;
  { Sessions /info gave a caller that no call has used yet, kept at most
    (beside the LINK_SESSIONS_PER_CLIENT it has used). }
  SESSIONS_PENDING = 4;
  { The longest body of a request read (bytes): the settings' JSON is a
    few kB; fphttpserver itself would take 2 GB into memory (delivery 28). }
  BODY_MOST = 1024 * 1024;
  { How long a connection may send nothing while its request is read (ms) -
    not while an answer is written: a paused player holds that. }
  READ_TIMEOUT_MS = 30000;

// "Parameter not used" (5024) is off from here: fphttpserver's events and
// TStream's methods have their parameters whether they are read or not.
// BELOW the last uses clause - above it the compiler forgot the setting when it
// went off to compile a used unit (zip 06)
{$warn 5024 off}

type
  { Bytes AStart .. AStart + ALength - 1 of a file as a stream of its
    own: fphttpserver sends a stream from its first byte to its last. }
  TWindowStream = class(TStream)
  private
    { The file (owned). }
    FFile: TFileStream;
    { Where the window begins in the file. }
    FStart: Int64;
    { The window's length. }
    FLength: Int64;
    { The place in the window. }
    FPos: Int64;
    { What a timed answer is logged as ('' = not timed), when it began, the
      furthest place read (delivery 71). }
    FTimedAs: string;
    FBegan: QWord;
    FFurthest: Int64;
  protected
    { The window's length. }
    function GetSize: Int64; override;
  public
    { A window on AFile, which is freed with it. }
    constructor Create(AFile: TFileStream; AStart, ALength: Int64);
    { Its sending logged when it is freed (the answer sent, or the
      connection gone): AWhat, how much, how long, how fast. }
    procedure TimeAs(const AWhat: string);
    { Closes the file (and logs a timed answer). }
    destructor Destroy; override;
    { Reads within the window. }
    function Read(var Buffer; Count: Longint): Longint; override;
    { Nothing is written. }
    function Write(const Buffer; Count: Longint): Longint; override;
    { Moves within the window. }
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;

  { A connection whose request is limited (delivery 28): a body of at most
    BODY_MOST, nothing heard for READ_TIMEOUT_MS ends it. }
  TBookConnection = class(TFPHTTPConnection)
  protected
    { Refuses a body longer than BODY_MOST before any of it is taken. }
    procedure ReadRequestContent(ARequest: TFPHTTPConnectionRequest); override;
    { The socket's read timeout. }
    procedure SetupSocket; override;
  end;

  { fphttpserver's server, with TBookConnection's connections. }
  TBookHttp = class(TFPHTTPServer)
  protected
    { A TBookConnection. }
    function CreateConnection(Data: TSocketStream): TFPHTTPConnection; override;
  end;

  { The thread fphttpserver accepts in (Active := True does not come
    back). }
  TServeThread = class(TThread)
  private
    { The server. }
    FHttp: TFPHTTPServer;
  protected
    { Listens. }
    procedure Execute; override;
  public
    { Starts listening with AHttp. }
    constructor Create(AHttp: TFPHTTPServer);
  end;

{ TWindowStream }

constructor TWindowStream.Create(AFile: TFileStream; AStart, ALength: Int64);
begin
  inherited Create;
  FFile := AFile;
  FStart := AStart;
  FLength := ALength;
  FPos := 0;
end;

procedure TWindowStream.TimeAs(const AWhat: string);
begin
  FTimedAs := AWhat;
  FBegan := GetTickCount64;
end;

destructor TWindowStream.Destroy;
var
  Ms: QWord;
  Mb, Rate: Double;
begin
  // the owner 2026-12-12 14:42, to time a download from the Zero: the
  // stream is freed by fphttpserver once its last byte is written to the
  // socket (or the connection broke) - near enough the transfer's end
  if FTimedAs <> '' then
  begin
    Ms := GetTickCount64 - FBegan;
    if Ms = 0 then
      Ms := 1;
    Mb := FFurthest / (1024 * 1024);
    Rate := Mb / (Ms / 1000);
    if FFurthest >= FLength then
      Log('%s - %.1f MB in %.1f s, %.2f MB/s (%.1f Mbit/s)', [FTimedAs, Mb, Ms / 1000, Rate, Rate * 8.388608])
    else
      Log('%s - stopped after %.1f of %.1f MB, %.1f s, %.2f MB/s', [FTimedAs, Mb, FLength / (1024 * 1024),
        Ms / 1000, Rate]);
  end;
  FFile.Free;
  inherited Destroy;
end;

function TWindowStream.GetSize: Int64;
begin
  Result := FLength;
end;

function TWindowStream.Read(var Buffer; Count: Longint): Longint;
begin
  Result := 0;
  if (Count <= 0) or (FPos >= FLength) then
    Exit;
  if Count > FLength - FPos then
    Count := Longint(FLength - FPos);
  FFile.Position := FStart + FPos;
  Result := FFile.Read(Buffer, Count);
  if Result > 0 then
    Inc(FPos, Result);
  if FPos > FFurthest then
    FFurthest := FPos;
end;

function TWindowStream.Write(const Buffer; Count: Longint): Longint;
begin
  Result := 0;
end;

function TWindowStream.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin
  case Origin of
    soBeginning: FPos := Offset;
    soCurrent: FPos := FPos + Offset;
    soEnd: FPos := FLength + Offset;
  end;
  if FPos < 0 then
    FPos := 0;
  if FPos > FLength then
    FPos := FLength;
  Result := FPos;
end;

{ TBookConnection }

procedure TBookConnection.ReadRequestContent(ARequest: TFPHTTPConnectionRequest);
begin
  if ARequest.ContentLength > BODY_MOST then
    raise EHTTPServer.CreateFmt('a body of %d bytes - %d at most', [ARequest.ContentLength, BODY_MOST]);
  // a form with files (delivery 29): refused before a byte of it is read -
  // httpdefs would write each of its files to the temp folder (its
  // InitPostVars, before any handler), and nothing ever deletes them
  if Pos('MULTIPART/', UpperCase(ARequest.ContentType)) > 0 then
    raise EHTTPServer.Create('a multipart body - this server takes JSON only');
  inherited ReadRequestContent(ARequest);
end;

procedure TBookConnection.SetupSocket;
var
  {$ifdef windows}
  Wait: LongWord;
  {$else}
  Wait: record
    Seconds: PtrInt;
    Micros: PtrInt;
  end;
  {$endif}
begin
  inherited SetupSocket;
  // reading only (SO_RCVTIMEO): TSocketStream.IOTimeout would time the
  // writes out too, and a player that pauses stops reading its answer
  {$ifdef windows}
  Wait := READ_TIMEOUT_MS;
  {$else}
  Wait.Seconds := READ_TIMEOUT_MS div 1000;
  Wait.Micros := 0;
  {$endif}
  fpSetSockOpt(Socket.Handle, SOL_SOCKET, SO_RCVTIMEO, @Wait, SizeOf(Wait));
end;

{ TBookHttp }

function TBookHttp.CreateConnection(Data: TSocketStream): TFPHTTPConnection;
begin
  Result := TBookConnection.Create(Self, Data);
end;

{ TServeThread }

constructor TServeThread.Create(AHttp: TFPHTTPServer);
begin
  FHttp := AHttp;
  inherited Create(False);
end;

procedure TServeThread.Execute;
begin
  try
    FHttp.Active := True;
  except
    on E: Exception do
      Log('http: the server stopped: %s', [E.Message]);
  end;
end;

{ Answers }

{ Sends AStream (freed by the response) as the whole answer. }
procedure SendStream(AResponse: TFPHTTPConnectionResponse; ACode: Integer; const AType: string;
  AStream: TStream; ALength: Int64);
begin
  AResponse.Code := ACode;
  AResponse.ContentType := AType;
  AResponse.ContentStream := AStream;
  AResponse.FreeContentStream := True;
  // the property is 32 bits wide: a longer answer writes the header itself
  if ALength <= High(Longint) then
    AResponse.ContentLength := Longint(ALength)
  else
    AResponse.SetHeader(hhContentLength, IntToStr(ALength));
end;

{ Sends a text of JSON. }
procedure SendText(AResponse: TFPHTTPConnectionResponse; ACode: Integer; const AText: string);
var
  S: TStringStream;
begin
  S := TStringStream.Create(AText);
  SendStream(AResponse, ACode, 'application/json; charset=utf-8', S, S.Size);
end;

{ Sends a JSON object (freed here). }
procedure SendJson(AResponse: TFPHTTPConnectionResponse; AJson: TJSONObject);
begin
  try
    SendText(AResponse, 200, AJson.AsJSON);
  finally
    AJson.Free;
  end;
end;

{ Sends ok true and nothing else. }
procedure SendOk(AResponse: TFPHTTPConnectionResponse);
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  O.Add('ok', True);
  SendJson(AResponse, O);
end;

{ Sends an error: ok false and why. }
procedure SendError(AResponse: TFPHTTPConnectionResponse; ACode: Integer; const AWhy: string);
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('ok', False);
    O.Add('error', AWhy);
    SendText(AResponse, ACode, O.AsJSON);
  finally
    O.Free;
  end;
end;

{ Deletes the files fphttpserver wrote for a form with files in it, should
  one have come in after all (delivery 29 - TBookConnection refuses such a
  body; this is for a Free Pascal that takes another way to InitPostVars).
  Their names are the request's own: nothing a caller named is deleted. }
procedure DropUploads(ARequest: TFPHTTPConnectionRequest);
var
  I: Integer;
  Temp: string;
begin
  try
    for I := ARequest.Files.Count - 1 downto 0 do
    begin
      Temp := ARequest.Files[I].LocalFileName;
      if Temp <> '' then
        DeleteFile(Temp);
    end;
  except
    // nothing to be done about it here
  end;
end;

{ TLinkSession }

constructor TLinkSession.Create;
begin
  inherited Create;
  Nonces := TStringList.Create;
  Nonces.Sorted := True;
  Nonces.Duplicates := dupIgnore;
end;

destructor TLinkSession.Destroy;
begin
  Nonces.Free;
  inherited Destroy;
end;

{ TBookServer }

constructor TBookServer.Create(ASettings: TSettings; ALibrary: TLibrary; AReaders: TReaders);
var
  Why: string;
begin
  inherited Create;
  FSettings := ASettings;
  FLibrary := ALibrary;
  FReaders := AReaders;
  FLock := TCriticalSection.Create;
  FSessions := TFPList.Create;
  // link 2's hashes checked against their vectors before a proof is given
  // (a wrong SHA-256 would make every proof wrong)
  FLink2 := LinkSelfTest(Why);
  if FLink2 then
    Log('link: speaks link %d - pairings proved, calls signed (the hashes passed their self-test)',
      [LINK_VERSION])
  else
    Log('link: LINK 2 IS OFF - the hashes failed their self-test (%s); link 1 only: a reader of link 2 ' +
      'will say this server needs updating', [Why]);
end;

destructor TBookServer.Destroy;
var
  I: Integer;
begin
  // FHttp and FThread stay: the accept only ends with the process
  for I := 0 to FSessions.Count - 1 do
    TLinkSession(FSessions[I]).Free;
  FSessions.Free;
  FLock.Free;
  inherited Destroy;
end;

function TBookServer.NewSession(const AClient: string): string;
var
  I, Count, Oldest: Integer;
  Now64, OldestTick: QWord;
  S: TLinkSession;
begin
  Result := NewToken;
  Now64 := GetTickCount64;
  FLock.Enter;
  try
    // the ones unused too long go
    for I := FSessions.Count - 1 downto 0 do
      if Now64 - TLinkSession(FSessions[I]).Tick > QWord(LINK_SESSION_LASTS) * 1000 then
      begin
        TLinkSession(FSessions[I]).Free;
        FSessions.Delete(I);
      end;
    // the caller's oldest not yet used, beyond the newest SESSIONS_PENDING
    // - 1: whoever asks /info with a paired id (they are announced) pushes
    // out only sessions nobody has used, never the reader's own (delivery
    // 28 - four /info calls a second kept a reader out)
    repeat
      Count := 0;
      Oldest := -1;
      OldestTick := High(QWord);
      for I := 0 to FSessions.Count - 1 do
        if (TLinkSession(FSessions[I]).Client = AClient) and not TLinkSession(FSessions[I]).Proved then
        begin
          Inc(Count);
          if TLinkSession(FSessions[I]).Tick < OldestTick then
          begin
            OldestTick := TLinkSession(FSessions[I]).Tick;
            Oldest := I;
          end;
        end;
      if (Count >= SESSIONS_PENDING) and (Oldest >= 0) then
      begin
        TLinkSession(FSessions[Oldest]).Free;
        FSessions.Delete(Oldest);
      end;
    until (Count < SESSIONS_PENDING) or (Oldest < 0);
    S := TLinkSession.Create;
    S.Session := Result;
    S.Client := AClient;
    S.Tick := Now64;
    FSessions.Add(S);
  finally
    FLock.Leave;
  end;
end;

function TBookServer.SessionToken(const ASession, AClient: string; out AErr: string): string;
var
  I: Integer;
  Found: Boolean;
  Now64: QWord;
begin
  Result := '';
  AErr := '';
  Now64 := GetTickCount64;
  Found := False;
  FLock.Enter;
  try
    for I := 0 to FSessions.Count - 1 do
      if TLinkSession(FSessions[I]).Session = LowerCase(ASession) then
      begin
        Found := (TLinkSession(FSessions[I]).Client = CleanId(AClient)) and
          (Now64 - TLinkSession(FSessions[I]).Tick <= QWord(LINK_SESSION_LASTS) * 1000);
        Break;
      end;
  finally
    FLock.Leave;
  end;
  if not Found then
  begin
    AErr := LINK_SESSION_GONE;
    Exit;
  end;
  // found by the caller's id, never by a name (12b)
  Result := FSettings.TokenOfId(AClient);
  if Result = '' then
    AErr := LINK_NOT_PAIRED;
end;

function TBookServer.SessionUse(const ASession, AClient, ANonce: string; out AErr: string): Boolean;
var
  I, K, Found, Index, Count, Oldest: Integer;
  S: TLinkSession;
  Now64, OldestTick: QWord;
begin
  Result := False;
  AErr := '';
  Now64 := GetTickCount64;
  FLock.Enter;
  try
    Found := -1;
    for I := 0 to FSessions.Count - 1 do
      if TLinkSession(FSessions[I]).Session = LowerCase(ASession) then
      begin
        Found := I;
        Break;
      end;
    if (Found < 0) or (TLinkSession(FSessions[Found]).Client <> CleanId(AClient)) then
    begin
      AErr := LINK_SESSION_GONE;
      Exit;
    end;
    S := TLinkSession(FSessions[Found]);
    if Now64 - S.Tick > QWord(LINK_SESSION_LASTS) * 1000 then
    begin
      S.Free;
      FSessions.Delete(Found);
      AErr := LINK_SESSION_GONE;
      Exit;
    end;
    if ANonce <> '' then
    begin
      // looked for and kept under the same lock: a call sent twice at once
      // is taken once (delivery 28)
      if S.Nonces.Find(LowerCase(ANonce), Index) then
      begin
        AErr := LINK_USED_AGAIN;
        Exit;
      end;
      // one caller does not fill the server's memory: proved again
      if S.Nonces.Count >= LINK_SESSION_NONCES_MAX then
      begin
        S.Free;
        FSessions.Delete(Found);
        AErr := LINK_SESSION_GONE;
        Exit;
      end;
      S.Nonces.Add(LowerCase(ANonce));
    end;
    S.Tick := Now64;
    if not S.Proved then
    begin
      S.Proved := True;
      // the caller's used sessions: its newest LINK_SESSIONS_PER_CLIENT
      repeat
        Count := 0;
        Oldest := -1;
        OldestTick := High(QWord);
        for K := 0 to FSessions.Count - 1 do
          if (TLinkSession(FSessions[K]).Client = S.Client) and TLinkSession(FSessions[K]).Proved then
          begin
            Inc(Count);
            if TLinkSession(FSessions[K]).Tick < OldestTick then
            begin
              OldestTick := TLinkSession(FSessions[K]).Tick;
              Oldest := K;
            end;
          end;
        if (Count > LINK_SESSIONS_PER_CLIENT) and (Oldest >= 0) then
        begin
          TLinkSession(FSessions[Oldest]).Free;
          FSessions.Delete(Oldest);
        end;
      until (Count <= LINK_SESSIONS_PER_CLIENT) or (Oldest < 0);
    end;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TBookServer.CallToken(ARequest: TFPHTTPConnectionRequest; const ACall: TCall; out AErr: string;
  out ASession, ANonce: string): string;
var
  Session, Client, Nonce, Proof: string;
begin
  Result := '';
  AErr := '';
  ASession := '';
  ANonce := '';
  if not FLink2 then
    Exit;
  try
    Session := Trim(ARequest.GetFieldByName('X-Link-Session'));
    if Session <> '' then
    begin
      Client := CleanId(Tidy(ARequest.GetFieldByName('X-Link-Id')));
      Nonce := Trim(ARequest.GetFieldByName('X-Link-Nonce'));
      Proof := LowerCase(Trim(ARequest.GetFieldByName('X-Link-Proof')));
      if (Client = '') or not LinkIsNonce(Nonce) or (Length(Proof) <> 64) then
      begin
        AErr := LINK_NOT_PAIRED;
        Exit;
      end;
      // the session and the token first, without the nonce: a wrong proof
      // uses no nonce up
      Result := SessionToken(Session, Client, AErr);
      if Result = '' then
        Exit;
      // the target as the request line has it (ARequest.URL: the path and
      // the query, as sent)
      if not SameSecret(Proof, LinkCallProof(Result, Session, Nonce, ACall.Method, ARequest.URL)) then
      begin
        Result := '';
        AErr := LINK_NOT_PAIRED;
        Exit;
      end;
      if not SessionUse(Session, Client, Nonce, AErr) then
        Result := ''
      else
      begin
        ASession := LowerCase(Session);
        ANonce := LowerCase(Nonce);
      end;
      Exit;
    end;
    // a player's /slice: in its address (a player sets no headers)
    Session := QueryValue(ACall.Query, 'session');
    if (Session <> '') and (ACall.Doc = '/slice') then
    begin
      Client := CleanId(Tidy(QueryValue(ACall.Query, 'id')));
      Proof := LowerCase(QueryValue(ACall.Query, 'proof'));
      if (Client = '') or (Length(Proof) <> 64) then
      begin
        AErr := LINK_NOT_PAIRED;
        Exit;
      end;
      Result := SessionToken(Session, Client, AErr);
      if Result = '' then
        Exit;
      if not SameSecret(Proof, LinkSliceProof(Result, Session, QueryValue(ACall.Query, 'path'),
        QueryValue(ACall.Query, 'offset'), QueryValue(ACall.Query, 'length'))) then
      begin
        Result := '';
        AErr := LINK_NOT_PAIRED;
        Exit;
      end;
      // (a slice's address has no nonce: the session lasts again)
      if not SessionUse(Session, Client, '', AErr) then
        Result := '';
    end;
  except
    Result := '';
    AErr := LINK_NOT_PAIRED;
  end;
end;

function TBookServer.Start: Integer;
var
  I, P: Integer;
begin
  P := 0;
  for I := 0 to LINK_HTTP_PORTS - 1 do
    if (FSettings.Port + I <= 65535) and PortFree(FSettings.Port + I) then
    begin
      P := FSettings.Port + I;
      Break;
    end;
  if P = 0 then
    raise Exception.CreateFmt('no free port from %d to %d', [FSettings.Port,
      FSettings.Port + LINK_HTTP_PORTS - 1]);
  FHttp := TBookHttp.Create(nil);
  FHttp.Port := P;
  // the connections that may wait to be taken (delivery 65): fphttpserver
  // asks for 5, and the sixth of a burst was dropped by the system and came
  // again a second later - twenty at once took 1 - 2 s, one after another
  // 14 ms (seen)
  FHttp.QueueSize := 64;
  FHttp.Threaded := True;
  FHttp.OnRequest := @HandleRequest;
  FHttp.OnRequestError := @HandleError;
  FPort := P;
  FStarted := GetTickCount64;
  FThread := TServeThread.Create(FHttp);
  Result := P;
end;

function TBookServer.Running: Boolean;
begin
  Result := (FThread <> nil) and not FThread.Finished;
end;

function TBookServer.TakesTickets: Boolean;
begin
  Result := (FSettings.SiteKey <> '') and FSettings.Claimed;
end;

procedure TBookServer.HandleError(Sender: TObject; E: Exception);
begin
  // a reader that hangs up in the middle of an answer is everyday: no line
end;

{ AAddress is this computer itself (127.x, ::1, an IPv4 loopback written
  as IPv6). }
function IsLoopback(const AAddress: string): Boolean;
var
  A: string;
begin
  A := LowerCase(Trim(AAddress));
  if Copy(A, 1, 7) = '::ffff:' then
    Delete(A, 1, 7);
  Result := (Copy(A, 1, 4) = '127.') or (A = '::1');
end;

{ The address and port ARequest came in on, as this server's socket has it
  ("192.168.1.128:47821"; '' when it cannot be told) - never the Host
  header, which a relay rewrites (12a). }
function ConnectionAddress(ARequest: TFPHTTPConnectionRequest): string;
var
  A: TSockAddr;
begin
  Result := '';
  try
    if (ARequest.Connection <> nil) and (ARequest.Connection.Socket <> nil) then
    begin
      A := ARequest.Connection.Socket.LocalAddress;
      Result := NetAddrToStr(A.sin_addr) + ':' + IntToStr(NToHs(A.sin_port));
    end;
  except
    Result := '';
  end;
end;

procedure TBookServer.HandleRequest(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
  var AResponse: TFPHTTPConnectionResponse);
var
  Call: TCall;
  Url: string;
  P: Integer;
begin
  // Every answer says the connection ends with it: fphttpserver (FPC
  // 3.2.2) closes it after each answer, and an HTTP/1.1 answer that does
  // not say so promises the opposite. FFmpeg 8.1 took the promise: to
  // seek it read the rest of the answer (all 242 MB of a book's audio)
  // to ask again on the same connection, found it closed, and gave up
  // with "Invalid data found when processing input" - the desktop
  // reader could not play a book from here (delivery 20).
  AResponse.SetCustomHeader('Connection', 'close');
  DropUploads(ARequest);
  // (said before anything can go wrong: the handler below reads them)
  Call.Paired := False;
  Call.Signed := False;
  try
    Url := ARequest.URL;
    P := Pos('?', Url);
    if P > 0 then
    begin
      Call.Query := Copy(Url, P + 1, MaxInt);
      Url := Copy(Url, 1, P - 1);
    end
    else
      Call.Query := ARequest.QueryString;
    Call.Doc := LowerCase(Url);
    Call.Method := UpperCase(ARequest.Method);
    Call.Body := ARequest.Content;
    Call.From := ARequest.RemoteAddress;
    Call.Range := ARequest.GetFieldByName('Range');
    Call.ClientName := Tidy(UrlDecode(ARequest.GetFieldByName('X-Link-Client')));
    Call.Token := Trim(ARequest.GetFieldByName('X-Link-Token'));
    // a player sets no headers: its address carries the token (/slice).
    // Never for /admin/: the token that manages the server is not written
    // into addresses (delivery 24)
    if (Call.Token = '') and (Copy(Call.Doc, 1, 7) <> '/admin/') then
      Call.Token := QueryValue(Call.Query, 'token');
    // link 2 (delivery 26, 12b): a call signed with a session - the
    // pairing's token it stands for (the token itself never sent). /admin/
    // too since delivery 28: the admin program signs its calls
    Call.LinkError := '';
    Call.Signed := False;
    Call.Session := '';
    Call.Nonce := '';
    if Call.Token = '' then
    begin
      Call.Token := CallToken(ARequest, Call, Call.LinkError, Call.Session, Call.Nonce);
      // (a /slice signed in its address has no nonce: nothing is sealed for it)
      Call.Signed := (Call.Token <> '') and (Call.Nonce <> '');
    end;
    // /info's proof is bound to the address the call came in on
    Call.Here := '';
    if Call.Doc = '/info' then
      Call.Here := ConnectionAddress(ARequest);
    Call.Paired := FSettings.FindToken(Call.Token, Call.Who);
    // the command line's token works from this computer only (delivery 23)
    if Call.Paired and (Call.Who.Id = LOCAL_CONTROL_ID) and not IsLoopback(Call.From) then
    begin
      Log('http: the command line''s token came from %s - refused (this computer only)', [Call.From]);
      Call.Paired := False;
    end;

    // who it is, and pairing: no token needed
    if Call.Doc = '/info' then
    begin
      DoInfo(Call, AResponse);
      Exit;
    end;
    if Call.Doc = '/pair' then
    begin
      DoPair(Call, AResponse);
      Exit;
    end;
    if Call.Doc = '/pair/confirm' then
    begin
      DoPairConfirm(Call, AResponse);
      Exit;
    end;
    if Call.Doc = '/pair/ticket' then
    begin
      DoPairTicket(Call, AResponse);
      Exit;
    end;
    // a proof of the admin token, never the token (delivery 28)
    if Call.Doc = '/admin/adopt' then
    begin
      DoAdopt(Call, AResponse);
      Exit;
    end;

    // everything else: paired programs only
    if not Call.Paired then
    begin
      // a link 2 call's own reason: "session gone" is asked for again
      if Call.LinkError <> '' then
        SendError(AResponse, 401, Call.LinkError)
      else
        SendError(AResponse, 401, 'not paired - pair with this ' + APP_SERVER + ' first');
      Exit;
    end;
    FSettings.Touch(Call.Token, Call.ClientName, Call.From);

    if Call.Doc = '/books' then
      SendText(AResponse, 200, FLibrary.BooksJson)
    else if Call.Doc = '/book' then
      DoBook(Call, AResponse)
    else if Call.Doc = '/slice' then
      DoSlice(Call, AResponse)
    else if Call.Doc = '/space' then
      DoSpace(Call, AResponse)
    else if Call.Doc = '/taken' then
      // nothing is offered yet, so nothing was
      SendText(AResponse, 200, '{"ok":false}')
    else if Call.Doc = '/bye' then
      SendOk(AResponse)
    else if (Call.Doc = '/upload') or (Call.Doc = '/upload/check') then
      SendError(AResponse, 507, 'this ' + APP_SERVER + ' takes no files')
    else if Copy(Call.Doc, 1, 7) = '/admin/' then
    begin
      if Call.Who.Role <> ROLE_ADMIN then
        SendError(AResponse, 403, 'this pairing reads books; it may not manage the server')
      // a signed call's address is pinned to the bytes that were sent
      // (delivery 65): the proof signs it un-escaped, and one proof fitted
      // "path=%2Fetc%26zz%3D1" and "path=%2Fetc&zz=1" alike - another folder
      // to this server. raw=<SHA-256 of the address before it>, its last
      // value, is looked at as it came
      else if Call.Signed and not LinkTargetPinned(ARequest.URL) then
      begin
        Log('http: %s %s from %s: the address is not pinned (raw=) - refused (an admin program or panel ' +
          'before build 65 pins none: update it)', [Call.Method, Call.Doc, Call.From]);
        SendError(AResponse, 400, 'the call''s address is not pinned (raw=<its SHA-256>): update the admin ' +
          'program or the panel (build 65 or later)');
      end
      // a signed call's body is named in its address, which the proof
      // signs (delivery 29): another body under the same proof is refused -
      // and a body named that did not come (delivery 65: it was taken)
      else if Call.Signed and ((Call.Body <> '') or (QueryValue(Call.Query, 'body') <> '')) and
        not SameSecret(LowerCase(QueryValue(Call.Query, 'body')), LinkBodyDigest(Call.Body)) then
      begin
        Log('http: %s %s from %s: the body is not the one its address names - refused (an admin program ' +
          'before build 29 names none: update it)', [Call.Method, Call.Doc, Call.From]);
        SendError(AResponse, 400, 'the body is not the one the call''s address names (body=<its SHA-256>): ' +
          'update the admin program (build 29 or later)');
      end
      else
        DoAdmin(Call, AResponse);
    end
    else
      SendError(AResponse, 404, 'no such call');
  except
    on E: Exception do
    begin
      // (a call without a pairing is anybody's: its lines are counted)
      if Call.Paired then
        Log('http: %s %s from %s: %s', [Call.Method, Call.Doc, Call.From, E.Message])
      else
        LogStranger('http: %s %s from %s: %s', [Call.Method, Call.Doc, Call.From, E.Message]);
      try
        // an answer half made is dropped - by the setter alone: it frees the
        // stream it had (FreeContentStream), so a Free before it freed the
        // stream twice (delivery 28)
        AResponse.ContentStream := nil;
        SendError(AResponse, 500, E.Message);
      except
        // nothing more to say
      end;
    end;
  end;
end;

procedure TBookServer.AddSecret(const ACall: TCall; AObject: TJSONObject; const AName, AWhat, AText: string);
begin
  if ACall.Signed then
    AObject.Add(AName + 'Sealed', LinkSeal(ACall.Token, ACall.Session, ACall.Nonce, 'answer.' + AWhat, AText))
  else
    AObject.Add(AName, AText);
end;

function TBookServer.SecretOf(const ACall: TCall; const AName: string; out AValue: string): Boolean;
begin
  if ACall.Signed then
    Result := LinkUnseal(ACall.Token, ACall.Session, ACall.Nonce, 'ask.' + AName,
      QueryValue(ACall.Query, AName + 'Sealed'), AValue)
  else
  begin
    AValue := QueryValue(ACall.Query, AName);
    Result := True;
  end;
end;

procedure TBookServer.DoInfo(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  O: TJSONObject;
  Client, Nonce, Token: string;
begin
  O := TJSONObject.Create;
  // (link 1 when the hashes failed their self-test - the log says why)
  if FLink2 then
    O.Add('link', LINK_VERSION)
  else
    O.Add('link', 1);
  O.Add('app', APP_SERVER);
  O.Add('name', FSettings.Name);
  // the name readers show it by, when its owner gave one (delivery 21)
  if FSettings.Nick <> '' then
    O.Add('nick', FSettings.Nick);
  O.Add('id', FSettings.Id);
  // link 2 (delivery 26, 12a): the caller says who it is and gives a
  // nonce - the pairing is proved, bound to the address the call came in
  // on, and a session given for its calls (12b)
  Client := CleanId(Tidy(QueryValue(ACall.Query, 'client')));
  if FLink2 and (Client <> '') then
  begin
    Nonce := LowerCase(QueryValue(ACall.Query, 'nonce'));
    Token := '';
    if LinkIsNonce(Nonce) and (ACall.Here <> '') then
      Token := FSettings.TokenOfId(Client);
    O.Add('paired', Token <> '');
    if Token <> '' then
    begin
      O.Add('proof', LinkServerProof(Token, FSettings.Id, Client, Nonce, ACall.Here));
      O.Add('session', NewSession(Client));
      O.Add('lasts', LINK_SESSION_LASTS);
    end;
  end
  else
    // link 1's: the token sent is good (ReaderTVOS, ReaderVega)
    O.Add('paired', ACall.Paired);
  // the command line on this computer asks whether this is its own server
  // before it sends its token (delivery 28): the answer is made with that
  // token, which only this server and its user's settings file hold, and
  // bound to the port the question came in on
  Nonce := LowerCase(QueryValue(ACall.Query, 'control'));
  if LinkIsNonce(Nonce) and IsLoopback(ACall.From) and (ACall.Here <> '') and (FSettings.LocalToken <> '') then
    O.Add('control', LinkControlProof(FSettings.LocalToken, FSettings.Id, Nonce, ACall.Here));
  // it takes a ticket of the link site in place of the code
  O.Add('ticket', TakesTickets);
  // beyond the protocol: it has no screen (a code it offers is shown by
  // its admin program), and which version it is
  O.Add('headless', True);
  O.Add('version', VersionText);
  SendJson(AResponse, O);
end;

procedure TBookServer.DoPair(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Client, Name, PairId: string;
  Blocked, Made: Boolean;
  Wait: Integer;
  Tick: QWord;
  O: TJSONObject;
begin
  if not FSettings.CodePairing then
  begin
    SendError(AResponse, 403, 'this ' + APP_SERVER +
      ' has no screen and pairs through link.epubunum.com only');
    Exit;
  end;
  Made := False;
  Client := CleanId(Tidy(QueryValue(ACall.Query, 'client')));
  if Client = '' then
    Client := ACall.From;
  Name := ACall.ClientName;
  // its id beside its name (delivery 30; Link-protocol 5, epubunum's zip
  // 697 - client=NAME&id=ID, as the Delphi programs ask): the pairing is
  // kept under the id, which is what link 2's /info?client=ID looks for -
  // it was kept under the NAME, and /info found none. Anything but a
  // UUID is no id: under client= as before (a reader's id, 6a)
  PairId := CleanId(Tidy(QueryValue(ACall.Query, 'id')));
  if not LinkIsId(PairId) then
    PairId := '';
  if PairId <> '' then
  begin
    // (client= is its name here: as written, not lower case)
    if Name = '' then
      Name := Tidy(QueryValue(ACall.Query, 'client'));
    Client := PairId;
  end;
  if Name = '' then
    Name := Client;
  // /pair needs no token, so anyone on the network can call it: a new
  // call never gives a fresh code (and five fresh guesses) while one is
  // still good, and after a code was ended by wrong codes none is
  // offered for a while - else the code is guessed by asking again
  Wait := 0;
  Tick := GetTickCount64;
  FLock.Enter;
  try
    // a wait long over is forgotten: the next wrong codes begin at 30 s
    // again (delivery 24 - it only ever grew until a reader paired)
    if (FPairBurnt > 0) and (Tick > FPairBlockedUntil + QWord(LINK_PAIR_WAIT_MAX) * 1000) then
      FPairBurnt := 0;
    Blocked := Tick < FPairBlockedUntil;
    if Blocked then
      Wait := Integer((FPairBlockedUntil - Tick) div 1000) + 1
    else if (FPairCode <> '') and (Tick <= FPairUntil) and not FPairRefused then
      // the code offered is still good: it stays, with its wrong codes
      Name := FPairName
    else
    begin
      FPairCode := NewPairCode;
      FPairClient := Client;
      FPairHasId := PairId <> '';
      FPairName := Name;
      FPairUntil := Tick + QWord(LINK_PAIR_MINUTES) * 60000;
      FPairWrong := 0;
      FPairRefused := False;
      Made := True;
    end;
  finally
    FLock.Leave;
  end;
  if Blocked then
  begin
    SendError(AResponse, 429, Format('too many wrong codes: ask again in %d s', [Wait]));
    Exit;
  end;
  // (never the code itself in the log; a line a code, not a line a call -
  // delivery 29: the call is anybody's)
  if Made then
    LogStranger('pairing: %s at %s asks for a code - it is shown in the admin program', [Name, ACall.From]);
  O := TJSONObject.Create;
  O.Add('ok', True);
  O.Add('message', 'Type the code the admin program of ' + FSettings.Name + ' shows');
  SendJson(AResponse, O);
end;

procedure TBookServer.DoPairConfirm(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Client, Code, Why, Name, Token, PairId: string;
  Wait: Int64;
  O: TJSONObject;
begin
  // turned off while a code was still good: off
  if not FSettings.CodePairing then
  begin
    SendError(AResponse, 403, 'this ' + APP_SERVER +
      ' has no screen and pairs through link.epubunum.com only');
    Exit;
  end;
  Client := CleanId(Tidy(QueryValue(ACall.Query, 'client')));
  // its id, when it sends one beside its name (delivery 30)
  PairId := CleanId(Tidy(QueryValue(ACall.Query, 'id')));
  if not LinkIsId(PairId) then
    PairId := '';
  Code := Trim(QueryValue(ACall.Query, 'code'));
  Why := '';
  Name := '';
  Wait := 0;
  FLock.Enter;
  try
    if FPairRefused then
      Why := 'the connection was refused on ' + APP_SERVER
    else if (FPairCode = '') or (GetTickCount64 > FPairUntil) then
    begin
      FPairCode := '';
      Why := 'no code is offered now: ask again';
    end
    else if not SameSecret(Code, FPairCode) then
    begin
      Inc(FPairWrong);
      Why := 'wrong code';
      if FPairWrong >= LINK_PAIR_TRIES then
      begin
        FPairCode := '';
        // the next code waits: 30 s, 1 min, 2 min ... an hour
        if FPairBurnt < 16 then
          Inc(FPairBurnt);
        Wait := Min(Int64(LINK_PAIR_WAIT) shl (FPairBurnt - 1), Int64(LINK_PAIR_WAIT_MAX));
        FPairBlockedUntil := GetTickCount64 + QWord(Wait) * 1000;
        Why := 'wrong code five times: ask again';
      end;
    end
    else
    begin
      // what the pairing is kept under (delivery 30) - an id before a
      // name, this call's before /pair's (the code may have been asked
      // for by one program and typed into another while it was good):
      // id= here, client= here when it is an id (a reader's, 6a), the
      // id /pair was given, client= here, /pair's
      if PairId <> '' then
        Client := PairId
      else if (Client = '') or (FPairHasId and not LinkIsId(Client)) then
        Client := FPairClient;
      // the code is right - but never under an id that is paired to MANAGE
      // the server (delivery 29: the id is the caller's to say, and the
      // reader's pairing took the admin's place). The code stays good
      if not FSettings.ReaderMayTake(Client) then
        Why := 'that id is paired to manage this server: a reader is not paired under it'
      else
      begin
        FPairCode := '';
        FPairBurnt := 0;
        Name := FPairName;
      end;
    end;
  finally
    FLock.Leave;
  end;
  if Why <> '' then
  begin
    LogStranger('pairing: refused (%s) for %s', [Why, ACall.From]);
    // once a wait, not once a call: the owner's way out of it
    if Wait > 0 then
      Log('pairing: no code is offered for %d s - pairing by the code turned off and on again (the admin ' +
        'program, or --code-pairing) ends the wait', [Wait]);
    SendError(AResponse, 403, Why);
    Exit;
  end;
  if ACall.ClientName <> '' then
    Name := ACall.ClientName;
  if Name = '' then
    Name := Client;
  // a pairing by the code reads books; managing needs the link site's
  // word (a ticket) or the admin token
  Token := FSettings.AddPairing(Client, Name, ROLE_READER, 'code');
  Log('pairing: %s paired by the code', [Name]);
  O := TJSONObject.Create;
  O.Add('ok', True);
  O.Add('token', Token);
  SendJson(AResponse, O);
end;

function TBookServer.TicketWrongOf(const AFrom: string; ADelta: Integer): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FTicketFrom) do
    if FTicketFrom[I].From = AFrom then
    begin
      Inc(FTicketFrom[I].Wrong, ADelta);
      if FTicketFrom[I].Wrong < 0 then
        FTicketFrom[I].Wrong := 0;
      Exit(FTicketFrom[I].Wrong);
    end;
  // (more addresses than are counted apart: the count of all holds them)
  if (ADelta > 0) and (Length(FTicketFrom) < TICKET_ADDRESSES) then
  begin
    SetLength(FTicketFrom, Length(FTicketFrom) + 1);
    FTicketFrom[High(FTicketFrom)].From := AFrom;
    FTicketFrom[High(FTicketFrom)].Wrong := 1;
    Result := 1;
  end;
end;

procedure TBookServer.DoPairTicket(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Ticket, Why, Name, Role, Token, Nonce: string;
  Site: TLinkSite;
  Install: TLinkSiteInstall;
  Ended, Good: Boolean;
  Window, Tick: QWord;
  O: TJSONObject;
begin
  Window := 0;
  if not TakesTickets then
  begin
    SendError(AResponse, 404, APP_SERVER + ' takes no tickets: no account at the link site has it yet');
    Exit;
  end;
  Ticket := Trim(QueryValue(ACall.Query, 'ticket'));
  // what the site's tickets look like: nothing else is sent to it - and
  // what is not sent counts for nothing (delivery 24: five lines of
  // anything a minute kept everybody's tickets out)
  if Length(Ticket) <> 64 then
  begin
    SendError(AResponse, 403, 'the ticket is not good');
    Exit;
  end;
  // link 2 (delivery 26, 12c): the caller's nonce - it gets a proof, never
  // the token
  Nonce := LowerCase(QueryValue(ACall.Query, 'nonce'));
  if (Nonce <> '') and (not FLink2 or not LinkIsNonce(Nonce)) then
  begin
    SendError(AResponse, 403, 'the nonce is not one');
    Exit;
  end;
  // each ticket looked at is a call to the site: not without end - five
  // refused a minute for one address, TICKET_TRIES_ALL for all of them
  Tick := GetTickCount64;
  FLock.Enter;
  try
    if (FTicketSince = 0) or (Tick - FTicketSince >= 60000) then
    begin
      FTicketSince := Tick;
      FTicketWrong := 0;
      SetLength(FTicketFrom, 0);
    end;
    Ended := (FTicketWrong >= TICKET_TRIES_ALL) or (TicketWrongOf(ACall.From, 0) >= LINK_TICKET_TRIES);
    // counted BEFORE the site is asked and taken back when the ticket was
    // good (delivery 28): counted after, any number sent at once all came
    // in under the limit while the site was being asked
    if not Ended then
    begin
      Inc(FTicketWrong);
      TicketWrongOf(ACall.From, 1);
      Window := FTicketSince;
    end;
  finally
    FLock.Leave;
  end;
  if Ended then
  begin
    SendError(AResponse, 429, 'too many tickets refused: wait a minute');
    Exit;
  end;
  Why := '';
  Good := False;
  Install.InstallId := '';
  Install.App := '';
  Install.Title := '';
  Install.Os := '';
  Install.Secret := '';
  Site := TLinkSite.Create(APP_SERVER, FSettings.Id, FSettings.SiteKey, FSettings.SiteUrl);
  try
    try
      Install := Site.Check(Ticket);
      Good := Install.InstallId <> '';
    except
      on E: Exception do
        Why := E.Message;
    end;
  finally
    Site.Free;
  end;
  if Good then
  begin
    FLock.Enter;
    try
      // (a new minute began meanwhile: nothing of this one to take back)
      if FTicketSince = Window then
      begin
        if FTicketWrong > 0 then
          Dec(FTicketWrong);
        TicketWrongOf(ACall.From, -1);
      end;
    finally
      FLock.Leave;
    end;
  end
  else
  begin
    if Why = '' then
      Why := 'the ticket is not good';
    LogStranger('pairing: a ticket from %s was refused: %s', [ACall.From, Why]);
    SendError(AResponse, 403, Why);
    Exit;
  end;
  // who it is and what it may do is the SITE's word, never the caller's:
  // only the admin program manages the server
  if Install.App = APP_ADMIN then
    Role := ROLE_ADMIN
  else
    Role := ROLE_READER;
  // the right to manage the server only by link 2 (delivery 28): a
  // ticket's pairing WITHOUT a nonce answers the token, so a ticket the
  // admin program handed to whoever announced this server's id - and
  // passed on here without the nonce - made the stranger an admin. The
  // admin program of 28 sends a nonce; a reader of link 1 (the TV
  // readers) still gets its token, until they speak link 2 (12d)
  if (Nonce = '') and (Role = ROLE_ADMIN) then
  begin
    Log('pairing: a ticket of %s from %s came without a nonce - refused (the admin program pairs by link 2 ' +
      'only: build 28 or later)', [APP_ADMIN, ACall.From]);
    SendError(AResponse, 403, 'the admin program pairs by link 2 only - update it (build 28 or later)');
    Exit;
  end;
  Name := ACall.ClientName;
  if Name = '' then
    Name := Tidy(Install.Title);
  if Name = '' then
    Name := Tidy(Install.App);
  if Nonce <> '' then
  begin
    // link 2: the token made from the ticket's secret, here as at the
    // caller - kept under the install id the SITE names (as always here)
    if Length(Install.Secret) <> 64 then
    begin
      Log('pairing: a ticket from %s was good, but the link site gave no secret - it needs updating',
        [ACall.From]);
      SendError(AResponse, 403, 'the link site gave no secret for the ticket - it needs updating');
      Exit;
    end;
    Token := LinkTicketToken(Install.Secret, FSettings.Id, CleanId(Install.InstallId));
    FSettings.SetPairing(CleanId(Install.InstallId), Name, Role, 'ticket', Token);
    Log('pairing: %s (%s) paired by a ticket of the link site as %s (link 2 - no token sent)',
      [Name, Install.App, Role]);
    O := TJSONObject.Create;
    O.Add('ok', True);
    O.Add('proof', LinkPairedProof(Token, Nonce));
    O.Add('role', Role);
    SendJson(AResponse, O);
    Exit;
  end;
  // link 1 (the admin program, ReaderTVOS, ReaderVega until updated): the
  // token in the answer
  Token := FSettings.AddPairing(CleanId(Install.InstallId), Name, Role, 'ticket');
  Log('pairing: %s (%s) paired by a ticket of the link site as %s', [Name, Install.App, Role]);
  O := TJSONObject.Create;
  O.Add('ok', True);
  O.Add('token', Token);
  O.Add('role', Role);
  SendJson(AResponse, O);
end;

procedure TBookServer.DoAdopt(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Client, Nonce, Proof, Admin, Token, Name: string;
  O: TJSONObject;
begin
  if ACall.Method <> 'POST' then
  begin
    SendError(AResponse, 404, 'no such call');
    Exit;
  end;
  if not FLink2 then
  begin
    SendError(AResponse, 403, 'link 2 is off on this server (its log says why)');
    Exit;
  end;
  Client := CleanId(Tidy(QueryValue(ACall.Query, 'client')));
  Nonce := LowerCase(QueryValue(ACall.Query, 'nonce'));
  Proof := LowerCase(QueryValue(ACall.Query, 'proof'));
  // (never under the ids the command line's and the admin token's own
  // pairings are found by)
  if (Client = '') or (Client = LOCAL_CONTROL_ID) or (Client = ADMIN_TOKEN_ID) or not LinkIsNonce(Nonce) or
    (Length(Proof) <> 64) then
  begin
    SendError(AResponse, 403, 'that is no proof of the admin token');
    Exit;
  end;
  Admin := FSettings.AdminToken;
  if (Admin = '') or not SameSecret(Proof, LinkAdminProof(Admin, FSettings.Id, Client, Nonce)) then
  begin
    LogStranger('pairing: a proof of the admin token from %s was not good', [ACall.From]);
    SendError(AResponse, 403, 'that is not this server''s admin token');
    Exit;
  end;
  // a proof is taken once (delivery 65): the same call sent again - by
  // whoever heard it on the network - paired the program again after its
  // pairing was ended, for as long as the admin token stayed. Looked at
  // after the proof: only who holds the token uses a nonce up
  if not FSettings.UseAdoptNonce(Nonce) then
  begin
    Log('pairing: a proof of the admin token from %s was used before (or the token has paired %d times: ' +
      'make a new one, --admin-token) - refused', [ACall.From, ADOPT_NONCES_MOST]);
    SendError(AResponse, 403, 'that proof of the admin token was used before: ask again (when this is the ' +
      'admin program or the panel asking anew, the admin token has been used too often - make a new one)');
    Exit;
  end;
  // the pairing's token made from the admin token at both ends: whoever
  // passed the call on learns nothing it can use
  Token := LinkAdminToken(Admin, FSettings.Id, Client);
  Name := ACall.ClientName;
  if Name = '' then
    Name := Client;
  FSettings.SetPairing(Client, Name, ROLE_ADMIN, 'admin token', Token);
  Log('pairing: %s paired by the admin token as admin (link 2 - no token sent)', [Name]);
  O := TJSONObject.Create;
  O.Add('ok', True);
  O.Add('proof', LinkPairedProof(Token, Nonce));
  O.Add('role', ROLE_ADMIN);
  SendJson(AResponse, O);
end;

procedure TBookServer.DoSpace(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  O, B: TJSONObject;
  List: TStringDynArray;
  Folder: string;
begin
  List := FLibrary.Folders;
  Folder := '';
  if Length(List) > 0 then
    Folder := List[0];
  O := TJSONObject.Create;
  B := TJSONObject.Create;
  B.Add('folder', Folder);
  B.Add('free', FreeSpace(Folder));
  O.Add('books', B);
  B := TJSONObject.Create;
  B.Add('folder', '');
  B.Add('free', Int64(0));
  O.Add('audio', B);
  O.Add('reserve', Int64(0));
  SendJson(AResponse, O);
end;

procedure TBookServer.DoBook(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Path, Full, Whom: string;
  Offset, Wanted, Size, Count: Int64;
  F: TFileStream;
  W: TWindowStream;
begin
  Path := QueryValue(ACall.Query, 'path');
  Offset := StrToInt64Def(QueryValue(ACall.Query, 'offset'), 0);
  Wanted := StrToInt64Def(QueryValue(ACall.Query, 'length'), -1);
  if not FLibrary.MayGet(Path, Full) then
  begin
    SendError(AResponse, 404, 'no such book');
    Exit;
  end;
  // the path that was checked, not the one that was sent (delivery 29)
  F := TFileStream.Create(Full, fmOpenRead or fmShareDenyWrite);
  Size := F.Size;
  if (Offset < 0) or (Offset > Size) then
    Offset := 0;
  if Wanted >= 0 then
  begin
    // a block of a streamed book: exactly those bytes
    Count := Min(Min(Wanted, Int64(LINK_RANGE_MAX)), Size - Offset);
    SendStream(AResponse, 200, 'application/octet-stream', TWindowStream.Create(F, Offset, Count), Count);
  end
  else
  begin
    // the book from there to its end - a download, timed in the log
    // (delivery 71; a block of a streamed book is not: there are many)
    Count := Size - Offset;
    W := TWindowStream.Create(F, Offset, Count);
    Whom := ACall.ClientName;
    if Whom = '' then
      Whom := ACall.From;
    if Offset > 0 then
      W.TimeAs(Format('book: %s to %s (from %.1f MB)', [Tidy(ExtractFileName(Full)), Whom,
        Offset / (1024 * 1024)]))
    else
      W.TimeAs(Format('book: %s to %s', [Tidy(ExtractFileName(Full)), Whom]));
    SendStream(AResponse, 200, BookTypeOf(Full), W, Count);
  end;
  AResponse.SetCustomHeader('X-Link-Size', IntToStr(Size));
  AResponse.SetCustomHeader('X-Link-Offset', IntToStr(Offset));
end;

procedure TBookServer.DoSlice(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Path, Full, Kind: string;
  Offset, Wanted, Size, First, Last: Int64;
  F: TFileStream;
begin
  Path := QueryValue(ACall.Query, 'path');
  Offset := StrToInt64Def(QueryValue(ACall.Query, 'offset'), -1);
  Wanted := StrToInt64Def(QueryValue(ACall.Query, 'length'), -1);
  if not FLibrary.MayGet(Path, Full) then
  begin
    SendError(AResponse, 404, 'no such book');
    Exit;
  end;
  // the path that was checked, not the one that was sent (delivery 29)
  F := TFileStream.Create(Full, fmOpenRead or fmShareDenyWrite);
  Size := F.Size;
  // (two numbers of a caller are never added before they are checked)
  if (Offset < 0) or (Wanted <= 0) or (Offset > Size) or (Wanted > Size - Offset) then
  begin
    F.Free;
    SendError(AResponse, 416, 'no such part of the book');
    Exit;
  end;
  Kind := Tidy(QueryValue(ACall.Query, 'type'));
  // not said: an .mp3 audiobook's file is no MP4 (delivery 81); a sound
  // inside an .epub is the link's audio/mp4
  if Kind = '' then
    if BookTypeOf(Full) = 'audio/mpeg' then
      Kind := 'audio/mpeg'
    else
      Kind := 'audio/mp4';
  // a Range is RELATIVE TO THE SLICE: the player sees a file of its own
  if ParseByteRange(ACall.Range, Wanted, First, Last) then
  begin
    SendStream(AResponse, 206, Kind, TWindowStream.Create(F, Offset + First, Last - First + 1),
      Last - First + 1);
    AResponse.SetCustomHeader('Content-Range', Format('bytes %d-%d/%d', [First, Last, Wanted]));
  end
  else
    SendStream(AResponse, 200, Kind, TWindowStream.Create(F, Offset, Wanted), Wanted);
  AResponse.SetCustomHeader('Accept-Ranges', 'bytes');
end;

function TBookServer.StatusJson(const ACall: TCall): TJSONObject;
var
  O, P: TJSONObject;
  A: TJSONArray;
  List: TStringDynArray;
  I, Count, Audio: Integer;
  Bytes: Int64;
  Tick: QWord;
begin
  Result := TJSONObject.Create;
  try
    Result.Add('ok', True);
    Result.Add('app', APP_SERVER);
    Result.Add('name', FSettings.Name);
    Result.Add('nick', FSettings.Nick);
    Result.Add('id', FSettings.Id);
    Result.Add('version', VersionText);
    Result.Add('os', MachineOs);
    Result.Add('address', PrimaryAddress);
    Result.Add('port', FPort);
    Result.Add('uptime', Int64((GetTickCount64 - FStarted) div 1000));
    Result.Add('settings', FSettings.FileName);
    Result.Add('codePairing', FSettings.CodePairing);
    O := TJSONObject.Create;
    O.Add('registered', FSettings.SiteKey <> '');
    O.Add('claimed', FSettings.Claimed);
    O.Add('tickets', TakesTickets);
    Result.Add('site', O);
    // the folders, and whether each is there
    A := TJSONArray.Create;
    Result.Add('folders', A);
    List := FLibrary.Folders;
    for I := 0 to High(List) do
    begin
      O := TJSONObject.Create;
      O.Add('path', List[I]);
      O.Add('exists', DirectoryExists(List[I]));
      O.Add('free', FreeSpace(List[I]));
      A.Add(O);
    end;
    A := TJSONArray.Create;
    Result.Add('direct', A);
    List := FSettings.Direct;
    for I := 0 to High(List) do
      A.Add(List[I]);
    FLibrary.Totals(Count, Audio, Bytes);
    Result.Add('books', Count);
    // how many of them are audiobooks (delivery 81)
    Result.Add('audiobooks', Audio);
    Result.Add('bytes', Bytes);
    Result.Add('paired', FSettings.PairedJson);
    // the readers whose link panel is open now: those that show a code
    Result.Add('readers', FReaders.ListJson);
    Result.Add('hearing', FReaders.Listening);
    // the code a reader waits for: shown by the admin program, typed on
    // the reader
    P := nil;
    Tick := GetTickCount64;
    FLock.Enter;
    try
      if (FPairCode <> '') and (Tick <= FPairUntil) and not FPairRefused then
      begin
        P := TJSONObject.Create;
        P.Add('client', FPairClient);
        P.Add('name', FPairName);
        // never in the clear to another computer (delivery 65): whoever
        // listened on the network read it and paired as a reader
        AddSecret(ACall, P, 'code', 'pairing.code', FPairCode);
        P.Add('seconds', Integer((FPairUntil - Tick) div 1000));
      end;
    finally
      FLock.Leave;
    end;
    if P <> nil then
      Result.Add('pairing', P)
    else
      Result.Add('pairing', TJSONNull.Create);
  except
    Result.Free;
    raise;
  end;
end;

procedure TBookServer.ApplyConfig(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Body: TJSONObject;
  V: TJSONData;
  List: TStringDynArray;
  I: Integer;
  Number: Int64;
  S: string;

  { The strings of the array AName of the body into List: False when the
    body has none. }
  function Strings(const AName: string): Boolean;
  var
    K: Integer;
  begin
    V := Body.Find(AName, jtArray);
    Result := V <> nil;
    SetLength(List, 0);
    if not Result then
      Exit;
    for K := 0 to V.Count - 1 do
      if V.Items[K].JSONType = jtString then
      begin
        SetLength(List, Length(List) + 1);
        List[High(List)] := V.Items[K].AsString;
      end;
  end;

begin
  Body := ParseJsonObject(ACall.Body);
  if Body = nil then
  begin
    SendError(AResponse, 400, 'the settings are sent as a JSON object');
    Exit;
  end;
  try
    S := Tidy(JStr(Body, 'name'));
    if (S <> '') and (S <> FSettings.Name) then
    begin
      FSettings.SetName(S);
      Log('admin: %s named the server "%s" - readers find their pairing by the name and must pair again',
        [ACall.Who.Name, S]);
    end;
    // the name readers show it by (delivery 21): '' takes it away
    V := Body.Find('nick', jtString);
    if (V <> nil) and (Tidy(V.AsString) <> FSettings.Nick) then
    begin
      FSettings.SetNick(Tidy(V.AsString));
      if FSettings.Nick = '' then
        Log('admin: %s took the name shown to readers away - they show "%s"', [ACall.Who.Name, FSettings.Name])
      else
        Log('admin: %s set the name shown to readers to "%s" (its name "%s" unchanged - readers stay paired)',
          [ACall.Who.Name, FSettings.Nick, FSettings.Name]);
    end;
    // the first port tried: from the next start (delivery 23 - the command
    // line's --port with the server running)
    // (JInt: a number that is no port - 1e30 - is none, not an error;
    // delivery 29)
    // - checked as the number it is, before it is made any smaller
    Number := JInt(Body, 'port', 0);
    if (Number >= 1) and (Number <= 65535) and (Number <> FSettings.Port) then
    begin
      FSettings.SetPort(Integer(Number));
      Log('admin: %s set the first port to %d - used from the next start', [ACall.Who.Name, FSettings.Port]);
    end;
    V := Body.Find('codePairing', jtBoolean);
    if (V <> nil) and (V.AsBoolean <> FSettings.CodePairing) then
    begin
      FSettings.SetCodePairing(V.AsBoolean);
      // the switch is also the owner's way out of a wait that wrong codes
      // of somebody on the network made: a code offered ends, and so do
      // the wait and its doubling (delivery 24)
      FLock.Enter;
      try
        FPairCode := '';
        FPairBlockedUntil := 0;
        FPairBurnt := 0;
      finally
        FLock.Leave;
      end;
      Log('admin: %s set pairing by the code to %s', [ACall.Who.Name, BoolToStr(V.AsBoolean, 'on', 'off')]);
    end;
    if Strings('folders') then
    begin
      // a folder is named whole (nothing relative to wherever the server
      // was started), without a delimiter at its end unless it is the top
      // of a tree or a drive
      for I := 0 to High(List) do
      begin
        S := Trim(List[I]);
        if Pos(#0, S) > 0 then
          S := '';
        if S <> '' then
          S := ExpandFileName(S);
        if Length(S) > 3 then
          S := ExcludeTrailingPathDelimiter(S);
        List[I] := S;
      end;
      FSettings.SetFolders(List);
      FLibrary.SetFolders(FSettings.Folders);
      Log('admin: %s set the book folders (%d)', [ACall.Who.Name, Length(FSettings.Folders)]);
    end;
    if Strings('direct') then
    begin
      FSettings.SetDirect(List);
      Log('admin: %s set the addresses announced to (%d)', [ACall.Who.Name, Length(List)]);
    end;
  finally
    Body.Free;
  end;
  SendJson(AResponse, StatusJson(ACall));
end;

procedure TBookServer.DoBrowse(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  Path, Parent: string;
  Dirs: TStringList;
  Roots: TStringDynArray;
  Books, I: Integer;
  O, D: TJSONObject;
  A: TJSONArray;
begin
  Path := QueryValue(ACall.Query, 'path');
  O := TJSONObject.Create;
  Dirs := TStringList.Create;
  try
    O.Add('ok', True);
    A := TJSONArray.Create;
    if Path = '' then
    begin
      // where choosing starts
      O.Add('path', '');
      O.Add('parent', '');
      O.Add('books', 0);
      O.Add('dirs', A);
      Roots := BrowseRoots;
      for I := 0 to High(Roots) do
      begin
        D := TJSONObject.Create;
        D.Add('name', Roots[I]);
        D.Add('path', Roots[I]);
        A.Add(D);
      end;
    end
    else
    begin
      Path := ExpandFileName(Path);
      if Length(Path) > 3 then
        Path := ExcludeTrailingPathDelimiter(Path);
      if not BrowseFolder(Path, Dirs, Books) then
      begin
        A.Free;
        SendError(AResponse, 404, 'no such folder');
        Exit;
      end;
      // a folder's parent; the top of a drive or of the tree leads back
      // to where choosing starts
      Parent := ExtractFileDir(ExcludeTrailingPathDelimiter(Path));
      if (Parent = ExcludeTrailingPathDelimiter(Path)) or (Parent = Path) then
        Parent := '';
      O.Add('path', Path);
      O.Add('parent', Parent);
      O.Add('books', Books);
      O.Add('dirs', A);
      for I := 0 to Dirs.Count - 1 do
      begin
        D := TJSONObject.Create;
        D.Add('name', Dirs[I]);
        D.Add('path', IncludeTrailingPathDelimiter(Path) + Dirs[I]);
        A.Add(D);
      end;
    end;
    SendText(AResponse, 200, O.AsJSON);
  finally
    Dirs.Free;
    O.Free;
  end;
end;

{ A refusal of the link site passed on: 502 when it was not reached (or
  not trusted), its
  own 409 (an account has the server) and 429 (too many), else 403 - with
  its words. }
procedure SendSiteError(AResponse: TFPHTTPConnectionResponse; E: ELinkSite);
begin
  if E.Status = 0 then
    // (its words say so already: "the link site was not reached: ...")
    SendError(AResponse, 502, E.Message)
  else if (E.Status = 409) or (E.Status = 429) then
    SendError(AResponse, E.Status, E.Message)
  else
    SendError(AResponse, 403, E.Message);
end;

procedure TBookServer.DoAdmin(const ACall: TCall; AResponse: TFPHTTPConnectionResponse);
var
  O: TJSONObject;
  Next: Integer;
  S, Secret: string;
  Code: TLinkSiteCode;
begin
  if ACall.Doc = '/admin/status' then
    SendJson(AResponse, StatusJson(ACall))
  else if ACall.Doc = '/admin/config' then
  begin
    if ACall.Method = 'POST' then
      ApplyConfig(ACall, AResponse)
    else
      SendJson(AResponse, StatusJson(ACall));
  end
  else if ACall.Doc = '/admin/log' then
  begin
    O := TJSONObject.Create;
    O.Add('ok', True);
    O.Add('lines', LogSince(StrToIntDef(QueryValue(ACall.Query, 'from'), 0), Next));
    O.Add('next', Next);
    SendJson(AResponse, O);
  end
  else if ACall.Doc = '/admin/browse' then
    DoBrowse(ACall, AResponse)
  else if ACall.Method <> 'POST' then
    // what changes something is a POST
    SendError(AResponse, 404, 'no such call')
  else if ACall.Doc = '/admin/rescan' then
  begin
    FLibrary.SetFolders(FSettings.Folders);
    SendJson(AResponse, StatusJson(ACall));
  end
  else if ACall.Doc = '/admin/unpair' then
  begin
    S := CleanId(QueryValue(ACall.Query, 'id'));
    if FSettings.RemovePairing(S) then
    begin
      Log('admin: %s ended the pairing of %s', [ACall.Who.Name, S]);
      SendJson(AResponse, StatusJson(ACall));
    end
    else
      SendError(AResponse, 404, 'no such pairing');
  end
  else if ACall.Doc = '/admin/pair/refuse' then
  begin
    FLock.Enter;
    try
      // the reader's next confirm is told so
      if FPairCode <> '' then
        FPairRefused := True;
    finally
      FLock.Leave;
    end;
    Log('admin: %s refused the pairing asked for', [ACall.Who.Name]);
    SendJson(AResponse, StatusJson(ACall));
  end
  else if ACall.Doc = '/admin/reader/pair' then
  begin
    // the reader shows its code; the admin program asks for it
    try
      FReaders.PairAsk(CleanId(QueryValue(ACall.Query, 'id')));
    except
      on E: EReader do
      begin
        SendError(AResponse, E.Status, E.Message);
        Exit;
      end;
    end;
    Log('admin: %s asked a reader to pair', [ACall.Who.Name]);
    SendJson(AResponse, StatusJson(ACall));
  end
  else if ACall.Doc = '/admin/reader/confirm' then
  begin
    // (never the code in the log - and sealed on its way here from another
    // computer, delivery 65: it pairs with the reader)
    if not SecretOf(ACall, 'code', Secret) then
    begin
      SendError(AResponse, 400, 'the code is sent sealed (codeSealed): update the admin program or the panel ' +
        '(build 65 or later)');
      Exit;
    end;
    try
      S := FReaders.PairConfirm(CleanId(QueryValue(ACall.Query, 'id')), Secret);
    except
      on E: EReader do
      begin
        Log('pairing: a reader refused: %s', [E.Message]);
        SendError(AResponse, E.Status, E.Message);
        Exit;
      end;
    end;
    Log('pairing: %s paired by its own code', [S]);
    SendJson(AResponse, StatusJson(ACall));
  end
  else if ACall.Doc = '/admin/token' then
  begin
    // the admin token made again, or taken away (delivery 23 - the command
    // line's --admin-token / --no-admin-token with the server running);
    // the new one is in this answer only
    S := QueryValue(ACall.Query, 'new');
    // said in full (delivery 29): a call without new= took the token away
    if (S <> '1') and (S <> '0') then
    begin
      SendError(AResponse, 400, 'say new=1 (a new admin token) or new=0 (none)');
      Exit;
    end;
    O := TJSONObject.Create;
    try
      O.Add('ok', True);
      if S = '1' then
      begin
        FSettings.SetAdminToken(NewToken);
        // (sealed for a signed call, delivery 65: it is the right to manage)
        AddSecret(ACall, O, 'token', 'token', FSettings.AdminToken);
        Log('admin: %s made a new admin token', [ACall.Who.Name]);
      end
      else
      begin
        FSettings.SetAdminToken('');
        Log('admin: %s took the admin token away', [ACall.Who.Name]);
      end;
    except
      O.Free;
      raise;
    end;
    SendJson(AResponse, O);
  end
  else if ACall.Doc = '/admin/site/activate' then
  begin
    // the one-time key of the site's "Make a key", sent on by the admin
    // program in place of --activate (and by the command line - delivery
    // 23 - with its --label)
    S := Trim(QueryValue(ACall.Query, 'label'));
    if S = '' then
      S := FSettings.SiteLabel;
    // the key is sealed on its way here from another computer (delivery
    // 65): it is the way into the owner's account at the site, and went in
    // the clear in the address
    if not SecretOf(ACall, 'key', Secret) then
    begin
      SendError(AResponse, 400, 'the key is sent sealed (keySealed): update the admin program (build 65 or ' +
        'later)');
      Exit;
    end;
    try
      // newid=1: a new id may be made when the site knows this one and its
      // key is lost - asked for in so many words, never done unasked
      // (delivery 29)
      S := Activate(FSettings, Secret, S, QueryValue(ACall.Query, 'newid') = '1');
    except
      on E: EActivateNeedsNewId do
      begin
        // 409: the caller may ask again with newid=1
        SendError(AResponse, 409, E.Message);
        Exit;
      end;
      on E: ELinkSite do
      begin
        SendError(AResponse, 403, E.Message);
        Exit;
      end;
    end;
    Log('link site: %s', [S]);
    SendJson(AResponse, StatusJson(ACall));
  end
  else if ACall.Doc = '/admin/site/code' then
  begin
    // a code shown on the server's own screen (bookpanel, delivery 59),
    // typed on the site by the owner, signed in: no key to type
    S := Trim(QueryValue(ACall.Query, 'label'));
    if S = '' then
      S := FSettings.SiteLabel;
    try
      Code := AskJoinCode(FSettings, S);
    except
      on E: EActivateNeedsNewId do
      begin
        SendError(AResponse, 409, E.Message);
        Exit;
      end;
      on E: ELinkSite do
      begin
        SendSiteError(AResponse, E);
        Exit;
      end;
    end;
    O := TJSONObject.Create;
    O.Add('ok', True);
    // sealed for a panel on another computer (delivery 65): whoever types
    // the code on the site first has the server in THEIR account
    AddSecret(ACall, O, 'code', 'code', Code.Code);
    AddSecret(ACall, O, 'url', 'url', Code.Url);
    O.Add('site', Code.Site);
    O.Add('expiresIn', Code.ExpiresIn);
    O.Add('interval', Code.Interval);
    SendJson(AResponse, O);
  end
  else if ACall.Doc = '/admin/site/check' then
  begin
    // whether an account has the server now: the site asked once
    try
      CheckClaimed(FSettings);
    except
      on E: ELinkSite do
      begin
        SendSiteError(AResponse, E);
        Exit;
      end;
    end;
    SendJson(AResponse, StatusJson(ACall));
  end
  else if ACall.Doc = '/admin/site/leave' then
  begin
    try
      LeaveAccount(FSettings);
    except
      on E: ELinkSite do
      begin
        SendSiteError(AResponse, E);
        Exit;
      end;
    end;
    SendJson(AResponse, StatusJson(ACall));
  end
  else
    SendError(AResponse, 404, 'no such call');
end;

end.
