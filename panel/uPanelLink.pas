{ The panel's way to bookmanagerd: /info and everything under /admin/
  (notes/Admin-protocol.md), as the admin program and the command line
  call them.

  - LOCAL (the server on this computer, run as its user): the command
    line's token from the server's settings file, sent as X-Link-Token to
    127.0.0.1 only - after /info?control=N answered the proof only that
    server can make (as uControl.RunningPort).
  - REMOTE: the admin program's own client (admin/uAdminClient.pas): link
    2, the pairing made once from the server's admin token (proved, never
    sent), the server proving it before every session, every call signed.
    The server found at the address kept, else by its announcements.

  And the panel's own state file. No token, admin token or pairing code is
  ever logged or printed. }
unit uPanelLink;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, fpjson, uAdminClient;

type
  { The server holds no pairing with the panel (any more). }
  EPanelNotPaired = class(EAdmin);

  { The panel's own settings and pairing: one JSON file, its owner's only,
    written beside itself and renamed over it. }
  TPanelState = class
  private
    { Where it is kept, and its values. }
    FPath: string;
    FData: TJSONObject;
    { Whether the file was there and read as JSON. }
    FLoaded: Boolean;
  public
    { The state at APath (read when it is there; an install id made once).
      A file that is there but is not JSON is kept as APath.broken, said
      on stderr, and the state starts empty (delivery 64: it was written
      over). AReadOnly: only read - nothing written, nothing moved, no id
      made (another bookpanel's changes looked at). }
    constructor Create(const APath: string; AReadOnly: Boolean = False);
    { Lets it go. }
    destructor Destroy; override;
    { This panel's install id. }
    function ClientId: string;
    { A value as text ('' when none). }
    function Text(const AName: string): string;
    { A value as a number (ADefault when none). }
    function Int(const AName: string; ADefault: Int64): Int64;
    { A value as a boolean (ADefault when none). }
    function Bool(const AName: string; ADefault: Boolean): Boolean;
    { A value set (saved by Save). }
    procedure SetText(const AName, AValue: string);
    { A number set. }
    procedure SetInt(const AName: string; AValue: Int64);
    { A boolean set. }
    procedure SetBool(const AName: string; AValue: Boolean);
    { A value taken away. }
    procedure Erase(const AName: string);
    { Written, mode 600, flushed to the card before it replaces the old
      file (a power cut leaves the old or the new, never an empty one).
      Raises when it cannot be. }
    procedure Save;
    { Where it is kept. }
    property Path: string read FPath;
    { Whether the file was there and read as JSON. }
    property Loaded: Boolean read FLoaded;
  end;

  { A way to the server. Call and Where may be used from two threads: Call
    from the worker only, Where from either. }
  TPanelClient = class
  protected
    { Guards what Where reads. }
    FLock: TCriticalSection;
  public
    { A client. }
    constructor Create;
    { Lets it go. }
    destructor Destroy; override;
    { One /admin/ call: the answer's object (the caller frees it). Raises
      EAdmin (status 0: not reached), EPanelNotPaired. }
    function Call(const AMethod, APath: string; const ABody: string = '';
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject; virtual; abstract;
    { A call that carries a secret (delivery 65 - the code a reader shows):
      AValue is the value AName of the address on this computer, and goes
      sealed with the pairing's token over the network (TAdminClient's
      CallSealed). Else as Call. }
    function CallSealed(const AMethod, APath, AName, AValue: string;
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject; virtual; abstract;
    { Where the server is, for the screen. }
    function Where: string; virtual; abstract;
  end;

  { The server on this computer, by the command line's token. }
  TLocalClient = class(TPanelClient)
  private
    { The settings file, the name sent. }
    FSettings, FName: string;
    { The settings' id and token, and the ports to look at. }
    FId, FToken: string;
    FPorts: array of Integer;
    { The port the server proved itself on (0 = not found yet). }
    FPort: Integer;
    { The settings read again. }
    procedure ReadSettings;
    { The server found and proved. }
    procedure Connect;
  public
    { A client for the server whose settings are at ASettings. }
    constructor Create(const ASettings, AName: string);
    function Call(const AMethod, APath: string; const ABody: string = '';
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject; override;
    function CallSealed(const AMethod, APath, AName, AValue: string;
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject; override;
    function Where: string; override;
  end;

  { A server on the network, by a pairing made from its admin token. }
  TRemoteClient = class(TPanelClient)
  private
    { The state's file, its "server", the pairing (server id, token), the
      panel's id, the name sent. }
    FStatePath, FServer, FServerId, FToken, FClientId, FName: string;
    { The admin program's client at the server found (nil = not found or
      not proved yet). }
    FClient: TAdminClient;
    { Where it was found, for Where. }
    FHost: string;
    FPort: Integer;
    { The server's address found: configured, else heard. AInfo: its /info
      when it was asked on the way (the caller frees it; may be nil).
      Raises EAdmin. }
    procedure Locate(out AInfo: TJSONObject);
    { The client made and the pairing proved. Raises. }
    procedure Prove;
    { The client forgotten: found again next time. }
    procedure Forget;
    { Call and CallSealed: the pairing proved first when it is not, the
      call made - with ASealValue sealed as ASealName when that is not ''. }
    function Ask(const AMethod, APath, ABody, ASealName, ASealValue: string; ATimeout: Integer): TJSONObject;
  public
    { A client for the server of AState. }
    constructor Create(AState: TPanelState; const AName: string);
    { Lets it go. }
    destructor Destroy; override;
    function Call(const AMethod, APath: string; const ABody: string = '';
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject; override;
    function CallSealed(const AMethod, APath, AName, AValue: string;
      ATimeout: Integer = ADMIN_TIMEOUT): TJSONObject; override;
    function Where: string; override;
    { Pairs the panel as admin by AAdminToken (never sent), at AAddress
      ('' = the state's, or the one heard); the pairing kept in AState and
      saved. The server's name. Raises EAdmin. }
    function Adopt(AState: TPanelState; const AAdminToken, AAddress: string): string;
  end;

{ The name the server shows this panel by. }
function PanelClientName: string;
{ The client for AState's "server": local (named, or when nothing is said
  and ASettings is readable), else over the network. AKind: what it is;
  AOwnId: the panel's own pairing id ('' for local: no pairing). }
function MakePanelClient(AState: TPanelState; const ASettings: string; out AKind, AOwnId: string): TPanelClient;
{ ~/.config (or $XDG_CONFIG_HOME) + ARest. }
function ConfigPath(const ARest: string): string;
{ What changes when the file at APath is written again ('' = not there):
  its inode, time to the nanosecond and size - a rename over it is a new
  inode, so two writes in one second are told apart (FileAge is whole
  seconds). }
function FileStamp(const APath: string): string;

implementation

uses
  BaseUnix, Unix, Math, fphttpclient, ssockets, uLinkCommon, uNet;

function PanelClientName: string;
var
  H: string;
begin
  H := MachineName;
  if Pos('.', H) > 0 then
    H := Copy(H, 1, Pos('.', H) - 1);
  Result := 'Display HAT panel on ' + H;
end;

function ConfigPath(const ARest: string): string;
var
  Base: string;
begin
  Base := GetEnvironmentVariable('XDG_CONFIG_HOME');
  if Base = '' then
    Base := GetEnvironmentVariable('HOME') + '/.config';
  Result := Base + '/' + ARest;
end;

function MakePanelClient(AState: TPanelState; const ASettings: string; out AKind, AOwnId: string): TPanelClient;
var
  W: string;
begin
  W := AState.Text('server');
  if (W = 'local') or ((W = '') and (ASettings <> '') and FileExists(ASettings)) then
  begin
    AKind := 'on this computer';
    AOwnId := '';
    Result := TLocalClient.Create(ASettings, PanelClientName);
  end
  else
  begin
    AKind := 'over the network';
    AOwnId := AState.ClientId;
    Result := TRemoteClient.Create(AState, PanelClientName);
  end;
end;

{ ------------------------------------------------------------- TPanelState }

{ A file's whole text. Raises when it cannot be read. }
function ReadTextFile(const APath: string): string;
var
  F: TFileStream;
begin
  Result := '';
  F := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, F.Size);
    if Length(Result) > 0 then
      F.ReadBuffer(Result[1], Length(Result));
  finally
    F.Free;
  end;
end;

function FileStamp(const APath: string): string;
var
  St: TStat;
begin
  St := Default(TStat);
  if FpStat(APath, St) <> 0 then
    Exit('');
  Result := Format('%d.%d.%d.%d', [Int64(St.st_ino), Int64(St.st_mtime), Int64(St.st_mtime_nsec),
    Int64(St.st_size)]);
end;

constructor TPanelState.Create(const APath: string; AReadOnly: Boolean);
var
  Unreadable: Boolean;
begin
  inherited Create;
  FPath := APath;
  FData := nil;
  Unreadable := False;
  if FileExists(APath) then
  begin
    try
      FData := ParseJsonObject(ReadTextFile(APath));
    except
      // (not read at all - its permissions: left as it is, and Save will say)
      Unreadable := True;
      FData := nil;
    end;
    FLoaded := FData <> nil;
    if not FLoaded and not Unreadable and not AReadOnly then
    begin
      // never written over: the pairing in it may be wanted back
      if FpRename(APath, APath + '.broken') = 0 then
      begin
        // (it may hold the pairing's token: its owner's only)
        FpChmod(APath + '.broken', &600);
        WriteLn(StdErr, Format('bookpanel: %s is not JSON - kept as %s.broken; the panel starts unpaired ' +
          '(bookpanel --adopt again)', [APath, APath]));
      end
      else
        WriteLn(StdErr, Format('bookpanel: %s is not JSON and cannot be moved aside (error %d)',
          [APath, fpGetErrno]));
    end;
  end;
  if FData = nil then
    FData := TJSONObject.Create;
  if AReadOnly then
    Exit;
  if CleanId(JStr(FData, 'clientId')) = '' then
  begin
    FData.Strings['clientId'] := NewLinkId;
    try
      Save;
    except
      // kept here; written with the next change
    end;
  end;
end;

destructor TPanelState.Destroy;
begin
  FData.Free;
  inherited Destroy;
end;

function TPanelState.ClientId: string;
begin
  Result := CleanId(JStr(FData, 'clientId'));
end;

function TPanelState.Text(const AName: string): string;
var
  V: TJSONData;
begin
  V := FData.Find(AName);
  if (V = nil) or (V.JSONType in [jtNull, jtObject, jtArray]) then
    Result := ''
  else
    Result := V.AsString;
end;

function TPanelState.Int(const AName: string; ADefault: Int64): Int64;
begin
  Result := JInt(FData, AName, ADefault);
end;

function TPanelState.Bool(const AName: string; ADefault: Boolean): Boolean;
begin
  Result := JBool(FData, AName, ADefault);
end;

procedure TPanelState.SetText(const AName, AValue: string);
begin
  FData.Strings[AName] := AValue;
end;

procedure TPanelState.SetInt(const AName: string; AValue: Int64);
begin
  FData.Int64s[AName] := AValue;
end;

procedure TPanelState.SetBool(const AName: string; AValue: Boolean);
begin
  FData.Booleans[AName] := AValue;
end;

procedure TPanelState.Erase(const AName: string);
begin
  if FData.IndexOfName(AName) >= 0 then
    FData.Delete(AName);
end;

procedure TPanelState.Save;
var
  Temp, Body, Dir: string;
  Fd, DirFd: cint;
begin
  Dir := ExtractFileDir(FPath);
  ForceDirectories(Dir);
  Temp := FPath + '.new';
  Body := FData.FormatJSON + LineEnding;
  Fd := FpOpen(Temp, O_WRONLY or O_CREAT or O_TRUNC, &600);
  if Fd < 0 then
    raise Exception.CreateFmt('cannot write %s (error %d)', [Temp, fpGetErrno]);
  try
    if FpWrite(Fd, Body[1], Length(Body)) <> Length(Body) then
      raise Exception.CreateFmt('cannot write %s (error %d)', [Temp, fpGetErrno]);
    // on the card before the rename makes it the file (delivery 64: a power
    // cut could leave an empty file, and the pairing was gone)
    if FpFsync(Fd) <> 0 then
      raise Exception.CreateFmt('cannot write %s (error %d)', [Temp, fpGetErrno]);
  finally
    FpClose(Fd);
  end;
  // (a file that was there already keeps its mode through O_CREAT)
  FpChmod(Temp, &600);
  if FpRename(Temp, FPath) <> 0 then
    raise Exception.CreateFmt('cannot write %s (error %d)', [FPath, fpGetErrno]);
  // the rename itself on the card too (the folder's entry)
  if Dir = '' then
    Dir := '.';
  DirFd := FpOpen(Dir, O_RDONLY);
  if DirFd >= 0 then
  begin
    FpFsync(DirFd);
    FpClose(DirFd);
  end;
end;

{ ------------------------------------------------------------ TPanelClient }

constructor TPanelClient.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TPanelClient.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

{ ------------------------------------------------------------- TLocalClient }

const
  { Waiting for /info while looking for the server on this computer (ms). }
  LOOK_TIMEOUT = 1500;

{ One call to 127.0.0.1:APort: the text answered and its status. Raises
  when nothing answered. }
function Fetch(APort: Integer; const AMethod, APath, AName, AToken, ABody: string; ATimeout: Integer;
  out AStatus: Integer): string;
var
  Http: TFPHTTPClient;
  Answer: TCappedStream;
begin
  AStatus := 0;
  Http := TFPHTTPClient.Create(nil);
  // (what listens on a port of this computer need not be the server: no
  // answer is read without end)
  Answer := TCappedStream.Create(ANSWER_MOST);
  try
    Http.ConnectTimeout := Min(ATimeout, ADMIN_TIMEOUT);
    Http.IOTimeout := ATimeout;
    Http.AddHeader('X-Link-Client', UrlEncode(AName));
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

constructor TLocalClient.Create(const ASettings, AName: string);
begin
  inherited Create;
  FSettings := ASettings;
  FName := AName;
end;

function TLocalClient.Where: string;
begin
  FLock.Enter;
  try
    if FPort > 0 then
      Result := Format('127.0.0.1:%d', [FPort])
    else
      Result := 'this computer';
  finally
    FLock.Leave;
  end;
end;

procedure TLocalClient.ReadSettings;
var
  Text: string;
  Root: TJSONObject;
  First, Listening, P: Integer;
begin
  try
    Text := ReadTextFile(FSettings);
  except
    on E: Exception do
      raise EAdmin.Create(0, Format('the server''s settings cannot be read (%s) - run the panel as the ' +
        'server''s user', [E.Message]));
  end;
  Root := ParseJsonObject(Text);
  if Root = nil then
    raise EAdmin.Create(0, 'the server''s settings file is not JSON');
  try
    FId := CleanId(JStr(Root, 'id'));
    FToken := Trim(JStr(Root, 'localToken'));
    First := JInt(Root, 'port', LINK_HTTP_PORT);
    if First <= 0 then
      First := LINK_HTTP_PORT;
    Listening := JInt(Root, 'listening', 0);
  finally
    Root.Free;
  end;
  FPorts := nil;
  if Listening > 0 then
  begin
    SetLength(FPorts, 1);
    FPorts[0] := Listening;
  end;
  for P := First to First + LINK_HTTP_PORTS - 1 do
    if (P <= 65535) and (P <> Listening) then
    begin
      SetLength(FPorts, Length(FPorts) + 1);
      FPorts[High(FPorts)] := P;
    end;
  if (FId = '') or (FToken = '') then
    raise EAdmin.Create(0, 'the server has not run yet with these settings (no id or token in them)');
end;

procedure TLocalClient.Connect;
var
  Nonce, Text: string;
  K, P, Status: Integer;
  Info: TJSONObject;
begin
  FLock.Enter;
  FPort := 0;
  FLock.Leave;
  ReadSettings;
  Nonce := NewToken;
  for K := 0 to High(FPorts) do
  begin
    P := FPorts[K];
    try
      Text := Fetch(P, 'GET', '/info?control=' + Nonce, FName, '', '', LOOK_TIMEOUT, Status);
    except
      Continue;
    end;
    if Status <> 200 then
      Continue;
    Info := ParseJsonObject(Text);
    if Info = nil then
      Continue;
    try
      if (JStr(Info, 'app') <> APP_SERVER) or (CleanId(JStr(Info, 'id')) <> FId) then
        Continue;
      if not JBool(Info, 'headless', False) then
        raise EAdmin.Create(0, 'this is a BookManager with a window of its own');
      // (ADMIN_SERVER_BUILD, 28 - not the 65 a panel on another computer
      // needs: here nothing crosses the network)
      if (JInt(Info, 'link', 1) < 2) or (StrToIntDef(Copy(JStr(Info, 'version'),
        LastDelimiter('.', JStr(Info, 'version')) + 1, MaxInt), -1) < ADMIN_SERVER_BUILD) then
        raise EAdmin.Create(0, Format('bookmanagerd %s is too old: build %d or later proves itself first',
          [JStr(Info, 'version', '?'), ADMIN_SERVER_BUILD]));
      // the answer only this server can make, before its token goes there
      if not SameSecret(LowerCase(JStr(Info, 'control')), LinkControlProof(FToken, FId, Nonce,
        Format('127.0.0.1:%d', [P]))) then
        raise EAdmin.Create(0, Format('something on 127.0.0.1:%d answers with the server''s id but does not ' +
          'prove it is the server - nothing was sent to it', [P]));
      FLock.Enter;
      FPort := P;
      FLock.Leave;
      Exit;
    finally
      Info.Free;
    end;
  end;
  raise EAdmin.Create(0, 'the server is not running on this computer');
end;

function TLocalClient.Call(const AMethod, APath: string; const ABody: string; ATimeout: Integer): TJSONObject;
var
  Attempt, Status, Port: Integer;
  Text, Reason: string;
begin
  Result := nil;
  for Attempt := 1 to 2 do
  begin
    if FPort = 0 then
      Connect;
    Port := FPort;
    try
      Text := Fetch(Port, AMethod, APath, FName, FToken, ABody, ATimeout, Status);
    except
      on E: Exception do
      begin
        FLock.Enter;
        FPort := 0;
        FLock.Leave;
        // found and proved again, and sent again - only when nothing went
        // out (no connection), or it only asks (GET): a POST that may have
        // reached the server is not made twice (delivery 64: a site check
        // given up was sent again - twice the wait, and twice the site's
        // call; a reader's code or a site code would be too)
        if (Attempt = 2) or not ((AMethod = 'GET') or ((E is ESocketError) and
          (ESocketError(E).Code in [seHostNotFound, seCreationFailed, seConnectFailed, seConnectTimeOut]))) then
          raise EAdmin.Create(0, Format('127.0.0.1:%d was not reached: %s', [Port, E.Message]));
        Continue;
      end;
    end;
    if (Status = 401) and (Attempt = 1) then
    begin
      // the server started again: a new token, maybe a new port
      FLock.Enter;
      FPort := 0;
      FLock.Leave;
      Continue;
    end;
    Result := ParseJsonObject(Text);
    if Result = nil then
      raise EAdmin.Create(Status, Format('127.0.0.1:%d answered %d', [Port, Status]));
    if (Status <> 200) or not JBool(Result, 'ok', True) then
    begin
      Reason := JStr(Result, 'error');
      if Reason = '' then
        Reason := Format('127.0.0.1:%d answered %d', [Port, Status]);
      FreeAndNil(Result);
      raise EAdmin.Create(Status, Reason);
    end;
    Exit;
  end;
end;

function TLocalClient.CallSealed(const AMethod, APath, AName, AValue: string; ATimeout: Integer): TJSONObject;
begin
  // (127.0.0.1 only, with the command line's token: nothing is sealed)
  if Pos('?', APath) > 0 then
    Result := Call(AMethod, APath + '&' + AName + '=' + UrlEncode(AValue), '', ATimeout)
  else
    Result := Call(AMethod, APath + '?' + AName + '=' + UrlEncode(AValue), '', ATimeout);
end;

{ ------------------------------------------------------------ TRemoteClient }

constructor TRemoteClient.Create(AState: TPanelState; const AName: string);
begin
  inherited Create;
  FStatePath := AState.Path;
  FServer := AState.Text('server');
  FServerId := CleanId(AState.Text('serverId'));
  FToken := AState.Text('token');
  FClientId := AState.ClientId;
  FName := AName;
end;

destructor TRemoteClient.Destroy;
begin
  FClient.Free;
  inherited Destroy;
end;

function TRemoteClient.Where: string;
begin
  FLock.Enter;
  try
    if FHost <> '' then
      Result := Format('%s:%d', [FHost, FPort])
    else if FServer <> '' then
      Result := FServer
    else
      Result := 'the network';
  finally
    FLock.Leave;
  end;
end;

procedure TRemoteClient.Forget;
begin
  FreeAndNil(FClient);
  FLock.Enter;
  FHost := '';
  FPort := 0;
  FLock.Leave;
end;

procedure TRemoteClient.Locate(out AInfo: TJSONObject);
var
  Host, Ip, Text, From, Names: string;
  Port: Integer;
  Listener: TUdpListener;
  Peer: TLinkPeer;
  Bye: Boolean;
  Ends: QWord;
  Heard: array of TLinkPeer;
  Fit: array of TLinkPeer;
  FitInfo: array of TJSONObject;
  I, K: Integer;
  Known: Boolean;
  Info: TJSONObject;
begin
  AInfo := nil;
  if (FServer <> '') and (FServer <> 'auto') then
  begin
    SplitAddress(FServer, Host, Port);
    Ip := ResolveIPv4(Host);
    if Ip = '' then
      raise EAdmin.Create(0, Host + ' is not found on the network');
    Port := FindServerPort(Ip, Port, FName, AInfo);
    if Port = 0 then
      raise EAdmin.Create(0, 'no BookManager answers at ' + FServer);
    FLock.Enter;
    FHost := Ip;
    FPort := Port;
    FLock.Leave;
    Exit;
  end;
  // heard: the server of our pairing by its id, or (not paired yet) every
  // BookManager heard
  Heard := nil;
  Listener := TUdpListener.Create(LINK_DISCOVERY_PORT);
  try
    if FServerId <> '' then
      Ends := GetTickCount64 + 3000
    else
      Ends := GetTickCount64 + 4000;
    while Listener.Listening and (GetTickCount64 < Ends) do
    begin
      if not Listener.Receive(Text, From) then
        Continue;
      if not ParseAnnouncement(Text, From, Peer, Bye) or Bye or (Peer.App <> APP_SERVER) or (Peer.Port = 0) then
        Continue;
      if (FServerId <> '') and (Peer.Id = FServerId) then
      begin
        FLock.Enter;
        FHost := Peer.Host;
        FPort := Peer.Port;
        FLock.Leave;
        Exit;
      end;
      Known := False;
      for I := 0 to High(Heard) do
        if Heard[I].Id = Peer.Id then
          Known := True;
      if not Known then
      begin
        SetLength(Heard, Length(Heard) + 1);
        Heard[High(Heard)] := Peer;
      end;
    end;
  finally
    Listener.Free;
  end;
  if FServerId <> '' then
    raise EAdmin.Create(0, 'the server is not heard on the network');
  // not paired yet: the one bookmanagerd heard (a BookManager with a window
  // announces itself too)
  Fit := nil;
  FitInfo := nil;
  for I := 0 to High(Heard) do
  begin
    if FindServerPort(Heard[I].Host, Heard[I].Port, FName, Info) = 0 then
      Continue;
    if JBool(Info, 'headless', False) then
    begin
      SetLength(Fit, Length(Fit) + 1);
      Fit[High(Fit)] := Heard[I];
      SetLength(FitInfo, Length(FitInfo) + 1);
      FitInfo[High(FitInfo)] := Info;
    end
    else
      Info.Free;
  end;
  if Length(Fit) = 1 then
  begin
    FLock.Enter;
    FHost := Fit[0].Host;
    FPort := Fit[0].Port;
    FLock.Leave;
    AInfo := FitInfo[0];
    Exit;
  end;
  for K := 0 to High(FitInfo) do
    FitInfo[K].Free;
  if Length(Fit) = 0 then
    raise EAdmin.Create(0, 'no bookmanagerd is heard on the network - name its address');
  Names := '';
  for K := 0 to High(Fit) do
  begin
    if Names <> '' then
      Names := Names + ', ';
    Names := Names + Fit[K].Name + ' at ' + Fit[K].Host;
  end;
  raise EAdmin.Create(0, 'more than one bookmanagerd is heard (' + Names + ') - name its address');
end;

procedure TRemoteClient.Prove;
var
  Info: TJSONObject;
  Result_: TProveResult;
  Why: string;
begin
  if (FToken = '') or (FServerId = '') then
    raise EPanelNotPaired.Create(401, 'the panel is not paired with a server');
  if FClient = nil then
  begin
    if FHost = '' then
    begin
      Locate(Info);
      Info.Free;
    end;
    FClient := TAdminClient.Create(FHost, FPort, FName, FClientId, FServerId);
    FClient.Token := FToken;
  end;
  try
    Result_ := FClient.Prove;
  except
    Forget;
    raise;
  end;
  if Result_ = prProved then
    Exit;
  Why := FClient.Why;
  if Result_ = prNotPaired then
    raise EPanelNotPaired.Create(401, Why);
  Forget;
  raise EAdmin.Create(0, Why);
end;

function TRemoteClient.Call(const AMethod, APath: string; const ABody: string; ATimeout: Integer): TJSONObject;
begin
  Result := Ask(AMethod, APath, ABody, '', '', ATimeout);
end;

function TRemoteClient.CallSealed(const AMethod, APath, AName, AValue: string; ATimeout: Integer): TJSONObject;
begin
  Result := Ask(AMethod, APath, '', AName, AValue, ATimeout);
end;

function TRemoteClient.Ask(const AMethod, APath, ABody, ASealName, ASealValue: string;
  ATimeout: Integer): TJSONObject;
begin
  if FClient = nil then
    Prove;
  try
    if ASealName <> '' then
      Result := FClient.CallSealed(AMethod, APath, ASealName, ASealValue, ATimeout)
    else
      Result := FClient.Call(AMethod, APath, ABody, ATimeout);
  except
    on E: EAdmin do
    begin
      if E.Status = 0 then
        // the address may have changed (DHCP): found again next time
        Forget
      else if E.Status = 401 then
      begin
        FreeAndNil(FClient);
        raise EPanelNotPaired.Create(401, E.Message);
      end;
      raise;
    end;
  end;
end;

function TRemoteClient.Adopt(AState: TPanelState; const AAdminToken, AAddress: string): string;
var
  Info: TJSONObject;
  Client: TAdminClient;
begin
  if AAddress <> '' then
  begin
    FServer := AAddress;
    AState.SetText('server', AAddress);
  end;
  FServerId := '';
  Forget;
  Locate(Info);
  try
    if Info = nil then
      FindServerPort(FHost, FPort, FName, Info);
    Result := JStr(Info, 'nick');
    if Result = '' then
      Result := JStr(Info, 'name');
  finally
    Info.Free;
  end;
  Client := TAdminClient.Create(FHost, FPort, FName, FClientId, '');
  try
    Client.Adopt(AAdminToken);
    FServerId := Client.ServerId;
    FToken := Client.Token;
  finally
    Client.Free;
  end;
  AState.SetText('serverId', FServerId);
  AState.SetText('token', FToken);
  AState.Save;
end;

end.
