(* The server's place at the link site (https://link.epubunum.com): made
  known, joined to its owner's account with the one-time key made on the
  site ("bookmanagerd --activate ABCD-EFGH-JKMN"), and asked at each
  start whether the account still has it.

  A server has no screen: the key is the way in. Once an account has it,
  the account's other installations - the admin program first - pair
  with it by a ticket of the site (/pair/ticket), no code typed. *)
unit uActivate;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uSettings, uLinkSite;

type
  { The link site knows the server's id, and the key it gave for it is not
    in the settings (delivery 29): only a new id helps, and that is the
    owner's to say - every reader pairs again after it. Activate raises it
    unless it was called with ANewId. Its Status is 409. }
  EActivateNeedsNewId = class(ELinkSite);

{ Joins the owner's account: makes the server known to the site first
  when it is not (ALabel = what the owner calls it, '' = nothing), then
  sends the one-time key. What happened, as a line for the log. Raises
  ELinkSite with the site's words when it did not work. BLOCKS (the
  site's timeouts).
  ANewId: when the site knows this id already and its key is lost, a new
  id may be made - EVERY PAIRING IS DROPPED with the old one. Without it
  that case raises EActivateNeedsNewId and nothing is changed (delivery
  29: it was done unasked, and a first activation whose answer was lost on
  the way was enough to get there at the second try). }
function Activate(ASettings: TSettings; const AActivationKey, ALabel: string; ANewId: Boolean = False): string;

