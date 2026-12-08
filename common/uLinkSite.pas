(* The link site (https://link.epubunum.com) from a Free Pascal program:
  this installation made known, joined to its owner's account, and paired
  with the account's other installations without the 6-digit code.

  A port of epubunum's demos/common/uLinkSite.pas (Delphi) - the same
  calls with the same names; the site's side is epubunum's web/link (its
  README has the endpoints and the limits).

  How it goes:
  1. Made known, once: Register sends the install id - the id the link
     announces - and gets a key. The caller keeps both.
  2. Joined to an account, one of two ways. Without a screen (the
     server): the owner makes a one-time key on the site and starts the
     program with it; Claim sends it. With a screen (the admin program):
     AskCode gives a code to show; the owner types it on the site; Status
     is asked every Interval seconds until it says True.
  3. Paired without the code: the client asks Ticket with the server's
     id (its /info) and hands the ticket to the server's /pair/ticket;
     the server asks Check and gives its own token. The site is not
     needed again.

  Every call BLOCKS (up to LINK_SITE_TIMEOUT twice). A call that does not
  work raises ELinkSite with the site's own words. An object is used by
  one thread at a time.

  HTTPS, AND WHO ANSWERS IS CHECKED (delivery 24): what the site says
  makes a pairing that manages the server, so an answer is taken only
  from a site whose certificate is good and is the site's own.
  - Windows: WinHTTP, the system's own HTTPS, which checks by itself. No
    OpenSSL DLLs any more.
  - Unix: fphttpclient with opensslsockets (the system's OpenSSL). Free
    Pascal 3.2.2 does not check a certificate, so SitePost does, right
    after the handshake and before a byte of the request goes: the chain
    against the system's certificate authorities (X509_verify_cert, the
    default paths - the package ca-certificates), the name against the
    site's host (X509_check_host, OpenSSL 1.0.2 and later). The calls are
    looked up in the libraries the openssl unit loaded.
  - macOS (delivery 37): the system's own HTTPS, NSURLSession (uMacHttps),
    which checks the certificate by itself against macOS's trust store.
    Never OpenSSL there: Free Pascal's openssl unit loads plain
    libcrypto.dylib first, which on macOS is the system's stub that ABORTS
    the program loading it - the openssl units are not even used. *)
unit uLinkSite;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

const
  { The site. }
  LINK_SITE_URL = 'https://link.epubunum.com';
  { How long the site may take to be reached, and to answer, ms. }
  LINK_SITE_TIMEOUT = 15000;

type
  { A call to the link site that did not work: the site's reason, or
    what went wrong on the way. }
  ELinkSite = class(Exception)
  private
    { Backing field of Status. }
    FStatus: Integer;
  public
    { An error with the HTTP status it came with (0 = not reached). }
    constructor Create(AStatus: Integer; const AText: string);
    { The HTTP status: 0 the site was not reached, 401 it does not know
      this installation (register again, as a new one), 403 not allowed,
      409 already so, 429 too many. }
    property Status: Integer read FStatus;
  end;

  { An installation, as the site tells of it. }
  TLinkSiteInstall = record
    { Its id as the site writes it (lower case, with hyphens). }
    InstallId: string;
    { 'BookManager', 'BookManagerAdmin', 'EpubBuilder' ... }
    App: string;
    { What its owner calls it ('' = nothing). }
    Title: string;
    { Its system ('' = not said). }
    Os: string;
    { Check's answer only (link 2, delivery 26 - epubunum's
      Link-protocol 12c): the ticket's secret, the pairing's token is made
      from ('' = a site of before). }
    Secret: string;
  end;

  { Installations. }
  TLinkSiteInstalls = array of TLinkSiteInstall;

  { A code to show (TLinkSite.AskCode). }
  TLinkSiteCode = record
    { The code, as it is shown: 'ABCD-EFGH'. }
    Code: string;
    { The site's address with the code in it. }
    Url: string;
    { The site's address to show beside the code. }
    Site: string;
    { The code works this long, s. }
    ExpiresIn: Integer;
    { Ask Status this often, s. }
    Interval: Integer;
  end;

  { This installation at the link site. }
  TLinkSite = class
  private
    { 'BookManager', 'BookManagerAdmin'. }
    FApp: string;
    { Backing field of InstallId. }
    FInstallId: string;
    { Backing field of Key. }
    FKey: string;
    { The site's address, without a slash at its end. }
    FSite: string;
    { POSTs ABody (freed here) to APath of the site: the answer's JSON,
      to be freed. Raises ELinkSite when the site was not reached, did
      not answer JSON, or refused. }
    function Post(const APath: string; ABody: TJSONObject): TJSONObject;
    { A request's body with this installation's id and key. Raises
      ELinkSite when it has no key yet (Register first). }
    function Signed: TJSONObject;
  public
    { This installation.
      AApp: the program. AInstallId: its id - the id the link announces
      (a UUID in any writing). AKey: the key
      Register once gave ('' = not made known yet). ASite: the site ('' =
      LINK_SITE_URL; another only for testing). }
    constructor Create(const AApp, AInstallId, AKey: string; const ASite: string = '');
    { Makes the installation known to the site, once: the key to keep
      (also in Key). Status 409: the site knows the id already and the
      key was lost - only a new id helps. ATitle: what the owner calls it
      ('' = nothing; never the computer's own name unless the owner
      chose it). }
    function Register(const ATitle: string): string;
    { Joins the owner's account with the one-time key made on the site
      (as typed: capitals and dashes do not matter). Status 403: the key
      is wrong, used or too old. }
    procedure Claim(const AActivationKey: string);
    { A code to show, for the owner to type on the site. A new one ends
      the one before. Status 409: it has an account already. }
    function AskCode: TLinkSiteCode;
    { Whether an account has this installation. AOthers: the account's
      other installations. }
    function Status(out AOthers: TLinkSiteInstalls): Boolean;
    { A ticket to pair with the installation AServerId of the same
      account, good for two minutes, once. Status 403: it is not one of
      the account's, or this one has no account. }
    function Ticket(const AServerId: string): string; overload;
    { The same, with the ticket's secret ticket.php gives beside it (link
      2, epubunum's Link-protocol 12c; '' = a site of before): the
      pairing's token is made from it at both ends (delivery 28 - the admin
      program). }
    function Ticket(const AServerId: string; out ASecret: string): string; overload;
    { Whether a ticket a client handed over is good: the client it was
      given to. Status 403: it is not. }
    function Check(const ATicket: string): TLinkSiteInstall;
    { Leaves the account (it stays known to the site). }
    procedure Release;
    { The id as the site wants it: a UUID, lower case, with hyphens. }
    property InstallId: string read FInstallId;
    { The key ('' = not made known yet). }
    property Key: string read FKey;
    { The site's address. }
    property Site: string read FSite;
  end;

{ An install id as the site writes it: a UUID, lower case, with its four
  hyphens, without braces. 32 hex digits get their hyphens; anything else
  comes back trimmed and lower case. }
function LinkSiteId(const AId: string): string;

implementation

uses
  {$if defined(unix) and not defined(darwin)} fphttpclient, ssockets, opensslsockets, openssl, dynlibs, {$endif}
  {$ifdef darwin} uMacHttps, {$endif}
  uLinkCommon;

{$if defined(unix) and not defined(darwin)}
// "Parameter not used" (5024) off: fphttpclient's event has its Sender
// whether it is read or not. BELOW the last uses clause (zip 06).
{$warn 5024 off}
{$endif}

const
  { Most bytes of an answer of the site that are read. }
  SITE_ANSWER_MOST = 1024 * 1024;

{ A site's address taken apart: https or http, the host (lower case),
  the port (443 or 80 when none is written) and what follows it ('' or
  '/...'). False when it is not such an address. }
function SplitSite(const ASite: string; out ASecure: Boolean; out AHost: string; out APort: Integer;
  out ABase: string): Boolean;
var
  S: string;
  P: Integer;
begin
  Result := False;
  ASecure := False;
  AHost := '';
  APort := 0;
  ABase := '';
  S := Trim(ASite);
  if LowerCase(Copy(S, 1, 8)) = 'https://' then
  begin
    ASecure := True;
    Delete(S, 1, 8);
  end
  else if LowerCase(Copy(S, 1, 7)) = 'http://' then
    Delete(S, 1, 7)
  else
    Exit;
  P := Pos('/', S);
  if P > 0 then
  begin
    ABase := Copy(S, P, MaxInt);
    S := Copy(S, 1, P - 1);
  end;
  P := Pos(':', S);
  if P > 0 then
  begin
    APort := StrToIntDef(Copy(S, P + 1, MaxInt), 0);
    S := Copy(S, 1, P - 1);
    if (APort < 1) or (APort > 65535) then
      Exit;
  end
  else if ASecure then
    APort := 443
  else
    APort := 80;
  AHost := LowerCase(S);
  Result := AHost <> '';
end;

{$ifdef windows}
{ winhttp.dll's WinHttpOpen: a session. }
function SiteHttpOpen(AAgent: PWideChar; AAccess: LongWord; AProxy, ABypass: PWideChar;
  AFlags: LongWord): Pointer; stdcall; external 'winhttp' name 'WinHttpOpen';
{ WinHttpSetTimeouts: to resolve, connect, send and receive, ms. }
function SiteHttpSetTimeouts(AHandle: Pointer; AResolve, AConnect, ASend, AReceive: Longint): LongBool; stdcall;
  external 'winhttp' name 'WinHttpSetTimeouts';
{ WinHttpConnect: a host and port of a session. }
function SiteHttpConnect(ASession: Pointer; AServer: PWideChar; APort: Word; AReserved: LongWord): Pointer;
  stdcall; external 'winhttp' name 'WinHttpConnect';
{ WinHttpOpenRequest: a request to a host. }
function SiteHttpOpenRequest(AConnect: Pointer; AVerb, AObject, AVersion, AReferrer: PWideChar;
  AAccept: Pointer; AFlags: LongWord): Pointer; stdcall; external 'winhttp' name 'WinHttpOpenRequest';
{ WinHttpSendRequest: the request and its body go. }
function SiteHttpSendRequest(ARequest: Pointer; AHeaders: PWideChar; AHeadersLength: LongWord;
  AOptional: Pointer; AOptionalLength, ATotalLength: LongWord; AContext: PtrUInt): LongBool; stdcall;
  external 'winhttp' name 'WinHttpSendRequest';
{ WinHttpReceiveResponse: waits for the answer's headers. }
function SiteHttpReceiveResponse(ARequest: Pointer; AReserved: Pointer): LongBool; stdcall;
  external 'winhttp' name 'WinHttpReceiveResponse';
{ WinHttpQueryHeaders: a header of the answer. }
function SiteHttpQueryHeaders(ARequest: Pointer; AInfoLevel: LongWord; AName: PWideChar; ABuffer: Pointer;
  ALength, AIndex: PLongWord): LongBool; stdcall; external 'winhttp' name 'WinHttpQueryHeaders';
{ WinHttpReadData: the next bytes of the answer (none = its end). }
function SiteHttpReadData(ARequest: Pointer; ABuffer: Pointer; AToRead: LongWord; ARead: PLongWord): LongBool;
  stdcall; external 'winhttp' name 'WinHttpReadData';
{ WinHttpCloseHandle. }
function SiteHttpCloseHandle(AHandle: Pointer): LongBool; stdcall; external 'winhttp' name 'WinHttpCloseHandle';

const
  { WINHTTP_FLAG_SECURE: HTTPS - and with it Windows checks the
    certificate (its chain, its dates, its name). }
  SITE_HTTP_SECURE = $00800000;
  { WINHTTP_QUERY_STATUS_CODE or WINHTTP_QUERY_FLAG_NUMBER. }
  SITE_HTTP_STATUS = 19 or $20000000;
  { ERROR_WINHTTP_SECURE_FAILURE: the certificate was not accepted. }
  SITE_HTTP_NOT_TRUSTED = 12175;

{ POSTs AText (JSON) to APath of the site ASite as the program AApp: the
  answer's text, its HTTP status in AStatus. Raises ELinkSite with status
  0 when the site was not reached or its certificate was not accepted. }
function SitePost(const ASite, APath, AApp, AText: string; out AStatus: Integer): string;
var
  Session, Connection, Request: Pointer;
  Secure: Boolean;
  Host, Base, Part: string;
  Port: Integer;
  WideAgent, WideHost, WidePath, WideVerb, WideHeaders: UnicodeString;
  Flags, Number, Size, Got: LongWord;
  Body: Pointer;
  Buffer: array[0..8191] of Byte;

  { Ends the call: what Windows said of its step AStep. }
  procedure Failed(const AStep: string);
  var
    Code: Integer;
  begin
    Code := GetLastOSError;
    if Code = SITE_HTTP_NOT_TRUSTED then
      raise ELinkSite.Create(0, 'the link site was not trusted: Windows did not accept its certificate');
    raise ELinkSite.Create(0, Format('the link site was not reached: %s, error %d', [AStep, Code]));
  end;

begin
  Result := '';
  AStatus := 0;
  if not SplitSite(ASite, Secure, Host, Port, Base) then
    raise ELinkSite.Create(0, 'the link site''s address is not one: ' + ASite);
  Session := nil;
  Connection := nil;
  Request := nil;
  try
    WideAgent := UTF8Decode(AApp);
    Session := SiteHttpOpen(PWideChar(WideAgent), 0, nil, nil, 0);
    if Session = nil then
      Failed('WinHttpOpen');
    SiteHttpSetTimeouts(Session, LINK_SITE_TIMEOUT, LINK_SITE_TIMEOUT, LINK_SITE_TIMEOUT, LINK_SITE_TIMEOUT);
    WideHost := UTF8Decode(Host);
    Connection := SiteHttpConnect(Session, PWideChar(WideHost), Word(Port), 0);
    if Connection = nil then
      Failed('WinHttpConnect');
    WideVerb := 'POST';
    WidePath := UTF8Decode(Base + APath);
    Flags := 0;
    if Secure then
      Flags := SITE_HTTP_SECURE;
    Request := SiteHttpOpenRequest(Connection, PWideChar(WideVerb), PWideChar(WidePath), nil, nil, nil, Flags);
    if Request = nil then
      Failed('WinHttpOpenRequest');
    WideHeaders := 'Content-Type: application/json'#13#10;
    Body := nil;
    if AText <> '' then
      Body := @AText[1];
    // (the headers' length -1: as long as their text)
    if not SiteHttpSendRequest(Request, PWideChar(WideHeaders), $FFFFFFFF, Body, Length(AText),
      Length(AText), 0) then
      Failed('WinHttpSendRequest');
    if not SiteHttpReceiveResponse(Request, nil) then
      Failed('WinHttpReceiveResponse');
    Number := 0;
    Size := SizeOf(Number);
    if not SiteHttpQueryHeaders(Request, SITE_HTTP_STATUS, nil, @Number, @Size, nil) then
      Failed('WinHttpQueryHeaders');
    repeat
      Got := 0;
      if not SiteHttpReadData(Request, @Buffer[0], SizeOf(Buffer), @Got) then
        Failed('WinHttpReadData');
      if Got > 0 then
      begin
        SetString(Part, PAnsiChar(@Buffer[0]), Got);
        Result := Result + Part;
      end;
    until (Got = 0) or (Length(Result) > SITE_ANSWER_MOST);
    AStatus := Integer(Number);
  finally
    if Request <> nil then
      SiteHttpCloseHandle(Request);
    if Connection <> nil then
      SiteHttpCloseHandle(Connection);
    if Session <> nil then
      SiteHttpCloseHandle(Session);
  end;
end;
{$endif}

{$if defined(unix) and not defined(darwin)}
type
  { An OpenSSL call that takes a pointer and gives one. }
  TSitePointerOf = function(AValue: Pointer): Pointer; cdecl;
  { ... that makes something. }
  TSiteNew = function: Pointer; cdecl;
  { ... that frees something. }
  TSiteFree = procedure(AValue: Pointer); cdecl;
  { ... that takes a pointer and gives a number. }
  TSiteNumberOf = function(AValue: Pointer): Longint; cdecl;
  { X509_STORE_CTX_init. }
  TSiteCtxInit = function(ACtx, AStore, ACert, AChain: Pointer): Longint; cdecl;
  { X509_STORE_CTX_set_default. }
  TSiteCtxDefault = function(ACtx: Pointer; AName: PChar): Longint; cdecl;
  { X509_verify_cert_error_string (its number is a C long). }
  TSiteErrorText = function(ACode: PtrInt): PChar; cdecl;
  { X509_check_host. }
  TSiteCheckHost = function(ACert: Pointer; AName: PChar; ALength: PtrUInt; AFlags: LongWord;
    APeerName: Pointer): Longint; cdecl;

var
  { SSL_get1_peer_certificate (OpenSSL 3) or SSL_get_peer_certificate:
    the certificate shown, to be freed. }
  GSitePeer: TSitePointerOf = nil;
  { SSL_get_peer_cert_chain: the certificates sent with it (not freed). }
  GSiteChain: TSitePointerOf = nil;
  { X509_STORE_new. }
  GSiteStoreNew: TSiteNew = nil;
  { X509_STORE_free. }
  GSiteStoreFree: TSiteFree = nil;
  { X509_STORE_set_default_paths: the system's certificate authorities. }
  GSiteStorePaths: TSiteNumberOf = nil;
  { X509_STORE_CTX_new. }
  GSiteCtxNew: TSiteNew = nil;
  { X509_STORE_CTX_free. }
  GSiteCtxFree: TSiteFree = nil;
  { X509_STORE_CTX_init. }
  GSiteCtxInit: TSiteCtxInit = nil;
  { X509_STORE_CTX_set_default. }
  GSiteCtxDefault: TSiteCtxDefault = nil;
  { X509_verify_cert: 1 = the chain is good. }
  GSiteVerify: TSiteNumberOf = nil;
  { X509_STORE_CTX_get_error. }
  GSiteCtxError: TSiteNumberOf = nil;
  { X509_verify_cert_error_string. }
  GSiteErrorText: TSiteErrorText = nil;
  { X509_free. }
  GSiteCertFree: TSiteFree = nil;
  { X509_check_host: 1 = the certificate is that host's. Looked up last:
    assigned, the others were looked up too. }
  GSiteCheckHost: TSiteCheckHost = nil;

{ The OpenSSL calls above, out of the libraries the openssl unit loaded
  (they are loaded by the handshake): True when all are there. }
function LoadSiteCalls: Boolean;
begin
  if not Assigned(GSiteCheckHost) then
  begin
    if (SSLLibHandle = 0) or (SSLUtilHandle = 0) then
      Exit(False);
    Pointer(GSitePeer) := GetProcedureAddress(SSLLibHandle, 'SSL_get1_peer_certificate');
    if not Assigned(GSitePeer) then
      Pointer(GSitePeer) := GetProcedureAddress(SSLLibHandle, 'SSL_get_peer_certificate');
    Pointer(GSiteChain) := GetProcedureAddress(SSLLibHandle, 'SSL_get_peer_cert_chain');
    Pointer(GSiteStoreNew) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_new');
    Pointer(GSiteStoreFree) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_free');
    Pointer(GSiteStorePaths) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_set_default_paths');
    Pointer(GSiteCtxNew) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_CTX_new');
    Pointer(GSiteCtxFree) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_CTX_free');
    Pointer(GSiteCtxInit) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_CTX_init');
    Pointer(GSiteCtxDefault) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_CTX_set_default');
    Pointer(GSiteVerify) := GetProcedureAddress(SSLUtilHandle, 'X509_verify_cert');
    Pointer(GSiteCtxError) := GetProcedureAddress(SSLUtilHandle, 'X509_STORE_CTX_get_error');
    Pointer(GSiteErrorText) := GetProcedureAddress(SSLUtilHandle, 'X509_verify_cert_error_string');
    Pointer(GSiteCertFree) := GetProcedureAddress(SSLUtilHandle, 'X509_free');
    Pointer(GSiteCheckHost) := GetProcedureAddress(SSLUtilHandle, 'X509_check_host');
  end;
  Result := Assigned(GSitePeer) and Assigned(GSiteChain) and Assigned(GSiteStoreNew) and
    Assigned(GSiteStoreFree) and Assigned(GSiteStorePaths) and Assigned(GSiteCtxNew) and Assigned(GSiteCtxFree) and
    Assigned(GSiteCtxInit) and Assigned(GSiteCtxDefault) and Assigned(GSiteVerify) and Assigned(GSiteCtxError) and
    Assigned(GSiteErrorText) and Assigned(GSiteCertFree) and Assigned(GSiteCheckHost);
end;

{ Whether the certificate the other end of the connection ASsl (OpenSSL's
  SSL) showed is good - its chain ends at one of the system's certificate
  authorities, its dates hold - and is AHost's. AWhy: why not. }
function CertificateFits(ASsl: Pointer; const AHost: string; out AWhy: string): Boolean;
var
  Cert, Store, Ctx: Pointer;
  Code: Longint;
begin
  Result := False;
  AWhy := '';
  if (ASsl = nil) or not LoadSiteCalls then
  begin
    AWhy := 'this OpenSSL has not what checks a certificate (1.0.2 or later is needed)';
    Exit;
  end;
  Cert := GSitePeer(ASsl);
  if Cert = nil then
  begin
    AWhy := 'it showed no certificate';
    Exit;
  end;
  try
    Store := GSiteStoreNew();
    if Store = nil then
    begin
      AWhy := 'no memory to check its certificate';
      Exit;
    end;
    try
      GSiteStorePaths(Store);
      Ctx := GSiteCtxNew();
      if Ctx = nil then
      begin
        AWhy := 'no memory to check its certificate';
        Exit;
      end;
      try
        if GSiteCtxInit(Ctx, Store, Cert, GSiteChain(ASsl)) <> 1 then
        begin
          AWhy := 'its certificate could not be checked';
          Exit;
        end;
        // as OpenSSL itself checks a server's
        GSiteCtxDefault(Ctx, 'ssl_server');
        if GSiteVerify(Ctx) <> 1 then
        begin
          Code := GSiteCtxError(Ctx);
          AWhy := Format('its certificate is not good: %s (%d)', [StrPas(GSiteErrorText(Code)), Code]);
          // 20: no authority of the system's signed it - or the system has
          // none
          if Code = 20 then
            AWhy := AWhy + ' - are the system''s certificate authorities there (the package ca-certificates)?';
          Exit;
        end;
      finally
        GSiteCtxFree(Ctx);
      end;
    finally
      GSiteStoreFree(Store);
    end;
    if GSiteCheckHost(Cert, PChar(AHost), Length(AHost), 0, nil) <> 1 then
    begin
      AWhy := 'its certificate is another host''s, not ' + AHost + '''s';
      Exit;
    end;
    Result := True;
  finally
    GSiteCertFree(Cert);
  end;
end;

type
  { What one call's connection is checked against, and what came of it. }
  TSiteGate = class
  public
    { The site's host: whose the certificate must be. }
    Host: string;
    { Why the certificate was refused ('' = it was not). }
    Why: string;
    { The certificate was looked at and is good. }
    Checked: Boolean;
    { fphttpclient's event: the connection's handler - one that checks
      the certificate, for HTTPS. }
    procedure GetHandler(Sender: TObject; const UseSSL: Boolean; out AHandler: TSocketHandler);
  end;

  { OpenSSL's connection, taken only when the certificate fits. }
  TSiteSocket = class(TOpenSSLSocketHandler)
  public
    { Whose connection it is. }
    Gate: TSiteGate;
    { The handshake, then the certificate: False when either fails -
      nothing of the request has gone yet. }
    function Connect: Boolean; override;
  end;

procedure TSiteGate.GetHandler(Sender: TObject; const UseSSL: Boolean; out AHandler: TSocketHandler);
var
  Made: TSiteSocket;
begin
  // (plain HTTP - a site for testing: the client's own handler)
  AHandler := nil;
  if not UseSSL then
    Exit;
  Made := TSiteSocket.Create;
  Made.Gate := Self;
  AHandler := Made;
end;

function TSiteSocket.Connect: Boolean;
var
  Reason: string;
begin
  Result := inherited Connect;
  if not Result then
    Exit;
  Reason := '';
  if (SSL <> nil) and CertificateFits(Pointer(SSL.SSL), Gate.Host, Reason) then
    Gate.Checked := True
  else
  begin
    if Reason = '' then
      Reason := 'its certificate could not be looked at';
    Gate.Why := Reason;
    Result := False;
  end;
end;

{ POSTs AText (JSON) to APath of the site ASite as the program AApp: the
  answer's text, its HTTP status in AStatus. Raises ELinkSite with status
  0 when the site was not reached or its certificate does not fit. }
function SitePost(const ASite, APath, AApp, AText: string; out AStatus: Integer): string;
var
  Client: TFPHTTPClient;
  Source: TStringStream;
  Answer: TCappedStream;
  Gate: TSiteGate;
  Secure: Boolean;
  Host, Base: string;
  Port: Integer;
begin
  Result := '';
  AStatus := 0;
  if not SplitSite(ASite, Secure, Host, Port, Base) then
    raise ELinkSite.Create(0, 'the link site''s address is not one: ' + ASite);
  Gate := TSiteGate.Create;
  Gate.Host := Host;
  Client := TFPHTTPClient.Create(nil);
  Source := TStringStream.Create(AText);
  // (as on Windows: an answer of the site is a few lines - delivery 29)
  Answer := TCappedStream.Create(SITE_ANSWER_MOST);
  try
    try
      Client.OnGetSocketHandler := @Gate.GetHandler;
      Client.AddHeader('User-Agent', AApp);
      Client.AddHeader('Content-Type', 'application/json');
      Client.ConnectTimeout := LINK_SITE_TIMEOUT;
      Client.IOTimeout := LINK_SITE_TIMEOUT;
      Client.RequestBody := Source;
      // every status is an answer here: the site's reason is in its JSON
      Client.HTTPMethod('POST', ASite + APath, Answer, []);
      AStatus := Client.ResponseStatusCode;
      Result := Answer.AsText;
    except
      on E: Exception do
        if Gate.Why <> '' then
          raise ELinkSite.Create(0, 'the link site was not trusted: ' + Gate.Why)
        else
          raise ELinkSite.Create(0, 'the link site was not reached: ' + E.Message);
    end;
    // never an answer of a site whose certificate was not looked at,
    // however the client went on
    if Secure and ((Gate.Why <> '') or not Gate.Checked) then
    begin
      AStatus := 0;
      Result := '';
      if Gate.Why <> '' then
        raise ELinkSite.Create(0, 'the link site was not trusted: ' + Gate.Why);
      raise ELinkSite.Create(0, 'the link site was not trusted: its certificate was not looked at');
    end;
  finally
    Client.RequestBody := nil;
    Client.Free;
    Source.Free;
    Answer.Free;
    Gate.Free;
  end;
end;
{$endif}

{$ifdef darwin}
{ POSTs AText (JSON) to APath of the site ASite as the program AApp: the
  answer's text, its HTTP status in AStatus. Raises ELinkSite with status
  0 when the site was not reached or macOS did not trust it. }
function SitePost(const ASite, APath, AApp, AText: string; out AStatus: Integer): string;
var
  Secure, NotTrusted: Boolean;
  Host, Base, Why: string;
  Port: Integer;
begin
  Result := '';
  AStatus := 0;
  if not SplitSite(ASite, Secure, Host, Port, Base) then
    raise ELinkSite.Create(0, 'the link site''s address is not one: ' + ASite);
  if not MacHttpsPost(ASite + APath, AApp, 'application/json', AText, LINK_SITE_TIMEOUT, SITE_ANSWER_MOST,
    AStatus, Result, Why, NotTrusted) then
  begin
    AStatus := 0;
    Result := '';
    if NotTrusted then
      raise ELinkSite.Create(0, 'the link site was not trusted: macOS did not accept its certificate - ' + Why);
    raise ELinkSite.Create(0, 'the link site was not reached: ' + Why);
  end;
end;
{$endif}

function LinkSiteId(const AId: string): string;
var
  S: string;
  I: Integer;
begin
  Result := CleanId(AId);
  S := StringReplace(Result, '-', '', [rfReplaceAll]);
  if Length(S) <> 32 then
    Exit;
  for I := 1 to 32 do
    if not (S[I] in ['0'..'9', 'a'..'f']) then
      Exit;
  Result := Copy(S, 1, 8) + '-' + Copy(S, 9, 4) + '-' + Copy(S, 13, 4) + '-' + Copy(S, 17, 4) + '-' +
    Copy(S, 21, 12);
end;

{ An installation out of the site's JSON (a value the site left out is
  null: '' here). }
function InstallOf(AJson: TJSONObject): TLinkSiteInstall;
begin
  Result.InstallId := JStr(AJson, 'install_id');
  Result.App := JStr(AJson, 'app');
  Result.Title := JStr(AJson, 'label');
  Result.Os := JStr(AJson, 'os');
  // (Check's answer gives it - not the install's own record)
  Result.Secret := '';
end;

{ ELinkSite }

constructor ELinkSite.Create(AStatus: Integer; const AText: string);
begin
  inherited Create(AText);
  FStatus := AStatus;
end;

{ TLinkSite }

constructor TLinkSite.Create(const AApp, AInstallId, AKey: string; const ASite: string);
begin
  inherited Create;
  FApp := AApp;
  FInstallId := LinkSiteId(AInstallId);
  FKey := AKey;
  FSite := Trim(ASite);
  if FSite = '' then
    FSite := LINK_SITE_URL;
  while (FSite <> '') and (FSite[Length(FSite)] = '/') do
    SetLength(FSite, Length(FSite) - 1);
end;

function TLinkSite.Post(const APath: string; ABody: TJSONObject): TJSONObject;
var
  Text, Why: string;
  HttpStatus: Integer;
begin
  Result := nil;
  HttpStatus := 0;
  try
    Text := ABody.AsJSON;
  finally
    ABody.Free;
  end;
  // (the site's certificate is checked on the way - SitePost)
  Text := SitePost(FSite, APath, FApp, Text, HttpStatus);
  Result := ParseJsonObject(Text);
  if Result = nil then
    raise ELinkSite.Create(HttpStatus, Format('the link site answered %d', [HttpStatus]));
  if (HttpStatus <> 200) or not JBool(Result, 'ok', False) then
  begin
    Why := JStr(Result, 'error');
    if Why = '' then
      Why := Format('the link site answered %d', [HttpStatus]);
    FreeAndNil(Result);
    raise ELinkSite.Create(HttpStatus, Why);
  end;
end;

function TLinkSite.Signed: TJSONObject;
begin
  if (FInstallId = '') or (FKey = '') then
    raise ELinkSite.Create(401, 'this installation is not known to the link site yet');
  Result := TJSONObject.Create;
  Result.Add('install_id', FInstallId);
  Result.Add('key', FKey);
end;

function TLinkSite.Register(const ATitle: string): string;
var
  Body, Answer: TJSONObject;
begin
  if FInstallId = '' then
    raise ELinkSite.Create(400, 'no install id to make known');
  Body := TJSONObject.Create;
  Body.Add('install_id', FInstallId);
  Body.Add('app', FApp);
  if Trim(ATitle) <> '' then
    Body.Add('label', Trim(ATitle));
  // what the machine is - never what it is called
  Body.Add('os', MachineOs);
  Answer := Post('/api/register.php', Body);
  try
    Result := JStr(Answer, 'key');
  finally
    Answer.Free;
  end;
  if Result = '' then
    raise ELinkSite.Create(200, 'no key in the link site''s answer');
  FKey := Result;
end;

procedure TLinkSite.Claim(const AActivationKey: string);
var
  Body: TJSONObject;
begin
  Body := Signed;
  Body.Add('activation_key', Trim(AActivationKey));
  Post('/api/claim.php', Body).Free;
end;

function TLinkSite.AskCode: TLinkSiteCode;
var
  Answer: TJSONObject;
begin
  Answer := Post('/api/code.php', Signed);
  try
    Result.Code := JStr(Answer, 'code');
    Result.Url := JStr(Answer, 'url');
    Result.Site := JStr(Answer, 'site');
    Result.ExpiresIn := JInt(Answer, 'expires_in', 600);
    Result.Interval := JInt(Answer, 'interval', 5);
  finally
    Answer.Free;
  end;
  if Result.Code = '' then
    raise ELinkSite.Create(200, 'no code in the link site''s answer');
  if Result.Interval < 1 then
    Result.Interval := 5;
end;

function TLinkSite.Status(out AOthers: TLinkSiteInstalls): Boolean;
var
  Answer: TJSONObject;
  List: TJSONData;
  I: Integer;
begin
  AOthers := nil;
  Answer := Post('/api/status.php', Signed);
  try
    Result := JBool(Answer, 'claimed', False);
    List := Answer.Find('installs', jtArray);
    if List <> nil then
    begin
      SetLength(AOthers, List.Count);
      for I := 0 to List.Count - 1 do
        if List.Items[I] is TJSONObject then
          AOthers[I] := InstallOf(TJSONObject(List.Items[I]))
        else
          AOthers[I] := InstallOf(nil);
    end;
  finally
    Answer.Free;
  end;
end;

function TLinkSite.Ticket(const AServerId: string): string;
var
  Secret: string;
begin
  Result := Ticket(AServerId, Secret);
end;

function TLinkSite.Ticket(const AServerId: string; out ASecret: string): string;
var
  Body, Answer: TJSONObject;
begin
  ASecret := '';
  Body := Signed;
  Body.Add('server', LinkSiteId(AServerId));
  Answer := Post('/api/ticket.php', Body);
  try
    Result := JStr(Answer, 'ticket');
    ASecret := LowerCase(Trim(JStr(Answer, 'secret')));
  finally
    Answer.Free;
  end;
  if Result = '' then
    raise ELinkSite.Create(200, 'no ticket in the link site''s answer');
end;

function TLinkSite.Check(const ATicket: string): TLinkSiteInstall;
var
  Body, Answer: TJSONObject;
  Client: TJSONData;
begin
  Body := Signed;
  Body.Add('ticket', Trim(ATicket));
  Answer := Post('/api/check.php', Body);
  try
    Client := Answer.Find('client', jtObject);
    Result := InstallOf(TJSONObject(Client));
    Result.Secret := LowerCase(JStr(Answer, 'secret'));
  finally
    Answer.Free;
  end;
  if Result.InstallId = '' then
    raise ELinkSite.Create(200, 'no client in the link site''s answer');
end;

procedure TLinkSite.Release;
begin
  Post('/api/release.php', Signed).Free;
end;

{$if defined(unix) and not defined(darwin)}
{ Free Pascal 3.2.2 looks for libssl.so, then .so.1.1 and older: it does
  not know OpenSSL 3, the only one of a present Linux (Debian 13), where
  plain libssl.so is there only with the development package. Its last
  and oldest name is given up for ".3", unless the list has it already (a
  newer Free Pascal). An older OpenSSL, where there is one, is still
  taken first. }
procedure KnowOpenSsl3;
var
  I: Integer;
begin
  for I := Low(DLLVersions) to High(DLLVersions) do
    if DLLVersions[I] = '.3' then
      Exit;
  DLLVersions[High(DLLVersions)] := '.3';
end;

initialization
  KnowOpenSsl3;
{$endif}

end.
