{ bookpanel - bookmanagerd at your fingertips: a Raspberry Pi (a Zero 2 W,
  a Pi 5) with one of Pimoroni's screens manages the server - the readers
  that ask to pair, the pairing code a reader asks the server for (shown
  here, as a BookManager with a window shows it), the paired devices, the
  library, pairing by the code on or off, the server's log.

  THE DISPLAY is looked for at every start (uPanelHw), and the program ends
  with "display not found" (exit 3) when there is no HyperPixel 4 (touch),
  no Display HAT Mini and no desktop to open a window on; exit 4 when
  another program has the HyperPixel and there is no desktop.

  Free Pascal, and nothing beyond what comes with it: the link is
  common/uLinkCommon.pas and admin/uAdminClient.pas (the admin program's
  own client, no LCL in it), the text is FreeType through fcl-image, the
  displays are the kernel's own interfaces (uPanelKernel). README.md beside
  this file has the rest.

  Built in panel/:   fpc -O2 -Fu../common -Fu../admin -FUlib bookpanel.lpr }
program bookpanel;

{$mode objfpc}{$H+}

uses
  cthreads, Classes, SysUtils, BaseUnix, termio, fpjson, uLinkCommon, uAdminClient, uPanelLink, uPanelHw,
  uPanelUi;

const
  { The exit codes: no display, a display another program has. }
  EXIT_NO_DISPLAY = 3;
  EXIT_DISPLAY_BUSY = 4;
  { Just after the system started (s up), no display is looked for again
    for this long (ms): its drivers may come after the service, which is
    not started again after exit 3 (delivery 64). }
  BOOT_UP_SECONDS = 120;
  BOOT_WAIT_MS = 20000;

  USAGE =
    'bookpanel - bookmanagerd on a Display HAT Mini or a HyperPixel 4 (Free Pascal)' + LineEnding +
    LineEnding +
    '  bookpanel                          run (as a service: install.sh)' + LineEnding +
    '  bookpanel --adopt [ADDRESS]        pair with a server on the network by its admin token' + LineEnding +
    '                                     (asked for, never shown); ADDRESS: its address, else the one heard' +
    LineEnding +
    '  bookpanel --check                  ask the server once and say how it is' + LineEnding +
    '  bookpanel --forget                 forget the pairing with the server' + LineEnding +
    'Kept in ~/.config/bookpanel/panel.json:' + LineEnding +
    '  --server local|auto|ADDRESS        where the server is' + LineEnding +
    '  --settings FILE                    the server''s settings (local)' + LineEnding +
    '  --display auto|hat|hyperpixel      looked for (auto), or taken as named' + LineEnding +
    '  --display desktop                  a desktop window, this time (not kept)' + LineEnding +
    '  --flip on|off                      the HAT turned the other way round' + LineEnding +
    '  --rotate 90|270                    the HyperPixel''s picture turned' + LineEnding +
    '  --touchrotate same|0|90|180|270    its touches' + LineEnding +
    '  --sleep SECONDS                    the screen off after that long untouched, 0 never (120)' + LineEnding +
    '  --led on|off                       the HAT''s LED used' + LineEnding +
    'Other:' + LineEnding +
    '  --state FILE                       the panel''s own settings file' + LineEnding +
    '  --sim [PNG]                        no display: the screen to PNG, keys a b x y (Y: Y held), q' + LineEnding +
    '  --sim-display hat|hyperpixel       which display --sim stands for' + LineEnding +
    '  --version';

var
  { Set by SIGTERM, SIGINT, SIGHUP and SIGQUIT: the loop ends, the screen
    goes dark. }
  GStop: Boolean = False;

  { Set by SIGUSR1: the screen written as a PNG at the next turn of the
    loop (TPanel.Grab - delivery 68), then cleared. }
  GGrab: Boolean = False;

{ SIGTERM / SIGINT / SIGHUP / SIGQUIT; SIGUSR1. }
procedure OnSignal(ASignal: cint); cdecl;
begin
  if ASignal = SIGUSR1 then
    GGrab := True
  else
    GStop := True;
end;

{ A line read from the terminal without showing it. }
function ReadSecret(const APrompt: string): string;
var
  Old, Quiet: Termios;
  Tty: Boolean;
begin
  Write(StdErr, APrompt);
  Flush(StdErr);
  Tty := (IsATTY(0) = 1) and (TCGetAttr(0, Old) = 0);
  if Tty then
  begin
    Quiet := Old;
    Quiet.c_lflag := Quiet.c_lflag and not ECHO;
    TCSetAttr(0, TCSANOW, Quiet);
  end;
  Result := '';
  if not EOF(Input) then
    ReadLn(Result);
  if Tty then
  begin
    TCSetAttr(0, TCSANOW, Old);
    WriteLn(StdErr);
  end;
  Result := Trim(Result);
