(* BookManagerAdmin - the window of a headless BookManager (bookmanagerd),
  on another computer of the same network.

  Lazarus (LCL): Windows, Linux, macOS. No package beyond the LCL and
  those that come with Free Pascal. *)
program BookManagerAdmin;

{$mode objfpc}{$H+}

uses
  {$ifdef unix} cthreads, {$endif}
  Interfaces, // this includes the LCL widgetset
  Forms, uAdminMain;

{$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TAdminForm, AdminForm);
  Application.Run;
end.
