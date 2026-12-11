(* uService - bookmanagerd started with the computer (delivery 23).

  Linux (systemd): --install-service writes a unit to
  /etc/systemd/system/bookmanagerd.service - this program with --server,
  as the user named (sudo's own user when none is), restarted when it
  fails - enables it for the boot and starts it; --uninstall-service stops
  it, disables it and removes the unit. Both as root (sudo). The server's
  settings are its user's, as when that user runs bookmanagerd: the same
  file the command line changes.

  macOS (launchd, delivery 40): --install-service writes a daemon to
  /Library/LaunchDaemons/com.epubunum.bookmanagerd.plist - this program
  with --server, as the user named (UserName, with HOME set to that user's
  home, so the settings are the same file), started at boot with nobody
  logged in, kept alive while the program's file is there (KeepAlive
  PathState: on an external disk it starts when the disk is mounted),
  without launchd's resource limits (ProcessType Interactive), its
  log in ~/Library/Logs/bookmanagerd.log - and loads it (launchctl
  bootstrap); --uninstall-service boots it out and removes the file. Both
  as root (sudo). Other systems: not yet (a message). *)
unit uService;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  { The service's name (systemctl ... bookmanagerd). }
  SERVICE_NAME = 'bookmanagerd';
  { Its unit file (Linux). }
  SERVICE_UNIT = '/etc/systemd/system/bookmanagerd.service';
  { Its launchd label (macOS). }
  SERVICE_LABEL = 'com.epubunum.bookmanagerd';
  { Its launchd daemon file (macOS). }
  SERVICE_PLIST = '/Library/LaunchDaemons/' + SERVICE_LABEL + '.plist';
  { Its log under the user's home (macOS). }
  SERVICE_LOG = 'Library/Logs/bookmanagerd.log';

{ The unit that runs AExe --server as AUser (with --config AConfig when
  not '').
  @param(AExe  this program, its whole path)
  @param(AUser  the user it runs as)
  @param(AConfig  the settings file, '' = the user's own)
  @returns(the unit's text) }
function ServiceUnitText(const AExe, AUser, AConfig: string): string;

{ The launchd daemon that runs AExe --server as AUser, whose home is
  AHome (with --config AConfig when not ''), logging to ALog.
  @param(AExe  this program, its whole path)
  @param(AUser  the user it runs as)
  @param(AHome  that user's home)
  @param(AConfig  the settings file, '' = the user's own)
  @param(ALog  the log file)
  @returns(the property list's text) }
function ServicePlistText(const AExe, AUser, AHome, AConfig, ALog: string): string;

{ Where the service's state is seen (a command, to print).
  @returns(the command) }
function ServiceStateCommand: string;

{ Installs, enables and starts the service. What happened, a line each;
  raises with the reason when it cannot.
  @param(AUser  the user it runs as ('' = sudo's own user))
  @param(AConfig  the settings file ('' = the user's own))
  @returns(what was done) }
function InstallService(const AUser, AConfig: string): string;

{ Stops, disables and removes the service. What happened.
  @returns(what was done) }
function UninstallService: string;

{ Whether the service is installed (its unit is there).
  @returns(the answer) }
function ServiceInstalled: Boolean;

{ The user the installed service runs as ('' = none installed).
  @returns(the user) }
function ServiceUser: string;

implementation

uses
  process {$ifdef linux}, BaseUnix, Unix{$endif} {$ifdef darwin}, BaseUnix{$endif};

// "Parameter not used" (5024) off: off Linux and macOS InstallService
// reads none of its parameters - the signature is every system's (delivery 34: the Mac's
// build said so). BELOW the last uses clause (zip 06).
{$warn 5024 off}

function ServiceInstalled: Boolean;
begin
  {$if defined(linux)}
  Result := FileExists(SERVICE_UNIT);
  {$elseif defined(darwin)}
  Result := FileExists(SERVICE_PLIST);
  {$else}
  Result := False;
  {$endif}
end;

function ServiceStateCommand: string;
begin
  {$ifdef darwin}
  Result := 'sudo launchctl print system/' + SERVICE_LABEL;
  {$else}
  Result := 'systemctl status ' + SERVICE_NAME;
  {$endif}
end;

{ The XML of a property list's string: &, < and > written out. }
function Xml(const AText: string): string;
begin
  Result := StringReplace(AText, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
end;

{ The XML of a property list's string back: &lt; &gt; &amp; read. }
function UnXml(const AText: string): string;
begin
  Result := StringReplace(AText, '&lt;', '<', [rfReplaceAll]);
  Result := StringReplace(Result, '&gt;', '>', [rfReplaceAll]);
  Result := StringReplace(Result, '&amp;', '&', [rfReplaceAll]);
end;

function ServiceUser: string;
var
  L: TStringList;
  {$ifdef darwin}
  P, Q: Integer;
  T: string;
  {$else}
  I: Integer;
  {$endif}
begin
  Result := '';
  if not ServiceInstalled then
    Exit;
  L := TStringList.Create;
  try
    try
      {$ifdef darwin}
      L.LoadFromFile(SERVICE_PLIST);
      {$else}
      L.LoadFromFile(SERVICE_UNIT);
      {$endif}
    except
      Exit;
    end;
    {$ifdef darwin}
    // <key>UserName</key> and the <string> after it
    T := L.Text;
    P := Pos('<key>UserName</key>', T);
    if P = 0 then
      Exit;
    Delete(T, 1, P);
    P := Pos('<string>', T);
    Q := Pos('</string>', T);
    if (P > 0) and (Q > P) then
      Result := UnXml(Trim(Copy(T, P + 8, Q - P - 8)));
    {$else}
    for I := 0 to L.Count - 1 do
      if Copy(Trim(L[I]), 1, 5) = 'User=' then
        Exit(Trim(Copy(Trim(L[I]), 6, MaxInt)));
    {$endif}
  finally
    L.Free;
  end;
end;

function ServicePlistText(const AExe, AUser, AHome, AConfig, ALog: string): string;
var
  Args: string;
begin
  Args := '    <string>' + Xml(AExe) + '</string>' + LineEnding + '    <string>--server</string>' + LineEnding;
  if AConfig <> '' then
    Args := Args + '    <string>--config</string>' + LineEnding + '    <string>' + Xml(AConfig) + '</string>' +
      LineEnding;
  Result :=
    '<?xml version="1.0" encoding="UTF-8"?>' + LineEnding +
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' +
    LineEnding +
    // (an XML comment may hold no "--": the options are named without it)
    '<!-- bookmanagerd as a launchd daemon, written by its install-service option' + LineEnding +
    '     (uninstall-service takes it away). Its settings are its user''s: change' + LineEnding +
    '     them as that user with the command line (nick, add-folder ...) while it runs. -->' + LineEnding +
    '<plist version="1.0">' + LineEnding +
    '<dict>' + LineEnding +
    '  <key>Label</key>' + LineEnding +
    '  <string>' + SERVICE_LABEL + '</string>' + LineEnding +
    '  <key>ProgramArguments</key>' + LineEnding +
    '  <array>' + LineEnding +
    Args +
    '  </array>' + LineEnding +
    '  <key>UserName</key>' + LineEnding +
    '  <string>' + Xml(AUser) + '</string>' + LineEnding +
    '  <key>EnvironmentVariables</key>' + LineEnding +
    '  <dict>' + LineEnding +
    '    <key>HOME</key>' + LineEnding +
    '    <string>' + Xml(AHome) + '</string>' + LineEnding +
    '  </dict>' + LineEnding +
    '  <key>WorkingDirectory</key>' + LineEnding +
    '  <string>' + Xml(AHome) + '</string>' + LineEnding +
    '  <key>RunAtLoad</key>' + LineEnding +
    '  <true/>' + LineEnding +
    '  <!-- running while the program is there: started when its disk is -->' + LineEnding +
    '  <key>KeepAlive</key>' + LineEnding +
    '  <dict>' + LineEnding +
    '    <key>PathState</key>' + LineEnding +
    '    <dict>' + LineEnding +
    '      <key>' + Xml(AExe) + '</key>' + LineEnding +
    '      <true/>' + LineEnding +
    '    </dict>' + LineEnding +
    '  </dict>' + LineEnding +
    '  <key>ThrottleInterval</key>' + LineEnding +
    '  <integer>10</integer>' + LineEnding +
    '  <!-- no resource limits, as an app: a server (left out, launchd stretched' + LineEnding +
    '       its timers - announcements every 4.3 s, not 2 - and limits its disk) -->' + LineEnding +
    '  <key>ProcessType</key>' + LineEnding +
    '  <string>Interactive</string>' + LineEnding +
    '  <key>StandardOutPath</key>' + LineEnding +
    '  <string>' + Xml(ALog) + '</string>' + LineEnding +
    '  <key>StandardErrorPath</key>' + LineEnding +
    '  <string>' + Xml(ALog) + '</string>' + LineEnding +
    '</dict>' + LineEnding +
    '</plist>' + LineEnding;
end;

function ServiceUnitText(const AExe, AUser, AConfig: string): string;
var
  Exec: string;
begin
  Exec := '"' + AExe + '" --server';
  if AConfig <> '' then
    Exec := Exec + ' --config "' + AConfig + '"';
  Result :=
    '# bookmanagerd as a service - written by bookmanagerd --install-service' + LineEnding +
    '# (bookmanagerd --uninstall-service takes it away). Its settings are' + LineEnding +
    '# ' + AUser + '''s: change them as ' + AUser + ' with bookmanagerd --nick ...' + LineEnding +
    '# while it runs. Its log: journalctl -u ' + SERVICE_NAME + ' -f' + LineEnding +
    LineEnding +
    '[Unit]' + LineEnding +
    'Description=BookManager without a window (epubunum)' + LineEnding +
    'After=network-online.target' + LineEnding +
    'Wants=network-online.target' + LineEnding +
    LineEnding +
    '[Service]' + LineEnding +
    'Type=simple' + LineEnding +
    'User=' + AUser + LineEnding +
    'ExecStart=' + Exec + LineEnding +
    'Restart=on-failure' + LineEnding +
    'RestartSec=5' + LineEnding +
    '# it only reads the books' + LineEnding +
    'ProtectSystem=full' + LineEnding +
    'NoNewPrivileges=true' + LineEnding +
    LineEnding +
    '[Install]' + LineEnding +
    'WantedBy=multi-user.target' + LineEnding;
end;

{$if defined(linux) or defined(darwin)}
{ Runs a command: True when it ended well; its output in AOutput - its
  error output too (delivery 44: launchctl says why on stderr, and the
  owner saw "launchctl bootstrap ...:" with nothing after it). }
function Run(const AExe: string; const AArgs: array of string; out AOutput: string): Boolean;
begin
  AOutput := '';
  try
    Result := RunCommand(AExe, AArgs, AOutput, [poStderrToOutPut]);
  except
    on E: Exception do
    begin
      AOutput := E.Message;
      Result := False;
    end;
  end;
  AOutput := Trim(AOutput);
end;
{$endif}

{$ifdef linux}
{ systemctl's whole path. }
function SystemCtl: string;
begin
  Result := '/usr/bin/systemctl';
  if not FileExists(Result) then
    Result := '/bin/systemctl';
end;

{ The checks both need: root, and systemd. }
procedure NeedRootAndSystemd;
begin
  if fpGetEUid <> 0 then
    raise Exception.Create('this needs root: run it with sudo');
  if not DirectoryExists('/run/systemd/system') then
    raise Exception.Create('this system does not run systemd: start bookmanagerd --server from its own ' +
      'start-up (an rc script, cron @reboot)');
end;

{ This program's whole path. }
function ThisProgram: string;
begin
  Result := fpReadLink('/proc/self/exe');
  if Result = '' then
    Result := ExpandFileName(ParamStr(0));
end;
{$endif}

{$ifdef darwin}
const
  { launchctl. }
  LAUNCHCTL = '/bin/launchctl';

{ Waits until launchd has no job of the label any more (10 s at most):
  bootout comes back before the job has gone, and a bootstrap at once is
  refused (delivery 44, seen). }
procedure WaitGone;
var
  I: Integer;
  Output: string;
begin
  for I := 1 to 40 do
  begin
    if not Run(LAUNCHCTL, ['print', 'system/' + SERVICE_LABEL], Output) then
      Exit;
    Sleep(250);
  end;
end;

{ The check both need: root. }
procedure NeedRoot;
begin
  if fpGetEUid <> 0 then
    raise Exception.Create('this needs root: run it with sudo');
end;

{ This program's whole path: as started (./bookmanagerd, a whole path), or
  found on the PATH. }
function ThisProgram: string;
begin
  Result := ExpandFileName(ParamStr(0));
  if not FileExists(Result) then
    Result := ExeSearch(ParamStr(0), GetEnvironmentVariable('PATH'));
  if Result = '' then
    Result := ExpandFileName(ParamStr(0));
end;

{ AUser's home, from the directory service ('/Users/<user>' when it does
  not say). }
function HomeOf(const AUser: string): string;
var
  Output: string;
  P: Integer;
begin
  Result := '/Users/' + AUser;
  // "NFSHomeDirectory: /Users/simon"
  if Run('/usr/bin/dscl', ['.', '-read', '/Users/' + AUser, 'NFSHomeDirectory'], Output) then
  begin
    P := Pos(':', Output);
    if (P > 0) and (Trim(Copy(Output, P + 1, MaxInt)) <> '') then
      Result := Trim(Copy(Output, P + 1, MaxInt));
  end;
end;

{ The log file made where it is not there yet - BY AUser, not by root
  (delivery 65): launchd writes to it as that user. Root made it, and then
  gave it to the user and set its mode by its NAME, in a folder that is the
  user's: a link put there under the log's name (--user NAME, another
  account) had root hand over whatever file the link led to. What the user
  makes for itself is the user's from its first byte, and a link is
  followed with the user's rights only. }
procedure MakeLog(const ALog, AUser: string);
var
  Output: string;
begin
  // (root may be anybody: sudo asks for nothing)
  Run('/usr/bin/sudo', ['-u', AUser, '/bin/mkdir', '-p', ExtractFileDir(ALog)], Output);
  Run('/usr/bin/sudo', ['-u', AUser, '/usr/bin/touch', ALog], Output);
end;
{$endif}

function InstallService(const AUser, AConfig: string): string;
{$ifdef linux}
var
  User, Output, Exe, Config: string;
  L: TStringList;
{$endif}
{$ifdef darwin}
var
  User, Output, Exe, Config, Home, Log: string;
  Tries: Integer;
  L: TStringList;
{$endif}
begin
  {$ifdef linux}
  NeedRootAndSystemd;
  User := Trim(AUser);
  if User = '' then
    User := GetEnvironmentVariable('SUDO_USER');
  if (User = '') or (User = 'root') then
    raise Exception.Create('say which user it runs as: --user NAME (not root - the server only reads the books)');
  if not Run('/usr/bin/id', ['-u', User], Output) then
    raise Exception.CreateFmt('there is no user %s', [User]);
  Exe := ThisProgram;
  Config := '';
  if AConfig <> '' then
    Config := ExpandFileName(AConfig);
  L := TStringList.Create;
  try
    L.Text := ServiceUnitText(Exe, User, Config);
    L.SaveToFile(SERVICE_UNIT);
  finally
    L.Free;
  end;
  Result := Format('wrote %s: %s --server as %s', [SERVICE_UNIT, Exe, User]) + LineEnding;
  if not Run(SystemCtl, ['daemon-reload'], Output) then
    raise Exception.Create('systemctl daemon-reload: ' + Output);
  if not Run(SystemCtl, ['enable', '--now', SERVICE_NAME], Output) then
    raise Exception.Create('systemctl enable --now ' + SERVICE_NAME + ': ' + Output);
  Result := Result +
    'started, and starts with the computer from now on' + LineEnding +
    'its state: systemctl status ' + SERVICE_NAME + ' - its log: journalctl -u ' + SERVICE_NAME + ' -f' +
    LineEnding +
    'its settings: as ' + User + ', bookmanagerd --show (changes reach it while it runs)' + LineEnding +
    'after building it again: sudo systemctl restart ' + SERVICE_NAME;
  {$endif}
  {$ifdef darwin}
  NeedRoot;
  User := Trim(AUser);
  if User = '' then
    User := GetEnvironmentVariable('SUDO_USER');
  if (User = '') or (User = 'root') then
    raise Exception.Create('say which user it runs as: --user NAME (not root - the server only reads the books)');
  if not Run('/usr/bin/id', ['-u', User], Output) then
    raise Exception.CreateFmt('there is no user %s', [User]);
  Home := HomeOf(User);
  Exe := ThisProgram;
  Config := '';
  if AConfig <> '' then
    Config := ExpandFileName(AConfig);
  Log := IncludeTrailingPathDelimiter(Home) + SERVICE_LOG;
  MakeLog(Log, User);
  // one that runs already (installed before) goes first - not loaded is
  // no error
  if FileExists(SERVICE_PLIST) then
  begin
    Run(LAUNCHCTL, ['bootout', 'system/' + SERVICE_LABEL], Output);
    WaitGone;
  end;
  L := TStringList.Create;
  try
    L.Text := ServicePlistText(Exe, User, Home, Config, Log);
    L.SaveToFile(SERVICE_PLIST);
  finally
    L.Free;
  end;
  // launchd takes a daemon's file only when root's and not writable by
  // others
  fpChown(SERVICE_PLIST, 0, 0);
  fpChmod(SERVICE_PLIST, &644);
  Result := Format('wrote %s: %s --server as %s', [SERVICE_PLIST, Exe, User]) + LineEnding;
  // a few tries: launchd may still be letting the old job go
  Tries := 1;
  while not Run(LAUNCHCTL, ['bootstrap', 'system', SERVICE_PLIST], Output) do
  begin
    if Tries >= 5 then
      raise Exception.Create('launchctl bootstrap system ' + SERVICE_PLIST + ': ' + Output);
    Inc(Tries);
    Sleep(1000);
  end;
  Result := Result +
    'started, and starts with the Mac from now on - with nobody logged in' + LineEnding +
    'its state: ' + ServiceStateCommand + ' - its log: tail -f ' + Log + LineEnding +
    'its settings: as ' + User + ', bookmanagerd --show (changes reach it while it runs)' + LineEnding +
    'after building it again: sudo launchctl kickstart -k system/' + SERVICE_LABEL;
  // an external disk is mounted at a login only, unless macOS is told
  if Copy(Exe, 1, 9) = '/Volumes/' then
    Result := Result + LineEnding +
      'the program is on ' + Copy(Exe, 1, Pos('/', Copy(Exe, 10, MaxInt)) + 9) + ': if that is an external ' +
      'disk, macOS mounts it only when someone logs in - unless told once: sudo defaults write ' +
      '/Library/Preferences/SystemConfiguration/autodiskmount AutomountDisksWithoutUserLogin -bool true ' +
      '(the server starts when the disk is there; the same goes for books on such a disk)';
  {$endif}
  {$if not defined(linux) and not defined(darwin)}
  Result := '';
  raise Exception.Create('--install-service is for Linux (systemd) and macOS (launchd) so far: start ' +
    'bookmanagerd --server from this system''s own start-up');
  {$endif}
end;

function UninstallService: string;
{$if defined(linux) or defined(darwin)}
var
  Output: string;
{$endif}
begin
  {$ifdef linux}
  NeedRootAndSystemd;
  if not FileExists(SERVICE_UNIT) then
    raise Exception.Create('there is no service to take away (' + SERVICE_UNIT + ' is not there)');
  // stopped and out of the boot - a unit already stopped is no error
  Run(SystemCtl, ['disable', '--now', SERVICE_NAME], Output);
  if not DeleteFile(SERVICE_UNIT) then
    raise Exception.Create('could not remove ' + SERVICE_UNIT);
  Run(SystemCtl, ['daemon-reload'], Output);
  Result := 'stopped, no longer started with the computer, and ' + SERVICE_UNIT + ' removed (the settings stay)';
  {$endif}
  {$ifdef darwin}
  NeedRoot;
  if not FileExists(SERVICE_PLIST) then
    raise Exception.Create('there is no service to take away (' + SERVICE_PLIST + ' is not there)');
  // stopped and out of launchd - one not loaded is no error
  Run(LAUNCHCTL, ['bootout', 'system/' + SERVICE_LABEL], Output);
  if not DeleteFile(SERVICE_PLIST) then
    raise Exception.Create('could not remove ' + SERVICE_PLIST);
  Result := 'stopped, no longer started with the Mac, and ' + SERVICE_PLIST + ' removed (the settings and the ' +
    'log stay)';
  {$endif}
  {$if not defined(linux) and not defined(darwin)}
  Result := '';
  raise Exception.Create('--uninstall-service is for Linux (systemd) and macOS (launchd) so far');
  {$endif}
end;

end.
