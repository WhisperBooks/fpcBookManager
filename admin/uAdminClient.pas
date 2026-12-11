(* The admin program's calls to a headless BookManager: the link's /info
  and /pair/ticket, and everything under /admin/ (notes/Admin-protocol.md).

  Plain HTTP on the home network, as the link is. Every call BLOCKS, for
  ADMIN_TIMEOUT at most: the admin program calls from its own window's
  thread (a server on the same network answers in milliseconds). A call
  that makes the SERVER ask somebody else is given that somebody's time
  (delivery 29 - ADMIN_TIMEOUT_READER, ADMIN_TIMEOUT_SITE): with 4 s for
  all of them the window said "not reached" of a server that was still
  asking, and then did what it was asked.

  LINK 2 (delivery 28 - epubunum's notes/Link-protocol.md 12): the server
  proves it holds this program's pairing (Prove, bound to the address
  called) before anything goes to it, then every call is signed with the
  session it gave. NO TOKEN IS EVER SENT: a ticket is handed over with a
  nonce and the token made at both ends (PairTicket), the admin token is
  proved, never sent (Adopt). Before 28 the token went in every call, in
  the clear, to whatever answered at the address with the server's id -
  which any device on the network can announce.

  A signed call's BODY is named in its address (delivery 29): body=<its
  SHA-256>, added by Call - the proof signs the address, so the body is
  the one that was sent or the server refuses it. An answer is read to
  ANSWER_MOST bytes and no further.

  A signed call's ADDRESS IS PINNED (delivery 65): raw=<SHA-256 of the
  address as sent>, its last value (uLinkCommon.LinkPinTarget) - the proof
  signs the address un-escaped, and fitted another escaping of it too. And
  WHAT IS SECRET IS SEALED with the pairing's token (LinkSeal): a value
  sent with CallSealed (the link site's key, a reader's code), and the
  values of an answer whose names end in "Sealed" (a pairing code, the
  site's join code, an admin token) - opened here, so that whoever reads
  the answer finds them under their plain names. Before 65 they crossed
  the network in the clear, signed and readable. *)
unit uAdminClient;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

const
  { How long the server may take to be reached, and to answer, ms. }
  ADMIN_TIMEOUT = 4000;
  { ... to answer a call that makes it ask a reader (/admin/reader/pair,
    .../confirm): the server gives the reader 5 s to be reached and 5 s to
    answer (uReaders' READER_TIMEOUT), ms. }
  ADMIN_TIMEOUT_READER = 12000;
  { ... to answer a call that makes it ask the link site
    (/admin/site/activate: up to three calls to the site, which mostly
    answers within a second - and may take 15 s to be reached and 15 s to
    answer, each), ms. }
  ADMIN_TIMEOUT_SITE = 60000;
  { The first build of bookmanagerd that takes this program's link 2:
    signed /admin/ calls, /admin/adopt, a ticket's nonce for the admin - and
    answers the command line's question (/info?control=), which is all a
    panel on the server's own computer needs. }
  ADMIN_SERVER_BUILD = 28;
  { The first build that takes what TAdminClient sends since delivery 65: a
    signed call's address pinned, its secrets sealed. }
  ADMIN_SEALED_BUILD = 65;

type
  { A call that did not work: the server's own words, or what went wrong
    on the way. }
  EAdmin = class(Exception)
  private
    { Backing field of Status. }
    FStatus: Integer;
  public
    { An error with its HTTP status (0 = the server was not reached). }
    constructor Create(AStatus: Integer; const AText: string);
    { The HTTP status: 0 not reached, 401 not paired, 403 paired but not
      to manage, 404 no such thing. }
    property Status: Integer read FStatus;
  end;

  { What came of asking the server to prove our pairing. }
  TProveResult = (
    { It holds it: a session is kept, the calls are signed. }
    prProved,
    { It holds no pairing with this program. }
    prNotPaired,
    { It is not what this program can talk to (older, another id, a
      BookManager with a window), or it did not prove the pairing: NOTHING
      is sent to it - Why says why. }
    prRefused);

  { One server. }
  TAdminClient = class
  private
    { Backing field of Host. }
    FHost: string;
    { Backing field of Port. }
    FPort: Integer;
    { Backing field of Token. }
    FToken: string;
    { Backing field of ClientName. }
    FClientName: string;
    { Backing field of ClientId. }
    FClientId: string;
    { Backing field of ServerId. }
    FServerId: string;
    { The session the server's proof came with ('' = none: not proved). }
    FSession: string;
    { Backing field of Why. }
    FWhy: string;
    { One call as it is: signed when ASigned (the session kept), else
      with no proof and no token. ATimeout: how long the answer may take,
      ms (the server is reached within ADMIN_TIMEOUT whatever it is). As
      Call. A signed call's address gets the value ASealName + 'Sealed' -
      ASealValue sealed for this call - when ASealName is not '', then
      body=<the body's SHA-256> when it has a body, then what pins it
      (raw=); the sealed values of its answer are opened. }
    function Send(const AMethod, APath, ABody, ASealName, ASealValue: string; ASigned: Boolean;
      ATimeout: Integer): TJSONObject;
    { Call and CallSealed: one call, proved again and made once more when
      the session is gone. }
    function Go(const AMethod, APath, ABody, ASealName, ASealValue: string; ATimeout: Integer): TJSONObject;
    { The values of AAnswer (and of its "pairing") whose names end in
      "Sealed" opened with the call's ANonce and put there under their plain
      names (delivery 65). Raises EAdmin when one cannot be opened: it was
      not sealed by the server of this pairing for this call. }
    procedure Unwrap(AAnswer: TJSONObject; const ANonce: string);
    { Whether AInfo (/info's answer) is the server this program can talk
      to: headless, link 2, build ADMIN_SERVER_BUILD or later, the id
      ServerId. False: Why says why. }
    function Fits(AInfo: TJSONObject): Boolean;
    { Backing setter of Token: the session goes with the token it was
      proved with. }
    procedure SetToken(const AValue: string);
  public
    { A server at AHost:APort (an IPv4 address in digits: the proof is
      bound to it), called under the name AClientName by the program
      AClientId ('' = /info only), whose id is AServerId ('' = not known
      yet). }
    constructor Create(const AHost: string; APort: Integer; const AClientName, AClientId, AServerId: string);
    { One call: the answer's JSON object (the caller frees it), signed with
      the session when the server proved our pairing. A "session gone" is
      proved again and the call made once more. Raises EAdmin when the
      server was not reached, did not answer JSON, answered another
      status than 200 or said ok false. APath begins with '/' and carries
      its query; ABody is a POST's JSON ('' = none) - a signed call's body
      is named in the address sent (body=<SHA-256>, delivery 29).
      ATimeout: how long the answer may take, ms. }
    function Call(const AMethod, APath: string; const ABody: string = '';
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject;
    { A call that carries a secret (delivery 65 - the link site's key, the
      code a reader shows): AValue goes sealed with the pairing's token, as
      the value AName + 'Sealed' of the address, and is read by the server
      of this pairing only. Signed calls only: raises EAdmin (status 0,
      nothing sent) when the server has not proved the pairing. Else as
      Call. }
    function CallSealed(const AMethod, APath, AName, AValue: string;
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject;
    { GET /info, nothing asked of it. }
    function Info: TJSONObject;
    { Whether the server is one this program can talk to (Fits). }
    function Check: Boolean;
    { /info with a nonce: the server proves it holds the pairing of
      Token, bound to Host:Port (12a). prProved keeps its session. Raises
      EAdmin when it was not reached. }
    function Prove: TProveResult;
    { Pairs by a ticket of the link site and its secret (12c): the nonce
      sent, the server's proof checked, Token made here - nothing secret
      goes. The role the server gave. Raises EAdmin. }
    function PairTicket(const ATicket, ASecret: string): string;
    { Pairs by the server's admin token, which is proved and NEVER sent
      (POST /admin/adopt): the server's proof checked, Token made here
      from the admin token. Raises EAdmin. }
    procedure Adopt(const AAdminToken: string);
    { The server's address. }
    property Host: string read FHost;
    { Its HTTP port. }
    property Port: Integer read FPort;
    { The pairing's token: what the proofs are made with - never sent
      ('' = none). Setting it forgets the session. }
    property Token: string read FToken write SetToken;
    { The name sent as X-Link-Client. }
    property ClientName: string read FClientName;
    { This program's id. }
    property ClientId: string read FClientId;
    { The server's id. }
    property ServerId: string read FServerId;
    { Why Check or Prove said no. }
    property Why: string read FWhy;
  end;

{ AHost as an IPv4 address in digits: itself when it is one, else looked
  up ('' = not found). The address called is the one a proof is made for. }
function ResolveIPv4(const AHost: string): string;

{ 'host' or 'host:port' taken apart: APort 0 when none was given. False
  when there is no host. }
function SplitAddress(const AText: string; out AHost: string; out APort: Integer): Boolean;

{ Looks for a BookManager at AHost: at APort when it is not 0, else at
  47821 - 47830. The port that answered /info as a BookManager, 0 when
  none did. AInfo: that answer (the caller frees it), nil when none. }
function FindServerPort(const AHost: string; APort: Integer; const AClientName: string;
  out AInfo: TJSONObject): Integer;

implementation

uses
  fphttpclient, sockets, resolve, uLinkCommon;

{ The build of a version text "0.0.28" (-1 = not one). }
function BuildOf(const AVersion: string): Integer;
var
  P: Integer;
begin
  P := LastDelimiter('.', AVersion);
  Result := StrToIntDef(Copy(AVersion, P + 1, MaxInt), -1);
end;

function ResolveIPv4(const AHost: string): string;
var
  A: in_addr;
  R: THostResolver;
begin
  A := StrToNetAddr(AHost);
  if (A.s_addr <> 0) and (NetAddrToStr(A) = AHost) then
    Exit(AHost);
  Result := '';
  R := THostResolver.Create(nil);
  try
    if R.NameLookup(AHost) then
      Result := R.AddressAsString;
  finally
    R.Free;
  end;
end;

function SplitAddress(const AText: string; out AHost: string; out APort: Integer): Boolean;
var
  S: string;
  P: Integer;
begin
  S := Trim(AText);
  // an address pasted whole
  if LowerCase(Copy(S, 1, 7)) = 'http://' then
    Delete(S, 1, 7);
  P := Pos('/', S);
  if P > 0 then
    S := Copy(S, 1, P - 1);
  APort := 0;
  P := Pos(':', S);
  if P > 0 then
  begin
    APort := StrToIntDef(Copy(S, P + 1, MaxInt), 0);
    S := Copy(S, 1, P - 1);
  end;
  if (APort < 0) or (APort > 65535) then
    APort := 0;
  AHost := Trim(S);
  Result := AHost <> '';
end;

function FindServerPort(const AHost: string; APort: Integer; const AClientName: string;
  out AInfo: TJSONObject): Integer;
var
  First, Last, P: Integer;
  Client: TAdminClient;
  Began: QWord;
begin
  Result := 0;
  AInfo := nil;
  if APort > 0 then
  begin
    First := APort;
    Last := APort;
  end
  else
  begin
    First := LINK_HTTP_PORT;
    Last := LINK_HTTP_PORT + LINK_HTTP_PORTS - 1;
  end;
  for P := First to Last do
  begin
    Began := GetTickCount64;
    Client := TAdminClient.Create(AHost, P, AClientName, '', '');
    try
      try
        AInfo := Client.Info;
      except
        on E: EAdmin do
          AInfo := nil;
      end;
    finally
      Client.Free;
    end;
    if AInfo <> nil then
    begin
      if JStr(AInfo, 'app') = APP_SERVER then
        Exit(P);
      FreeAndNil(AInfo);
    end
    else if GetTickCount64 - Began > ADMIN_TIMEOUT div 2 then
      // no answer at all (a refused port answers at once): nobody is at
      // the address, and the other ports would each wait as long
      Exit;
  end;
end;

{ EAdmin }

constructor EAdmin.Create(AStatus: Integer; const AText: string);
begin
  inherited Create(AText);
  FStatus := AStatus;
end;

{ TAdminClient }

constructor TAdminClient.Create(const AHost: string; APort: Integer; const AClientName, AClientId, AServerId: string);
begin
  inherited Create;
  FHost := AHost;
  FPort := APort;
  FClientName := AClientName;
  FClientId := CleanId(AClientId);
  FServerId := CleanId(AServerId);
end;

{ ATarget with one more value: after a '?' when it has none yet, else
  after an '&'. }
function WithValue(const ATarget, AValue: string): string;
begin
  if Pos('?', ATarget) > 0 then
    Result := ATarget + '&' + AValue
  else
    Result := ATarget + '?' + AValue;
end;

function TAdminClient.Send(const AMethod, APath, ABody, ASealName, ASealValue: string; ASigned: Boolean;
  ATimeout: Integer): TJSONObject;
var
  Http: TFPHTTPClient;
  Source: TStringStream;
  Answer: TCappedStream;
  Text, Reason, Nonce, Target: string;
  HttpStatus: Integer;
begin
  Result := nil;
  HttpStatus := 0;
  Text := '';
  Nonce := '';
  // (a secret goes sealed or not at all)
  if (ASealName <> '') and not ASigned then
    raise EAdmin.Create(0, 'the server has not proved our pairing: nothing secret is sent to it');
  Target := APath;
  if ASigned then
  begin
    Nonce := NewToken;
    // the secret sealed for this call (delivery 65), the body named in the
    // address, which is what the proof signs (delivery 29) - and the
    // address pinned to the bytes sent, last (delivery 65)
    if ASealName <> '' then
      Target := WithValue(Target, ASealName + 'Sealed=' + LinkSeal(FToken, FSession, Nonce, 'ask.' + ASealName,
        ASealValue));
    if ABody <> '' then
      Target := WithValue(Target, 'body=' + LinkBodyDigest(ABody));
    Target := LinkPinTarget(Target);
  end;
  Http := TFPHTTPClient.Create(nil);
  Source := TStringStream.Create(ABody);
  // (never an answer without end: /info is asked of whatever is at the
  // address, before it has proved anything - delivery 29)
  Answer := TCappedStream.Create(ANSWER_MOST);
  try
    try
      Http.ConnectTimeout := ADMIN_TIMEOUT;
      Http.IOTimeout := ATimeout;
      // link 2 (12b): the session and a proof of the token in place of the
      // token - the target signed as it goes out (fphttpclient writes the
      // path and query it is given)
      if ASigned then
      begin
        Http.AddHeader('X-Link-Id', FClientId);
        Http.AddHeader('X-Link-Session', FSession);
        Http.AddHeader('X-Link-Nonce', Nonce);
        Http.AddHeader('X-Link-Proof', LinkCallProof(FToken, FSession, Nonce, UpperCase(AMethod), Target));
      end;
      if FClientName <> '' then
        Http.AddHeader('X-Link-Client', UrlEncode(FClientName));
      if ABody <> '' then
      begin
        Http.AddHeader('Content-Type', 'application/json');
        Http.RequestBody := Source;
      end;
      // every status is an answer here: the server's reason is in its JSON
      Http.HTTPMethod(AMethod, Format('http://%s:%d%s', [FHost, FPort, Target]), Answer, []);
      HttpStatus := Http.ResponseStatusCode;
      Text := Answer.AsText;
    except
      on E: Exception do
        raise EAdmin.Create(0, Format('%s:%d was not reached: %s', [FHost, FPort, E.Message]));
    end;
  finally
    Http.RequestBody := nil;
    Http.Free;
    Source.Free;
    Answer.Free;
  end;
  Result := ParseJsonObject(Text);
  if Result = nil then
    raise EAdmin.Create(HttpStatus, Format('%s:%d answered %d', [FHost, FPort, HttpStatus]));
  // (/taken says ok false with 200; nothing the admin program calls does)
  if (HttpStatus <> 200) or not JBool(Result, 'ok', True) then
  begin
    Reason := JStr(Result, 'error');
    if Reason = '' then
      Reason := Format('%s:%d answered %d', [FHost, FPort, HttpStatus]);
    FreeAndNil(Result);
    raise EAdmin.Create(HttpStatus, Reason);
  end;
  // what the server sealed for this call, under its plain names
  if ASigned then
    try
      Unwrap(Result, Nonce);
    except
      FreeAndNil(Result);
      raise;
    end;
end;

procedure TAdminClient.Unwrap(AAnswer: TJSONObject; const ANonce: string);

  { The sealed values of AObject, whose place in the answer is APlace ('',
    or 'pairing.'). }
  procedure Open(AObject: TJSONObject; const APlace: string);
  var
    I: Integer;
    Name, Plain, Text: string;
  begin
    for I := AObject.Count - 1 downto 0 do
    begin
      Name := AObject.Names[I];
      if (Length(Name) <= 6) or (Copy(Name, Length(Name) - 5, 6) <> 'Sealed') or
        (AObject.Items[I].JSONType <> jtString) then
        Continue;
      Plain := Copy(Name, 1, Length(Name) - 6);
      if not LinkUnseal(FToken, FSession, ANonce, 'answer.' + APlace + Plain, AObject.Items[I].AsString, Text) then
        raise EAdmin.Create(0, Format('%s:%d sent a sealed value that does not open - not the answer of our ' +
          'server to this call; nothing of it was used', [FHost, FPort]));
      AObject.Delete(I);
      // (never beside a plain value of the same name: the sealed one is it)
      if AObject.IndexOfName(Plain) >= 0 then
        AObject.Delete(Plain);
      AObject.Add(Plain, Text);
    end;
  end;

var
  Pairing: TJSONData;
begin
  if AAnswer = nil then
    Exit;
  Open(AAnswer, '');
  Pairing := AAnswer.Find('pairing', jtObject);
  if Pairing <> nil then
    Open(TJSONObject(Pairing), 'pairing.');
end;

function TAdminClient.Go(const AMethod, APath, ABody, ASealName, ASealValue: string; ATimeout: Integer): TJSONObject;
begin
  try
    Result := Send(AMethod, APath, ABody, ASealName, ASealValue, (FSession <> '') and (FToken <> ''), ATimeout);
  except
    on E: EAdmin do
    begin
      // the session was forgotten (unused 10 minutes, the server started
      // again): proved again, and the call made once more (12b) - sealed
      // and pinned anew, for the new session
      if (E.Status = 401) and (E.Message = 'session gone') and (FToken <> '') then
      begin
        if Prove <> prProved then
          raise EAdmin.Create(401, FWhy);
        Result := Send(AMethod, APath, ABody, ASealName, ASealValue, True, ATimeout);
      end
      else
        raise;
    end;
  end;
end;

function TAdminClient.Call(const AMethod, APath: string; const ABody: string; ATimeout: Integer): TJSONObject;
begin
  Result := Go(AMethod, APath, ABody, '', '', ATimeout);
end;

function TAdminClient.CallSealed(const AMethod, APath, AName, AValue: string; ATimeout: Integer): TJSONObject;
begin
  Result := Go(AMethod, APath, '', AName, AValue, ATimeout);
end;

procedure TAdminClient.SetToken(const AValue: string);
begin
  FToken := AValue;
  FSession := '';
end;

function TAdminClient.Info: TJSONObject;
begin
  Result := Send('GET', '/info', '', '', '', False, ADMIN_TIMEOUT);
end;

function TAdminClient.Fits(AInfo: TJSONObject): Boolean;
var
  Build: Integer;
begin
  Result := False;
  if JStr(AInfo, 'app') <> APP_SERVER then
  begin
    FWhy := Format('%s:%d is not a BookManager', [FHost, FPort]);
    Exit;
  end;
  if not JBool(AInfo, 'headless', False) then
  begin
    FWhy := 'This is a BookManager with a window of its own: it cannot be managed from here.';
    Exit;
  end;
  if (FServerId <> '') and (CleanId(JStr(AInfo, 'id')) <> FServerId) then
  begin
    FWhy := Format('%s:%d answers as another server now (%s): connect again', [FHost, FPort,
      JStr(AInfo, 'name')]);
    Exit;
  end;
  Build := BuildOf(JStr(AInfo, 'version'));
  if (JInt(AInfo, 'link', 1) < 2) or (Build < ADMIN_SEALED_BUILD) then
  begin
    FWhy := Format('%s is bookmanagerd %s: this program (%d or later on both ends) seals what is secret and ' +
      'pins the address of its calls, which that build does not take. Update the server - nothing was sent ' +
      'to it.', [JStr(AInfo, 'name'), JStr(AInfo, 'version', '?'), ADMIN_SEALED_BUILD]);
    Exit;
  end;
  if FServerId = '' then
    FServerId := CleanId(JStr(AInfo, 'id'));
  FWhy := '';
  Result := True;
end;

function TAdminClient.Check: Boolean;
var
  Answer: TJSONObject;
begin
  Answer := Info;
  try
    Result := Fits(Answer);
  finally
    Answer.Free;
  end;
end;

function TAdminClient.Prove: TProveResult;
var
  Answer: TJSONObject;
  Nonce, Expected, Session: string;
begin
  FSession := '';
  FWhy := '';
  if FToken = '' then
  begin
    FWhy := 'This program holds no pairing with the server.';
    Exit(prNotPaired);
  end;
  Nonce := NewToken;
  Answer := Send('GET', '/info?client=' + UrlEncode(FClientId) + '&nonce=' + Nonce, '', '', '', False,
    ADMIN_TIMEOUT);
  try
    if not Fits(Answer) then
      Exit(prRefused);
    if not JBool(Answer, 'paired', False) then
    begin
      FWhy := 'The server holds no pairing with this program (any more).';
      Exit(prNotPaired);
    end;
    // made as the server makes it, with the address THIS program called:
    // a stranger that passed our nonce on to the real server got a proof
    // of the real server's address, not of its own (12a)
    Expected := LinkServerProof(FToken, FServerId, FClientId, Nonce, Format('%s:%d', [FHost, FPort]));
    Session := LowerCase(JStr(Answer, 'session'));
    if not SameSecret(LowerCase(JStr(Answer, 'proof')), Expected) or not LinkIsNonce(Session) then
    begin
      FWhy := Format('%s at %s:%d did not prove our pairing - nothing was sent to it. If it is your server, ' +
        'pair with it again.', [JStr(Answer, 'name'), FHost, FPort]);
      Exit(prRefused);
    end;
    FSession := Session;
    Result := prProved;
  finally
    Answer.Free;
  end;
end;

function TAdminClient.PairTicket(const ATicket, ASecret: string): string;
var
  Answer: TJSONObject;
  Nonce, Made: string;
begin
  if Length(ASecret) <> 64 then
    raise EAdmin.Create(0, 'the link site gave no secret with the ticket - it needs updating');
  if not Check then
    raise EAdmin.Create(0, FWhy);
  Nonce := NewToken;
  Made := LinkTicketToken(ASecret, FServerId, FClientId);
  // the ticket with a nonce (12c): what comes back is a proof, never a
  // token - whoever passed the ticket on learns nothing
  Answer := Send('POST', '/pair/ticket?client=' + UrlEncode(FClientId) + '&ticket=' + UrlEncode(ATicket) +
    '&nonce=' + Nonce, '', '', '', False, ADMIN_TIMEOUT_SITE);
  try
    if JStr(Answer, 'token') <> '' then
      raise EAdmin.Create(0, 'the server answered a token in place of a proof - it needs updating');
    if not SameSecret(LowerCase(JStr(Answer, 'proof')), LinkPairedProof(Made, Nonce)) then
      raise EAdmin.Create(0, 'the server did not prove the pairing - nothing was kept');
    Result := JStr(Answer, 'role');
  finally
    Answer.Free;
  end;
  FToken := Made;
  FSession := '';
end;

procedure TAdminClient.Adopt(const AAdminToken: string);
var
  Answer: TJSONObject;
  Nonce, Made: string;
begin
  if not Check then
    raise EAdmin.Create(0, FWhy);
  Nonce := NewToken;
  Made := LinkAdminToken(AAdminToken, FServerId, FClientId);
  Answer := Send('POST', '/admin/adopt?client=' + UrlEncode(FClientId) + '&nonce=' + Nonce + '&proof=' +
    LinkAdminProof(AAdminToken, FServerId, FClientId, Nonce), '', '', '', False, ADMIN_TIMEOUT);
  try
    if not SameSecret(LowerCase(JStr(Answer, 'proof')), LinkPairedProof(Made, Nonce)) then
      raise EAdmin.Create(0, 'the server did not prove the pairing - nothing was kept');
  finally
    Answer.Free;
  end;
  FToken := Made;
  FSession := '';
end;

end.
