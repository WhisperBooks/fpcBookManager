(* The admin program's calls to a headless BookManager: the link's /info
  and /pair/ticket, and everything under /admin/ (notes/Admin-protocol.md).

  Plain HTTP on the home network, as the link is. Every call BLOCKS, for
  ADMIN_TIMEOUT at most: the admin program calls from its own window's
  thread (a server on the same network answers in milliseconds). *)
unit uAdminClient;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

const
  { How long the server may take to be reached, and to answer, ms. }
  ADMIN_TIMEOUT = 4000;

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
  public
    { A server at AHost:APort, called under the name AClientName. }
    constructor Create(const AHost: string; APort: Integer; const AClientName: string);
    { One call: the answer's JSON object (the caller frees it). Raises
      EAdmin when the server was not reached, did not answer JSON,
      answered another status than 200 or said ok false. APath begins
      with '/' and carries its query; ABody is a POST's JSON ('' = none). }
    function Call(const AMethod, APath: string; const ABody: string = ''): TJSONObject;
    { GET /info. }
    function Info: TJSONObject;
    { The server's address. }
    property Host: string read FHost;
    { Its HTTP port. }
    property Port: Integer read FPort;
    { The token sent with every call ('' = none). }
    property Token: string read FToken write FToken;
    { The name sent as X-Link-Client. }
    property ClientName: string read FClientName;
  end;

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
  fphttpclient, uLinkCommon;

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
    Client := TAdminClient.Create(AHost, P, AClientName);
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

constructor TAdminClient.Create(const AHost: string; APort: Integer; const AClientName: string);
begin
  inherited Create;
  FHost := AHost;
  FPort := APort;
  FClientName := AClientName;
end;

function TAdminClient.Call(const AMethod, APath: string; const ABody: string): TJSONObject;
var
  Http: TFPHTTPClient;
  Source, Answer: TStringStream;
  Text, Why: string;
  HttpStatus: Integer;
begin
  Result := nil;
  HttpStatus := 0;
  Text := '';
  Http := TFPHTTPClient.Create(nil);
  Source := TStringStream.Create(ABody);
  Answer := TStringStream.Create('');
  try
    try
      Http.ConnectTimeout := ADMIN_TIMEOUT;
      Http.IOTimeout := ADMIN_TIMEOUT;
      if FToken <> '' then
        Http.AddHeader('X-Link-Token', FToken);
      if FClientName <> '' then
        Http.AddHeader('X-Link-Client', UrlEncode(FClientName));
      if ABody <> '' then
      begin
        Http.AddHeader('Content-Type', 'application/json');
        Http.RequestBody := Source;
      end;
      // every status is an answer here: the server's reason is in its JSON
      Http.HTTPMethod(AMethod, Format('http://%s:%d%s', [FHost, FPort, APath]), Answer, []);
      HttpStatus := Http.ResponseStatusCode;
      Text := Answer.DataString;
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
    Why := JStr(Result, 'error');
    if Why = '' then
      Why := Format('%s:%d answered %d', [FHost, FPort, HttpStatus]);
    FreeAndNil(Result);
    raise EAdmin.Create(HttpStatus, Why);
  end;
end;

function TAdminClient.Info: TJSONObject;
begin
  Result := Call('GET', '/info');
end;

end.
