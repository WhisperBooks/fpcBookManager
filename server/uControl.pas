(* uControl - bookmanagerd run again while its server runs (delivery 23).

  The command line finds the server running on this computer (its /info
  on 127.0.0.1, at the port the settings say it last listened on, at their
  first port or up to nine above it, with the settings' id) and sends it the change - the calls the admin
  program makes, with the command line's own token (TSettings.LocalToken:
  in the settings file, which only the server's user reads; the server
  takes it from this computer only). *)
unit uControl;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, uSettings;

type
  { The running server could not be asked, or said no: its words. }
  EControl = class(Exception);

{ The port of ASettings' server running on this computer; 0 = none
  answers there; -1 = something answers with the server's id but does not
  prove it is the server (delivery 28: another user's program on the port,
  or a bookmanagerd before 28) - nothing is sent to it.
  @param(ASettings  the settings the server was started with)
  @returns(the port, 0 = not running, -1 = not proved) }
function RunningPort(ASettings: TSettings): Integer;

{ A bookmanagerd answering here that is NOT ASettings' (another user's
  server, with its own settings): its port, 0 = none.
  @param(ASettings  the settings read)
  @returns(the port) }
function OtherPort(ASettings: TSettings): Integer;

{ Asks the running server: AMethod APath (with ABody, JSON, when not
  '') as the command line. Its JSON answer - the caller frees it. Raises
  EControl with the server's words when it said no, or when it does not
  know the command line (an older server). ALong: the call may take the
  link site's time (activation).
  @param(ASettings  the settings (the command line's token))
  @param(APort  the server's port (RunningPort))
  @param(AMethod  GET or POST)
  @param(APath  /admin/...)
  @param(ABody  the JSON sent, '' = none)
  @param(ALong  wait up to 30 s, not 5)
  @returns(the answer) }
function ControlCall(ASettings: TSettings; APort: Integer; const AMethod, APath, ABody: string;
  ALong: Boolean = False): TJSONObject;

implementation

uses
  Types, fphttpclient, uLinkCommon;

const
  { Waiting for /info while looking for the server (ms): it is this
    computer. }
  LOOK_TIMEOUT = 1500;
  { Waiting for an answer to a change (ms). }
  CALL_TIMEOUT = 5000;
  { ... to an activation, which asks the link site (ms). }
  LONG_TIMEOUT = 30000;

{ One call to 127.0.0.1:APort: the text answered and its status. Raises
  when nothing answered. }
function Fetch(APort: Integer; const AMethod, APath, AToken, ABody: string; ATimeout: Integer;
  out AStatus: Integer): string;
var
  Http: TFPHTTPClient;
  Answer: TCappedStream;
begin
  AStatus := 0;
  Http := TFPHTTPClient.Create(nil);
  // (what listens on a port of this computer need not be the server: no
  // answer is read without end - delivery 29)
  Answer := TCappedStream.Create(ANSWER_MOST);
  try
    Http.ConnectTimeout := ATimeout;
    Http.IOTimeout := ATimeout;
    Http.AddHeader('X-Link-Client', 'bookmanagerd');
    if AToken <> '' then
      Http.AddHeader('X-Link-Token', AToken);
    if ABody <> '' then
    begin
      Http.AddHeader('Content-Type', 'application/json');
      Http.RequestBody := TStringStream.Create(ABody);
    end;
    try
      // every status is an answer: the reason is in its JSON
      Http.HTTPMethod(AMethod, Format('http://127.0.0.1:%d%s', [APort, APath]), Answer, []);
    finally
      if Http.RequestBody <> nil then
      begin
        Http.RequestBody.Free;
        Http.RequestBody := nil;
      end;
    end;
    AStatus := Http.ResponseStatusCode;
    Result := Answer.AsText;
  finally
    Answer.Free;
    Http.Free;
  end;
end;

{ The ports ASettings' server may be listening on: the one it last
  listened on first (the settings' "listening" - delivery 29: after --port
  the first port is the NEXT start's, and the server still running on the
  old one was looked for at the new one, not found, and its settings file
  changed behind its back), then the first port and the nine above it. }
function PortsToTry(ASettings: TSettings): TIntegerDynArray;
var
  P: Integer;
begin
  Result := nil;
  if ASettings.Listening > 0 then
  begin
    SetLength(Result, 1);
    Result[0] := ASettings.Listening;
  end;
  for P := ASettings.Port to ASettings.Port + 9 do
    if (P <= 65535) and (P <> ASettings.Listening) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := P;
    end;
end;

function RunningPort(ASettings: TSettings): Integer;
var
  P, K, Status: Integer;
  Ports: TIntegerDynArray;
  Info: TJSONObject;
  Text, Nonce: string;
begin
  Result := 0;
  Nonce := NewToken;
  Ports := PortsToTry(ASettings);
  for K := 0 to High(Ports) do
  begin
    P := Ports[K];
    try
      Text := Fetch(P, 'GET', '/info?control=' + Nonce, '', '', LOOK_TIMEOUT, Status);
    except
      // nothing there
      Continue;
    end;
    if Status <> 200 then
      Continue;
    Info := ParseJsonObject(Text);
    if Info = nil then
      Continue;
    try
      // this server: the same id (another BookManager may use the port) -
      // and, before the command line's token goes to it, the answer only
      // this server can make (delivery 28): the id is in every
      // announcement, and any program of any user of this computer may
      // listen on a port of 127.0.0.1
      if (JStr(Info, 'app') = APP_SERVER) and (CleanId(JStr(Info, 'id')) = CleanId(ASettings.Id)) then
      begin
        if (ASettings.LocalToken <> '') and SameSecret(LowerCase(JStr(Info, 'control')),
          LinkControlProof(ASettings.LocalToken, ASettings.Id, Nonce, Format('127.0.0.1:%d', [P]))) then
          Exit(P);
        Exit(-1);
      end;
    finally
      Info.Free;
    end;
  end;
end;

function OtherPort(ASettings: TSettings): Integer;
var
  P, K, Status: Integer;
  Ports: TIntegerDynArray;
  Info: TJSONObject;
  Text: string;
begin
  Result := 0;
  Ports := PortsToTry(ASettings);
  for K := 0 to High(Ports) do
  begin
    P := Ports[K];
    try
      Text := Fetch(P, 'GET', '/info', '', '', LOOK_TIMEOUT, Status);
    except
      Continue;
    end;
    Info := ParseJsonObject(Text);
    if Info = nil then
      Continue;
    try
      // a bookmanagerd ("headless" - not the Delphi BookManager, which may
      // run on the same computer) with another id
      if (JStr(Info, 'app') = APP_SERVER) and JBool(Info, 'headless', False) and
        (CleanId(JStr(Info, 'id')) <> CleanId(ASettings.Id)) then
        Exit(P);
    finally
      Info.Free;
    end;
  end;
end;

function ControlCall(ASettings: TSettings; APort: Integer; const AMethod, APath, ABody: string;
  ALong: Boolean): TJSONObject;
var
  Token, Text, Why: string;
  Status, Timeout: Integer;
begin
  Result := nil;
  // (RunningPort's -1: never a token to what did not prove it is the server)
  if APort <= 0 then
    raise EControl.Create('the server running here did not prove it is this server');
  Token := ASettings.LocalToken;
  if Token = '' then
    raise EControl.Create('the running server is older than this command line (it made no token for it): ' +
      'stop it and start it again with --server, or change this in the admin program');
  if ALong then
    Timeout := LONG_TIMEOUT
  else
    Timeout := CALL_TIMEOUT;
  try
    Text := Fetch(APort, AMethod, APath, Token, ABody, Timeout, Status);
  except
    on E: Exception do
      raise EControl.CreateFmt('the running server did not answer on port %d: %s', [APort, E.Message]);
  end;
  if Status = 401 then
    raise EControl.Create('the running server does not know this command line''s token: stop it and start ' +
      'it again with --server');
  Result := ParseJsonObject(Text);
  if Result = nil then
    raise EControl.CreateFmt('the running server answered %d', [Status]);
  if (Status <> 200) or not JBool(Result, 'ok', True) then
  begin
    Why := JStr(Result, 'error');
    if Why = '' then
      Why := Format('the running server answered %d', [Status]);
    FreeAndNil(Result);
    raise EControl.Create(Why);
  end;
end;

end.
