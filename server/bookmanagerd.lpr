(* bookmanagerd - a BookManager without a window.

  It serves the .epub books of its folders to epubunum's readers over the
  link (epubunum's notes/Link-protocol.md): announced every 2 s, /info,
  pairing, /books, /book, /slice. It has no screen, so it joins its
  owner's account at https://link.epubunum.com with a one-time key
  (--activate) and is then managed from the admin program
  (BookManagerAdmin, a Lazarus program) on another computer.

  Started with an option that changes the settings, it changes them, says
  so and ends; started with none, it serves until it is stopped (Ctrl+C,
  SIGTERM). Stop a running server before changing its settings from the
  command line: it would write its own over them.

  Free Pascal 3.2 or later; no package beyond those that come with it.
  Windows, Linux (a Raspberry Pi), macOS. *)
program bookmanagerd;

{$mode objfpc}{$H+}

uses
  {$ifdef unix} cthreads, BaseUnix, {$endif}
  {$ifdef windows} Windows, {$endif}
  Classes, SysUtils, Types,
  uVersion, uLinkCommon, uLinkSite, uNet, uLog, uSettings, uLibrary, uAnnounce, uBonjour, uActivate, uReaders,
  uServer;

// "Parameter not used" (5024) is off from here: the system's signal and
// console handlers have their parameter whether it is read or not.
// BELOW the last uses clause - above it the compiler forgot the setting when it
// went off to compile a used unit (zip 06)
{$warn 5024 off}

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
  WriteLn('  bookmanagerd                      serve the books until stopped');
  WriteLn;
  WriteLn('Changing the settings (each does it, says so and ends):');
  WriteLn('  --add-folder PATH                 serve the .epub books of PATH and its sub folders');
  WriteLn('  --remove-folder PATH              stop serving PATH');
  WriteLn('  --nick NAME                       the name readers SHOW it by ("Bedroom server"); pairings stay');
  WriteLn('  --no-nick                         readers show its name again');
  WriteLn('  --name NAME                       its own name (paired readers must pair again - --nick is the one to use)');
  WriteLn('  --port N                          the first HTTP port tried (default 47821)');
  WriteLn('  --activate KEY                    join your account: KEY is made at ', LINK_SITE_URL);
  WriteLn('  --label TEXT                      with --activate: what the site calls this server');
  WriteLn('  --admin-token                     make a token to type into the admin program, and show it');
  WriteLn('  --no-admin-token                  take that token away again');
  WriteLn;
  WriteLn('Other:');
  WriteLn('  --config FILE                     the settings file (default: ', DefaultSettingsFile, ')');
  WriteLn('  --show                            show the settings (no secrets) and end');
  WriteLn('  --avahi                           print an Avahi service file (Bonjour, for iPhone / iPad / Apple TV)');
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
  BookManager advertises itself by Bonjour (the protocol's section 4). }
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

{ ASettings' folders with APath added (AAdd) or taken out. }
procedure ChangeFolders(ASettings: TSettings; const APath: string; AAdd: Boolean);
var
  Old, New_: TStringDynArray;
  Full: string;
  I: Integer;
begin
  Full := ExpandFileName(APath);
  if Length(Full) > 3 then
    Full := ExcludeTrailingPathDelimiter(Full);
  Old := ASettings.Folders;
  New_ := nil;
  for I := 0 to High(Old) do
    if Old[I] <> Full then
    begin
      SetLength(New_, Length(New_) + 1);
      New_[High(New_)] := Old[I];
    end;
  if AAdd then
  begin
    SetLength(New_, Length(New_) + 1);
    New_[High(New_)] := Full;
    if not DirectoryExists(Full) then
      WriteLn('note: ', Full, ' is not there now');
  end;
  ASettings.SetFolders(New_);
  if AAdd then
    WriteLn('serving ', Full)
  else
    WriteLn('no longer serving ', Full);
end;

{ Serves until Quit. }
procedure Serve(ASettings: TSettings);
var
  Books: TLibrary;
  Readers: TReaders;
  Server: TBookServer;
  Announcer: TAnnouncer;
  Advert: TBonjourAdvert;
  Port, Count: Integer;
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
  Books.Totals(Count, Bytes);
  Log('library: %d book(s), %.1f GB', [Count, Bytes / 1073741824]);
  Readers := TReaders.Create(ASettings);
  Server := TBookServer.Create(ASettings, Books, Readers);
  Port := Server.Start;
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
  ConfigFile, Arg, Value, ActivationKey, SiteLabel: string;
  I: Integer;
  Changed, WantShow, WantAvahi: Boolean;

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

begin
  {$ifdef windows}
  // names of files and folders are UTF-8 here, as in the link's JSON
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);
  {$endif}
  ConfigFile := DefaultSettingsFile;
  // first: which settings, and what needs none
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
      ConfigFile := Next;
    Inc(I);
  end;
  try
    Settings := TSettings.Create(ConfigFile);
  except
    on E: Exception do
    begin
      WriteLn('bookmanagerd: ', E.Message);
      Halt(2);
    end;
  end;
  // then: what changes them
  Changed := False;
  WantShow := False;
  WantAvahi := False;
  ActivationKey := '';
  SiteLabel := Settings.SiteLabel;
  try
    I := 1;
    while I <= ParamCount do
    begin
      Arg := ParamStr(I);
      if Arg = '--config' then
        Next
      else if Arg = '--add-folder' then
      begin
        ChangeFolders(Settings, Next, True);
        Changed := True;
      end
      else if Arg = '--remove-folder' then
      begin
        ChangeFolders(Settings, Next, False);
        Changed := True;
      end
      else if Arg = '--name' then
      begin
        Value := Trim(Next);
        if Value = '' then
          raise Exception.Create('--name needs a name');
        Settings.SetName(Value);
        WriteLn('named "', Settings.Name, '" (readers paired under another name must pair again)');
        Changed := True;
      end
      // the name readers show it by (delivery 21): nothing depends on it
      else if Arg = '--nick' then
      begin
        Value := Trim(Next);
        if Value = '' then
          raise Exception.Create('--nick needs a name (--no-nick takes it away)');
        Settings.SetNick(Value);
        WriteLn('readers show it as "', Settings.Nick, '" (its name "', Settings.Name, '" unchanged - pairings stay)');
        Changed := True;
      end
      else if Arg = '--no-nick' then
      begin
        Settings.SetNick('');
        WriteLn('readers show it by its name, "', Settings.Name, '"');
        Changed := True;
      end
      else if Arg = '--port' then
      begin
        Value := Next;
        if (StrToIntDef(Value, 0) < 1) or (StrToIntDef(Value, 0) > 65535) then
          raise Exception.Create('--port needs a number from 1 to 65535');
        Settings.SetPort(StrToInt(Value));
        WriteLn('first port ', Settings.Port);
        Changed := True;
      end
      else if Arg = '--activate' then
        ActivationKey := Trim(Next)
      else if Arg = '--label' then
        SiteLabel := Trim(Next)
      else if Arg = '--admin-token' then
      begin
        Settings.SetAdminToken(NewToken);
        WriteLn('admin token (type it into the admin program; it is not shown again):');
        WriteLn(Settings.AdminToken);
        Changed := True;
      end
      else if Arg = '--no-admin-token' then
      begin
        Settings.SetAdminToken('');
        WriteLn('the admin token is taken away');
        Changed := True;
      end
      else if Arg = '--show' then
        WantShow := True
      else if Arg = '--avahi' then
        WantAvahi := True
      else
        raise Exception.Create('unknown option ' + Arg + ' (--help lists them)');
      Inc(I);
    end;
    if ActivationKey <> '' then
    begin
      WriteLn(Activate(Settings, ActivationKey, SiteLabel));
      Changed := True;
    end;
  except
    on E: Exception do
    begin
      WriteLn('bookmanagerd: ', E.Message);
      Halt(2);
    end;
  end;
  if WantAvahi then
  begin
    PrintAvahi(Settings);
    Halt(0);
  end;
  if WantShow then
  begin
    Show(Settings);
    Halt(0);
  end;
  if Changed then
    Halt(0);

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
  // threads still listen: no unit's clean-up, the process just ends
  Halt(ExitCode);
end.
