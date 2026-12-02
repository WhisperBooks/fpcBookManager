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

  HTTPS is fphttpclient with opensslsockets: the OpenSSL libraries must
  be on the machine (Linux has them; on Windows the two OpenSSL DLLs go
  beside the program - see the README). *)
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
    function Ticket(const AServerId: string): string;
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
  fphttpclient, opensslsockets, {$ifdef unix} openssl, {$endif} uLinkCommon;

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
  Client: TFPHTTPClient;
  Source, Answer: TStringStream;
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
  Client := TFPHTTPClient.Create(nil);
  Source := TStringStream.Create(Text);
  Answer := TStringStream.Create('');
  try
    try
      Client.AddHeader('User-Agent', FApp);
      Client.AddHeader('Content-Type', 'application/json');
      Client.ConnectTimeout := LINK_SITE_TIMEOUT;
      Client.IOTimeout := LINK_SITE_TIMEOUT;
      Client.RequestBody := Source;
      // every status is an answer here: the site's reason is in its JSON
      Client.HTTPMethod('POST', FSite + APath, Answer, []);
      HttpStatus := Client.ResponseStatusCode;
      Text := Answer.DataString;
    except
      on E: Exception do
        raise ELinkSite.Create(0, 'the link site was not reached: ' + E.Message);
    end;
  finally
    Client.RequestBody := nil;
    Client.Free;
    Source.Free;
    Answer.Free;
  end;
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
  Body, Answer: TJSONObject;
begin
  Body := Signed;
  Body.Add('server', LinkSiteId(AServerId));
  Answer := Post('/api/ticket.php', Body);
  try
    Result := JStr(Answer, 'ticket');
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

{$ifdef unix}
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
