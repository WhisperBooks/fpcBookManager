(* The server's log: every line to the console (systemd's journal on a
  Raspberry Pi) and the last LOG_KEPT lines in memory, for the admin
  program's Log tab (GET /admin/log).

  Never a token, a key or a pairing code in a line. Any thread may
  write.

  A LINE IS ONE LINE (delivery 65): every control character of a line is
  written as a blank, whoever's words they are. A reader's reason for
  refusing a code came with line ends and a terminal's escapes in it and
  was logged as it was - the log then showed a line "admin: ... made a new
  admin token" that nobody had written, and cleared the terminal it was
  read in.

  THE CONSOLE IS WRITTEN BY A THREAD OF ITS OWN (delivery 29). A line was
  written to it by whoever logged, with the log's lock held: a console
  that takes nothing - text marked with the mouse in a Windows console
  window, Ctrl+S, a journal that is behind - then held every thread that
  had a line to write, and with them the server. Now a line is kept and
  handed over; when the console is LOG_WAITING lines behind, the lines
  after that are left out of the console (never of the lines kept) and
  counted. LogFlush waits for what is still to be written, before the
  program ends.

  LINES A STRANGER CAN CAUSE (a call without a pairing, an announcement)
  go through LogStranger: LOG_STRANGER_LINES a minute at most - anybody on
  the network could push everything else out of the lines kept. *)
unit uLog;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

const
  { Lines kept in memory. }
  LOG_KEPT = 1000;
  { Lines that may wait for the console before more are left out of it. }
  LOG_WAITING = 2000;
  { Lines a minute that callers without a pairing can cause. }
  LOG_STRANGER_LINES = 20;

{ Writes a line: to the console with the time before it, and kept. }
procedure Log(const ALine: string); overload;

{ Writes a formatted line. }
procedure Log(const AFormat: string; const AArgs: array of const); overload;

{ Writes a formatted line that somebody without a pairing caused: one of
  LOG_STRANGER_LINES a minute at most - the first left out is said, the
  others of that minute are not.
  @param(AFormat  the line, as Format takes it)
  @param(AArgs  its values) }
procedure LogStranger(const AFormat: string; const AArgs: array of const);

{ Waits until every line is on the console, AMilliseconds at most - before
  the program ends.
  @param(AMilliseconds  the longest it waits) }
procedure LogFlush(AMilliseconds: Integer);

{ The lines from number AFrom on (the first line ever written is 0), as
  a JSON array of strings; ANext is the number to ask from next time.
  Lines no longer kept are left out. The caller frees the array. }
function LogSince(AFrom: Integer; out ANext: Integer): TJSONArray;

implementation

uses
  SyncObjs;

type
  { Writes the waiting lines to the console, for as long as the program
    runs. }
  TLogWriter = class(TThread)
  protected
    { Writes. }
    procedure Execute; override;
  end;

var
  { Guards everything below. }
  Lock: TCriticalSection;
  { The lines kept. }
  Lines: TStringList;
  { The number of Lines[0]. }
  First: Integer = 0;
  { The lines not yet on the console. }
  Waiting: TStringList;
  { Lines left out of the console since it fell behind. }
  LeftOut: Integer = 0;
  { The thread that writes them (nil = not started, or there is none to
    be had: then whoever logs writes, as before). }
  Writer: TLogWriter = nil;
  { No thread could be made: not tried again. }
  NoWriter: Boolean = False;
  { The writer has lines in its hand. }
  Writing: Boolean = False;
  { Set when a line waits. }
  Wake: PRTLEvent = nil;
  { The minute LogStranger counts in began then (GetTickCount64). }
  StrangerSince: QWord = 0;
  { Its lines in that minute. }
  StrangerLines: Integer = 0;

{ A line to the console; nothing when there is none. }
procedure ToConsole(const ALine: string);
begin
  try
    WriteLn(ALine);
    Flush(Output);
  except
    // no console (a service without one): the lines kept are the log
  end;
end;

{ TLogWriter }

procedure TLogWriter.Execute;
var
  Mine: TStringList;
  Count, I: Integer;
