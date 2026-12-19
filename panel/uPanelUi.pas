{ The panel's screens and its loop: what is drawn, what the four buttons
  (and the HyperPixel's touches) do, the calls to the server on a thread of
  their own (one at a time), the LED.

  The buttons by where they are, not by their letters:
      A (top left)      Up            X (top right)     OK / Open
      B (bottom left)   Down          Y (bottom right)  Back
  Y held 1 s: back to the start. Y at the start: the screen off.

  A call's answer is handled by the panel, never by the screen that asked
  (the screen may be gone by then): each call is a TPanelJob that says what
  is done with its answer. }
unit uPanelUi;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Contnrs, fpjson, uPanelGfx, uPanelHw, uPanelLink;

const
  { The panel's version: the build of the repository it came with. }
  PANEL_VERSION = '0.0.81';

type
  TPanel = class;

  { What is done with a call's answer. }
  TJobAction = (
    { nothing more than the state taken in }
    jaNone,
    { the server's state, asked every 2 s }
    jaPoll,
    { the books counted: a toast }
    jaRescanned,
    { a reader asked to pair: its code typed next (A1 its id, A2 its name) }
    jaCodeEntry,
    { a reader paired by its code: back, a toast (A2 its name) }
    jaReaderPaired,
    { a pairing ended: back, a toast (A2 its name) }
    jaUnpaired,
    { a code refused: a toast }
    jaRefused,
    { pairing by the code changed: a toast }
    jaCodePairing,
    { new lines of the log (Serial: the log screen's) }
    jaLog,
    { a code to join an account: shown (delivery 59) }
    jaSiteCode,
    { whether an account has the server yet: the join screen told }
    jaSiteCheck,
    { the account left: a toast }
    jaSiteLeft);

  { One call to the server, and what is done with its answer. }
  TPanelJob = class
  public
    { The call: method, path with its query, JSON body ('' = none), how
      long it may take (ms). }
    Method, Path, Body: string;
    Timeout: Integer;
    { A secret of the call ('' = none; delivery 65 - the code a reader
      shows): SealValue goes as the value SealName of the address - sealed,
      when the server is on another computer (TPanelClient.CallSealed). }
    SealName, SealValue: string;
    { The words shown while the user waits ('' = in the background). }
    Words: string;
    { What is done with the answer, with what. }
    Action: TJobAction;
    A1, A2: string;
    Serial: Integer;
    { The title an error is shown under ('' = 'Did not work'). }
    FailTitle: string;
    { The client it went to (set when queued). }
    Client: TPanelClient;
    { What came back: the answer (freed with the job), or why not. }
    Answer: TJSONObject;
    Failed, NotPaired: Boolean;
    Status: Integer;
    Why: string;
    { A call. }
    constructor Create(const AMethod, APath: string; AAction: TJobAction; const AWords: string = '');
    { Lets the answer go. }
    destructor Destroy; override;
  end;

  { One screen: a title, what the four buttons do, a body. }
  TScreen = class
  public
    { The title shown (default: the server's name). }
    function Title(APanel: TPanel): string; virtual;
    { What the buttons do ('' = nothing). }
    function Hints(APanel: TPanel): THints; virtual;
    { The body between ATop and ABottom. }
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); virtual;
    { A button by its role. Back goes back by default. }
    procedure Press(APanel: TPanel; ARole: TRole); virtual;
    { The server's state changed. }
    procedure Update(APanel: TPanel); virtual;
    { A touch at X, Y (the HyperPixel), in the screens' coordinates. }
    procedure Tap(APanel: TPanel; X, Y: Double); virtual;
  end;

  { The calls, one after another, on a thread of their own. }
  TWorker = class(TThread)
  private
    { The calls waiting, and those answered. }
    FLock: TCriticalSection;
    FWake: TEvent;
    FJobs, FDone: TFPList;
  protected
    { Runs the calls. }
    procedure Execute; override;
  public
    { Started. }
    constructor Create;
    { A call queued. }
    procedure Add(AJob: TPanelJob);
    { The next call answered (nil = none). }
    function TakeDone: TPanelJob;
  end;

  { The panel. }
  TPanel = class
  private
    FHw: TPanelDisplay;
    FState: TPanelState;
    FOptions: TDisplayOptions;
    FSettings: string;
    FSleepAfter: Integer;
    FUseLed: Boolean;
    { The client, and every one made (freed at the end: a call may still
      use an older one). }
    FClient: TPanelClient;
    FClients: TObjectList;
    { The state file as last read (FileStamp). }
    FStateStamp: string;
    { Looks at the server's state that failed one after another. }
    FFailures: Integer;
    FWorker: TWorker;
    { Screens taken off, freed at the next turn of the loop (a screen's own
      Press may take it off). }
    FDead: TObjectList;
    { Whether OfferSite has looked (once a run). }
    FSiteOffered: Boolean;
    FToastText: string;
    FToastColour: TRgb;
    FToastUntil, FGreenUntil: Double;
    FShownClient, FShownCode, FShownName: string;
    FPolling: Boolean;
    FScreenOn: Boolean;
    FLastInput: Double;
    FHeld: array[Char] of Double;
    FRepeat: array[Char] of Double;
    FHeldSet, FLongDone: TLetters;
    FLetter: array[TRole] of Char;
    FLastImage: TPanelImage;
    FLastExtra: string;
    FSerial: Integer;
    procedure MakeClient;
    procedure ReloadState;
    procedure Poll;
    procedure Done(AJob: TPanelJob);
    procedure TakeStatus(AStatus: TJSONObject);
    { A look at the server's state failed: counted; the offline screen
      after FAILS_OFFLINE in a row (delivery 64: the first one replaced
      every screen, and an HTTP error left the old state up, unsaid). }
    procedure PollFailed(AJob: TPanelJob);
    { The offline screen on top of the screens there (they stay: back
      when the server is), AWhy said on it. }
    procedure GoOffline(const AWhy: string; ANotPaired: Boolean);
    { The offline screens taken off. }
    procedure DropOffline;
    { The topmost screen of AClass taken off (not the start). }
    procedure DropTop(AClass: TClass);
    { The status line's words for a state not fresh ('' = it is). }
    function StaleText: string;
    { At the first state of the run: the Link site screen over the start
      when the server is in no account (delivery 70). }
    procedure OfferSite;
    procedure CheckCode;
    procedure ReadButtons;
    procedure DoRole(ARole: TRole);
    procedure LedNow(out R, G, B: Boolean);
    function Render(out AHints: THints): TPanelImage;
    function Hint(C: TPanelCanvas; ARole: TRole; const AWords: string; Y: Double; ARight: Boolean): Double;
    procedure StatusLine(C: TPanelCanvas; ALeft, ARight, Y: Double);
    procedure DrawBusy(C: TPanelCanvas);
    function RoleOf(ALetter: Char; out ARole: TRole): Boolean;
  public
    { The screens' fonts and scale. }
    Fonts: TPanelFonts;
    Scale: Integer;
    { The server's last state (owned), when it came. }
    Status: TJSONObject;
    StatusAt: Double;
    { What is wrong ('' = nothing); whether the panel is not paired. }
    Error: string;
    NotPaired: Boolean;
    { The screens, the start at the bottom. }
    Stack: TFPList;
    { A call the user waits for: its words ('' = none). }
    Busy: string;
    { The panel's own pairing id (remote only); what the client is. }
    OwnId, ClientKind: string;
    { The code the user hid: its client and code. }
    HiddenClient, HiddenCode: string;
    { Whether the screen is to be drawn again; when the next look is due. }
    Dirty: Boolean;
    NextPoll: Double;
    { On AHw, with AState (the panel owns neither), as AOptions says. }
    constructor Create(AHw: TPanelDisplay; AState: TPanelState; const AOptions: TDisplayOptions;
      const ASettings: string; ASleepAfter: Integer; AUseLed: Boolean; const AButtons: string);
    { Lets go of what it made. }
    destructor Destroy; override;
    { Until AStop is set (signals) or a simulation ends; AGrab set (SIGUSR1)
      writes the screen as a PNG (Grab) and is cleared. }
    procedure Loop(var AStop, AGrab: Boolean);
    { The screen as it is drawn now, as fpcReader's grab: logs/screen-
      YYYYMMDD-HHNNSS.png beside the program, else in
      ~/.local/state/bookpanel (delivery 69). }
    procedure Grab;
    { The screen dark, the LED off. }
    procedure Close;
    { The screen on top. }
    function Top: TScreen;
    { AScreen on top. }
    procedure Push(AScreen: TScreen);
    { Back one screen (never past the start). }
    procedure Pop;
    { Back to the start. }
    procedure Home;
    { A message to read. }
    procedure Message(const ATitle, AText: string);
    { A short note at the bottom. }
    procedure Toast(const AText: string; const AColour: TRgb);
    { The LED green a moment. }
    procedure FlashGreen;
    { The screen off (any button wakes it). }
    procedure SleepScreen;
    { The screen on. }
    procedure Wake;
    { The code screen again. }
    procedure ShowCode;
    { A call the user waits for (its words shown meanwhile). The panel
      owns AJob. }
    procedure Run(AJob: TPanelJob);
    { A call in the background. The panel owns AJob. }
    procedure Background(AJob: TPanelJob);
    { A number for a log screen's calls. }
    function NewSerial: Integer;
    { Where the server is looked for. }
    function Where: string;
  end;

{ The server's name as readers show it. }
function NameOf(AStatus: TJSONObject): string;

implementation

uses
  Math, uLinkCommon, uAdminClient, uPanelQr;

const
  { How often the server is asked how it is, s; while it is not reached. }
  POLL_SECONDS = 2.0;
  RETRY_SECONDS = 5.0;
  { Up and Down repeat when held: after, and every, s. }
  REPEAT_AFTER = 0.45;
  REPEAT_EVERY = 0.12;
  { How long a toast is shown, s. }
  TOAST_SECONDS = 3.0;
  { A row of a list. }
  ROW = 26;
  { How long a check of the join code may take, ms; how long after one
    that did not work the next waits, s (delivery 64). }
  CHECK_TIMEOUT = 8000;
  CHECK_AFTER_FAIL = 15.0;
  { The server's state this old (s, no call of the user's on its way):
    said in the status line. }
  STALE_SECONDS = 12.0;
  { Looks at the server's state that fail one after another before the
    offline screen is shown (one is shown at once while nothing has come
    yet; not paired at once too). }
  FAILS_OFFLINE = 3;
  { The link site as shown (its calls are the server's). }
  SITE_SHOWN = 'link.epubunum.com';
  { A QR code's light: white, not the text's grey. }
  C_WHITE: TRgb = (R: 255; G: 255; B: 255);

{ ---------------------------------------------------------------- helpers }

{ The buttons' words. }
function H(const AUp, ADown, AOk, ABack: string): THints;
begin
  Result[roUp] := AUp;
  Result[roDown] := ADown;
  Result[roOk] := AOk;
  Result[roBack] := ABack;
end;

function NameOf(AStatus: TJSONObject): string;
begin
  Result := JStr(AStatus, 'nick');
  if Result = '' then
    Result := JStr(AStatus, 'name');
  if Result = '' then
    Result := 'bookmanagerd';
end;

{ An array of a JSON object (nil = none). }
function JArr(AObject: TJSONObject; const AName: string): TJSONArray;
var
  V: TJSONData;
begin
  Result := nil;
  if AObject = nil then
    Exit;
  V := AObject.Find(AName, jtArray);
  if V <> nil then
    Result := TJSONArray(V);
end;

{ An object of a JSON object (nil = none). }
function JObj(AObject: TJSONObject; const AName: string): TJSONObject;
var
  V: TJSONData;
begin
  Result := nil;
  if AObject = nil then
    Exit;
  V := AObject.Find(AName, jtObject);
  if V <> nil then
    Result := TJSONObject(V);
end;

{ How many items an array of a JSON object has. }
function JCount(AObject: TJSONObject; const AName: string): Integer;
var
  A: TJSONArray;
begin
  A := JArr(AObject, AName);
  if A = nil then
    Result := 0
  else
    Result := A.Count;
end;

{ Item AIndex of an array of a JSON object, as an object (nil = none). }
function JItem(AObject: TJSONObject; const AName: string; AIndex: Integer): TJSONObject;
var
  A: TJSONArray;
begin
  Result := nil;
  A := JArr(AObject, AName);
  if (A <> nil) and (AIndex >= 0) and (AIndex < A.Count) and (A.Items[AIndex].JSONType = jtObject) then
    Result := A.Objects[AIndex];
end;

{ A number of a JSON object as text ('?' when none). }
function JNum(AObject: TJSONObject; const AName: string): string;
var
  V: TJSONData;
begin
  Result := '?';
  if AObject = nil then
    Exit;
  V := AObject.Find(AName, jtNumber);
  if V <> nil then
    Result := V.AsString;
end;

{ 1234567 -> '1.2 MB'. }
function HumanBytes(N: Double): string;
const
  UNITS: array[0..4] of string = ('bytes', 'kB', 'MB', 'GB', 'TB');
var
  U: Integer;
begin
  if N < 0 then
    Exit('?');
  for U := 0 to 4 do
  begin
    if (N < 1000) or (U = 4) then
    begin
      if U = 0 then
        Exit(Format('%d bytes', [Round(N)]));
      Exit(Format('%.1f %s', [N, UNITS[U]], DefaultFormatSettings));
    end;
    N := N / 1000;
  end;
  Result := '?';
end;

{ A span, short: '12 s', '5 min', '3 h 4 min', '2 d 3 h'. }
function HumanSeconds(S: Int64): string;
begin
  if S < 0 then
    Result := 'never'
  else if S < 60 then
    Result := Format('%d s', [S])
  else if S < 3600 then
    Result := Format('%d min', [S div 60])
  else if S < 86400 then
    Result := Format('%d h %d min', [S div 3600, S mod 3600 div 60])
  else
    Result := Format('%d d %d h', [S div 86400, S mod 86400 div 3600]);
end;

{ ---------------------------------------------------------------- TPanelJob }

constructor TPanelJob.Create(const AMethod, APath: string; AAction: TJobAction; const AWords: string);
begin
  inherited Create;
  Method := AMethod;
  Path := APath;
  Action := AAction;
  Words := AWords;
  Timeout := ADMIN_TIMEOUT;
end;

destructor TPanelJob.Destroy;
begin
  Answer.Free;
  inherited Destroy;
end;

{ ------------------------------------------------------------------ TWorker }

constructor TWorker.Create;
begin
  FLock := TCriticalSection.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FJobs := TFPList.Create;
  FDone := TFPList.Create;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TWorker.Add(AJob: TPanelJob);
begin
  FLock.Enter;
  try
    FJobs.Add(AJob);
  finally
    FLock.Leave;
  end;
  FWake.SetEvent;
end;

function TWorker.TakeDone: TPanelJob;
begin
  Result := nil;
  FLock.Enter;
  try
    if FDone.Count > 0 then
    begin
      Result := TPanelJob(FDone[0]);
      FDone.Delete(0);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TWorker.Execute;
var
  Job: TPanelJob;
begin
  while not Terminated do
  begin
    Job := nil;
    FLock.Enter;
    try
      if FJobs.Count > 0 then
      begin
        Job := TPanelJob(FJobs[0]);
        FJobs.Delete(0);
      end;
    finally
      FLock.Leave;
    end;
    if Job = nil then
    begin
      FWake.WaitFor(500);
      Continue;
    end;
    try
      if Job.SealName <> '' then
        Job.Answer := Job.Client.CallSealed(Job.Method, Job.Path, Job.SealName, Job.SealValue, Job.Timeout)
      else
        Job.Answer := Job.Client.Call(Job.Method, Job.Path, Job.Body, Job.Timeout);
    except
      on E: EPanelNotPaired do
      begin
        Job.Failed := True;
        Job.NotPaired := True;
        Job.Status := E.Status;
        Job.Why := E.Message;
      end;
      on E: EAdmin do
      begin
        Job.Failed := True;
        Job.Status := E.Status;
        Job.Why := E.Message;
      end;
      on E: Exception do
      begin
        Job.Failed := True;
        Job.Status := 0;
        Job.Why := E.Message;
      end;
    end;
    FLock.Enter;
    try
      FDone.Add(Job);
    finally
      FLock.Leave;
    end;
  end;
end;

{ ------------------------------------------------------------------ TScreen }

function TScreen.Title(APanel: TPanel): string;
begin
  Result := NameOf(APanel.Status);
end;

function TScreen.Hints(APanel: TPanel): THints;
begin
  Result := H('Up', 'Down', 'Open', 'Back');
end;

procedure TScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
begin
end;

procedure TScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole = roBack then
    APanel.Pop;
end;

procedure TScreen.Update(APanel: TPanel);
begin
end;

procedure TScreen.Tap(APanel: TPanel; X, Y: Double);
begin
end;

type
  { A row of a list: its words, its value, the value's colour; what it is
    ('' = only its place), so the row chosen stays chosen when rows come
    and go above it. }
  TRow = record
    Lbl, Value: string;
    Colour: TRgb;
    Key: string;
  end;
  TRows = array of TRow;

  { A line of a text: label ('' = the value over the whole width), value,
    colour. }
  TTextLine = record
    Lbl, Value: string;
    Colour: TRgb;
  end;
  TTextLines = array of TTextLine;

{ A row (AKey: what it is). }
function Row_(const ALbl, AValue: string; const AColour: TRgb; const AKey: string = ''): TRow;
begin
  Result.Lbl := ALbl;
  Result.Value := AValue;
  Result.Colour := AColour;
  Result.Key := AKey;
end;

{ A line. }
function Line_(const ALbl, AValue: string; const AColour: TRgb): TTextLine;
begin
  Result.Lbl := ALbl;
  Result.Value := AValue;
  Result.Colour := AColour;
end;

{ ARow added to ARows. }
procedure AddRow(var ARows: TRows; const ARow: TRow);
begin
  SetLength(ARows, Length(ARows) + 1);
  ARows[High(ARows)] := ARow;
end;

{ ALine added to ALines. }
procedure AddLine(var ALines: TTextLines; const ALine: TTextLine);
begin
  SetLength(ALines, Length(ALines) + 1);
  ALines[High(ALines)] := ALine;
end;

type
  { A list of rows; Up and Down move, OK opens. }
  TListScreen = class(TScreen)
  private
    { Where the rows were drawn, for a touch. }
    FTop: Double;
    FShown: Integer;
    { The key of the row chosen ('' = none known): Sel follows it. }
    FSelKey: string;
  protected
    { Sel moved to the row of the key chosen, when it is still there
      (delivery 64: rows coming and going above it moved the choice onto
      another row - OK then did that one). }
    procedure Follow(const ARows: TRows);
    { The key of the row now chosen kept. }
    procedure Remember(const ARows: TRows);
  public
    { The row chosen, the first shown. }
    Sel, First: Integer;
    constructor Create;
    { The rows. }
    function Rows(APanel: TPanel): TRows; virtual;
    { Shown when there are none. }
    function EmptyText(APanel: TPanel): string; virtual;
    { OK on row AIndex. }
    procedure Open(APanel: TPanel; AIndex: Integer); virtual;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Tap(APanel: TPanel; X, Y: Double); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

constructor TListScreen.Create;
begin
  inherited Create;
  FTop := -1;
  FShown := 1;
end;

function TListScreen.Rows(APanel: TPanel): TRows;
begin
  Result := nil;
end;

function TListScreen.EmptyText(APanel: TPanel): string;
begin
  Result := 'Nothing here.';
end;

procedure TListScreen.Open(APanel: TPanel; AIndex: Integer);
begin
end;

procedure TListScreen.Follow(const ARows: TRows);
var
  I: Integer;
begin
  if FSelKey = '' then
    Exit;
  for I := 0 to High(ARows) do
    if ARows[I].Key = FSelKey then
    begin
      Sel := I;
      Exit;
    end;
end;

procedure TListScreen.Remember(const ARows: TRows);
begin
  if (Sel >= 0) and (Sel <= High(ARows)) then
    FSelKey := ARows[Sel].Key;
end;

function TListScreen.Hints(APanel: TPanel): THints;
var
  N: Integer;
  RS: TRows;
begin
  RS := Rows(APanel);
  Follow(RS);
  N := Length(RS);
  Result := H('', '', '', 'Back');
  if N > 1 then
  begin
    Result[roUp] := 'Up';
    Result[roDown] := 'Down';
  end;
  if N > 0 then
    Result[roOk] := 'Open';
end;

procedure TListScreen.Press(APanel: TPanel; ARole: TRole);
var
  N: Integer;
  RS: TRows;
begin
  RS := Rows(APanel);
  Follow(RS);
  N := Length(RS);
  if (ARole = roUp) and (N > 0) then
  begin
    Sel := (Sel + N - 1) mod N;
    Remember(RS);
  end
  else if (ARole = roDown) and (N > 0) then
  begin
    Sel := (Sel + 1) mod N;
    Remember(RS);
  end
  else if (ARole = roOk) and (N > 0) then
    Open(APanel, Min(Sel, N - 1))
  else
    inherited Press(APanel, ARole);
end;

procedure TListScreen.Tap(APanel: TPanel; X, Y: Double);
var
  I: Integer;
  RS: TRows;
begin
  if (FTop < 0) or (Y < FTop) then
    Exit;
  RS := Rows(APanel);
  I := First + Trunc((Y - FTop) / ROW);
  if (I >= First) and (I < Min(Length(RS), First + FShown)) then
  begin
    Sel := I;
    Remember(RS);
    Open(APanel, I);
  end;
end;

procedure TListScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  RS: TRows;
  L: TStringList;
  Y, VW, HH, Bar, Pos_: Double;
  Shown, I: Integer;
  Colour: TRgb;
begin
  RS := Rows(APanel);
  if Length(RS) = 0 then
  begin
    Y := ATop + 8;
    L := WrapText(C, EmptyText(APanel), APanel.Fonts.Body, PANEL_WIDTH - 24);
    try
      for I := 0 to L.Count - 1 do
      begin
        C.Text(12, Y, L[I], APanel.Fonts.Body, C_DIM);
        Y := Y + 21;
      end;
    finally
      L.Free;
    end;
    Exit;
  end;
  Follow(RS);
  Sel := Max(0, Min(Sel, High(RS)));
  // (the row chosen gone: the one now in its place is the one chosen)
  Remember(RS);
  Shown := Max(1, Trunc((ABottom - ATop) / ROW));
  if Sel < First then
    First := Sel;
  if Sel >= First + Shown then
    First := Sel - Shown + 1;
  First := Max(0, Min(First, Length(RS) - Shown));
  FTop := ATop;
  FShown := Shown;
  Y := ATop;
  for I := First to Min(High(RS), First + Shown - 1) do
  begin
    if I = Sel then
      C.RoundedRectangle(4, Y, PANEL_WIDTH - 9, Y + ROW - 3, 6, @C_SELECT);
    if RS[I].Value = '' then
      VW := 0
    else
      VW := C.TextLength(RS[I].Value, APanel.Fonts.Value);
    C.Text(12, Y + 3, FitText(C, RS[I].Lbl, APanel.Fonts.Body, PANEL_WIDTH - 36 - VW), APanel.Fonts.Body, C_TEXT);
    if RS[I].Value <> '' then
    begin
      Colour := RS[I].Colour;
      if (I = Sel) and SameRgb(Colour, C_DIM) then
        Colour := C_TEXT;
      C.Text(PANEL_WIDTH - 16 - VW, Y + 4, RS[I].Value, APanel.Fonts.Value, Colour);
    end;
    Y := Y + ROW;
  end;
  if Length(RS) > Shown then
  begin
    HH := ABottom - ATop - 4;
    Bar := Max(12, Floor(HH * Shown / Length(RS)));
    Pos_ := ATop + 2 + Floor((HH - Bar) * First / Max(1, Length(RS) - Shown));
    C.RoundedRectangle(PANEL_WIDTH - 5, Pos_, PANEL_WIDTH - 2, Pos_ + Bar, 2, @C_DIM);
  end;
end;

type
  { Lines of text to read; Up and Down scroll. }
  TTextScreen = class(TScreen)
  protected
    FFirst, FCount, FShown: Integer;
  public
    constructor Create;
    { The lines. }
    function Lines(APanel: TPanel): TTextLines; virtual;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

constructor TTextScreen.Create;
begin
  inherited Create;
  FShown := 1;
end;

function TTextScreen.Lines(APanel: TPanel): TTextLines;
begin
  Result := nil;
end;

function TTextScreen.Hints(APanel: TPanel): THints;
begin
  if FCount > FShown then
    Result := H('Up', 'Down', '', 'Back')
  else
    Result := H('', '', '', 'Back');
end;

procedure TTextScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole = roUp then
    FFirst := Max(0, FFirst - 1)
  else if ARole = roDown then
    FFirst := Min(Max(0, FCount - FShown), FFirst + 1)
  else
    inherited Press(APanel, ARole);
end;

procedure TTextScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
type
  TOut = record
    Lbl, Value: string;
    Colour: TRgb;
    Cont: Boolean;
  end;
var
  Outs: array of TOut;
  L: TStringList;
  TL: TTextLine;
  K, I: Integer;
  Y: Double;

  procedure Add(const ALbl, AValue: string; const AColour: TRgb; ACont: Boolean);
  begin
    SetLength(Outs, Length(Outs) + 1);
    Outs[High(Outs)].Lbl := ALbl;
    Outs[High(Outs)].Value := AValue;
    Outs[High(Outs)].Colour := AColour;
    Outs[High(Outs)].Cont := ACont;
  end;

begin
  Outs := nil;
  for TL in Lines(APanel) do
  begin
    if TL.Lbl <> '' then
    begin
      L := WrapText(C, TL.Value, APanel.Fonts.Value, PANEL_WIDTH - 24 - 104);
      try
        if L.Count = 0 then
          L.Add('');
        Add(TL.Lbl, L[0], TL.Colour, False);
        for K := 1 to L.Count - 1 do
          Add('', L[K], TL.Colour, True);
      finally
        L.Free;
      end;
    end
    else
    begin
      L := WrapText(C, TL.Value, APanel.Fonts.Value, PANEL_WIDTH - 24);
      try
        for K := 0 to L.Count - 1 do
          Add('', L[K], TL.Colour, False);
      finally
        L.Free;
      end;
    end;
  end;
  FCount := Length(Outs);
  FShown := Max(1, Trunc((ABottom - ATop) / 21));
  FFirst := Min(FFirst, Max(0, FCount - FShown));
  Y := ATop + 2;
  for I := FFirst to Min(High(Outs), FFirst + FShown - 1) do
  begin
    if (Outs[I].Lbl <> '') or Outs[I].Cont then
    begin
      C.Text(12, Y, Outs[I].Lbl, APanel.Fonts.Small, C_DIM);
      C.Text(116, Y, Outs[I].Value, APanel.Fonts.Value, Outs[I].Colour);
    end
    else
      C.Text(12, Y, Outs[I].Value, APanel.Fonts.Value, Outs[I].Colour);
    Y := Y + 21;
  end;
end;

type
  { A question: OK yes (its call run), Back no. }
  TConfirmScreen = class(TScreen)
  private
    FQuestion, FText: string;
    FYes: TPanelJob;
  public
    { AQuestion as the title, AText beneath, AYes run when OK (owned). }
    constructor Create(const AQuestion, AText: string; AYes: TPanelJob);
    destructor Destroy; override;
    function Title(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

constructor TConfirmScreen.Create(const AQuestion, AText: string; AYes: TPanelJob);
begin
  inherited Create;
  FQuestion := AQuestion;
  FText := AText;
  FYes := AYes;
end;

destructor TConfirmScreen.Destroy;
begin
  FYes.Free;
  inherited Destroy;
end;

function TConfirmScreen.Title(APanel: TPanel): string;
begin
  Result := FQuestion;
end;

function TConfirmScreen.Hints(APanel: TPanel): THints;
begin
  Result := H('', '', 'Yes', 'No');
end;

procedure TConfirmScreen.Press(APanel: TPanel; ARole: TRole);
var
  Job: TPanelJob;
begin
  if ARole = roOk then
  begin
    Job := FYes;
    FYes := nil;
    APanel.Pop;
    APanel.Run(Job);
  end
  else if ARole = roBack then
    APanel.Pop;
end;

procedure TConfirmScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  L: TStringList;
  I: Integer;
  Y: Double;
begin
  Y := ATop + 6;
  L := WrapText(C, FText, APanel.Fonts.Body, PANEL_WIDTH - 24);
  try
    for I := 0 to L.Count - 1 do
    begin
      C.Text(12, Y, L[I], APanel.Fonts.Body, C_TEXT);
      Y := Y + 21;
    end;
  finally
    L.Free;
  end;
end;

type
  { Something to read: OK closes it. }
  TMessageScreen = class(TScreen)
  private
    FTitle, FText: string;
  public
    constructor Create(const ATitle, AText: string);
    function Title(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

constructor TMessageScreen.Create(const ATitle, AText: string);
begin
  inherited Create;
  FTitle := ATitle;
  FText := AText;
end;

function TMessageScreen.Title(APanel: TPanel): string;
begin
  Result := FTitle;
end;

function TMessageScreen.Hints(APanel: TPanel): THints;
begin
  Result := H('', '', 'OK', '');
end;

procedure TMessageScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole in [roOk, roBack] then
    APanel.Pop;
end;

procedure TMessageScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  L: TStringList;
  I: Integer;
  Y: Double;
begin
  Y := ATop + 4;
  L := WrapText(C, FText, APanel.Fonts.Body, PANEL_WIDTH - 24);
  try
    for I := 0 to Min(L.Count, Trunc((ABottom - ATop) / 21)) - 1 do
    begin
      C.Text(12, Y, L[I], APanel.Fonts.Body, C_TEXT);
      Y := Y + 21;
    end;
  finally
    L.Free;
  end;
end;

type
  { The code a reader asked the server for (6a), as a BookManager with a
    window shows it: typed on the reader. }
  TCodeScreen = class(TScreen)
  public
    Client, Name, Code: string;
    { The state's "pairing". }
    constructor Create(APairing: TJSONObject);
    function Title(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

constructor TCodeScreen.Create(APairing: TJSONObject);
begin
  inherited Create;
  Client := CleanId(JStr(APairing, 'client'));
  Name := JStr(APairing, 'name');
  if Name = '' then
    Name := 'A reader';
  Code := JStr(APairing, 'code');
end;

function TCodeScreen.Title(APanel: TPanel): string;
begin
  Result := 'Pairing code';
end;

function TCodeScreen.Hints(APanel: TPanel): THints;
begin
  Result := H('', '', 'Hide', 'Refuse');
end;

procedure TCodeScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole = roOk then
  begin
    APanel.HiddenClient := Client;
    APanel.HiddenCode := Code;
    APanel.Pop;
  end
  else if ARole = roBack then
    APanel.Push(TConfirmScreen.Create('Refuse the code?', Name + ' will not be paired by this code.',
      TPanelJob.Create('POST', '/admin/pair/refuse', jaRefused, 'Refusing...')));
end;

procedure TCodeScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  S: string;
  CW: Double;
  Left: Int64;
begin
  C.Text(12, ATop, FitText(C, Name + ' asks to pair.', APanel.Fonts.Body, PANEL_WIDTH - 24), APanel.Fonts.Body,
    C_TEXT);
  C.Text(12, ATop + 22, 'Type this code on it:', APanel.Fonts.Body, C_DIM);
  if Length(Code) = 6 then
    S := Copy(Code, 1, 3) + ' ' + Copy(Code, 4, 3)
  else
    S := Code;
  CW := C.TextLength(S, APanel.Fonts.Code);
  C.RoundedRectangle(16, ATop + 50, PANEL_WIDTH - 16, ATop + 120, 10, @C_PANEL);
  C.Text((PANEL_WIDTH - CW) / 2, ATop + 54, S, APanel.Fonts.Code, C_AMBER);
  Left := JInt(JObj(APanel.Status, 'pairing'), 'seconds', 0) - Trunc(Monotonic - APanel.StatusAt);
  if Left > 0 then
    C.Text(12, ATop + 128, Format('%d s left', [Left]), APanel.Fonts.Small, C_DIM);
end;

type
  { The six digits a reader shows, typed with Up and Down (or touched). }
  TCodeEntryScreen = class(TScreen)
  private
    FRid, FName: string;
    FDigits: array[0..5] of Integer;
    FPos: Integer;
  public
    { For the reader ARid, called AName. }
    constructor Create(const ARid, AName: string);
    function Title(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Tap(APanel: TPanel; X, Y: Double); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

const
  { The code's boxes. }
  BOX = 40;
  GAP = 8;
  BOX_X0 = (PANEL_WIDTH - (6 * BOX + 5 * GAP + 10)) div 2;

constructor TCodeEntryScreen.Create(const ARid, AName: string);
begin
  inherited Create;
  FRid := ARid;
  FName := AName;
end;

function TCodeEntryScreen.Title(APanel: TPanel): string;
begin
  Result := 'Type the reader''s code';
end;

function TCodeEntryScreen.Hints(APanel: TPanel): THints;
begin
  Result := H('+1', '-1', 'Next', 'Prev');
  if FPos = 5 then
    Result[roOk] := 'Send';
  if FPos = 0 then
    Result[roBack] := 'Cancel';
end;

procedure TCodeEntryScreen.Press(APanel: TPanel; ARole: TRole);
var
  Code: string;
  I: Integer;
  Job: TPanelJob;
begin
  case ARole of
    roUp: FDigits[FPos] := (FDigits[FPos] + 1) mod 10;
    roDown: FDigits[FPos] := (FDigits[FPos] + 9) mod 10;
    roOk:
      if FPos < 5 then
        Inc(FPos)
      else
      begin
        Code := '';
        for I := 0 to 5 do
          Code := Code + IntToStr(FDigits[I]);
        // (the code is the job's secret: sealed on its way to a server on
        // another computer - delivery 65)
        Job := TPanelJob.Create('POST', '/admin/reader/confirm?id=' + UrlEncode(FRid), jaReaderPaired,
          'Sending the code to ' + FName + '...');
        Job.SealName := 'code';
        Job.SealValue := Code;
        Job.A2 := FName;
        Job.Timeout := ADMIN_TIMEOUT_READER;
        Job.FailTitle := 'Not paired';
        APanel.Run(Job);
      end;
    roBack:
      if FPos > 0 then
        Dec(FPos)
      else
        APanel.Pop;
  end;
end;

procedure TCodeEntryScreen.Tap(APanel: TPanel; X, Y: Double);
var
  I, Left: Integer;
begin
  if (Y < 100) or (Y > 156) then
    Exit;
  for I := 0 to 5 do
  begin
    Left := BOX_X0 + I * (BOX + GAP);
    if I >= 3 then
      Inc(Left, 10);
    if (X >= Left) and (X <= Left + BOX) then
    begin
      if I = FPos then
        FDigits[I] := (FDigits[I] + 1) mod 10
      else
        FPos := I;
      Exit;
    end;
  end;
end;

procedure TCodeEntryScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  I: Integer;
  X, Y, TW: Double;
  T: string;
  Colour: TRgb;
begin
  C.Text(12, ATop + 2, FitText(C, 'The code ' + FName + ' shows:', APanel.Fonts.Body, PANEL_WIDTH - 24),
    APanel.Fonts.Body, C_DIM);
  Y := ATop + 44;
  for I := 0 to 5 do
  begin
    X := BOX_X0 + I * (BOX + GAP);
    if I >= 3 then
      X := X + 10;
    if I = FPos then
      C.RoundedRectangle(X, Y, X + BOX, Y + 56, 7, @C_SELECT, @C_ACCENT, 2)
    else
      C.RoundedRectangle(X, Y, X + BOX, Y + 56, 7, @C_PANEL);
    T := IntToStr(FDigits[I]);
    TW := C.TextLength(T, APanel.Fonts.Digit);
    if I <= FPos then
      Colour := C_TEXT
    else
      Colour := C_DIM;
    C.Text(X + (BOX - TW) / 2, Y + 8, T, APanel.Fonts.Digit, Colour);
  end;
  C.Text(12, Y + 72, Format('Digit %d of 6', [FPos + 1]), APanel.Fonts.Small, C_DIM);
end;

type
  { The readers whose link panel is open now: they show a code. }
  TReadersScreen = class(TListScreen)
  public
    function Title(APanel: TPanel): string; override;
    function Rows(APanel: TPanel): TRows; override;
    function EmptyText(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Open(APanel: TPanel; AIndex: Integer); override;
  end;

function TReadersScreen.Title(APanel: TPanel): string;
begin
  Result := 'Readers asking to pair';
end;

function TReadersScreen.Rows(APanel: TPanel): TRows;
var
  I: Integer;
  R: TJSONObject;
  N, V: string;
begin
  Result := nil;
  for I := 0 to JCount(APanel.Status, 'readers') - 1 do
  begin
    R := JItem(APanel.Status, 'readers', I);
    N := JStr(R, 'name');
    if N = '' then
      N := JStr(R, 'id', '?');
    if JBool(R, 'paired', False) then
      V := 'paired'
    else
      V := '';
    AddRow(Result, Row_(N, V, C_GREEN, 'reader:' + JStr(R, 'id')));
  end;
end;

function TReadersScreen.EmptyText(APanel: TPanel): string;
begin
  Result := 'No reader is asking to pair. Open a reader''s link panel ("Get books from BookManager") and it appears here.';
end;

function TReadersScreen.Hints(APanel: TPanel): THints;
begin
  Result := inherited Hints(APanel);
  if Result[roOk] <> '' then
    Result[roOk] := 'Pair';
end;

procedure TReadersScreen.Open(APanel: TPanel; AIndex: Integer);
var
  R: TJSONObject;
  Job: TPanelJob;
  Rid, Name: string;
begin
  R := JItem(APanel.Status, 'readers', AIndex);
  Rid := JStr(R, 'id');
  Name := JStr(R, 'name');
  if Name = '' then
    Name := Rid;
  Job := TPanelJob.Create('POST', '/admin/reader/pair?id=' + UrlEncode(Rid), jaCodeEntry,
    'Asking ' + Name + ' to pair...');
  Job.A1 := Rid;
  Job.A2 := Name;
  Job.Timeout := ADMIN_TIMEOUT_READER;
  APanel.Run(Job);
end;

type
  { One pairing, and ending it. }
  TPairingScreen = class(TTextScreen)
  private
    FPid: string;
    { Its entry in the state (nil = gone). }
    function Pairing(APanel: TPanel): TJSONObject;
    { Whether it is the panel's own. }
    function Mine(APanel: TPanel): Boolean;
  public
    constructor Create(const APid: string);
    function Title(APanel: TPanel): string; override;
    function Lines(APanel: TPanel): TTextLines; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
  end;

constructor TPairingScreen.Create(const APid: string);
begin
  inherited Create;
  FPid := APid;
end;

function TPairingScreen.Pairing(APanel: TPanel): TJSONObject;
var
  I: Integer;
  P: TJSONObject;
begin
  Result := nil;
  for I := 0 to JCount(APanel.Status, 'paired') - 1 do
  begin
    P := JItem(APanel.Status, 'paired', I);
    if CleanId(JStr(P, 'id')) = FPid then
      Exit(P);
  end;
end;

function TPairingScreen.Mine(APanel: TPanel): Boolean;
begin
  Result := (APanel.OwnId <> '') and (FPid = APanel.OwnId);
end;

function TPairingScreen.Title(APanel: TPanel): string;
begin
  Result := 'Paired device';
end;

function TPairingScreen.Lines(APanel: TPanel): TTextLines;
var
  P: TJSONObject;
  Idle: Int64;
  Since, Role, Last, From: string;
begin
  Result := nil;
  P := Pairing(APanel);
  if P = nil then
  begin
    AddLine(Result, Line_('', 'It is no longer paired.', C_DIM));
    Exit;
  end;
  Idle := JInt(P, 'idle', -1);
  Since := StringReplace(JStr(P, 'since'), 'T', ' ', []);
  if (Since <> '') and (Since[Length(Since)] = 'Z') then
    SetLength(Since, Length(Since) - 1);
  Role := JStr(P, 'role');
  if Mine(APanel) then
    Role := Role + ' (this panel)';
  if Idle < 0 then
    Last := 'none since the start'
  else
    Last := HumanSeconds(Idle) + ' ago';
  From := JStr(P, 'from');
  if From = '' then
    From := '-';
  AddLine(Result, Line_('Name', JStr(P, 'name'), C_TEXT));
  AddLine(Result, Line_('Role', Role, C_TEXT));
  AddLine(Result, Line_('Paired by', JStr(P, 'how'), C_TEXT));
  AddLine(Result, Line_('Since', Copy(Since, 1, 16), C_TEXT));
  AddLine(Result, Line_('Last call', Last, C_TEXT));
  AddLine(Result, Line_('From', From, C_TEXT));
end;

function TPairingScreen.Hints(APanel: TPanel): THints;
begin
  Result := inherited Hints(APanel);
  if (Pairing(APanel) <> nil) and not Mine(APanel) then
    Result[roOk] := 'End it'
  else
    Result[roOk] := '';
end;

procedure TPairingScreen.Press(APanel: TPanel; ARole: TRole);
var
  P: TJSONObject;
  Name: string;
  Job: TPanelJob;
begin
  P := Pairing(APanel);
  if (ARole = roOk) and (P <> nil) and not Mine(APanel) then
  begin
    Name := JStr(P, 'name');
    if Name = '' then
      Name := FPid;
    Job := TPanelJob.Create('POST', '/admin/unpair?id=' + UrlEncode(FPid), jaUnpaired, 'Ending the pairing...');
    Job.A2 := Name;
    APanel.Push(TConfirmScreen.Create('End the pairing?', Name +
      ' will have to pair again to read books from the server.', Job));
    Exit;
  end;
  inherited Press(APanel, ARole);
end;

type
  { Who is paired with the server. }
  TPairedScreen = class(TListScreen)
  public
    function Title(APanel: TPanel): string; override;
    function Rows(APanel: TPanel): TRows; override;
    function EmptyText(APanel: TPanel): string; override;
    procedure Open(APanel: TPanel; AIndex: Integer); override;
  end;

function TPairedScreen.Title(APanel: TPanel): string;
begin
  Result := 'Paired devices';
end;

function TPairedScreen.Rows(APanel: TPanel): TRows;
var
  I: Integer;
  P: TJSONObject;
  N, V: string;
  Colour: TRgb;
begin
  Result := nil;
  for I := 0 to JCount(APanel.Status, 'paired') - 1 do
  begin
    P := JItem(APanel.Status, 'paired', I);
    N := JStr(P, 'name');
    if N = '' then
      N := JStr(P, 'id', '?');
    if (APanel.OwnId <> '') and (CleanId(JStr(P, 'id')) = APanel.OwnId) then
      V := 'this panel'
    else
      V := JStr(P, 'role');
    if JStr(P, 'role') = 'admin' then
      Colour := C_ACCENT
    else
      Colour := C_DIM;
    AddRow(Result, Row_(N, V, Colour, 'pairing:' + JStr(P, 'id')));
  end;
end;

function TPairedScreen.EmptyText(APanel: TPanel): string;
begin
  Result := 'Nothing is paired yet. Readers asking to pair lists the readers that can be.';
end;

procedure TPairedScreen.Open(APanel: TPanel; AIndex: Integer);
begin
  APanel.Push(TPairingScreen.Create(CleanId(JStr(JItem(APanel.Status, 'paired', AIndex), 'id'))));
end;

type
  { The book folders, and looking through them again. }
  TLibraryScreen = class(TTextScreen)
  public
    function Title(APanel: TPanel): string; override;
    function Lines(APanel: TPanel): TTextLines; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
  end;

function TLibraryScreen.Title(APanel: TPanel): string;
begin
  Result := 'Library';
end;

function TLibraryScreen.Lines(APanel: TPanel): TTextLines;
var
  I: Integer;
  F: TJSONObject;
begin
  Result := nil;
  AddLine(Result, Line_('Books', JNum(APanel.Status, 'books') + ' (' +
    HumanBytes(JInt(APanel.Status, 'bytes', -1)) + ')', C_TEXT));
  // (a server before 81 says none)
  if JInt(APanel.Status, 'audiobooks', 0) > 0 then
    AddLine(Result, Line_('Audiobooks', JNum(APanel.Status, 'audiobooks') + ' of them', C_TEXT));
  if JCount(APanel.Status, 'folders') = 0 then
    AddLine(Result, Line_('', 'No book folder yet: bookmanagerd --add-folder, or the admin program.', C_AMBER));
  for I := 0 to JCount(APanel.Status, 'folders') - 1 do
  begin
    F := JItem(APanel.Status, 'folders', I);
    AddLine(Result, Line_('', JStr(F, 'path'), C_TEXT));
    if not JBool(F, 'exists', False) then
      AddLine(Result, Line_('', '    not there', C_RED))
    else if JInt(F, 'free', -1) >= 0 then
      AddLine(Result, Line_('', '    ' + HumanBytes(JInt(F, 'free', -1)) + ' free', C_DIM));
  end;
end;

function TLibraryScreen.Hints(APanel: TPanel): THints;
begin
  Result := inherited Hints(APanel);
  Result[roOk] := 'Rescan';
end;

procedure TLibraryScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole = roOk then
    APanel.Run(TPanelJob.Create('POST', '/admin/rescan', jaRescanned, 'Looking through the folders...'))
  else
    inherited Press(APanel, ARole);
end;

type
  { The server itself. }
  TServerScreen = class(TTextScreen)
  public
    function Title(APanel: TPanel): string; override;
    function Lines(APanel: TPanel): TTextLines; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
  end;

  { The server's place at the link site: in an account or not; Join (a
    code shown) or Leave (delivery 59). }
  TSiteScreen = class(TTextScreen)
  public
    function Title(APanel: TPanel): string; override;
    function Lines(APanel: TPanel): TTextLines; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
  end;

  { A code from the link site, shown with its QR code, for the owner of
    an account to type there, signed in; closes itself when the server is
    in the account. }
  TJoinScreen = class(TScreen)
  private
    { The code as shown ('ABCD-EFGH'), the site to sign in at. }
    FCode, FSite: string;
    { The QR code of the site's url with the code in it; whether made. }
    FQr: TQrCode;
    FHasQr: Boolean;
    { When the code runs out, how often the site is asked. }
    FUntil, FInterval: Double;
  public
    { A check is on its way; why the last one did not work ('' = it did);
      when the last was asked or answered (the next waits from then). }
    Checking: Boolean;
    Why: string;
    Asked: Double;
    { From /admin/site/code's answer. }
    constructor Create(AAnswer: TJSONObject);
    function Title(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Update(APanel: TPanel); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
    { Whether the code has run out. }
    function Expired: Boolean;
  end;

{ The call for a code to join an account. }
function JoinCodeJob: TPanelJob;
begin
  Result := TPanelJob.Create('POST', '/admin/site/code', jaSiteCode, 'Asking the link site for a code...');
  Result.Timeout := ADMIN_TIMEOUT_SITE;
  Result.FailTitle := 'No code';
end;

function TServerScreen.Title(APanel: TPanel): string;
begin
  Result := 'Server';
end;

function TServerScreen.Lines(APanel: TPanel): TTextLines;
var
  S, Site: TJSONObject;
  Account, Nick: string;
  Colour: TRgb;
begin
  Result := nil;
  S := APanel.Status;
  Site := JObj(S, 'site');
  if JBool(Site, 'claimed', False) then
    Account := 'in an account'
  else if JBool(Site, 'registered', False) then
    Account := 'known, in no account'
  else
    Account := 'in no account';
  Nick := JStr(S, 'nick');
  if Nick = '' then
    Nick := '(its name)';
  AddLine(Result, Line_('Name', JStr(S, 'name'), C_TEXT));
  AddLine(Result, Line_('Shown as', Nick, C_TEXT));
  AddLine(Result, Line_('Version', JStr(S, 'version'), C_TEXT));
  AddLine(Result, Line_('Address', JStr(S, 'address', '?') + ':' + JNum(S, 'port'), C_TEXT));
  AddLine(Result, Line_('Up for', HumanSeconds(JInt(S, 'uptime', 0)), C_TEXT));
  AddLine(Result, Line_('System', JStr(S, 'os'), C_TEXT));
  if JBool(Site, 'claimed', False) then
    Colour := C_TEXT
  else
    Colour := C_AMBER;
  AddLine(Result, Line_('Link site', Account, Colour));
  if JBool(S, 'hearing', False) then
    AddLine(Result, Line_('Readers', 'heard', C_TEXT))
  else
    AddLine(Result, Line_('Readers', 'NOT heard (UDP 47820)', C_RED));
  AddLine(Result, Line_('Panel', PANEL_VERSION + ' (Free Pascal), ' + APanel.ClientKind, C_DIM));
end;

function TServerScreen.Hints(APanel: TPanel): THints;
begin
  Result := inherited Hints(APanel);
  Result[roOk] := 'Link site';
end;

procedure TServerScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole = roOk then
    APanel.Push(TSiteScreen.Create)
  else
    inherited Press(APanel, ARole);
end;

function TSiteScreen.Title(APanel: TPanel): string;
begin
  Result := 'Link site';
end;

function TSiteScreen.Lines(APanel: TPanel): TTextLines;
var
  Site: TJSONObject;
begin
  Result := nil;
  Site := JObj(APanel.Status, 'site');
  if JBool(Site, 'claimed', False) then
  begin
    AddLine(Result, Line_('Account', 'joined', C_GREEN));
    AddLine(Result, Line_('Site', SITE_SHOWN, C_TEXT));
    AddLine(Result, Line_('', 'Readers signed in to the same account pair with this server by themselves, ' +
      'no code typed. Leave, and it may join another account.', C_DIM));
  end
  else
  begin
    AddLine(Result, Line_('Account', 'none', C_AMBER));
    AddLine(Result, Line_('Site', SITE_SHOWN, C_TEXT));
    AddLine(Result, Line_('', 'Join: a code is shown here. Sign in at ' + SITE_SHOWN + ' on a phone or ' +
      'computer and type it (or scan its QR code). The account''s readers then pair by themselves.', C_DIM));
  end;
end;

function TSiteScreen.Hints(APanel: TPanel): THints;
begin
  Result := inherited Hints(APanel);
  if JBool(JObj(APanel.Status, 'site'), 'claimed', False) then
    Result[roOk] := 'Leave'
  else
    Result[roOk] := 'Join';
end;

procedure TSiteScreen.Press(APanel: TPanel; ARole: TRole);
var
  Job: TPanelJob;
begin
  if ARole <> roOk then
  begin
    inherited Press(APanel, ARole);
    Exit;
  end;
  if JBool(JObj(APanel.Status, 'site'), 'claimed', False) then
  begin
    Job := TPanelJob.Create('POST', '/admin/site/leave', jaSiteLeft, 'Leaving the account...');
    Job.Timeout := ADMIN_TIMEOUT_SITE;
    APanel.Push(TConfirmScreen.Create('Leave the account?', 'Readers paired already stay paired. Others ' +
      'of the account no longer pair by themselves, until this server joins an account again.', Job));
  end
  else
    APanel.Run(JoinCodeJob);
end;

constructor TJoinScreen.Create(AAnswer: TJSONObject);
var
  Url: string;
begin
  inherited Create;
  FCode := JStr(AAnswer, 'code');
  FSite := JStr(AAnswer, 'site', SITE_SHOWN);
  Url := JStr(AAnswer, 'url');
  FHasQr := (Url <> '') and QrEncode(Url, FQr);
  FUntil := Monotonic + JInt(AAnswer, 'expiresIn', 600);
  FInterval := Max(2, JInt(AAnswer, 'interval', 5));
  Asked := Monotonic;
end;

function TJoinScreen.Title(APanel: TPanel): string;
begin
  Result := 'Join an account';
end;

function TJoinScreen.Expired: Boolean;
begin
  Result := Monotonic >= FUntil;
end;

function TJoinScreen.Hints(APanel: TPanel): THints;
begin
  if Expired then
    Result := H('', '', 'New code', 'Back')
  else
    Result := H('', '', '', 'Back');
end;

procedure TJoinScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if (ARole = roOk) and Expired then
  begin
    APanel.Pop;
    APanel.Run(JoinCodeJob);
  end
  else if ARole = roBack then
    APanel.Pop;
end;

procedure TJoinScreen.Update(APanel: TPanel);
var
  Job: TPanelJob;
  Wait: Double;
begin
  if JBool(JObj(APanel.Status, 'site'), 'claimed', False) then
  begin
    // typed on the site: done (when another screen is on top, at the
    // next state after it is gone)
    if APanel.Top <> Self then
      Exit;
    APanel.Pop;
    // and the Link site screen under it (delivery 70): the start, which
    // says "joined" now
    if APanel.Top is TSiteScreen then
      APanel.Pop;
    APanel.Toast('Joined the account', C_GREEN);
    APanel.FlashGreen;
    Exit;
  end;
  // after a check that did not work, a longer wait: the site is slow or
  // not reached, and the server's state waits behind each check
  if Why = '' then
    Wait := FInterval
  else
    Wait := Max(FInterval, CHECK_AFTER_FAIL);
  if Checking or Expired or (APanel.Top <> Self) or (Monotonic - Asked < Wait) then
    Exit;
  Asked := Monotonic;
  Checking := True;
  Job := TPanelJob.Create('POST', '/admin/site/check', jaSiteCheck);
  // (not ADMIN_TIMEOUT_SITE's 60 s: the calls go one at a time, and the
  // state every 2 s waited behind a check of a site not reached - the
  // panel stood still; a check given up is asked again, delivery 64)
  Job.Timeout := CHECK_TIMEOUT;
  APanel.Background(Job);
end;

procedure TJoinScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  M, N, X, Y, Q: Integer;
  X0, Y0, TX, TW, Ty: Double;
  Left: Int64;
  L: TStringList;
  I: Integer;
  Colour: TRgb;
begin
  TX := 12;
  // a code run out is no longer offered to a phone's camera
  if FHasQr and not Expired then
  begin
    // the QR code at the left, whole modules, its light border of 4
    N := FQr.Size + 8;
    M := Max(2, Trunc((ABottom - ATop - 4) / N));
    X0 := 12;
    Y0 := ATop + 2;
    C.Rectangle(X0, Y0, X0 + N * M - 1 / C.Scale, Y0 + N * M - 1 / C.Scale, C_WHITE);
    for Y := 0 to FQr.Size - 1 do
      for X := 0 to FQr.Size - 1 do
        if QrDark(FQr, X, Y) then
          C.Rectangle(X0 + (X + 4) * M, Y0 + (Y + 4) * M, X0 + (X + 5) * M - 1 / C.Scale,
            Y0 + (Y + 5) * M - 1 / C.Scale, C_BLACK);
    TX := X0 + N * M + 12;
  end;
  TW := PANEL_WIDTH - 12 - TX;
  Ty := ATop;
  L := WrapText(C, 'Scan it - or sign in at ' + FSite + ' and type:', APanel.Fonts.Small, TW);
  try
    for I := 0 to L.Count - 1 do
    begin
      C.Text(TX, Ty, L[I], APanel.Fonts.Small, C_DIM);
      Ty := Ty + 15;
    end;
  finally
    L.Free;
  end;
  Ty := Ty + 4;
  // 'ABCD-EFGH': a half a line, big
  if Expired then
    Colour := C_DIM
  else
    Colour := C_AMBER;
  Q := Pos('-', FCode);
  if Q > 0 then
  begin
    // (6 px closer than build 59's: the line of why under the time left
    // was cut by the HAT's bottom row)
    C.Text(TX, Ty, Copy(FCode, 1, Q - 1), APanel.Fonts.Digit, Colour);
    C.Text(TX, Ty + 38, Copy(FCode, Q + 1, MaxInt), APanel.Fonts.Digit, Colour);
    Ty := Ty + 78;
  end
  else
  begin
    C.Text(TX, Ty, FitText(C, FCode, APanel.Fonts.Digit, TW), APanel.Fonts.Digit, Colour);
    Ty := Ty + 44;
  end;
  if Expired then
    C.Text(TX, Ty, 'The code has run out.', APanel.Fonts.Small, C_RED)
  else
  begin
    Left := Trunc(FUntil - Monotonic);
    if Left >= 60 then
      C.Text(TX, Ty, Format('%d min left', [(Left + 59) div 60]), APanel.Fonts.Small, C_DIM)
    else
      C.Text(TX, Ty, Format('%d s left', [Left]), APanel.Fonts.Small, C_DIM);
  end;
  if Why <> '' then
    C.Text(TX, Ty + 15, FitText(C, Why, APanel.Fonts.Small, TW), APanel.Fonts.Small, C_AMBER);
end;

type
  { The server's log, newest at the bottom; it follows while shown. }
  TLogScreen = class(TScreen)
  public
    { The lines kept, the next to ask for, this screen's number for its
      calls. }
    LogLines: TStringList;
    Next: Int64;
    Serial: Integer;
    { LogLines changed since they were last wrapped. }
    Changed: Boolean;
  private
    FBack, FCount, FShown: Integer;
    FAsked: Double;
    { LogLines wrapped to the screen's width, as last drawn (delivery 64:
      all 300 were wrapped again at every picture). }
    FWrapped: TStringList;
  public
    constructor Create(ASerial: Integer);
    destructor Destroy; override;
    function Title(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Update(APanel: TPanel); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

constructor TLogScreen.Create(ASerial: Integer);
begin
  inherited Create;
  LogLines := TStringList.Create;
  FWrapped := TStringList.Create;
  Changed := True;
  Serial := ASerial;
  FShown := 1;
end;

destructor TLogScreen.Destroy;
begin
  FWrapped.Free;
  LogLines.Free;
  inherited Destroy;
end;

function TLogScreen.Title(APanel: TPanel): string;
begin
  Result := 'Log';
end;

function TLogScreen.Hints(APanel: TPanel): THints;
begin
  Result := H('Up', 'Down', '', 'Back');
  if FBack > 0 then
    Result[roOk] := 'End';
end;

procedure TLogScreen.Press(APanel: TPanel; ARole: TRole);
begin
  case ARole of
    roUp: FBack := Min(Max(0, FCount - FShown), FBack + 3);
    roDown: FBack := Max(0, FBack - 3);
    roOk: FBack := 0;
  else
    inherited Press(APanel, ARole);
  end;
end;

procedure TLogScreen.Update(APanel: TPanel);
var
  Job: TPanelJob;
begin
  if (APanel.Busy <> '') or (Monotonic - FAsked < POLL_SECONDS) then
    Exit;
  FAsked := Monotonic;
  Job := TPanelJob.Create('GET', '/admin/log?from=' + IntToStr(Next), jaLog);
  Job.Serial := Serial;
  APanel.Background(Job);
end;

procedure TLogScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  Wrapped, L: TStringList;
  Line, Rest: string;
  I, Ends: Integer;
  Y: Double;
begin
  Wrapped := FWrapped;
  if Changed then
  begin
    Changed := False;
    Wrapped.Clear;
    for Line in LogLines do
    begin
      // "2026-12-11 02:34:00  admin: ..." -> "02:34:00 admin: ..."
      Rest := Line;
      if (Length(Line) > 20) and (Line[5] = '-') and (Line[11] = ' ') then
        Rest := Copy(Line, 12, 8) + ' ' + TrimLeft(Copy(Line, 20, MaxInt));
      L := WrapText(C, Rest, APanel.Fonts.Mono, PANEL_WIDTH - 16);
      try
        Wrapped.AddStrings(L);
      finally
        L.Free;
      end;
    end;
  end;
  FCount := Wrapped.Count;
  FShown := Max(1, Trunc((ABottom - ATop) / 13));
  Ends := Max(0, Wrapped.Count - FBack);
  Y := ATop;
  if Wrapped.Count = 0 then
    C.Text(8, Y, '(asking...)', APanel.Fonts.Mono, C_DIM);
  for I := Max(0, Ends - FShown) to Ends - 1 do
  begin
    C.Text(8, Y, Wrapped[I], APanel.Fonts.Mono, C_TEXT);
    Y := Y + 13;
  end;
end;

type
  { The server not reached, or the panel not paired with it. }
  TOfflineScreen = class(TScreen)
  public
    function Title(APanel: TPanel): string; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double); override;
  end;

function TOfflineScreen.Title(APanel: TPanel): string;
begin
  if APanel.NotPaired then
    Result := 'Not paired'
  else
    Result := 'Server not reached';
end;

function TOfflineScreen.Hints(APanel: TPanel): THints;
begin
  Result := H('', '', 'Retry', 'Sleep');
end;

procedure TOfflineScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole = roOk then
    APanel.NextPoll := 0
  else if ARole = roBack then
    APanel.SleepScreen;
end;

procedure TOfflineScreen.Draw(APanel: TPanel; C: TPanelCanvas; ATop, ABottom: Double);
var
  Text: string;
  L: TStringList;
  I: Integer;
  Y: Double;
  Colour: TRgb;
begin
  if APanel.NotPaired then
  begin
    Text := 'This panel is not paired with the server. On the server run:'#10'  bookmanagerd --admin-token'#10 +
      'then on this Pi:'#10'  bookpanel --adopt';
    Colour := C_TEXT;
  end
  else
  begin
    Text := APanel.Error;
    if Text = '' then
      Text := 'Looking for the server...';
    Text := Text + #10#10'Where: ' + APanel.Where;
    Colour := C_AMBER;
  end;
  Y := ATop + 4;
  L := WrapText(C, Text, APanel.Fonts.Value, PANEL_WIDTH - 24);
  try
    for I := 0 to Min(L.Count, Trunc((ABottom - ATop) / 20)) - 1 do
    begin
      C.Text(12, Y, L[I], APanel.Fonts.Value, Colour);
      Y := Y + 20;
    end;
  finally
    L.Free;
  end;
end;

type
  { What a row of the start is. }
  THomeKey = (hkCode, hkSite, hkReaders, hkPaired, hkLibrary, hkCodePairing, hkServer, hkLog);
  { The rows' keys. }
  THomeKeys = array of THomeKey;

  { The start: what there is, with its count. }
  THomeScreen = class(TListScreen)
  private
    { The keys of the rows. }
    function Keys(APanel: TPanel): THomeKeys;
  public
    function Rows(APanel: TPanel): TRows; override;
    function Hints(APanel: TPanel): THints; override;
    procedure Press(APanel: TPanel; ARole: TRole); override;
    procedure Open(APanel: TPanel; AIndex: Integer); override;
  end;

function THomeScreen.Keys(APanel: TPanel): THomeKeys;
var
  N: Integer;
  Site: TJSONObject;
  Joined: Boolean;

  { K added at the end. }
  procedure Add(K: THomeKey);
  begin
    SetLength(Result, N + 1);
    Result[N] := K;
    Inc(N);
  end;

begin
  Result := nil;
  N := 0;
  Site := JObj(APanel.Status, 'site');
  Joined := JBool(Site, 'claimed', False);
  if JObj(APanel.Status, 'pairing') <> nil then
    Add(hkCode);
  // the link site: first while the server is in no account (the owner
  // 2026-12-12 14:36 - it was two screens down, under Server: "an
  // emmensly stupid place to put it"), after Server once it is
  if (Site <> nil) and not Joined then
    Add(hkSite);
  Add(hkPaired);
  Add(hkLibrary);
  Add(hkCodePairing);
  Add(hkServer);
  if (Site <> nil) and Joined then
    Add(hkSite);
  Add(hkLog);
  // seldom used (only while a reader's link panel is open): last (the owner, build 58)
  Add(hkReaders);
end;

function THomeScreen.Rows(APanel: TPanel): TRows;
var
  K: THomeKey;
  S: TJSONObject;
  N, CP: string;
  Readers: Integer;
  Colour: TRgb;
  V: TJSONData;
begin
  Result := nil;
  S := APanel.Status;
  for K in Keys(APanel) do
    case K of
      hkCode:
        begin
          N := JStr(JObj(S, 'pairing'), 'name');
          if N = '' then
            N := 'a reader';
          AddRow(Result, Row_('Code for ' + N, 'show', C_AMBER, 'code'));
        end;
      hkReaders:
        begin
          Readers := JCount(S, 'readers');
          if Readers > 0 then
            Colour := C_ACCENT
          else
            Colour := C_DIM;
          AddRow(Result, Row_('Readers asking to pair', IntToStr(Readers), Colour, 'readers'));
        end;
      hkPaired: AddRow(Result, Row_('Paired devices', IntToStr(JCount(S, 'paired')), C_DIM, 'paired'));
      hkLibrary: AddRow(Result, Row_('Library', JNum(S, 'books') + ' books', C_DIM, 'library'));
      hkCodePairing:
        begin
          V := nil;
          if S <> nil then
            V := S.Find('codePairing', jtBoolean);
          if V = nil then
            CP := '?'
          else if V.AsBoolean then
            CP := 'on'
          else
            CP := 'off';
          if CP = 'on' then
            Colour := C_GREEN
          else
            Colour := C_AMBER;
          AddRow(Result, Row_('Pairing by the code', CP, Colour, 'codepairing'));
        end;
      hkServer: AddRow(Result, Row_('Server', JStr(S, 'version'), C_DIM, 'server'));
      hkSite:
        if JBool(JObj(S, 'site'), 'claimed', False) then
          AddRow(Result, Row_('Link site', 'joined', C_GREEN, 'site'))
        else
          AddRow(Result, Row_('Link site - join', 'none', C_AMBER, 'site'));
      hkLog: AddRow(Result, Row_('Log', '', C_DIM, 'log'));
    end;
end;

function THomeScreen.Hints(APanel: TPanel): THints;
var
  K: THomeKeys;
begin
  Result := inherited Hints(APanel);
  K := Keys(APanel);
  if K[Min(Sel, High(K))] = hkCodePairing then
    Result[roOk] := 'Change'
  else
    Result[roOk] := 'Open';
  Result[roBack] := 'Sleep';
end;

procedure THomeScreen.Press(APanel: TPanel; ARole: TRole);
begin
  if ARole = roBack then
    APanel.SleepScreen
  else
    inherited Press(APanel, ARole);
end;

procedure THomeScreen.Open(APanel: TPanel; AIndex: Integer);
var
  On_: Boolean;
  Job: TPanelJob;
begin
  case Keys(APanel)[AIndex] of
    hkCode: APanel.ShowCode;
    hkReaders: APanel.Push(TReadersScreen.Create);
    hkPaired: APanel.Push(TPairedScreen.Create);
    hkLibrary: APanel.Push(TLibraryScreen.Create);
    hkServer: APanel.Push(TServerScreen.Create);
    hkSite: APanel.Push(TSiteScreen.Create);
    hkLog: APanel.Push(TLogScreen.Create(APanel.NewSerial));
    hkCodePairing:
      begin
        On_ := not JBool(APanel.Status, 'codePairing', False);
        if On_ then
          Job := TPanelJob.Create('POST', '/admin/config', jaCodePairing, 'Pairing by the code on...')
        else
          Job := TPanelJob.Create('POST', '/admin/config', jaCodePairing, 'Pairing by the code off...');
        if On_ then
          Job.Body := '{"codePairing":true}'
        else
          Job.Body := '{"codePairing":false}';
        APanel.Run(Job);
      end;
  end;
end;

{ ------------------------------------------------------------------- TPanel }

constructor TPanel.Create(AHw: TPanelDisplay; AState: TPanelState; const AOptions: TDisplayOptions;
  const ASettings: string; ASleepAfter: Integer; AUseLed: Boolean; const AButtons: string);
var
  Order: string;
  Ch: Char;
  R: TRole;
  K: Integer;
begin
  inherited Create;
  FHw := AHw;
  FState := AState;
  FOptions := AOptions;
  FSettings := ASettings;
  FSleepAfter := ASleepAfter;
  FUseLed := AUseLed;
  Scale := AHw.Scale;
  Fonts := TPanelFonts.Create(Scale);
  FClients := TObjectList.Create(True);
  FDead := TObjectList.Create(True);
  Stack := TFPList.Create;
  Stack.Add(THomeScreen.Create);
  FScreenOn := True;
  FLastInput := Monotonic;
  Dirty := True;
  MakeClient;
  FWorker := TWorker.Create;
  // letter -> role, by where the buttons are
  Order := '';
  for Ch in UpperCase(AButtons) do
    if (Ch in ['A', 'B', 'X', 'Y']) and (Pos(Ch, Order) = 0) then
      Order := Order + Ch;
  if (Length(Order) <> 4) or AHw.FixedButtons then
    Order := 'ABXY';
  if AOptions.Flip and not AHw.FixedButtons then
    Order := Order[4] + Order[3] + Order[2] + Order[1];
  K := 1;
  for R := Low(TRole) to High(TRole) do
  begin
    FLetter[R] := Order[K];
    Inc(K);
  end;
end;

destructor TPanel.Destroy;
var
  I: Integer;
begin
  // (the worker may be inside a call: it is not waited for, nor freed - the
  // program ends next)
  FWorker.Terminate;
  for I := 0 to Stack.Count - 1 do
    TScreen(Stack[I]).Free;
  Stack.Free;
  FDead.Free;
  Fonts.Free;
  Status.Free;
  FLastImage.Free;
  inherited Destroy;
end;

function TPanel.RoleOf(ALetter: Char; out ARole: TRole): Boolean;
var
  R: TRole;
begin
  for R := Low(TRole) to High(TRole) do
    if FLetter[R] = ALetter then
    begin
      ARole := R;
      Exit(True);
    end;
  ARole := roUp;
  Result := False;
end;

procedure TPanel.MakeClient;
var
  Kind, Own: string;
begin
  FStateStamp := FileStamp(FState.Path);
  FClient := MakePanelClient(FState, FSettings, Kind, Own);
  FClients.Add(FClient);
  ClientKind := Kind;
  OwnId := Own;
end;

procedure TPanel.ReloadState;
var
  Stamp: string;
  Fresh: TPanelState;
begin
  Stamp := FileStamp(FState.Path);
  if (Stamp = '') or (Stamp = FStateStamp) then
    Exit;
  // another bookpanel (--adopt, --server) changed it: read again - only
  // read (nothing written or moved from here), and not taken when it is
  // not JSON (the pairing kept)
  Fresh := TPanelState.Create(FState.Path, True);
  try
    if not Fresh.Loaded then
    begin
      FStateStamp := Stamp;
      Exit;
    end;
    FState.SetText('server', Fresh.Text('server'));
    if Fresh.Text('serverId') <> '' then
      FState.SetText('serverId', Fresh.Text('serverId'))
    else
      FState.Erase('serverId');
    if Fresh.Text('token') <> '' then
      FState.SetText('token', Fresh.Text('token'))
    else
      FState.Erase('token');
    if Fresh.Text('settings') <> '' then
      FSettings := Fresh.Text('settings');
  finally
    Fresh.Free;
  end;
  MakeClient;
  NotPaired := False;
end;

function TPanel.Where: string;
begin
  Result := FClient.Where;
end;

function TPanel.NewSerial: Integer;
begin
  Inc(FSerial);
  Result := FSerial;
end;

function TPanel.Top: TScreen;
begin
  Result := TScreen(Stack[Stack.Count - 1]);
end;

procedure TPanel.Push(AScreen: TScreen);
begin
  Stack.Add(AScreen);
  Dirty := True;
end;

procedure TPanel.Pop;
begin
  if Stack.Count > 1 then
  begin
    FDead.Add(TObject(Stack[Stack.Count - 1]));
    Stack.Delete(Stack.Count - 1);
  end;
  Dirty := True;
end;

procedure TPanel.DropTop(AClass: TClass);
var
  K: Integer;
begin
  for K := Stack.Count - 1 downto 1 do
    if TObject(Stack[K]) is AClass then
    begin
      FDead.Add(TObject(Stack[K]));
      Stack.Delete(K);
      Dirty := True;
      Exit;
    end;
end;

procedure TPanel.DropOffline;
var
  K: Integer;
begin
  for K := Stack.Count - 1 downto 1 do
    if TObject(Stack[K]) is TOfflineScreen then
    begin
      FDead.Add(TObject(Stack[K]));
      Stack.Delete(K);
    end;
  Dirty := True;
end;

procedure TPanel.GoOffline(const AWhy: string; ANotPaired: Boolean);
begin
  Error := AWhy;
  if Error = '' then
    Error := 'no answer';
  NotPaired := ANotPaired;
  if not (Top is TOfflineScreen) then
    Push(TOfflineScreen.Create);
  Dirty := True;
end;

procedure TPanel.PollFailed(AJob: TPanelJob);
var
  Why: string;
begin
  Inc(FFailures);
  if AJob.Status = 0 then
    Why := AJob.Why
  else if AJob.Why = '' then
    Why := Format('the server answered %d', [AJob.Status])
  else
    Why := Format('the server answered %d: %s', [AJob.Status, AJob.Why]);
  // at once while nothing has come yet, or while it is shown already (the
  // reason kept fresh); else after a few in a row - one lost on WiFi does
  // not take the screens away
  if (Status = nil) or (Error <> '') or NotPaired or (FFailures >= FAILS_OFFLINE) then
  begin
    GoOffline(Why, False);
    NextPoll := Monotonic + RETRY_SECONDS;
  end;
  Dirty := True;
end;

function TPanel.StaleText: string;
var
  Age: Double;
begin
  Result := '';
  if (Status = nil) or (Busy <> '') or (Error <> '') or NotPaired then
    Exit;
  Age := Monotonic - StatusAt;
  if FFailures > 0 then
    Result := 'no answer - asking again'
  else if Age > STALE_SECONDS then
    Result := Format('no answer for %d s', [Trunc(Age)]);
end;

procedure TPanel.Home;
begin
  if Top is TOfflineScreen then
    Exit;
  while Stack.Count > 1 do
    Pop;
  Dirty := True;
end;

procedure TPanel.Message(const ATitle, AText: string);
begin
  Push(TMessageScreen.Create(ATitle, AText));
end;

procedure TPanel.Toast(const AText: string; const AColour: TRgb);
begin
  FToastText := AText;
  FToastColour := AColour;
  FToastUntil := Monotonic + TOAST_SECONDS;
  Dirty := True;
end;

procedure TPanel.FlashGreen;
begin
  FGreenUntil := Monotonic + 3.0;
end;

procedure TPanel.SleepScreen;
begin
  FScreenOn := False;
  FHw.Backlight(False);
end;

procedure TPanel.Wake;
begin
  FLastInput := Monotonic;
  if not FScreenOn then
  begin
    FScreenOn := True;
    Dirty := True;
    FreeAndNil(FLastImage);
    FHw.Backlight(True);
  end;
end;

procedure TPanel.ShowCode;
var
  P: TJSONObject;
begin
  P := JObj(Status, 'pairing');
  if P <> nil then
  begin
    HiddenClient := '';
    HiddenCode := '';
    Push(TCodeScreen.Create(P));
  end;
end;

procedure TPanel.Run(AJob: TPanelJob);
begin
  Busy := AJob.Words;
  if Busy = '' then
    Busy := 'Working...';
  AJob.Words := Busy;
  Dirty := True;
  Background(AJob);
end;

procedure TPanel.Background(AJob: TPanelJob);
begin
  AJob.Client := FClient;
  FWorker.Add(AJob);
end;

procedure TPanel.Poll;
begin
  if FPolling then
    Exit;
  FPolling := True;
  ReloadState;
  Background(TPanelJob.Create('GET', '/admin/status', jaPoll));
end;

procedure TPanel.Done(AJob: TPanelJob);
var
  I, K: Integer;
  Lines: TJSONArray;
  S: TObject;
  Log: TLogScreen;
  Words: string;
begin
  Words := AJob.Words;
  if Words <> '' then
    Busy := '';
  Dirty := True;
  if AJob.Action = jaPoll then
  begin
    // (PollFailed waits longer once the offline screen is up)
    FPolling := False;
    NextPoll := Monotonic + POLL_SECONDS;
  end;
  if AJob.Action = jaSiteCheck then
    for I := 0 to Stack.Count - 1 do
      if TObject(Stack[I]) is TJoinScreen then
      begin
        TJoinScreen(Stack[I]).Checking := False;
        TJoinScreen(Stack[I]).Asked := Monotonic;
        if AJob.Failed and (AJob.Status = 0) then
          // (given up: the site slow - the server itself not reached is the
          // poll's to say)
          TJoinScreen(Stack[I]).Why := 'site slow - retrying'
        else if AJob.Failed then
          TJoinScreen(Stack[I]).Why := AJob.Why
        else
          TJoinScreen(Stack[I]).Why := '';
      end;
  if AJob.Failed then
  begin
    if AJob.Action = jaSiteCheck then
      // asked again at the next turn; the join screen shows why
      Exit;
    if AJob.NotPaired then
    begin
      GoOffline(AJob.Why, True);
      NextPoll := Monotonic + RETRY_SECONDS;
    end
    else if AJob.Action = jaPoll then
      PollFailed(AJob)
    else if AJob.Action = jaLog then
      // (whether the server is reached is the poll's to say; the log
      // screen asks again)
    else if AJob.FailTitle <> '' then
      Message(AJob.FailTitle, AJob.Why)
    else
      Message('Did not work', AJob.Why);
    Exit;
  end;
  if AJob.Action = jaLog then
  begin
    for I := 0 to Stack.Count - 1 do
    begin
      S := TObject(Stack[I]);
      if (S is TLogScreen) and (TLogScreen(S).Serial = AJob.Serial) then
      begin
        Log := TLogScreen(S);
        Lines := JArr(AJob.Answer, 'lines');
        if Lines <> nil then
          for K := 0 to Lines.Count - 1 do
            if Lines.Items[K].JSONType = jtString then
              Log.LogLines.Add(Lines.Strings[K]);
        while Log.LogLines.Count > 300 do
          Log.LogLines.Delete(0);
        if (Lines <> nil) and (Lines.Count > 0) then
          Log.Changed := True;
        Log.Next := JInt(AJob.Answer, 'next', Log.Next);
      end;
    end;
    Exit;
  end;
  // every other call answers the server's state
  if (AJob.Answer <> nil) and (AJob.Answer.Find('paired') <> nil) then
  begin
    TakeStatus(AJob.Answer);
    AJob.Answer := nil;
  end;
  case AJob.Action of
    jaRescanned: Toast(JNum(Status, 'books') + ' books', C_TEXT);
    jaCodeEntry: Push(TCodeEntryScreen.Create(AJob.A1, AJob.A2));
    jaReaderPaired:
      begin
        // the code typed taken off - not whatever is on top now (the state
        // in this answer may have put a code screen there)
        DropTop(TCodeEntryScreen);
        Toast(AJob.A2 + ' is paired', C_GREEN);
        FlashGreen;
      end;
    jaUnpaired:
      begin
        DropTop(TPairingScreen);
        Toast(AJob.A2 + ' is no longer paired', C_TEXT);
      end;
    jaRefused: Toast('Refused', C_TEXT);
    jaSiteCode: Push(TJoinScreen.Create(AJob.Answer));
    jaSiteLeft: Toast('Left the account', C_TEXT);
    jaCodePairing:
      if JBool(Status, 'codePairing', False) then
        Toast('Code pairing: on', C_TEXT)
      else
        Toast('Code pairing: off', C_TEXT);
  end;
end;

procedure TPanel.TakeStatus(AStatus: TJSONObject);
var
  I: Integer;
  Copy_: TFPList;
begin
  Status.Free;
  Status := AStatus;
  StatusAt := Monotonic;
  FFailures := 0;
  if (Error <> '') or NotPaired then
  begin
    // back to the screens that were there
    Error := '';
    NotPaired := False;
    DropOffline;
  end;
  OfferSite;
  CheckCode;
  Copy_ := TFPList.Create;
  try
    Copy_.Assign(Stack);
    for I := 0 to Copy_.Count - 1 do
      TScreen(Copy_[I]).Update(Self);
  finally
    Copy_.Free;
  end;
  Dirty := True;
end;

procedure TPanel.OfferSite;
var
  Site: TJSONObject;
begin
  // the first state of this run that says where the server stands: in no
  // account, the Link site screen (Join) comes up over the start - the
  // first thing seen (the owner 2026-12-12 14:36). Once a run: Back from it
  // is not undone by the next state, and a Leave made here is not followed
  // by the screen pushed again. A code waiting goes over it (CheckCode,
  // after this).
  if FSiteOffered then
    Exit;
  Site := JObj(Status, 'site');
  if Site = nil then
    Exit;
  FSiteOffered := True;
  if not JBool(Site, 'claimed', False) and (Top is THomeScreen) then
  begin
    // the start's choice on its Link site row, for Back from the screen
    // (it was on the row first before the state came: Paired devices)
    THomeScreen(Top).FSelKey := 'site';
    THomeScreen(Top).Sel := 0;
    Push(TSiteScreen.Create);
  end;
end;

procedure TPanel.CheckCode;
var
  P, X: TJSONObject;
  Client, Code: string;
  Paired, Showing: Boolean;
  I: Integer;

  { The code screens taken off. }
  procedure DropCodes;
  var
    K: Integer;
  begin
    for K := Stack.Count - 1 downto 0 do
      if TObject(Stack[K]) is TCodeScreen then
      begin
        FDead.Add(TObject(Stack[K]));
        Stack.Delete(K);
      end;
    if Stack.Count = 0 then
      Stack.Add(THomeScreen.Create);
  end;

begin
  P := JObj(Status, 'pairing');
  if P = nil then
  begin
    if FShownClient <> '' then
    begin
      Paired := False;
      for I := 0 to JCount(Status, 'paired') - 1 do
      begin
        X := JItem(Status, 'paired', I);
        if CleanId(JStr(X, 'id')) = FShownClient then
          Paired := True;
      end;
      DropCodes;
      if Paired then
      begin
        Toast(FShownName + ' is paired', C_GREEN);
        FlashGreen;
      end
      else
        Toast('The code is no longer offered', C_TEXT);
      FShownClient := '';
      FShownCode := '';
    end;
    Exit;
  end;
  Client := CleanId(JStr(P, 'client'));
  Code := JStr(P, 'code');
  if (FShownClient <> '') and ((FShownClient <> Client) or (FShownCode <> Code)) then
    DropCodes;
  FShownClient := Client;
  FShownCode := Code;
  FShownName := JStr(P, 'name');
  if FShownName = '' then
    FShownName := 'The reader';
  Showing := False;
  for I := 0 to Stack.Count - 1 do
    if TObject(Stack[I]) is TCodeScreen then
      Showing := True;
  if ((Client <> HiddenClient) or (Code <> HiddenCode)) and not Showing then
  begin
    Wake;
    if not (Top is TConfirmScreen) then
      Push(TCodeScreen.Create(P));
  end;
end;

procedure TPanel.DoRole(ARole: TRole);
var
  S: TScreen;
begin
  if Busy <> '' then
    Exit;
  S := Top;
  if S.Hints(Self)[ARole] = '' then
    Exit;
  S.Press(Self, ARole);
  Dirty := True;
end;

procedure TPanel.ReadButtons;
var
  Now_: Double;
  Held: TLetters;
  T: TTap;
  L: Char;
  R: TRole;
begin
  Now_ := Monotonic;
  Held := FHw.Pressed;
  if Held <> FHeldSet then
    // (the HyperPixel lights the button held)
    Dirty := True;
  for T in FHw.Taps do
    if not FScreenOn then
      Wake
    else if Busy = '' then
    begin
      Wake;
      Top.Tap(Self, T.X, T.Y);
      Dirty := True;
    end;
  for L in Held - FHeldSet do
  begin
    FHeld[L] := Now_;
    FRepeat[L] := Now_;
    if not FScreenOn then
    begin
      // the press that wakes does nothing else
      Include(FLongDone, L);
      Wake;
      Continue;
    end;
    Wake;
    if RoleOf(L, R) and (R in [roUp, roDown, roOk]) then
      DoRole(R);
  end;
  for L in FHeldSet - Held do
  begin
    if RoleOf(L, R) and (R = roBack) and not (L in FLongDone) and (Now_ - FHeld[L] < LONG_PRESS) then
      DoRole(roBack);
    Exclude(FLongDone, L);
  end;
  for L in Held * FHeldSet do
  begin
    if (L in FLongDone) or not RoleOf(L, R) then
      Continue;
    if (R = roBack) and (Now_ - FHeld[L] >= LONG_PRESS) then
    begin
      Include(FLongDone, L);
      if Busy = '' then
        Home;
    end
    else if (R in [roUp, roDown]) and (Now_ - FHeld[L] >= REPEAT_AFTER) and (Now_ - FRepeat[L] >= REPEAT_EVERY) then
    begin
      FRepeat[L] := Now_;
      DoRole(R);
    end;
  end;
  FHeldSet := Held;
end;

procedure TPanel.LedNow(out R, G, B: Boolean);
var
  Now_: Double;
begin
  Now_ := Monotonic;
  R := False;
  G := False;
  B := False;
  if (JObj(Status, 'pairing') <> nil) and (Error = '') then
    B := Trunc(Now_ * 2) mod 2 = 0
  else if (Error <> '') or NotPaired then
    R := True
  else if Now_ < FGreenUntil then
    G := True;
end;

function TPanel.Hint(C: TPanelCanvas; ARole: TRole; const AWords: string; Y: Double; ARight: Boolean): Double;
var
  Letter: string;
  TW, CX, TX, LW: Double;
begin
  if AWords = '' then
  begin
    if ARight then
      Exit(PANEL_WIDTH)
    else
      Exit(0);
  end;
  Letter := FLetter[ARole];
  TW := C.TextLength(AWords, Fonts.Small);
  if ARight then
  begin
    CX := PANEL_WIDTH - 13;
    TX := CX - 13 - TW;
  end
  else
  begin
    CX := 13;
    TX := CX + 13;
  end;
  C.Ellipse(CX - 10, Y, CX + 10, Y + 20, C_ACCENT);
  LW := C.TextLength(Letter, Fonts.Key);
  C.Text(CX - LW / 2, Y + 3, Letter, Fonts.Key, C_BG);
  C.Text(TX, Y + 2, AWords, Fonts.Small, C_TEXT);
  if ARight then
    Result := TX
  else
    Result := TX + TW;
end;

procedure TPanel.StatusLine(C: TPanelCanvas; ALeft, ARight, Y: Double);
var
  Text: string;
  Colour: TRgb;
  Room, TW, X: Double;
begin
  Text := '';
  Colour := C_DIM;
  if (FToastText <> '') and (Monotonic < FToastUntil) then
  begin
    Text := FToastText;
    Colour := FToastColour;
  end
  else if (Error <> '') or NotPaired then
  begin
    if NotPaired then
      Text := 'not paired'
    else
      Text := 'not reached';
    Colour := C_RED;
  end
  else if StaleText <> '' then
  begin
    Text := StaleText;
    Colour := C_AMBER;
  end
  else if (JObj(Status, 'pairing') <> nil) and not (Top is TCodeScreen) then
  begin
    Text := 'a code is waiting';
    Colour := C_AMBER;
  end
  else if Status <> nil then
    Text := JStr(Status, 'address', '?') + ':' + JNum(Status, 'port');
  if Text = '' then
    Exit;
  // centred when it fits there, else in the room between the two
  Room := ARight - ALeft - 16;
  Text := FitText(C, Text, Fonts.Small, Room);
  TW := C.TextLength(Text, Fonts.Small);
  X := (PANEL_WIDTH - TW) / 2;
  if (X < ALeft + 8) or (X + TW > ARight - 8) then
    X := ALeft + 8 + (Room - TW) / 2;
  C.Text(X, Y, Text, Fonts.Small, Colour);
end;

procedure TPanel.DrawBusy(C: TPanelCanvas);
var
  L: TStringList;
  I, N: Integer;
  Y, TW, X: Double;
begin
  C.RoundedRectangle(20, 80, PANEL_WIDTH - 20, 170, 10, @C_PANEL, @C_ACCENT, 2);
  L := WrapText(C, Busy, Fonts.Body, PANEL_WIDTH - 60);
  try
    Y := 92;
    for I := 0 to Min(L.Count, 2) - 1 do
    begin
      TW := C.TextLength(L[I], Fonts.Body);
      C.Text((PANEL_WIDTH - TW) / 2, Y, L[I], Fonts.Body, C_TEXT);
      Y := Y + 22;
    end;
  finally
    L.Free;
  end;
  N := Trunc(Monotonic * 6) mod 8;
  for I := 0 to 7 do
  begin
    X := PANEL_WIDTH / 2 - 42 + I * 12;
    if I = N then
      C.Ellipse(X, 148, X + 7, 155, C_ACCENT)
    else
      C.Ellipse(X, 148, X + 7, 155, C_DIM);
  end;
end;

function TPanel.Render(out AHints: THints): TPanelImage;
var
  C: TPanelCanvas;
  S: TScreen;
  Corners: Boolean;
  Left, Right: Double;
begin
  Result := TPanelImage.Create(PANEL_WIDTH * Scale, PANEL_HEIGHT * Scale, C_BG);
  C := TPanelCanvas.Create(Result, Scale);
  try
    S := Top;
    AHints := S.Hints(Self);
    if Busy <> '' then
      AHints := H('', '', '', '');
    Corners := FHw.HintsInFrame;
    if Corners then
    begin
      Hint(C, roUp, AHints[roUp], 3, False);
      Hint(C, roOk, AHints[roOk], 3, True);
    end;
    C.Text(10, 25, FitText(C, S.Title(Self), Fonts.Title, PANEL_WIDTH - 20), Fonts.Title, C_TEXT);
    C.HLine(10, PANEL_WIDTH - 10, 50, C_PANEL);
    if Corners then
      S.Draw(Self, C, 56, PANEL_HEIGHT - 28)
    else
      S.Draw(Self, C, 56, PANEL_HEIGHT - 6);
    if Corners then
    begin
      C.Rectangle(0, PANEL_HEIGHT - 26, PANEL_WIDTH, PANEL_HEIGHT, C_BG);
      Left := Hint(C, roDown, AHints[roDown], PANEL_HEIGHT - 23, False);
      Right := Hint(C, roBack, AHints[roBack], PANEL_HEIGHT - 23, True);
      StatusLine(C, Left, Right, PANEL_HEIGHT - 21);
    end
    else
      StatusLine(C, 0, PANEL_WIDTH, 5);
    if Busy <> '' then
      DrawBusy(C);
  finally
    C.Free;
  end;
end;

procedure TPanel.Loop(var AStop, AGrab: Boolean);
var
  Now_: Double;
  Job: TPanelJob;
  Tick, LastTick: Int64;
  Img: TPanelImage;
  Hints: THints;
  Held: TRoleSet;
  Extra: string;
  L: Char;
  R: TRole;
  LR, LG, LB, PR, PG, PB, LedSet: Boolean;
begin
  LastTick := 0;
  LedSet := False;
  PR := False;
  PG := False;
  PB := False;
  while not AStop do
  begin
    FDead.Clear;
    Now_ := Monotonic;
    ReadButtons;
    repeat
      Job := FWorker.TakeDone;
      if Job <> nil then
        try
          Done(Job);
        finally
          Job.Free;
        end;
    until Job = nil;
    if (Now_ >= NextPoll) and (Busy = '') then
      Poll;
    // (a code in a state that is not fresh keeps it awake no longer)
    if FScreenOn and (FSleepAfter > 0) and (Now_ - FLastInput > FSleepAfter) and
      ((JObj(Status, 'pairing') = nil) or (Error <> '') or NotPaired) and not (Top is TJoinScreen) then
      SleepScreen;
    // what changes with time: the code's seconds, the busy mark, a toast
    Tick := Trunc(Now_ * 4);
    if Tick <> LastTick then
    begin
      LastTick := Tick;
      // (the join code's minutes and the age of a state not fresh too -
      // delivery 64; an unchanged picture is not sent again)
      if (Busy <> '') or (Top is TCodeScreen) or (Top is TJoinScreen) or (FToastText <> '') or
        (StaleText <> '') then
        Dirty := True;
      if (FToastText <> '') and (Now_ >= FToastUntil) then
        FToastText := '';
    end;
    if Dirty and FScreenOn then
    begin
      Dirty := False;
      Img := Render(Hints);
      Held := [];
      for L in FHeldSet do
        if RoleOf(L, R) then
          Include(Held, R);
      Extra := Hints[roUp] + '|' + Hints[roDown] + '|' + Hints[roOk] + '|' + Hints[roBack] + '|';
      for R := Low(TRole) to High(TRole) do
        if R in Held then
          Extra := Extra + IntToStr(Ord(R));
      if Img.Same(FLastImage) and (Extra = FLastExtra) then
        Img.Free
      else
      begin
        FLastImage.Free;
        FLastImage := Img;
        FLastExtra := Extra;
        FHw.Show(Img, Hints, Held);
      end;
    end;
    if AGrab then
    begin
      AGrab := False;
      Grab;
    end;
    if FUseLed then
      LedNow(LR, LG, LB)
    else
    begin
      LR := False;
      LG := False;
      LB := False;
    end;
    if not LedSet or (LR <> PR) or (LG <> PG) or (LB <> PB) then
    begin
      LedSet := True;
      PR := LR;
      PG := LG;
      PB := LB;
      FHw.Led(LR, LG, LB);
    end;
    Sleep(20);
  end;
end;

procedure TPanel.Grab;
var
  Img: TPanelImage;
  Hints: THints;
  Name, Dir, Path: string;
  Saved: Boolean;
begin
  // drawn afresh: what is on the screen when it is on, what it would show
  // when it is off (the HAT's display cannot be read back). Where and how
  // fpcReader puts its grabs (the owner 14:19: "that put the png in
  // panel's folder"): logs/ beside the program; the service's
  // /usr/local/bin is not the user's, so then ~/.local/state/bookpanel
  Name := FormatDateTime('"screen-"yyyymmdd"-"hhnnss', Now) + '.png';
  Saved := False;
  Path := '';
  try
    Img := Render(Hints);
    try
      Dir := ExtractFilePath(ExpandFileName(ParamStr(0))) + 'logs';
      if ForceDirectories(Dir) then
      begin
        Path := IncludeTrailingPathDelimiter(Dir) + Name;
        Saved := Img.SavePng(Path);
      end;
      if not Saved then
      begin
        Dir := GetEnvironmentVariable('XDG_STATE_HOME');
        if Dir = '' then
          Dir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + '.local/state';
        Dir := IncludeTrailingPathDelimiter(Dir) + 'bookpanel';
        if ForceDirectories(Dir) then
        begin
          Path := IncludeTrailingPathDelimiter(Dir) + Name;
          Saved := Img.SavePng(Path);
        end;
      end;
    finally
      Img.Free;
    end;
    if Saved then
      WriteLn('bookpanel: grab: ', Path)
    else
      WriteLn(StdErr, 'bookpanel: grab: the screen could not be written (logs/ beside the program, ' +
        '~/.local/state/bookpanel)');
  except
    on E: Exception do
      WriteLn(StdErr, 'bookpanel: grab: ', E.Message);
  end;
  Flush(Output);
end;

procedure TPanel.Close;
var
  Black: TPanelImage;
begin
  try
    Black := TPanelImage.Create(PANEL_WIDTH * Scale, PANEL_HEIGHT * Scale, C_BLACK);
    try
      FHw.Show(Black, H('', '', '', ''), []);
    finally
      Black.Free;
    end;
    FHw.Backlight(False);
    FHw.Led(False, False, False);
  except
    // ending anyway
  end;
end;

end.
