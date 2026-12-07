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
  Classes, SysUtils, uSettings;

{ Joins the owner's account: makes the server known to the site first
  when it is not (ALabel = what the owner calls it, '' = nothing), then
  sends the one-time key. What happened, as a line for the log. Raises
  ELinkSite with the site's words when it did not work. BLOCKS (the
  site's timeouts). }
function Activate(ASettings: TSettings; const AActivationKey, ALabel: string): string;

{ Asks the site whether an account has the server and keeps the answer;
  a site that is not reached changes nothing. BLOCKS. }
procedure AskClaimed(ASettings: TSettings);

{ AskClaimed in a thread of its own (freed when done): the start does
  not wait for the site. }
procedure AskClaimedInBackground(ASettings: TSettings);

implementation

uses
  SyncObjs, uLinkCommon, uLinkSite, uLog;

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
  inherited Create(True);
  FreeOnTerminate := True;
  Start;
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

{ Activate's work; ActivateLock is held. }
function ActivateLocked(ASettings: TSettings; const AActivationKey, ALabel: string): string;
var
  Site: TLinkSite;
  Key: string;
  Others: TLinkSiteInstalls;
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
          // the site knows this id and its key was lost (the settings
          // were reset): only a new id helps - and with it every reader
          // pairs again
          Log('link site: this id is registered and its key is lost - a new id is made; readers must pair again');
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

function Activate(ASettings: TSettings; const AActivationKey, ALabel: string): string;
begin
  ActivateLock.Enter;
  try
    Result := ActivateLocked(ASettings, AActivationKey, ALabel);
  finally
    ActivateLock.Leave;
  end;
end;

procedure AskClaimed(ASettings: TSettings);
var
  Site: TLinkSite;
  Others: TLinkSiteInstalls;
  Was, Claimed: Boolean;
begin
  if ASettings.SiteKey = '' then
  begin
    ASettings.SetClaimed(False);
    Log('link site: not activated. Make a key at %s ("Make a key") and start once with --activate KEY',
      [LINK_SITE_URL]);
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

initialization
  ActivateLock := TCriticalSection.Create;
  // not freed at the end: a thread may still be activating as the process
  // closes

end.