{ A code for the owner to type on the site, signed in (or the QR code
  of its Url): the server joins the account that types it - the way in
  for a server WITH a screen (bookpanel, delivery 59). Makes the server
  known to the site first when it is not (ALabel as Activate's). Raises
  ELinkSite: 409 an account has it already (kept so), 429 too many codes
  asked for; EActivateNeedsNewId as Activate. Never logs the code.
  BLOCKS. }
function AskJoinCode(ASettings: TSettings; const ALabel: string): TLinkSiteCode;
{ Whether an account has the server now (the site asked once, the answer
  kept, a change logged). Raises ELinkSite when the site was not reached
  or refused - nothing is changed then. BLOCKS. }
function CheckClaimed(ASettings: TSettings): Boolean;
{ The server leaves its account (it stays known to the site, and may
  join another). Pairings already made stay. Raises ELinkSite. BLOCKS. }
procedure LeaveAccount(ASettings: TSettings);
{ Asks the site whether an account has the server and keeps the answer;
  a site that is not reached changes nothing. BLOCKS - and waits for an
  activation that is on its way (delivery 65: its answer, asked for before
  the activation and come after it, said "no account" over the one just
  joined - tickets were refused until the next start). }
procedure AskClaimed(ASettings: TSettings);

{ AskClaimed in a thread of its own (freed when done): the start does
  not wait for the site. }
procedure AskClaimedInBackground(ASettings: TSettings);

implementation

uses
  SyncObjs, uLinkCommon, uLog;

var
  { One activation at a time (delivery 28): two at once on a server not
    yet known to the site (the command line and the admin program) made
    the second one's register a 409 - and that made a new id and dropped
    every pairing. }
  ActivateLock: TCriticalSection;

type
  { Asks the site once. }
  TClaimThread = class(TThread)
  private
    { Whose place is asked for. }
    FSettings: TSettings;
  protected
    { Asks. }
    procedure Execute; override;
  public
    { Starts asking. }
    constructor Create(ASettings: TSettings);
  end;

constructor TClaimThread.Create(ASettings: TSettings);
begin
  FSettings := ASettings;
  // (not Start from in here - delivery 29, as uLibrary's TRefreshThread:
  // Free Pascal starts it once the constructor is done)
  FreeOnTerminate := True;
  inherited Create(False);
end;

procedure TClaimThread.Execute;
begin
  try
    AskClaimed(FSettings);
  except
    on E: Exception do
      Log('link site: %s', [E.Message]);
  end;
end;

procedure AskClaimedInBackground(ASettings: TSettings);
begin
  TClaimThread.Create(ASettings);
end;

{ The server's key at the site, the server made known first when it is
  not (ALabel, ANewId: as Activate's); ActivateLock is held. }
function RegisteredKey(ASettings: TSettings; const ALabel: string; ANewId: Boolean): string;
var
  Site: TLinkSite;
  Key: string;
begin
  Key := ASettings.SiteKey;
  if Key = '' then
  begin
    Site := TLinkSite.Create(APP_SERVER, ASettings.Id, '', ASettings.SiteUrl);
    try
      try
        Key := Site.Register(ALabel);
      except
        on E: ELinkSite do
        begin
          if E.Status <> 409 then
            raise;
          // the site knows this id and its key is not here (the settings
          // were reset - or an activation before this one reached the site
          // and its answer never came back): only a new id helps, and with
          // it every reader pairs again. Never unasked (delivery 29)
          if not ANewId then
            raise EActivateNeedsNewId.Create(409, 'the link site knows this server''s id already, and the key ' +
              'it gave for it is not in the settings (the settings were reset, or an earlier activation''s ' +
              'answer was lost). Only a new id helps - and every reader paired with this server must then ' +
              'pair again: bookmanagerd --activate KEY --new-id (in the admin program: answer Yes)');
          Log('link site: this id is registered and its key is lost - a new id is made, as asked; readers ' +
            'must pair again');
          ASettings.NewId;
          FreeAndNil(Site);
          Site := TLinkSite.Create(APP_SERVER, ASettings.Id, '', ASettings.SiteUrl);
          Key := Site.Register(ALabel);
        end;
      end;
      ASettings.SetSite(Key, ALabel);
    finally
      Site.Free;
    end;
  end;
  Result := Key;
end;

{ Activate's work; ActivateLock is held. }
function ActivateLocked(ASettings: TSettings; const AActivationKey, ALabel: string; ANewId: Boolean): string;
var
  Site: TLinkSite;
  Key: string;
  Others: TLinkSiteInstalls;
begin
  Key := RegisteredKey(ASettings, ALabel, ANewId);
  Site := TLinkSite.Create(APP_SERVER, ASettings.Id, Key, ASettings.SiteUrl);
  try
    try
      Site.Claim(AActivationKey);
      Result := 'joined the account at ' + Site.Site;
    except
      on E: ELinkSite do
      begin
        // 409: an account has it already - fine when the site says so
        if (E.Status <> 409) or not Site.Status(Others) then
          raise;
        Result := 'an account at ' + Site.Site + ' has this server already';
      end;
    end;
    ASettings.SetClaimed(True);
  finally
    Site.Free;
  end;
end;

function Activate(ASettings: TSettings; const AActivationKey, ALabel: string; ANewId: Boolean): string;
begin
  ActivateLock.Enter;
  try
    Result := ActivateLocked(ASettings, AActivationKey, ALabel, ANewId);
  finally
    ActivateLock.Leave;
  end;
end;

function AskJoinCode(ASettings: TSettings; const ALabel: string): TLinkSiteCode;
var
  Site: TLinkSite;
  Key: string;
begin
  ActivateLock.Enter;
  try
    Key := RegisteredKey(ASettings, ALabel, False);
    Site := TLinkSite.Create(APP_SERVER, ASettings.Id, Key, ASettings.SiteUrl);
    try
      try
        Result := Site.AskCode;
      except
        on E: ELinkSite do
        begin
          // 409: an account has it already - kept so, and said
          if E.Status = 409 then
            ASettings.SetClaimed(True);
          raise;
        end;
      end;
      // (the code is the way into the server's account: never logged)
      if Result.ExpiresIn >= 120 then
        Log('link site: a code was asked for, to join an account at %s (good for %d minutes)',
          [Result.Site, Result.ExpiresIn div 60])
      else
        Log('link site: a code was asked for, to join an account at %s (good for %d s)',
          [Result.Site, Result.ExpiresIn]);
    finally
      Site.Free;
    end;
  finally
    ActivateLock.Leave;
  end;
end;

function CheckClaimed(ASettings: TSettings): Boolean;
var
  Site: TLinkSite;
  Others: TLinkSiteInstalls;
  Was: Boolean;
begin
  if ASettings.SiteKey = '' then
  begin
    ASettings.SetClaimed(False);
    Exit(False);
  end;
  ActivateLock.Enter;
  try
    Was := ASettings.Claimed;
    Site := TLinkSite.Create(APP_SERVER, ASettings.Id, ASettings.SiteKey, ASettings.SiteUrl);
    try
      Result := Site.Status(Others);
    finally
      Site.Free;
    end;
    ASettings.SetClaimed(Result);
    if Result and not Was then
      Log('link site: joined the account (by its code); %d other installation(s) in it', [Length(Others)])
    else if Was and not Result then
      Log('link site: no account has this server now');
  finally
    ActivateLock.Leave;
  end;
end;

procedure LeaveAccount(ASettings: TSettings);
var
  Site: TLinkSite;
begin
  if ASettings.SiteKey = '' then
  begin
    ASettings.SetClaimed(False);
    Exit;
  end;
  ActivateLock.Enter;
  try
    Site := TLinkSite.Create(APP_SERVER, ASettings.Id, ASettings.SiteKey, ASettings.SiteUrl);
    try
      Site.Release;
    finally
      Site.Free;
    end;
    ASettings.SetClaimed(False);
    Log('link site: left the account (pairings made stay; tickets are refused until it joins one)');
  finally
    ActivateLock.Leave;
  end;
end;

{ AskClaimed's work; ActivateLock is held. }
procedure AskClaimedLocked(ASettings: TSettings);
var
  Site: TLinkSite;
  Others: TLinkSiteInstalls;
  Was, Claimed: Boolean;
begin
  if ASettings.SiteKey = '' then
  begin
    ASettings.SetClaimed(False);
    Log('link site: not activated. Make a key at %s ("Make a key") and start once with --activate KEY ' +
      '(or join from bookpanel: Link site, on its start)', [LINK_SITE_URL]);
    Exit;
  end;
  Was := ASettings.Claimed;
  Site := TLinkSite.Create(APP_SERVER, ASettings.Id, ASettings.SiteKey, ASettings.SiteUrl);
  try
    try
      Claimed := Site.Status(Others);
      ASettings.SetClaimed(Claimed);
      if Claimed then
        Log('link site: in an account with %d other installation(s); tickets are taken', [Length(Others)])
      else
        Log('link site: known, but no account has this server: start once with --activate KEY');
    except
      on E: ELinkSite do
        if E.Status = 0 then
        begin
          // not reached: what was true last time stays
          if Was then
            Log('link site: not reached (%s); tickets will be refused until it is', [E.Message])
          else
            Log('link site: not reached (%s)', [E.Message]);
        end
        else if (E.Status = 401) or (E.Status = 403) then
        begin
          // the site's own no: it does not know this installation, or no
          // account has it
          ASettings.SetClaimed(False);
          Log('link site: %s (status %d)', [E.Message, E.Status]);
        end
        else
          // anything else is no word about the account (a fault of the
          // site, too many calls, a page of some network's own in the
          // site's place): what was true last time stays (delivery 24)
          Log('link site: %s (status %d) - asked again at the next start', [E.Message, E.Status]);
    end;
  finally
    Site.Free;
  end;
end;

procedure AskClaimed(ASettings: TSettings);
begin
  // one question to the site at a time, as every other one here: what is
  // read, asked and kept is one step (delivery 65)
  ActivateLock.Enter;
  try
    AskClaimedLocked(ASettings);
  finally
    ActivateLock.Leave;
  end;
end;

initialization
  ActivateLock := TCriticalSection.Create;
  // not freed at the end: a thread may still be activating as the process
  // closes

end.
