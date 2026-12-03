(* The version of the headless BookManager and of its admin program.

  major.minor.build, as epubunum's: VERSION_BUILD is the number of the
  delivery that last changed this repository. Versions are compared part
  by part as integers. *)
unit uVersion;

{$mode objfpc}{$H+}

interface

const
  { Changes only when the owner says. }
  VERSION_MAJOR = 0;
  { Changes only when the owner says. }
  VERSION_MINOR = 0;
  { The delivery that last changed the repository. }
  VERSION_BUILD = 19;

{ The version as text: '0.0.1'. }
function VersionText: string;

implementation

uses
  SysUtils;

function VersionText: string;
begin
  Result := Format('%d.%d.%d', [VERSION_MAJOR, VERSION_MINOR, VERSION_BUILD]);
end;

end.
