(* The readers that show a code: heard, asked to pair, and paired.

  Most readers do not ask BookManager to pair - BookManager asks THEM
  (the link's protocol, section 6): the reader's link panel is open, it
  announces itself (UDP 47820; an iPhone, iPad or Apple TV straight to
  the BookManagers it has found, the others to everybody), BookManager
  POSTs /pair to the reader's own server, the reader shows a 6-digit
  code, and BookManager sends the code back with /pair/confirm. The
  reader makes the token, and that one token works both ways.

  A server has nobody to type the code into it, so the two calls are made
  when the admin program says so (POST /admin/reader/pair, .../confirm -
  notes/Admin-protocol.md) and the code is typed there.

  THE ID GOES WITH THE NAME (notes/Link-id-proposal.md): both calls carry
  id=<this server's id> beside client=<its name>, so that a reader can
  keep the token under the id, which never changes. A reader of today
  ignores it.

  The thread listens; the calls to a reader are made by whoever calls
  PairAsk / PairConfirm (the HTTP server's threads) and BLOCK for
  READER_TIMEOUT at most. *)
unit uReaders;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, fpjson, uNet, uSettings;

const
  { How long a reader may take to be reached, and to answer, ms. }
  READER_TIMEOUT = 5000;
  { Most readers kept at a time: announcements are anybody's to send. }
  READERS_MOST = 64;
  { The shortest token of a reader that is kept (theirs are a GUID's 32
    or 36 characters). }
  READER_TOKEN_LEAST = 16;

type
  { A call to a reader that did not work: its own words, or what went
    wrong on the way. }
  EReader = class(Exception)
  private
    { Backing field of Status. }
    FStatus: Integer;
  public
    { An error with the HTTP status the admin program is answered with
      (404 the reader is not heard, 403 it refused, 502 it was not
      reached). }
    constructor Create(AStatus: Integer; const AText: string);
    { That status. }
    property Status: Integer read FStatus;
  end;

  { A reader heard, and when. }
  TReaderHeard = record
    { Who and where. }
    Peer: TLinkPeer;
    { When it was last heard (GetTickCount64 - delivery 65: the system's
      steady clock; by the wall's, an hour of summer time or a clock set
      after the start dropped every reader, or kept one that had gone). }
    Seen: QWord;
  end;

  { The readers heard. }
  TReaders = class(TThread)
  private
    { Who this server is, and who is paired. }
    FSettings: TSettings;
    { Guards the two below. }
    FLock: TCriticalSection;
    { The readers heard in the last LINK_GONE_SECONDS. }
    FList: array of TReaderHeard;
    { Whether the port is listened on. }
    FListening: Boolean;
    { The reader last asked to pair, where it was then (Id '' = none):
      its code goes there and nowhere else (delivery 24). }
    FAsked: TLinkPeer;
    { When it was asked (GetTickCount64). }
    FAskedAt: QWord;
    { A reader announced itself. }
    procedure Heard(const APeer: TLinkPeer);
    { A reader said goodbye - from the address it is heard at. }
    procedure Gone(const APeer: TLinkPeer);
    { Those not heard for LINK_GONE_SECONDS go; the lock is held. }
    procedure Prune;
    { POSTs to APath of APeer's own server: its answer (the caller frees
      it). Raises EReader with the reader's words when it refuses. }
    function Post(const APeer: TLinkPeer; const APath: string): TJSONObject;
  protected
    { Listens until terminated. }
    procedure Execute; override;
  public
    { Starts listening for the readers of ASettings' server. }
    constructor Create(ASettings: TSettings);
    { Frees it (terminate and wait first). }
    destructor Destroy; override;
    { Whether announcements are heard (False: the port was not free to
      listen on). }
    function Listening: Boolean;
    { The readers heard now: id, name, host, port, paired. The caller
      frees it. }
    function ListJson: TJSONArray;
    { The reader AId, if it is heard now. }
    function Find(const AId: string; out APeer: TLinkPeer): Boolean;
    { Asks the reader AId to pair: it shows its code. Raises EReader. }
    procedure PairAsk(const AId: string);
    { Sends the reader AId the code it shows and keeps the token it
      answers: the reader's name. Raises EReader. }
    function PairConfirm(const AId, ACode: string): string;
  end;

implementation

uses
  fphttpclient, uLinkCommon, uLog;

const
  { What is said of an id a reader's pairing is not kept under. }
  NOT_A_READERS_ID = 'that id is paired to manage this server (or is one of the server''s own): a reader is ' +
    'not paired under it. If it is the admin program''s, end its pairing first.';

{ EReader }

constructor EReader.Create(AStatus: Integer; const AText: string);
begin
  inherited Create(AText);
  FStatus := AStatus;
end;

{ TReaders }

constructor TReaders.Create(ASettings: TSettings);
begin
  FSettings := ASettings;
  FLock := TCriticalSection.Create;
  inherited Create(False);
end;

destructor TReaders.Destroy;
begin
  inherited Destroy;
  FLock.Free;
end;

function TReaders.Listening: Boolean;
begin
  FLock.Enter;
  try
    Result := FListening;
  finally
    FLock.Leave;
  end;
end;

procedure TReaders.Execute;
var
  Listener: TUdpListener;
  Text, Host: string;
  Peer: TLinkPeer;
  Bye: Boolean;
begin
  Listener := TUdpListener.Create(LINK_DISCOVERY_PORT);
  try
    FLock.Enter;
    try
      FListening := Listener.Listening;
    finally
      FLock.Leave;
    end;
    if not Listener.Listening then
    begin
      Log('readers: UDP port %d could not be listened on - a reader that shows a code cannot be paired',
        [LINK_DISCOVERY_PORT]);
      Exit;
    end;
    while not Terminated do
      try
        if not Listener.Receive(Text, Host) then
          Continue;
        if not ParseAnnouncement(Text, Host, Peer, Bye) then
          Continue;
        // readers only - and never this server's own announcement
        if (Peer.App <> APP_READER) or (Peer.Id = FSettings.Id) then
          Continue;
        if Bye or (Peer.Port = 0) then
          Gone(Peer)
        else
          Heard(Peer);
      except
        // whatever a datagram held, the listening goes on (delivery 24:
        // anybody on the network sends them) - and no line: one a
        // datagram would fill the log
      end;
  finally
    Listener.Free;
  end;
end;

procedure TReaders.Heard(const APeer: TLinkPeer);
var
  I: Integer;
  Known: Boolean;
begin
  Known := False;
  FLock.Enter;
  try
    Prune;
    for I := 0 to High(FList) do
      if FList[I].Peer.Id = APeer.Id then
      begin
        // the same id from ANOTHER address while this one is still
        // heard is not taken: an id is anybody's to say, and the code
        // typed would go to whoever said it last (delivery 24). A reader
        // that moved is heard again once the old address is gone
        if FList[I].Peer.Host = APeer.Host then
        begin
          FList[I].Peer := APeer;
          FList[I].Seen := GetTickCount64;
        end;
        Known := True;
        Break;
      end;
    if not Known and (Length(FList) >= READERS_MOST) then
      Known := True
    else if not Known then
    begin
      SetLength(FList, Length(FList) + 1);
      FList[High(FList)].Peer := APeer;
      FList[High(FList)].Seen := GetTickCount64;
    end;
  finally
    FLock.Leave;
  end;
  // (an announcement is anybody's to send: its lines are counted - delivery 29)
  if not Known then
    LogStranger('readers: "%s" has its link panel open at %s:%d', [APeer.Name, APeer.Host, APeer.Port]);
end;

procedure TReaders.Gone(const APeer: TLinkPeer);
var
  I, K: Integer;
begin
  FLock.Enter;
  try
    for I := High(FList) downto 0 do
      if (FList[I].Peer.Id = APeer.Id) and (FList[I].Peer.Host = APeer.Host) then
      begin
        for K := I to High(FList) - 1 do
          FList[K] := FList[K + 1];
        SetLength(FList, Length(FList) - 1);
      end;
  finally
    FLock.Leave;
  end;
end;

procedure TReaders.Prune;
var
  I, K: Integer;
  Tick: QWord;
begin
  Tick := GetTickCount64;
  for I := High(FList) downto 0 do
    if Tick - FList[I].Seen > QWord(LINK_GONE_SECONDS) * 1000 then
    begin
      for K := I to High(FList) - 1 do
        FList[K] := FList[K + 1];
      SetLength(FList, Length(FList) - 1);
    end;
end;

function TReaders.ListJson: TJSONArray;
var
  I: Integer;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  FLock.Enter;
  try
    Prune;
    for I := 0 to High(FList) do
    begin
      O := TJSONObject.Create;
      O.Add('id', FList[I].Peer.Id);
      O.Add('name', FList[I].Peer.Name);
      O.Add('host', FList[I].Peer.Host);
      O.Add('port', FList[I].Peer.Port);
      O.Add('paired', FSettings.IsPaired(FList[I].Peer.Id));
      Result.Add(O);
    end;
  finally
    FLock.Leave;
  end;
end;

function TReaders.Find(const AId: string; out APeer: TLinkPeer): Boolean;
var
  I: Integer;
begin
  Result := False;
  APeer.App := '';
  APeer.Name := '';
  APeer.Id := '';
  APeer.Host := '';
  APeer.Port := 0;
  FLock.Enter;
  try
    Prune;
    for I := 0 to High(FList) do
      if FList[I].Peer.Id = AId then
      begin
        APeer := FList[I].Peer;
        Exit(True);
      end;
  finally
    FLock.Leave;
  end;
end;

function TReaders.Post(const APeer: TLinkPeer; const APath: string): TJSONObject;
var
  Http: TFPHTTPClient;
  Answer: TCappedStream;
  Text, Why: string;
  HttpStatus: Integer;
begin
  Result := nil;
  HttpStatus := 0;
  Text := '';
  Http := TFPHTTPClient.Create(nil);
  // what announced itself as a reader has proved nothing: its answer is a
  // few lines, and no more than that is read (delivery 29 - an answer
  // without end was read to the end of the memory)
  Answer := TCappedStream.Create(ANSWER_MOST_STRANGER);
  try
    try
      Http.ConnectTimeout := READER_TIMEOUT;
      Http.IOTimeout := READER_TIMEOUT;
      // who calls, as BookManager says it
      Http.AddHeader('X-Link-Client', UrlEncode(FSettings.Name));
      // every status is an answer here: the reader's reason is in its JSON
      Http.HTTPMethod('POST', Format('http://%s:%d%s', [APeer.Host, APeer.Port, APath]), Answer, []);
      HttpStatus := Http.ResponseStatusCode;
      Text := Answer.AsText;
    except
      on E: Exception do
        raise EReader.Create(502, Format('"%s" was not reached at %s:%d: %s', [APeer.Name, APeer.Host,
          APeer.Port, E.Message]));
    end;
  finally
    Http.Free;
    Answer.Free;
  end;
  Result := ParseJsonObject(Text);
  if Result = nil then
    raise EReader.Create(502, Format('"%s" answered %d', [APeer.Name, HttpStatus]));
  if (HttpStatus <> 200) or not JBool(Result, 'ok', True) then
  begin
    // the reader's own words (wrong code, refused, ask again in N s) - a
    // stranger's: one line of them, 80 characters (delivery 65 - they went
    // to the log and the admin program's window as they came, line ends
    // and a terminal's escapes with them)
    Why := Tidy(JStr(Result, 'error'));
    if Why = '' then
      Why := Format('"%s" answered %d', [APeer.Name, HttpStatus]);
    FreeAndNil(Result);
    raise EReader.Create(403, Why);
  end;
end;

procedure TReaders.PairAsk(const AId: string);
var
  Peer: TLinkPeer;
begin
  if not Find(AId, Peer) then
    raise EReader.Create(404, 'that reader is not heard now: open its link panel');
  // an id is anybody's to announce: never one whose pairing MANAGES this
  // server - the reader's pairing would take its place (delivery 29)
  if not FSettings.ReaderMayTake(Peer.Id) then
    raise EReader.Create(403, NOT_A_READERS_ID);
  // client = the name, as every BookManager sends it; id = what a reader
  // should keep the token under
  Post(Peer, '/pair?client=' + UrlEncode(FSettings.Name) + '&id=' + UrlEncode(FSettings.Id)).Free;
  // where it was asked: its code goes there only
  FLock.Enter;
  try
    FAsked := Peer;
    FAskedAt := GetTickCount64;
  finally
    FLock.Leave;
  end;
end;

function TReaders.PairConfirm(const AId, ACode: string): string;
var
  Peer, Asked: TLinkPeer;
  AskedAt: QWord;
  Answer: TJSONObject;
  Code, Token: string;
  I: Integer;
begin
  if not Find(AId, Peer) then
    raise EReader.Create(404, 'that reader is not heard now: open its link panel');
  // the code goes to the address that was asked for it, and only while
  // the reader is still heard there (delivery 24)
  FLock.Enter;
  try
    Asked := FAsked;
    AskedAt := FAskedAt;
  finally
    FLock.Leave;
  end;
  if not FSettings.ReaderMayTake(Peer.Id) then
    raise EReader.Create(403, NOT_A_READERS_ID);
  if (Asked.Id <> AId) or (GetTickCount64 - AskedAt > QWord(LINK_PAIR_MINUTES) * 60000) then
    raise EReader.Create(403, 'ask that reader to pair first ("Ask it to pair"), then type the code it shows');
  if (Asked.Host <> Peer.Host) or (Asked.Port <> Peer.Port) then
    raise EReader.Create(403, Format('"%s" is heard at %s:%d now, not at %s:%d where it was asked: ask it to ' +
      'pair again', [Peer.Name, Peer.Host, Peer.Port, Asked.Host, Asked.Port]));
  // a code is digits: nothing else is sent on to a reader
  Code := Trim(ACode);
  if (Code = '') or (Length(Code) > 12) then
    raise EReader.Create(403, 'type the code the reader shows');
  for I := 1 to Length(Code) do
    if not (Code[I] in ['0'..'9']) then
      raise EReader.Create(403, 'type the code the reader shows');
  Answer := Post(Peer, '/pair/confirm?client=' + UrlEncode(FSettings.Name) + '&id=' + UrlEncode(FSettings.Id) +
    '&code=' + Code);
  try
    Token := Trim(JStr(Answer, 'token'));
  finally
    Answer.Free;
  end;
  if (Length(Token) < READER_TOKEN_LEAST) or (Length(Token) > 128) then
    raise EReader.Create(502, Format('no token in the answer of "%s" (or one too short to keep)', [Peer.Name]));
  FLock.Enter;
  try
    FAsked.Id := '';
  finally
    FLock.Leave;
  end;
  // the reader made the token; it reads books and nothing else
  FSettings.SetPairing(Peer.Id, Peer.Name, ROLE_READER, 'its code', Token);
  Result := Peer.Name;
end;

end.