end;

{ How long the system has been up, s (-1 = not known). }
function UpSeconds: Double;
var
  F: TextFile;
  Line: string;
  Sp: Integer;
begin
  Result := -1;
  try
    AssignFile(F, '/proc/uptime');
    Reset(F);
    try
      ReadLn(F, Line);
    finally
      CloseFile(F);
    end;
    Sp := Pos(' ', Line);
    if Sp > 0 then
      SetLength(Line, Sp - 1);
    Result := StrToFloatDef(Line, -1, DefaultFormatSettings);
  except
    Result := -1;
  end;
end;

{ How many items the array AName of AObject has (0 = none, or not an
  array). }
function ArrCount(AObject: TJSONObject; const AName: string): Integer;
var
  V: TJSONData;
begin
  Result := 0;
  V := AObject.Find(AName, jtArray);
  if V <> nil then
    Result := V.Count;
end;

{ Whether AValue is one of AOk; says so when not. }
function OneOf(const AOption, AValue: string; const AOk: array of string): Boolean;
var
  S: string;
begin
  for S in AOk do
    if S = AValue then
      Exit(True);
  WriteLn(StdErr, Format('bookpanel: %s %s - not one of its values (--help)', [AOption, AValue]));
  Result := False;
end;

var
  Opt: TStringList;
  I: Integer;
  A, Why, Token, Srv, Name, Kind, OwnId, Settings, StatePath, SimPng: string;
  Adopt, Check, Forget, Sim, Changed, Local: Boolean;
  AdoptAddress: string;
  State: TPanelState;
  Options: TDisplayOptions;
  SleepAfter: Integer;
  UseLed: Boolean;
  Client: TPanelClient;
  Remote: TRemoteClient;
  St: TJSONObject;
  Hw: TPanelDisplay;
  Script: TStringList;
  Panel: TPanel;
  Act: SigActionRec;
  Code: Integer;
  Started: QWord;
  Waited: Boolean;

  { A kept option, from the command line to the state. }
  procedure Keep(const AOption, AName: string; AKind: Char);
  var
    V: string;
  begin
    if Opt.IndexOfName(AOption) < 0 then
      Exit;
    V := Opt.Values[AOption];
    case AKind of
      'b': State.SetBool(AName, V = 'on');
      'i': State.SetInt(AName, StrToIntDef(V, 0));
    else
      State.SetText(AName, V);
    end;
    Changed := True;
  end;

  { Whether an option was given. }
  function Has(const AOption: string): Boolean;
  begin
    Result := Opt.IndexOfName(AOption) >= 0;
  end;

