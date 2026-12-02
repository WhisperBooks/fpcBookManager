(* The server's log: every line to the console (systemd's journal on a
  Raspberry Pi) and the last LOG_KEPT lines in memory, for the admin
  program's Log tab (GET /admin/log).

  Never a token, a key or a pairing code in a line. Any thread may
  write. *)
unit uLog;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

const
  { Lines kept in memory. }
  LOG_KEPT = 1000;

{ Writes a line: to the console with the time before it, and kept. }
procedure Log(const ALine: string); overload;

{ Writes a formatted line. }
procedure Log(const AFormat: string; const AArgs: array of const); overload;

{ The lines from number AFrom on (the first line ever written is 0), as
  a JSON array of strings; ANext is the number to ask from next time.
  Lines no longer kept are left out. The caller frees the array. }
function LogSince(AFrom: Integer; out ANext: Integer): TJSONArray;

implementation

uses
  SyncObjs;

var
  { Guards the three below and the console. }
  Lock: TCriticalSection;
  { The lines kept. }
  Lines: TStringList;
  { The number of Lines[0]. }
  First: Integer = 0;

procedure Log(const ALine: string);
var
  S: string;
begin
  S := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + '  ' + ALine;
  Lock.Enter;
  try
    Lines.Add(S);
    while Lines.Count > LOG_KEPT do
    begin
      Lines.Delete(0);
      Inc(First);
    end;
    try
      WriteLn(S);
      Flush(Output);
    except
      // no console (a service): the lines kept are the log
    end;
  finally
    Lock.Leave;
  end;
end;

procedure Log(const AFormat: string; const AArgs: array of const);
begin
  Log(Format(AFormat, AArgs));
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
  // not freed at the end: the server's threads may still write while the
  // program closes

end.