begin
  Mine := TStringList.Create;
  try
    while not Terminated do
    begin
      RTLEventWaitFor(Wake, 500);
      Count := 0;
      Lock.Enter;
      try
        Mine.Assign(Waiting);
        Waiting.Clear;
        Count := LeftOut;
        LeftOut := 0;
        Writing := (Mine.Count > 0) or (Count > 0);
      finally
        Lock.Leave;
      end;
      // (outside the lock: the console may take its time)
      for I := 0 to Mine.Count - 1 do
        ToConsole(Mine[I]);
      if Count > 0 then
        ToConsole(Format('log: the console was behind - %d line(s) were left out of it (the admin program''s ' +
          'Log tab has the last %d)', [Count, LOG_KEPT]));
      Mine.Clear;
      Lock.Enter;
      try
        Writing := False;
      finally
        Lock.Leave;
      end;
    end;
  finally
    Mine.Free;
  end;
end;

procedure Log(const ALine: string);
var
  S: string;
  I: Integer;
  Direct: Boolean;
begin
  S := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + '  ' + ALine;
  // one line, and nothing a terminal acts on (delivery 65)
  for I := 1 to Length(S) do
    if (S[I] < ' ') or (S[I] = #127) then
      S[I] := ' ';
  Direct := False;
  Lock.Enter;
  try
    Lines.Add(S);
    while Lines.Count > LOG_KEPT do
    begin
      Lines.Delete(0);
      Inc(First);
    end;
    // the writer, at the first line
    if (Writer = nil) and not NoWriter then
      try
        Wake := RTLEventCreate;
        Writer := TLogWriter.Create(False);
      except
        Writer := nil;
        NoWriter := True;
      end;
    if Writer = nil then
      Direct := True
    else if Waiting.Count >= LOG_WAITING then
      Inc(LeftOut)
    else
      Waiting.Add(S);
  finally
    Lock.Leave;
  end;
  if Direct then
    ToConsole(S)
  else
    RTLEventSetEvent(Wake);
end;

procedure Log(const AFormat: string; const AArgs: array of const);
begin
  Log(Format(AFormat, AArgs));
end;

procedure LogStranger(const AFormat: string; const AArgs: array of const);
var
  Now64: QWord;
  Nth: Integer;
begin
  Now64 := GetTickCount64;
  Lock.Enter;
  try
    if (StrangerSince = 0) or (Now64 - StrangerSince >= 60000) then
    begin
      StrangerSince := Now64;
      StrangerLines := 0;
    end;
    Inc(StrangerLines);
    Nth := StrangerLines;
  finally
    Lock.Leave;
  end;
  if Nth <= LOG_STRANGER_LINES then
    Log(Format(AFormat, AArgs))
  else if Nth = LOG_STRANGER_LINES + 1 then
    Log(Format('log: more than %d lines a minute from callers that are not paired - the rest of this minute''s ' +
      'are left out', [LOG_STRANGER_LINES]));
end;

procedure LogFlush(AMilliseconds: Integer);
var
  Until64: QWord;
  Done: Boolean;
begin
  Until64 := GetTickCount64 + QWord(AMilliseconds);
  repeat
    Lock.Enter;
    try
      Done := (Writer = nil) or ((Waiting.Count = 0) and (LeftOut = 0) and not Writing);
    finally
      Lock.Leave;
    end;
    if Done then
      Exit;
    RTLEventSetEvent(Wake);
    Sleep(10);
  until GetTickCount64 >= Until64;
end;

function LogSince(AFrom: Integer; out ANext: Integer): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  Lock.Enter;
  try
    if AFrom < First then
      AFrom := First;
    for I := AFrom - First to Lines.Count - 1 do
      Result.Add(Lines[I]);
    ANext := First + Lines.Count;
  finally
    Lock.Leave;
  end;
end;

initialization
  Lock := TCriticalSection.Create;
  Lines := TStringList.Create;
  Waiting := TStringList.Create;
  // not freed at the end: the server's threads may still write while the
  // program closes

end.
