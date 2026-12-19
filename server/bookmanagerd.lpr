(* bookmanagerd - a BookManager without a window.

  It serves the books of its folders - .epub, and audiobooks: .m4b, .m4a,
  .mp3 - to epubunum's readers over the link (epubunum's
  notes/Link-protocol.md): announced every 2 s, /info, pairing, /books,
  /book, /slice. It has no screen, so it joins its
  owner's account at https://link.epubunum.com with a one-time key
  (--activate) and is then managed from the admin program
  (BookManagerAdmin, a Lazarus program) on another computer.

  Started with nothing, it lists what it takes. --server serves until it
  is stopped (Ctrl+C, SIGTERM) - what the service runs: --install-service
  makes it start with the computer (Linux, systemd). An option that
  changes the settings changes them, says so and ends; with the server
  running on this computer, the running server is told and takes the
  change at once (uControl - delivery 23).

  Free Pascal 3.2 or later; no package beyond those that come with it.
  Windows, Linux (a Raspberry Pi), macOS. *)
program bookmanagerd;

{$mode objfpc}{$H+}

uses
  {$ifdef unix} cthreads, BaseUnix, {$endif}
  {$ifdef windows} Windows, {$endif}
  Classes, SysUtils, Types,
  fpjson, uVersion, uLinkCommon, uLinkSite, uNet, uLog, uSettings, uLibrary, uAnnounce, uBonjour, uActivate,
  uReaders, uServer, uControl, uService;

// "Parameter not used" (5024) is off from here: the system's signal and
// console handlers have their parameter whether it is read or not.
// BELOW the last uses clause - above it the compiler forgot the setting when it
// went off to compile a used unit (zip 06)
{$warn 5024 off}