begin
  Opt := TStringList.Create;
  Adopt := False;
  Check := False;
  Forget := False;
  Sim := False;
  AdoptAddress := '';
  SimPng := '/tmp/bookpanel.png';
  I := 1;
  while I <= ParamCount do
  begin
    A := ParamStr(I);
    if (A = '-h') or (A = '--help') then
    begin
      WriteLn(USAGE);
      Halt(0);
    end
    else if A = '--version' then
    begin
      WriteLn('bookpanel ', PANEL_VERSION, ' (Free Pascal)');
      Halt(0);
    end
    else if A = '--adopt' then
    begin
      Adopt := True;
      if (I < ParamCount) and (Copy(ParamStr(I + 1), 1, 1) <> '-') then
      begin
        Inc(I);
        AdoptAddress := ParamStr(I);
      end;
    end
    else if A = '--check' then
      Check := True
    else if A = '--forget' then
      Forget := True
    else if A = '--sim' then
    begin
      Sim := True;
      if (I < ParamCount) and (Copy(ParamStr(I + 1), 1, 1) <> '-') then
      begin
        Inc(I);
        SimPng := ParamStr(I);
      end;
    end
    else if (A = '--server') or (A = '--settings') or (A = '--display') or (A = '--flip') or (A = '--rotate') or
      (A = '--touchrotate') or (A = '--sleep') or (A = '--led') or (A = '--state') or (A = '--sim-display') or
      (A = '--sim-script') or (A = '--sim-frames') then
    begin
      if I = ParamCount then
      begin
        WriteLn(StdErr, 'bookpanel: ', A, ' wants a value');
        Halt(2);
      end;
      Inc(I);
      Opt.Values[A] := ParamStr(I);
    end
    else
    begin
      WriteLn(StdErr, 'bookpanel: ', A, ' is not an option (--help)');
      Halt(2);
    end;
    Inc(I);
  end;
  if (Has('--display') and not OneOf('--display', Opt.Values['--display'], ['auto', 'hat', 'hyperpixel', 'desktop'])) or
    (Has('--flip') and not OneOf('--flip', Opt.Values['--flip'], ['on', 'off'])) or
    (Has('--led') and not OneOf('--led', Opt.Values['--led'], ['on', 'off'])) or
    (Has('--rotate') and not OneOf('--rotate', Opt.Values['--rotate'], ['90', '270'])) or
    (Has('--touchrotate') and not OneOf('--touchrotate', Opt.Values['--touchrotate'],
      ['same', '0', '90', '180', '270'])) or
    (Has('--sim-display') and not OneOf('--sim-display', Opt.Values['--sim-display'], ['hat', 'hyperpixel'])) or
    (Has('--sleep') and (StrToIntDef(Opt.Values['--sleep'], -1) < 0)) then
    Halt(2);

  if not LinkSelfTest(Why) then
  begin
    WriteLn(StdErr, 'bookpanel: the link''s hashes are wrong here (', Why, ') - nothing is sent');
    Halt(2);
  end;

  if Has('--state') then
    StatePath := Opt.Values['--state']
  else
    StatePath := ConfigPath('bookpanel/panel.json');
  State := TPanelState.Create(StatePath);
  Changed := False;
  Keep('--server', 'server', 's');
  Keep('--settings', 'settings', 's');
  // (a desktop window is for that run only: kept, the service - which has
  // no desktop - would look for one at its next start)
  if Opt.Values['--display'] <> 'desktop' then
    Keep('--display', 'display', 's');
  Keep('--flip', 'flip', 'b');
  Keep('--rotate', 'rotate', 'i');
  Keep('--touchrotate', 'touchrotate', 's');
  Keep('--sleep', 'sleep', 'i');
  Keep('--led', 'led', 'b');
  if Forget then
  begin
    State.Erase('token');
    State.Erase('serverId');
    Changed := True;
    WriteLn('the pairing is forgotten here (the server keeps it until it is ended there)');
  end;
  if Changed then
    try
      State.Save;
    except
      on E: Exception do
      begin
        WriteLn(StdErr, 'bookpanel: ', E.Message);
        Halt(1);
      end;
    end;

  Options.Display := State.Text('display');
  if Opt.Values['--display'] = 'desktop' then
    Options.Display := 'desktop';
  if Options.Display = '' then
    Options.Display := 'auto';
  Options.Flip := State.Bool('flip', False);
  Options.Rotate := State.Int('rotate', 90);
  Options.TouchRotate := State.Text('touchrotate');
  if Options.TouchRotate = '' then
    Options.TouchRotate := 'same';
  SleepAfter := State.Int('sleep', 120);
  UseLed := State.Bool('led', True);
  Settings := State.Text('settings');
  if Settings = '' then
    Settings := ConfigPath('bookmanagerd/bookmanagerd.json');

  if Adopt then
  begin
    Token := ReadSecret('The server''s admin token (bookmanagerd --admin-token shows it): ');
    if not LinkIsNonce(Token) then
    begin
      WriteLn(StdErr, 'that is not an admin token (32 hex digits)');
      Halt(1);
    end;
    Srv := State.Text('server');
    if (Srv = 'local') or ((AdoptAddress = '') and (Srv = '')) then
      State.SetText('server', 'auto');
    Remote := TRemoteClient.Create(State, PanelClientName);
    try
      try
        Name := Remote.Adopt(State, Token, AdoptAddress);
        WriteLn(Format('paired with %s (%s) - the panel manages it now', [Name, Remote.Where]));
      except
        on E: Exception do
        begin
          WriteLn(StdErr, 'not paired: ', E.Message);
          Halt(1);
        end;
      end;
    finally
      Remote.Free;
    end;
    Halt(0);
  end;

  if Check then
  begin
    Client := MakePanelClient(State, Settings, Kind, OwnId);
    try
      St := Client.Call('GET', '/admin/status');
      try
        WriteLn(Format('%s (%s) at %s, %s - %d books, %d paired, %d readers heard, pairing by the code %s',
          [NameOf(St), JStr(St, 'version'), Client.Where, Kind, JInt(St, 'books', 0),
          ArrCount(St, 'paired'), ArrCount(St, 'readers'),
          BoolToStr(JBool(St, 'codePairing', False), 'on', 'off')]));
      finally
        St.Free;
      end;
    except
      on E: EPanelNotPaired do
      begin
        WriteLn('not paired: ', E.Message);
        Halt(1);
      end;
      on E: Exception do
      begin
        WriteLn('not reached: ', E.Message);
        Halt(1);
      end;
    end;
    Halt(0);
  end;

  // the signals before the display is taken: one that comes while it is
  // being set up ends the program through Close and the display's own
  // ending (the HyperPixel's mode and backlight given back) - SIGHUP too, a
  // dropped ssh session (delivery 64: it killed the panel without them)
  FillChar(Act, SizeOf(Act), 0);
  Act.sa_handler := SigActionHandler(@OnSignal);
  FpSigAction(SIGTERM, @Act, nil);
  FpSigAction(SIGINT, @Act, nil);
  FpSigAction(SIGHUP, @Act, nil);
  FpSigAction(SIGQUIT, @Act, nil);
  // the screen to a PNG: pkill -USR1 -x bookpanel (delivery 68)
  FpSigAction(SIGUSR1, @Act, nil);
  FpSignal(SIGPIPE, SignalHandler(SIG_IGN));

  Hw := nil;
  try
    if Sim then
    begin
      Script := nil;
      if Has('--sim-script') then
      begin
        Script := TStringList.Create;
        Script.StrictDelimiter := True;
        Script.Delimiter := ',';
        Script.QuoteChar := #0;
        Script.DelimitedText := Opt.Values['--sim-script'];
      end;
      if Has('--sim-display') then
        Hw := MakeSimulation(SimPng, Script, Opt.Values['--sim-frames'], Opt.Values['--sim-display'])
      else
        Hw := MakeSimulation(SimPng, Script, Opt.Values['--sim-frames'], 'hat');
      Script.Free;
      if not Has('--sim-script') then
        WriteLn('bookpanel: the screen is in ', SimPng, '; keys a b x y (Y: Y held), q quits');
    end
    else
    begin
      Started := GetTickCount64;
      Waited := False;
      repeat
        try
          Hw := FindDisplay(Options);
        except
          on E: ENoDisplay do
          begin
            // just after the system started: its drivers may not be there
            // yet (the touch panel, spidev, DRM) - looked for again a while
            if GStop or (UpSeconds < 0) or (UpSeconds > BOOT_UP_SECONDS) or
              (GetTickCount64 - Started > BOOT_WAIT_MS) then
              raise;
            if not Waited then
            begin
              WriteLn('bookpanel: no display yet - the system has just started: looking again for up to ',
                BOOT_WAIT_MS div 1000, ' s');
              Flush(Output);
            end;
            Waited := True;
            Sleep(2000);
          end;
        end;
      until Hw <> nil;
    end;
  except
    on E: ENoDisplay do
    begin
      WriteLn(StdErr, 'bookpanel: display not found - no Display HAT Mini, HyperPixel 4 or desktop can be used ' +
        'here:' + LineEnding + '  ' + StringReplace(E.Message, LineEnding, LineEnding + '  ', [rfReplaceAll]));
      Halt(EXIT_NO_DISPLAY);
    end;
    on E: EDisplayBusy do
    begin
      WriteLn(StdErr, 'bookpanel: ', E.Message);
      Halt(EXIT_DISPLAY_BUSY);
    end;
    on E: Exception do
    begin
      WriteLn(StdErr, 'bookpanel: ', E.Message);
      Halt(1);
    end;
  end;
  if not Sim then
  begin
    Srv := State.Text('server');
    Local := (Srv = 'local') or ((Srv = '') and FileExists(Settings));
    if Local then
      WriteLn('bookpanel ', PANEL_VERSION, ' (Free Pascal): ', Hw.Name, ', the server on this computer')
    else
      WriteLn('bookpanel ', PANEL_VERSION, ' (Free Pascal): ', Hw.Name, ', the server over the network');
    Flush(Output);
  end;

  Code := 0;
  try
    Panel := TPanel.Create(Hw, State, Options, Settings, SleepAfter, UseLed, State.Text('buttons'));
    try
      try
        Panel.Loop(GStop, GGrab);
      except
        on E: ESimulationEnd do
          ;
        on E: EDisplayBusy do
        begin
          WriteLn(StdErr, 'bookpanel: ', E.Message);
          Code := EXIT_DISPLAY_BUSY;
        end;
      end;
      Panel.Close;
    finally
      Panel.Free;
    end;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, 'bookpanel: ', E.Message);
      Code := 1;
    end;
  end;
  Hw.Free;
  Flush(Output);
  // (the worker may be inside a call: it is not waited for)
  Halt(Code);
end.
