(* uService - bookmanagerd started with the computer (delivery 23).

  Linux (systemd): --install-service writes a unit to
  /etc/systemd/system/bookmanagerd.service - this program with --server,
  as the user named (sudo's own user when none is), restarted when it
  fails - enables it for the boot and starts it; --uninstall-service stops
  it, disables it and removes the unit. Both as root (sudo). The server's
  settings are its user's, as when that user runs bookmanagerd: the same
  file the command line changes. Other systems: not yet (a message). *)
unit uService;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  { The service's name (systemctl ... bookmanagerd). }
  SERVICE_NAME = 'bookmanagerd';
  { Its unit file. }
  SERVICE_UNIT = '/etc/systemd/system/bookmanagerd.service';

{ The unit that runs AExe --server as AUser (with --config AConfig when
  not '').
  @param(AExe  this program, its whole path)
  @param(AUser  the user it runs as)
  @param(AConfig  the settings file, '' = the user's own)
  @returns(the unit's text) }
function ServiceUnitText(const AExe, AUser, AConfig: string): string;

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
  process {$ifdef linux}, BaseUnix, Unix{$endif};

// "Parameter not used" (5024) off: off Linux InstallService reads none of
// its parameters - the signature is every system's (delivery 34: the Mac's
// build said so). BELOW the last uses clause (zip 06).
{$warn 5024 off}

function ServiceInstalled: Boolean;
begin
  {$ifdef linux}
  Result := FileExists(SERVICE_UNIT);
  {$else}
  Result := False;
  {$endif}
end;

function ServiceUser: string;
var
  L: TStringList;
  I: Integer;
begin
  Result := '';
  if not ServiceInstalled then
    Exit;
  L := TStringList.Create;
  try
    try
      L.LoadFromFile(SERVICE_UNIT);
    except
      Exit;
    end;
    for I := 0 to L.Count - 1 do
      if Copy(Trim(L[I]), 1, 5) = 'User=' then
        Exit(Trim(Copy(Trim(L[I]), 6, MaxInt)));
  finally
    L.Free;
  end;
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

{$ifdef linux}
{ Runs a command: True when it ended well; its output in AOutput. }
function Run(const AExe: string; const AArgs: array of string; out AOutput: string): Boolean;
begin
  AOutput := '';
  try
    Result := RunCommand(AExe, AArgs, AOutput);
  except
    on E: Exception do
    begin
      AOutput := E.Message;
      Result := False;
    end;
  end;
  AOutput := Trim(AOutput);
end;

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

function InstallService(const AUser, AConfig: string): string;
{$ifdef linux}
var
  User, Output, Exe, Config: string;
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
  {$else}
  Result := '';
  raise Exception.Create('--install-service is for Linux (systemd) so far: start bookmanagerd --server from ' +
    'this system''s own start-up');
  {$endif}
end;

function UninstallService: string;
{$ifdef linux}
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
  {$else}
  Result := '';
  raise Exception.Create('--uninstall-service is for Linux (systemd) so far');
  {$endif}
end;

end.