const
  { What is said when something on this computer answers with this
    server's id but does not prove it is it (delivery 28). }
  NOT_PROVED = 'something on this computer answers on this server''s ports with its id but does not ' +
    'prove it is this server - nothing was sent to it. A bookmanagerd before build 28: stop it and start ' +
    'this one with --server (or restart its service: --status says how). Else another program listens there.';

var
  { Set by Ctrl+C or a signal: the server ends. }
  Quit: Boolean = False;

{$ifdef unix}
{ SIGINT, SIGTERM: end. }
procedure OnSignal(ASignal: Longint); cdecl;
begin
  Quit := True;
end;
{$endif}

{$ifdef windows}
{ Ctrl+C, the console closed, the system going down: end. }
function OnConsole(AType: DWORD): BOOL; stdcall;
begin
  Quit := True;
  // the goodbye wants a moment before the system takes the process
  Sleep(700);
  Result := True;
end;
{$endif}

{ What the program takes. }
procedure Usage;
begin
  WriteLn('bookmanagerd ', VersionText, ' - a BookManager without a window');
  WriteLn;
  WriteLn('Run it:');
  WriteLn('  --server                          serve the books until stopped (Ctrl+C, SIGTERM)');
  WriteLn('  --install-service [--user NAME]   start it with the computer, as NAME or sudo''s user (Linux, macOS; sudo)');
  WriteLn('  --uninstall-service               no longer start it with the computer (sudo)');
  WriteLn('  --status                          whether it runs here, and how it is');
  WriteLn;
  WriteLn('Change its settings (each says so and ends; a server running here takes it at once):');
  WriteLn('  --add-folder PATH                 serve the books (.epub) and audiobooks (.m4b, .m4a, .mp3)');
  WriteLn('                                    of PATH and its sub folders');
  WriteLn('  --remove-folder PATH              stop serving PATH');
  WriteLn('  --nick NAME                       the name readers SHOW it by ("Bedroom server"); pairings stay');
  WriteLn('  --no-nick                         readers show its name again');
  WriteLn('  --code-pairing on|off             whether a reader may pair with a 6-digit code');
  WriteLn('  --activate KEY                    join your account: KEY is made at ', LINK_SITE_URL);
  WriteLn('  --label TEXT                      with --activate: what the site calls this server');
  WriteLn('  --new-id                          with --activate, when it says so: a new id (readers pair again)');
  WriteLn('  --admin-token                     make a token to type into the admin program, and show it');
  WriteLn('  --no-admin-token                  take that token away again');
  WriteLn('  --port N                          the first HTTP port tried (default 47821; from the next start)');
  WriteLn('  --name NAME                       its own name (paired readers must pair again - --nick is the one to use)');
  WriteLn;
  WriteLn('Other:');
  WriteLn('  --show                            the settings (no secrets) - the running server''s when it runs');
  WriteLn('  --config FILE                     the settings file (default: ', DefaultSettingsFile, ')');
  WriteLn('  --avahi                           print an Avahi service file (only where the server cannot advertise itself)');
  WriteLn('  --version, --help');
end;

{ A text safe inside XML. }
function Xml(const AText: string): string;
begin
  Result := StringReplace(AText, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
end;

{ An Avahi service file that advertises the server as the Delphi
  BookManager advertises itself by Bonjour (the protocol's section 4) -
  since build 32 only for a Linux without Avahi's client library: the
  server advertises itself (uBonjour), and a file left in
  /etc/avahi/services that no longer matches takes its name. }
procedure PrintAvahi(ASettings: TSettings);
begin
  WriteLn('<?xml version="1.0" standalone="no"?>');
  WriteLn('<!DOCTYPE service-group SYSTEM "avahi-service.dtd">');
  WriteLn('<service-group>');
  // a dot ends a DNS label
  WriteLn('  <name>', Xml(StringReplace(ASettings.Name, '.', '-', [rfReplaceAll])), '</name>');
  WriteLn('  <service>');
  WriteLn('    <type>_epubunum._tcp</type>');
  WriteLn('    <port>', ASettings.Port, '</port>');
  WriteLn('    <txt-record>app=', APP_SERVER, '</txt-record>');
  WriteLn('    <txt-record>id=', ASettings.Id, '</txt-record>');
  WriteLn('    <txt-record>v=', VersionText, '</txt-record>');
  WriteLn('  </service>');
  WriteLn('</service-group>');
end;

{ The settings, without their secrets. }
procedure Show(ASettings: TSettings);
var
  List: TStringDynArray;
  I: Integer;
begin
  WriteLn('settings   ', ASettings.FileName);
  WriteLn('name       ', ASettings.Name);
  if ASettings.Nick <> '' then
    WriteLn('shown as   ', ASettings.Nick)
  else
    WriteLn('shown as   its name (no --nick)');
  WriteLn('id         ', ASettings.Id);
  WriteLn('port       ', ASettings.Port);
  List := ASettings.Folders;
  if Length(List) = 0 then
    WriteLn('folders    none - add one with --add-folder PATH');
  for I := 0 to High(List) do
    WriteLn('folder     ', List[I]);
  if ASettings.SiteKey = '' then
    WriteLn('link site  not activated')
  else if ASettings.Claimed then
    WriteLn('link site  in an account')
  else
    WriteLn('link site  known, in no account');
  WriteLn('code       ', BoolToStr(ASettings.CodePairing, 'offered (shown by the admin program)', 'not offered'));
  WriteLn('admin token ', BoolToStr(ASettings.AdminToken <> '', 'set', 'none'));
  WriteLn('paired     ', ASettings.PairedCount);
end;

{ AFolders with APath added (AAdd) or taken out: the path whole, without
  a delimiter at its end unless it is a drive or the top. }
function FoldersWith(const AFolders: TStringDynArray; const APath: string; AAdd: Boolean): TStringDynArray;
var
  Full: string;
  I: Integer;
begin
  Result := nil;
  Full := ExpandFileName(APath);
  if Length(Full) > 3 then
    Full := ExcludeTrailingPathDelimiter(Full);
  for I := 0 to High(AFolders) do
    if AFolders[I] <> Full then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := AFolders[I];
    end;
  if AAdd then
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Full;
    if not DirectoryExists(Full) then
      WriteLn('note: ', Full, ' is not there now');
    WriteLn('serving ', Full);
  end
  else
    WriteLn('no longer serving ', Full);
end;

{ The running server's state (/admin/status), as --show and --status say
  it. }
procedure ShowLive(AStatus: TJSONObject; AFull: Boolean);
var
  A: TJSONArray;
  O: TJSONObject;
  Site: TJSONObject;
  I: Integer;
begin
  WriteLn('running    yes - port ', JInt(AStatus, 'port'), ', version ', JStr(AStatus, 'version'), ', up ',
    JInt(AStatus, 'uptime') div 60, ' min');
  WriteLn('name       ', JStr(AStatus, 'name'));
  if JStr(AStatus, 'nick') <> '' then
    WriteLn('shown as   ', JStr(AStatus, 'nick'))
  else
    WriteLn('shown as   its name (no --nick)');
  WriteLn('books      ', JInt(AStatus, 'books'), ' (', JInt(AStatus, 'bytes') div 1073741824, ' GB)');
  if JInt(AStatus, 'audiobooks') > 0 then
    WriteLn('           ', JInt(AStatus, 'audiobooks'), ' of them audiobooks');
  if AStatus.Find('paired', jtArray) <> nil then
    WriteLn('paired     ', TJSONArray(AStatus.Find('paired', jtArray)).Count);
  if not AFull then
    Exit;
  WriteLn('id         ', JStr(AStatus, 'id'));
  WriteLn('settings   ', JStr(AStatus, 'settings'));
  WriteLn('address    ', JStr(AStatus, 'address'));
  A := TJSONArray(AStatus.Find('folders', jtArray));
  if (A = nil) or (A.Count = 0) then
    WriteLn('folders    none - add one with --add-folder PATH')
  else
    for I := 0 to A.Count - 1 do
      if A.Items[I].JSONType = jtObject then
      begin
        O := TJSONObject(A.Items[I]);
        if JBool(O, 'exists', True) then
          WriteLn('folder     ', JStr(O, 'path'))
        else
          WriteLn('folder     ', JStr(O, 'path'), ' (not there now)');
      end;
  Site := TJSONObject(AStatus.Find('site', jtObject));
  if (Site = nil) or not JBool(Site, 'registered') then
    WriteLn('link site  not activated')
  else if JBool(Site, 'claimed') then
    WriteLn('link site  in an account')
  else
    WriteLn('link site  known, in no account');
  WriteLn('code       ', BoolToStr(JBool(AStatus, 'codePairing', True), 'offered (shown by the admin program)',
    'not offered'));
end;

{ Serves until Quit. }
procedure Serve(ASettings: TSettings);
var
  Books: TLibrary;
  Readers: TReaders;
  Server: TBookServer;
  Announcer: TAnnouncer;
  Advert: TBonjourAdvert;
  Port, Count, Audio: Integer;
  Bytes: Int64;
  List: TStringDynArray;
  I: Integer;
begin
  Log('bookmanagerd %s on %s', [VersionText, MachineOs]);
  Log('settings: %s', [ASettings.FileName]);
  Books := TLibrary.Create;
  Books.SetFolders(ASettings.Folders);
  List := ASettings.Folders;
  if Length(List) = 0 then
    Log('library: no folder yet - add one in the admin program or with --add-folder PATH');
  for I := 0 to High(List) do
    if not DirectoryExists(List[I]) then
      Log('library: %s is not there now', [List[I]]);
  Books.Totals(Count, Audio, Bytes);
  if Audio > 0 then
    Log('library: %d book(s), %d of them audiobooks, %.1f GB', [Count, Audio, Bytes / 1073741824])
  else
    Log('library: %d book(s), %.1f GB', [Count, Bytes / 1073741824]);
  Readers := TReaders.Create(ASettings);
  Server := TBookServer.Create(ASettings, Books, Readers);
  Port := Server.Start;
  // where the command line finds this server (delivery 29): the first
  // port of the settings may be changed for the NEXT start while it runs
  try
    ASettings.SetListening(Port);
  except
    on E: Exception do
      Log('settings: %s - the command line may not find this server', [E.Message]);
  end;
  Log('link: "%s" (%s) at %s:%d', [ASettings.Name, ASettings.Id, PrimaryAddress, Port]);
  if ASettings.AdminToken <> '' then
    Log('admin: an admin token is set');
  Announcer := TAnnouncer.Create(ASettings, Port);
  // the Apple TV, the iPhone and the iPad find the server by this only
  Advert := TBonjourAdvert.Create(ASettings.Name, Port, ['app', 'id', 'v'],
    [APP_SERVER, ASettings.Id, VersionText]);
  Log('bonjour: %s', [Advert.State]);
  AskClaimedInBackground(ASettings);
  // a moment for the accept to begin, then until stopped
  while not Quit do
  begin
    Sleep(200);
    if not Server.Running then
    begin
      Log('http: the server is not listening any more: ending');
      ExitCode := 1;
      Break;
    end;
    // renamed (the admin program): the service is advertised under the
    // new name
    if Advert.Name <> ASettings.Name then
    begin
      FreeAndNil(Advert);
      Advert := TBonjourAdvert.Create(ASettings.Name, Port, ['app', 'id', 'v'],
        [APP_SERVER, ASettings.Id, VersionText]);
      Log('bonjour: %s', [Advert.State]);
    end;
  end;
  Log('ending');
  // off Bonjour first: its goodbye on the network (up to 2 s)
  FreeAndNil(Advert);
  Announcer.Terminate;
  Announcer.WaitFor;
  Announcer.SayBye;
  Announcer.Free;
  Readers.Terminate;
  Readers.WaitFor;
  // fphttpserver's accept does not come back by itself: the process ends
  // with it listening
end;

var
  Settings: TSettings;
  I, Port: Integer;
  Arg, Value, ConfigFile, ActivationKey, SiteLabel, ServiceUser, NewName, NewNick, CodeArg: string;
  NewPort: Integer;
  Adds, Removes, Folders: TStringDynArray;
  NickGiven, TokenNew, TokenNone, LabelGiven, WantShow, WantAvahi, WantServer, WantStatus, WantInstall,
    WantUninstall, HasChange, NewIdGiven: Boolean;
  Config, Answer: TJSONObject;
  A: TJSONArray;

{ The value after option I (which is then skipped); ends the program
  when there is none. }
function Next: string;
begin
  if I >= ParamCount then
  begin
    WriteLn(ParamStr(I), ' needs a value');
    Halt(2);
  end;
  Inc(I);
  Result := ParamStr(I);
end;

{ Ends with AWhy said. }
procedure Fail(const AWhy: string);
begin
  // (the log's lines first: its writer is a thread of its own)
  LogFlush(1000);
  WriteLn('bookmanagerd: ', AWhy);
  Halt(2);
end;

{ --status' last line: whether the service is installed. }
procedure SayService;
begin
  if ServiceInstalled then
    WriteLn('service    installed (', ServiceStateCommand, ')')
  else
    WriteLn('service    not installed (sudo bookmanagerd --install-service starts it with the computer)');
end;

begin
  // names of files and folders are UTF-8 here, as in the link's JSON - on
  // Linux too (delivery 32): there the RTL took the code page from the
  // locale, and a server started without a UTF-8 one (LANG unset, or C)
  // made every character past ASCII a '?' - in its name on the network
  // (seen), and wherever a string met another code page
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);
  {$ifdef unix}
  // a connection the other end has closed is an error where it is written,
  // not the end of the program (delivery 29). fphttpserver asks for that
  // itself on Linux and FreeBSD only, fphttpclient and OpenSSL nowhere:
  // on macOS a player that hung up in the middle of a book ended the
  // server, on Linux a reader or the link site could (systemd ignores the
  // signal for its services - a server started by hand had nobody)
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  {$endif}
  // nothing asked: what it takes (delivery 23 - serving is --server)
  if ParamCount = 0 then
  begin
    Usage;
    Halt(0);
  end;
  ConfigFile := DefaultSettingsFile;
  ActivationKey := '';
  SiteLabel := '';
  ServiceUser := '';
  NewName := '';
  NewNick := '';
  CodeArg := '';
  NewPort := 0;
  Adds := nil;
  Removes := nil;
  NickGiven := False;
  TokenNew := False;
  TokenNone := False;
  LabelGiven := False;
  WantShow := False;
  WantAvahi := False;
  WantServer := False;
  WantStatus := False;
  WantInstall := False;
  WantUninstall := False;
  NewIdGiven := False;
  // what is asked, all of it first
  I := 1;
  while I <= ParamCount do
  begin
    Arg := ParamStr(I);
    if (Arg = '--help') or (Arg = '-h') or (Arg = '/?') then
    begin
      Usage;
      Halt(0);
    end
    else if Arg = '--version' then
    begin
      WriteLn(VersionText);
      Halt(0);
    end
    else if Arg = '--config' then
      ConfigFile := Next
    else if Arg = '--server' then
      WantServer := True
    else if Arg = '--status' then
      WantStatus := True
    else if Arg = '--install-service' then
      WantInstall := True
    else if Arg = '--uninstall-service' then
      WantUninstall := True
    else if Arg = '--user' then
      ServiceUser := Trim(Next)
    else if Arg = '--add-folder' then
    begin
      SetLength(Adds, Length(Adds) + 1);
      Adds[High(Adds)] := Next;
    end
    else if Arg = '--remove-folder' then
    begin
      SetLength(Removes, Length(Removes) + 1);
      Removes[High(Removes)] := Next;
    end
    else if Arg = '--name' then
    begin
      NewName := Trim(Next);
      if NewName = '' then
        Fail('--name needs a name');
    end
    // the name readers show it by (delivery 21): nothing depends on it
    else if Arg = '--nick' then
    begin
      NewNick := Trim(Next);
      if NewNick = '' then
        Fail('--nick needs a name (--no-nick takes it away)');
      NickGiven := True;
    end
    else if Arg = '--no-nick' then
    begin
      NewNick := '';
      NickGiven := True;
    end
    else if Arg = '--code-pairing' then
    begin
      CodeArg := LowerCase(Trim(Next));
      if (CodeArg <> 'on') and (CodeArg <> 'off') then
        Fail('--code-pairing takes on or off');
    end
    else if Arg = '--port' then
    begin
      Value := Next;
      NewPort := StrToIntDef(Value, 0);
      if (NewPort < 1) or (NewPort > 65535) then
        Fail('--port needs a number from 1 to 65535');
    end
    else if Arg = '--activate' then
      ActivationKey := Trim(Next)
    else if Arg = '--label' then
    begin
      SiteLabel := Trim(Next);
      LabelGiven := True;
    end
    else if Arg = '--new-id' then
      NewIdGiven := True
    else if Arg = '--admin-token' then
      TokenNew := True
    else if Arg = '--no-admin-token' then
      TokenNone := True
    else if Arg = '--show' then
      WantShow := True
    else if Arg = '--avahi' then
      WantAvahi := True
    else
      Fail('unknown option ' + Arg + ' (bookmanagerd alone lists them)');
    Inc(I);
  end;
  HasChange := (Length(Adds) > 0) or (Length(Removes) > 0) or (NewName <> '') or NickGiven or (CodeArg <> '') or
    (NewPort > 0) or (ActivationKey <> '') or TokenNew or TokenNone;

  // the service: as root, before any settings are read (root's own are
  // not the server's)
  if WantInstall or WantUninstall then
  begin
    if HasChange or WantServer or WantShow or WantStatus or WantAvahi or (WantInstall and WantUninstall) then
      Fail('--install-service and --uninstall-service go alone (with --user, --config)');
    try
      if WantInstall then
        WriteLn(InstallService(ServiceUser, BoolToStr(ConfigFile <> DefaultSettingsFile, ConfigFile, '')))
      else
        WriteLn(UninstallService);
    except
      on E: Exception do
        Fail(E.Message);
    end;
    Halt(0);
  end;
  if ServiceUser <> '' then
    Fail('--user goes with --install-service');
  if NewIdGiven and (ActivationKey = '') then
    Fail('--new-id goes with --activate KEY');

  // only looked at (--show, --status, --avahi), and there are no settings
  // yet: none are made for it (delivery 29 - a look made a settings file
  // with a new id, for whoever looked: root's, with sudo)
  if not HasChange and not WantServer and not FileExists(ExpandFileName(ConfigFile)) and
    not FileExists(ExpandFileName(ConfigFile) + '.tmp') then
  begin
    if WantAvahi then
      Fail('there are no settings yet (' + ExpandFileName(ConfigFile) + '): --avahi prints the name, the id ' +
        'and the port of a server that has been started once, or been given a setting');
    WriteLn('running    no - and no settings yet (', ExpandFileName(ConfigFile), '): the first --server, or ',
      'the first setting, makes them');
    if WantStatus then
      SayService;
    Halt(0);
  end;

  Settings := nil;
  try
    Settings := TSettings.Create(ConfigFile);
  except
    on E: Exception do
      Fail(E.Message);
  end;

  if WantAvahi then
  begin
    PrintAvahi(Settings);
    Halt(0);
  end;

  // serving
  if WantServer then
  begin
    if HasChange or WantShow or WantStatus then
      Fail('--server goes alone (with --config): change the settings before, or while it runs');
    Port := RunningPort(Settings);
    if Port > 0 then
      Fail(Format('it is running here already (port %d) - bookmanagerd --status', [Port]));
    if Port < 0 then
      Fail(NOT_PROVED);
    // the command line's token: what tells this server a change while it
    // runs (delivery 23)
    Settings.EnsureLocalToken;
    {$ifdef unix}
    fpSignal(SIGINT, SignalHandler(@OnSignal));
    fpSignal(SIGTERM, SignalHandler(@OnSignal));
    {$endif}
    {$ifdef windows}
    SetConsoleCtrlHandler(@OnConsole, True);
    {$endif}
    try
      Serve(Settings);
    except
      on E: Exception do
      begin
        Log('bookmanagerd: %s', [E.Message]);
        ExitCode := 1;
      end;
    end;
    // threads still listen: no unit's clean-up, the process just ends -
    // once the log's last lines are on the console
    LogFlush(2000);
    Halt(ExitCode);
  end;

  Port := 0;
  if HasChange or WantShow or WantStatus then
  begin
    Port := RunningPort(Settings);
    if Port < 0 then
      Fail(NOT_PROVED);
    // a server runs here, but with other settings - another user's (the
    // service's): this user's file would be changed for nothing
    if (Port = 0) and HasChange and (OtherPort(Settings) > 0) then
    begin
      // (the unit's function: this program's own ServiceUser is --user's
      // value, empty here - it hid the function until delivery 24)
      Value := uService.ServiceUser;
      if Value <> '' then
        Fail(Format('the server running here is %s''s (the service) - its settings are %s''s: sudo -u %s ' +
          'bookmanagerd ...', [Value, Value, Value]))
      else
        Fail('a BookManager runs here with other settings (another user''s, or another --config): run this ' +
          'as that user, or with its --config');
    end;
  end;

  if HasChange then
  begin
    try
      if Port > 0 then
      begin
        // the server runs here: it is told, and keeps the change itself
        WriteLn('(the server running here, port ', Port, ', takes it at once)');
        Config := TJSONObject.Create;
        try
          if (Length(Adds) > 0) or (Length(Removes) > 0) then
          begin
            Folders := Settings.Folders;
            for I := 0 to High(Adds) do
              Folders := FoldersWith(Folders, Adds[I], True);
            for I := 0 to High(Removes) do
              Folders := FoldersWith(Folders, Removes[I], False);
            A := TJSONArray.Create;
            for I := 0 to High(Folders) do
              A.Add(Folders[I]);
            Config.Add('folders', A);
          end;
          if NewName <> '' then
            Config.Add('name', NewName);
          if NickGiven then
            Config.Add('nick', NewNick);
          if CodeArg <> '' then
            Config.Add('codePairing', CodeArg = 'on');
          if NewPort > 0 then
            Config.Add('port', NewPort);
          if Config.Count > 0 then
          begin
            Answer := ControlCall(Settings, Port, 'POST', '/admin/config', Config.AsJSON);
            try
              if NewName <> '' then
                WriteLn('named "', JStr(Answer, 'name'), '" (readers paired under another name must pair again)');
              if NickGiven then
                if JStr(Answer, 'nick') <> '' then
                  WriteLn('readers show it as "', JStr(Answer, 'nick'), '"')
                else
                  WriteLn('readers show it by its name, "', JStr(Answer, 'name'), '"');
              if CodeArg <> '' then
                WriteLn('pairing by the code: ', BoolToStr(JBool(Answer, 'codePairing', True), 'on', 'off'));
              if NewPort > 0 then
                WriteLn('first port ', NewPort, ' from the next start');
            finally
              Answer.Free;
            end;
          end;
        finally
          Config.Free;
        end;
        if TokenNew or TokenNone then
        begin
          Answer := ControlCall(Settings, Port, 'POST', '/admin/token?new=' + BoolToStr(TokenNew, '1', '0'), '');
          try
            if TokenNew then
            begin
              WriteLn('admin token (type it into the admin program; it is not shown again):');
              WriteLn(JStr(Answer, 'token'));
            end
            else
              WriteLn('the admin token is taken away');
          finally
            Answer.Free;
          end;
        end;
        if ActivationKey <> '' then
        begin
          Value := '/admin/site/activate?key=' + UrlEncode(ActivationKey);
          if LabelGiven then
            Value := Value + '&label=' + UrlEncode(SiteLabel);
          if NewIdGiven then
            Value := Value + '&newid=1';
          Answer := ControlCall(Settings, Port, 'POST', Value, '', True);
          try
            WriteLn('activated - the server is known to the link site; the log says what it said');
          finally
            Answer.Free;
          end;
        end;
      end
      else
      begin
        // not running here: the file, as before
        if (Length(Adds) > 0) or (Length(Removes) > 0) then
        begin
          Folders := Settings.Folders;
          for I := 0 to High(Adds) do
            Folders := FoldersWith(Folders, Adds[I], True);
          for I := 0 to High(Removes) do
            Folders := FoldersWith(Folders, Removes[I], False);
          Settings.SetFolders(Folders);
        end;
        if NewName <> '' then
        begin
          Settings.SetName(NewName);
          WriteLn('named "', Settings.Name, '" (readers paired under another name must pair again)');
        end;
        if NickGiven then
        begin
          Settings.SetNick(NewNick);
          if Settings.Nick <> '' then
            WriteLn('readers show it as "', Settings.Nick, '" (its name "', Settings.Name, '" unchanged)')
          else
            WriteLn('readers show it by its name, "', Settings.Name, '"');
        end;
        if CodeArg <> '' then
        begin
          Settings.SetCodePairing(CodeArg = 'on');
          WriteLn('pairing by the code: ', CodeArg);
        end;
        if NewPort > 0 then
        begin
          Settings.SetPort(NewPort);
          WriteLn('first port ', Settings.Port);
        end;
        if TokenNew then
        begin
          Settings.SetAdminToken(NewToken);
          WriteLn('admin token (type it into the admin program; it is not shown again):');
          WriteLn(Settings.AdminToken);
        end;
        if TokenNone then
        begin
          Settings.SetAdminToken('');
          WriteLn('the admin token is taken away');
        end;
        if ActivationKey <> '' then
        begin
          if not LabelGiven then
            SiteLabel := Settings.SiteLabel;
          WriteLn(Activate(Settings, ActivationKey, SiteLabel, NewIdGiven));
        end;
        WriteLn('(not running here: kept for its next start)');
      end;
    except
      on E: Exception do
        Fail(E.Message);
    end;
  end;

  if WantStatus or WantShow then
  begin
    if Port > 0 then
    begin
      try
        Answer := ControlCall(Settings, Port, 'GET', '/admin/status', '');
        try
          ShowLive(Answer, WantShow);
        finally
          Answer.Free;
        end;
      except
        on E: Exception do
          Fail(E.Message);
      end;
    end
    else
    begin
      WriteLn('running    no');
      if WantShow then
        Show(Settings);
    end;
    if WantStatus then
      SayService;
  end;
  LogFlush(2000);
  Halt(0);
end.
