(* The server's settings: who it is, its book folders, its place at the
  link site and the programs paired with it - one JSON file, written
  whole beside itself and put in place by ONE rename each time something
  changes (delivery 24: never deleted first - a power cut between the two
  left no settings, and the next start made a new server of it).

  The file holds secrets (the link site's key, the tokens): on Unix it
  is made readable by its owner only, from its first byte. Every method
  may be called from any thread.

  A change that cannot be written is taken back and raises (delivery 29):
  what the server goes on with is what its file has. *)
unit uSettings;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, SyncObjs, fpjson;

const
  { The id of the pairing the command line's token gives (delivery 23):
    bookmanagerd run again with a setting, on the same computer. }
  LOCAL_CONTROL_ID = 'command-line';
  { The id of the pairing the admin token itself gives (link 1: the token
    sent as it is). }
  ADMIN_TOKEN_ID = 'admin-token';
  { How many pairings one admin token makes (/admin/adopt, delivery 65):
    the nonce of each is kept, so that its proof is taken once - then a new
    token is wanted. }
  ADOPT_NONCES_MOST = 256;

type
  { A program paired with the server. }
  TPairing = record
    { Its id: a reader's link id, or its install id at the link site. }
    Id: string;
    { Its name, as it said it (the device's name). }
    Name: string;
    { ROLE_READER or ROLE_ADMIN. }
    Role: string;
    { Its token. }
    Token: string;
    { When it was paired (text, UTC). }
    Since: string;
    { How it was paired: 'code' or 'ticket'. }
    How: string;
    { When it last called (0 = not since the server started). Not kept. }
    Seen: TDateTime;
    { The address it last called from. Not kept. }
    From: string;
  end;

  { Programs paired. }
  TPairings = array of TPairing;

  { Everything of the settings that is kept in the file, as it was before
    a change (delivery 29): put back when the change could not be written. }
  TSettingsState = record
    { The server's id. }
    Id: string;
    { Its name. }
    Name: string;
    { The name readers show it by. }
    Nick: string;
    { The first HTTP port tried. }
    Port: Integer;
    { The port the server last listened on. }
    Listening: Integer;
    { Whether a 6-digit code is offered. }
    CodePairing: Boolean;
    { The link site's key. }
    SiteKey: string;
    { What the owner calls the server there. }
    SiteLabel: string;
    { Whether an account has the server. }
    Claimed: Boolean;
    { The admin token. }
    AdminToken: string;
    { The command line's token. }
    LocalToken: string;
    { The book folders, a line each. }
    Folders: string;
    { The addresses announced to, a line each. }
    Direct: string;
    { The nonces the admin token's proofs came with, a line each. }
    Adopted: string;
    { The programs paired. }
    Paired: TPairings;
  end;

  { The settings. }
  TSettings = class
  private
    { Guards every field. }
    FLock: TCriticalSection;
    { The file. }
    FFileName: string;
    { The server's id. }
    FId: string;
    { Its name. }
    FName: string;
    { The name readers SHOW it by ('' = none; delivery 21). }
    FNick: string;
    { The first HTTP port tried. }
    FPort: Integer;
    { The port the server last listened on (0 = it never ran; delivery 29).
      Kept, so that the command line finds a running server whose first
      port was changed for its NEXT start: it is only where to look - what
      answers there still has to prove it is this server. }
    FListening: Integer;
    { Whether a 6-digit code is offered (shown in the admin program). }
    FCodePairing: Boolean;
    { The key the link site gave ('' = not made known). }
    FSiteKey: string;
    { The link site's address ('' = the real one). }
    FSiteUrl: string;
    { What the owner calls the server at the link site. }
    FSiteLabel: string;
    { Whether an account has the server (kept; asked again at each start
      when the site is reached). }
    FClaimed: Boolean;
    { A token typed into the admin program in place of a pairing ('' =
      none). }
    FAdminToken: string;
    { The command line's token (delivery 23): what bookmanagerd run again
      with a setting sends the running server - from this computer only.
      Made at the server's first start, kept in the file (which only its
      user reads). '' = not made yet. }
    FLocalToken: string;
    { The folders whose books are served. }
    FFolders: TStringList;
    { Addresses the announcements are also sent to. }
    FDirect: TStringList;
    { The nonces of the proofs of the admin token that were taken
      (/admin/adopt, delivery 65): none is taken twice. Kept; emptied when
      the admin token or the server's id changes - a proof is made with
      both, so the old ones are good for nothing then. }
    FAdopted: TStringList;
    { The programs paired. }
    FPaired: TPairings;
    { Writes the file; the lock is held. }
    procedure SaveLocked;
    { What is kept, as it is now; the lock is held. }
    function State: TSettingsState;
    { Writes the file - and when that cannot be done puts back AWas, what
      was kept before the change, and raises: the server never goes on with
      settings its file does not have (delivery 29). The lock is held. }
    procedure SaveOrUndo(const AWas: TSettingsState);
    { The index of the pairing with id AId, -1 = none; the lock is held. }
    function IndexOfId(const AId: string): Integer;
  public
    { The settings of AFileName, read if it exists, else made (a new id,
      the name "BookManager on <machine>") and written. }
    constructor Create(const AFileName: string);
    { Frees them. }
    destructor Destroy; override;
    { The file. }
    function FileName: string;
    { The server's id. }
    function Id: string;
    { Its name. }
    function Name: string;
    { The name readers SHOW it by - its owner's ("Bedroom server";
      delivery 21: announced and in /info as "nick"); '' = none, its name
      is shown. Nothing finds the server by it. }
    function Nick: string;
    { The first HTTP port tried. }
    function Port: Integer;
    { The port the server last listened on (0 = it never ran). }
    function Listening: Integer;
    { Whether a 6-digit code is offered. }
    function CodePairing: Boolean;
    { The link site's key ('' = not made known). }
    function SiteKey: string;
    { The link site's address ('' = the real one). }
    function SiteUrl: string;
    { What the owner calls the server at the link site. }
    function SiteLabel: string;
    { Whether an account has the server. }
    function Claimed: Boolean;
    { The admin token ('' = none). }
    function AdminToken: string;
    { The book folders. }
    function Folders: TStringDynArray;
    { The addresses announced to besides the broadcasts. }
    function Direct: TStringDynArray;
    { A new name (kept). Readers find their token by the server's NAME:
      those paired must pair again. }
    procedure SetName(const AName: string);
    { The name readers show it by (kept; '' takes it away). Unlike the
      name, nothing depends on it: readers stay paired. }
    procedure SetNick(const ANick: string);
    { Another first port (kept; used at the next start). }
    procedure SetPort(APort: Integer);
    { The port the server listens on now (kept). }
    procedure SetListening(APort: Integer);
    { Whether a 6-digit code is offered (kept). }
    procedure SetCodePairing(AValue: Boolean);
    { The link site's key and the label it was registered with (kept). }
    procedure SetSite(const AKey, ALabel: string);
    { A new id (kept): when the link site knows the old one and its key
      was lost. Every pairing is dropped - the readers knew the old id. }
    procedure NewId;
    { Whether an account has the server (kept). }
    procedure SetClaimed(AValue: Boolean);
    { The admin token (kept; '' = none). The nonces of the old one's proofs
      are forgotten. }
    procedure SetAdminToken(const AToken: string);
    { A proof of the admin token came with ANonce and was good: True, and
      the nonce kept, when it is the first time - False when a proof with it
      was taken before, or the token has made ADOPT_NONCES_MOST pairings. }
    function UseAdoptNonce(const ANonce: string): Boolean;
    { The command line's token (delivery 23; '' = not made yet). }
    function LocalToken: string;
    { The command line's token made when there is none (kept). }
    procedure EnsureLocalToken;
    { The book folders (kept): empty lines and doubles left out. }
    procedure SetFolders(const AFolders: array of string);
    { The addresses announced to (kept). }
    procedure SetDirect(const AHosts: array of string);
    { Whose token AToken is: False when nobody's. The admin token gives
      a pairing with the id 'admin-token'; the command line's token one
      with the id LOCAL_CONTROL_ID (the server takes it from this computer
      only). }
    function FindToken(const AToken: string; out APairing: TPairing): Boolean;
    { A call came with AToken: when, from where, and under which name
      ('' = not said). }
    procedure Touch(const AToken, AName, AFrom: string);
    { Pairs the program AId (kept): its new token. A pairing of the same
      id is replaced. }
    function AddPairing(const AId, AName, ARole, AHow: string): string;
    { Pairs the program AId with a token IT made (kept) - a reader that
      showed its code: the link's one token works both ways. A pairing of
      the same id is replaced. }
    procedure SetPairing(const AId, AName, ARole, AHow, AToken: string);
    { Whether the program AId is paired. }
    function IsPaired(const AId: string): Boolean;
    { Whether a pairing that only reads may be kept under AId (delivery
      29): not under an id that is paired to MANAGE the server - a reader's
      pairing took its place and its right away - and not under the two ids
      of the tokens that are no pairings (ADMIN_TOKEN_ID, LOCAL_CONTROL_ID). }
    function ReaderMayTake(const AId: string): Boolean;
    { Ends the pairing of AId (kept): False when there was none. }
    function RemovePairing(const AId: string): Boolean;
    { The pairings without their tokens, as JSON. The caller frees it. }
    function PairedJson: TJSONArray;
    { How many are paired. }
    function PairedCount: Integer;
    { The token of the program paired under AId ('' = none) - a link 2
      proof is checked with it (delivery 26: by the id, never a name;
      not the admin token or the command line's). }
    function TokenOfId(const AId: string): string;
  end;

{ The folder the settings are kept in when none is named: the user's
  configuration folder for "bookmanagerd". }
function DefaultSettingsFile: string;

implementation

uses
  DateUtils, {$ifdef unix} BaseUnix, {$endif} uLinkCommon;

const
  { The text a time is kept as. }
  STAMP = 'yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"';

{$ifdef windows}
{ kernel32's MoveFileExW, under a name of its own: a rename that takes
  the place of the file there. }
function WinMoveFileEx(AFrom, ATo: PWideChar; AFlags: LongWord): LongBool; stdcall;
  external 'kernel32' name 'MoveFileExW';

{ kernel32's FlushFileBuffers, under a name of its own (delivery 28): what
  was written to the file AHandle is on the disk when it comes back -
  MOVEFILE_WRITE_THROUGH waits for the rename, not for the file's bytes. }
function WinFlushFile(AHandle: THandle): LongBool; stdcall; external 'kernel32' name 'FlushFileBuffers';

const
  { MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH. }
  WIN_MOVE_OVER = 1 or 8;
{$endif}

{$ifdef unix}
{ The C library's fsync, under a name of its own (delivery 25: BaseUnix
  of Free Pascal 3.2.2 has no fpFsync): what was written to the file
  AHandle is on the disk when it comes back. }
function SettingsSync(AHandle: Longint): Longint; cdecl; external 'c' name 'fsync';

{ The folder AFolder's own entries on the disk (delivery 65): a rename is
  one of them, and without this a power cut just after a save could bring
  the old settings back - a pairing just made, gone. What a file system
  does not do for a folder is no error. }
procedure SyncFolder(const AFolder: string);
var
  Handle: cint;
begin
  Handle := fpOpen(PChar(AFolder), O_RDONLY, 0);
  if Handle < 0 then
    Exit;
  SettingsSync(Handle);
  fpClose(Handle);
end;
{$endif}

function DefaultSettingsFile: string;
begin
  Result := IncludeTrailingPathDelimiter(GetAppConfigDir(False)) + 'bookmanagerd.json';
end;

{ The strings of a JSON array of AObject (nothing when it is not there). }
procedure ReadStrings(AObject: TJSONObject; const AName: string; AInto: TStringList);
var
  A: TJSONData;
  I: Integer;
begin
  AInto.Clear;
  A := AObject.Find(AName, jtArray);
  if A = nil then
    Exit;
  for I := 0 to A.Count - 1 do
    if (A.Items[I].JSONType = jtString) and (Trim(A.Items[I].AsString) <> '') then
      AInto.Add(Trim(A.Items[I].AsString));
end;

{ A list's lines as a JSON array. }
function StringsJson(AList: TStringList): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to AList.Count - 1 do
    Result.Add(AList[I]);
end;

{ A list's lines as an array. }
function StringsArray(AList: TStringList): TStringDynArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, AList.Count);
  for I := 0 to AList.Count - 1 do
    Result[I] := AList[I];
end;

{ TSettings }

constructor TSettings.Create(const AFileName: string);
var
  L: TStringList;
  Root: TJSONObject;
  A: TJSONData;
  O: TJSONObject;
  I: Integer;
  P: TPairing;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FFolders := TStringList.Create;
  FDirect := TStringList.Create;
  FAdopted := TStringList.Create;
  FFileName := ExpandFileName(AFileName);
  FPort := LINK_HTTP_PORT;
  FCodePairing := True;
  Root := nil;
  // a build before 24 deleted the file before it renamed the new one: a
  // new one left beside nothing is the settings
  if not FileExists(FFileName) and FileExists(FFileName + '.tmp') then
    RenameFile(FFileName + '.tmp', FFileName);
  if FileExists(FFileName) then
  begin
    L := TStringList.Create;
    try
      L.LoadFromFile(FFileName);
      Root := ParseJsonObject(L.Text);
    finally
      L.Free;
    end;
    // never start over on a file that is there but cannot be read: its
    // pairings and the link site's key would be lost with the next save
    if Root = nil then
      raise Exception.CreateFmt('the settings in %s are not readable JSON: mend the file or move it away',
        [FFileName]);
  end;
  if Root <> nil then
    try
      FId := CleanId(JStr(Root, 'id'));
      FName := Trim(JStr(Root, 'name'));
      FNick := Trim(JStr(Root, 'nick'));
      FPort := JInt(Root, 'port', LINK_HTTP_PORT);
      FListening := JInt(Root, 'listening', 0);
      FCodePairing := JBool(Root, 'codePairing', True);
      FSiteKey := JStr(Root, 'siteKey');
      FSiteUrl := Trim(JStr(Root, 'siteUrl'));
      FSiteLabel := JStr(Root, 'siteLabel');
      FClaimed := JBool(Root, 'claimed', False) and (FSiteKey <> '');
      FAdminToken := Trim(JStr(Root, 'adminToken'));
      FLocalToken := Trim(JStr(Root, 'localToken'));
      ReadStrings(Root, 'folders', FFolders);
      ReadStrings(Root, 'direct', FDirect);
      ReadStrings(Root, 'adopted', FAdopted);
      A := Root.Find('paired', jtArray);
      if A <> nil then
        for I := 0 to A.Count - 1 do
          if A.Items[I] is TJSONObject then
          begin
            O := TJSONObject(A.Items[I]);
            P.Id := CleanId(JStr(O, 'id'));
            P.Name := JStr(O, 'name');
            P.Role := JStr(O, 'role', ROLE_READER);
            P.Token := JStr(O, 'token');
            P.Since := JStr(O, 'since');
            P.How := JStr(O, 'how');
            P.Seen := 0;
            P.From := '';
            // only the two roles there are: anything else reads books
            if P.Role <> ROLE_ADMIN then
              P.Role := ROLE_READER;
            if (P.Id <> '') and (P.Token <> '') then
            begin
              SetLength(FPaired, Length(FPaired) + 1);
              FPaired[High(FPaired)] := P;
            end;
          end;
    finally
      Root.Free;
    end;
  if (FPort < 1) or (FPort > 65535) then
    FPort := LINK_HTTP_PORT;
  if (FListening < 1) or (FListening > 65535) then
    FListening := 0;
  if (FId = '') or (FName = '') then
  begin
    if FId = '' then
      FId := NewLinkId;
    if FName = '' then
    begin
      FName := MachineName;
      if FName <> '' then
        FName := APP_SERVER + ' on ' + FName
      else
        FName := APP_SERVER;
    end;
    FLock.Enter;
    try
      SaveLocked;
    finally
      FLock.Leave;
    end;
  end;
end;

destructor TSettings.Destroy;
begin
  FFolders.Free;
  FDirect.Free;
  FAdopted.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TSettings.SaveLocked;
var
  Root, O: TJSONObject;
  A: TJSONArray;
  F: TFileStream;
  I: Integer;
  Temp, Whole: string;
  Moved: Boolean;
  {$ifdef windows}
  WideFrom, WideTo: UnicodeString;
  {$endif}
begin
  Root := TJSONObject.Create;
  try
    Root.Add('id', FId);
    Root.Add('name', FName);
    if FNick <> '' then
      Root.Add('nick', FNick);
    Root.Add('port', FPort);
    if FListening > 0 then
      Root.Add('listening', FListening);
    Root.Add('codePairing', FCodePairing);
    Root.Add('siteKey', FSiteKey);
    Root.Add('siteUrl', FSiteUrl);
    Root.Add('siteLabel', FSiteLabel);
    Root.Add('claimed', FClaimed);
    Root.Add('adminToken', FAdminToken);
    if FLocalToken <> '' then
      Root.Add('localToken', FLocalToken);
    Root.Add('folders', StringsJson(FFolders));
    Root.Add('direct', StringsJson(FDirect));
    if FAdopted.Count > 0 then
      Root.Add('adopted', StringsJson(FAdopted));
    A := TJSONArray.Create;
    Root.Add('paired', A);
    for I := 0 to High(FPaired) do
    begin
      O := TJSONObject.Create;
      O.Add('id', FPaired[I].Id);
      O.Add('name', FPaired[I].Name);
      O.Add('role', FPaired[I].Role);
      O.Add('token', FPaired[I].Token);
      O.Add('since', FPaired[I].Since);
      O.Add('how', FPaired[I].How);
      A.Add(O);
    end;
    Whole := Root.FormatJSON + LineEnding;
    ForceDirectories(ExtractFilePath(FFileName));
    // written beside the file and put in its place whole
    Temp := FFileName + '.tmp';
    // (one left over may be anybody's to read: made anew)
    DeleteFile(Temp);
    // its owner only from its making (Unix): the key and the tokens are
    // in it
    F := TFileStream.Create(Temp, fmCreate, &600);
    try
      F.WriteBuffer(Whole[1], Length(Whole));
      // on the disk before it takes the old file's place - and when it
      // cannot be put there (a full or failing disk), the old file stays
      // (delivery 65: what fsync said was not looked at)
      {$ifdef unix}
      if SettingsSync(F.Handle) <> 0 then
        raise Exception.CreateFmt('the settings could not be written to %s (not on the disk)', [Temp]);
      {$endif}
      {$ifdef windows}
      WinFlushFile(F.Handle);
      {$endif}
    finally
      F.Free;
    end;
    {$ifdef unix}
    fpChmod(Temp, &600);
    // rename(2) puts it in the old file's place in one step
    Moved := RenameFile(Temp, FFileName);
    if Moved then
      SyncFolder(ExtractFileDir(FFileName));
    {$else}
    {$ifdef windows}
    WideFrom := UTF8Decode(Temp);
    WideTo := UTF8Decode(FFileName);
    Moved := WinMoveFileEx(PWideChar(WideFrom), PWideChar(WideTo), WIN_MOVE_OVER);
    {$else}
    Moved := (not FileExists(FFileName) or DeleteFile(FFileName)) and RenameFile(Temp, FFileName);
    {$endif}
    {$endif}
    if not Moved then
      raise Exception.CreateFmt('the settings could not be written to %s', [FFileName]);
  finally
    Root.Free;
  end;
end;

function TSettings.State: TSettingsState;
begin
  Result.Id := FId;
  Result.Name := FName;
  Result.Nick := FNick;
  Result.Port := FPort;
  Result.Listening := FListening;
  Result.CodePairing := FCodePairing;
  Result.SiteKey := FSiteKey;
  Result.SiteLabel := FSiteLabel;
  Result.Claimed := FClaimed;
  Result.AdminToken := FAdminToken;
  Result.LocalToken := FLocalToken;
  Result.Folders := FFolders.Text;
  Result.Direct := FDirect.Text;
  Result.Adopted := FAdopted.Text;
  Result.Paired := Copy(FPaired);
end;

procedure TSettings.SaveOrUndo(const AWas: TSettingsState);
begin
  try
    SaveLocked;
  except
    FId := AWas.Id;
    FName := AWas.Name;
    FNick := AWas.Nick;
    FPort := AWas.Port;
    FListening := AWas.Listening;
    FCodePairing := AWas.CodePairing;
    FSiteKey := AWas.SiteKey;
    FSiteLabel := AWas.SiteLabel;
    FClaimed := AWas.Claimed;
    FAdminToken := AWas.AdminToken;
    FLocalToken := AWas.LocalToken;
    FFolders.Text := AWas.Folders;
    FDirect.Text := AWas.Direct;
    FAdopted.Text := AWas.Adopted;
    FPaired := Copy(AWas.Paired);
    raise;
  end;
end;

function TSettings.IndexOfId(const AId: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(FPaired) do
    if FPaired[I].Id = AId then
      Exit(I);
end;

function TSettings.FileName: string;
begin
  Result := FFileName;
end;

function TSettings.Id: string;
begin
  FLock.Enter;
  try
    Result := FId;
  finally
    FLock.Leave;
  end;
end;

function TSettings.Name: string;
begin
  FLock.Enter;
  try
    Result := FName;
  finally
    FLock.Leave;
  end;
end;

function TSettings.Port: Integer;
begin
  FLock.Enter;
  try
    Result := FPort;
  finally
    FLock.Leave;
  end;
end;

function TSettings.Listening: Integer;
begin
  FLock.Enter;
  try
    Result := FListening;
  finally
    FLock.Leave;
  end;
end;

function TSettings.CodePairing: Boolean;
begin
  FLock.Enter;
  try
    Result := FCodePairing;
  finally
    FLock.Leave;
  end;
end;

function TSettings.SiteKey: string;
begin
  FLock.Enter;
  try
    Result := FSiteKey;
  finally
    FLock.Leave;
  end;
end;

function TSettings.SiteUrl: string;
begin
  FLock.Enter;
  try
    Result := FSiteUrl;
  finally
    FLock.Leave;
  end;
end;

function TSettings.SiteLabel: string;
begin
  FLock.Enter;
  try
    Result := FSiteLabel;
  finally
    FLock.Leave;
  end;
end;

function TSettings.Claimed: Boolean;
begin
  FLock.Enter;
  try
    Result := FClaimed;
  finally
    FLock.Leave;
  end;
end;

function TSettings.AdminToken: string;
begin
  FLock.Enter;
  try
    Result := FAdminToken;
  finally
    FLock.Leave;
  end;
end;

function TSettings.Folders: TStringDynArray;
begin
  FLock.Enter;
  try
    Result := StringsArray(FFolders);
  finally
    FLock.Leave;
  end;
end;

function TSettings.Direct: TStringDynArray;
begin
  FLock.Enter;
  try
    Result := StringsArray(FDirect);
  finally
    FLock.Leave;
  end;
end;

function TSettings.Nick: string;
begin
  FLock.Enter;
  try
    Result := FNick;
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetNick(const ANick: string);
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    FNick := Trim(ANick);
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetName(const AName: string);
var
  Was: TSettingsState;
begin
  if Trim(AName) = '' then
    Exit;
  FLock.Enter;
  try
    Was := State;
    FName := Trim(AName);
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetPort(APort: Integer);
var
  Was: TSettingsState;
begin
  if (APort < 1) or (APort > 65535) then
    Exit;
  FLock.Enter;
  try
    Was := State;
    FPort := APort;
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetListening(APort: Integer);
var
  Was: TSettingsState;
begin
  if (APort < 1) or (APort > 65535) then
    Exit;
  FLock.Enter;
  try
    if FListening = APort then
      Exit;
    Was := State;
    FListening := APort;
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetCodePairing(AValue: Boolean);
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    FCodePairing := AValue;
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetSite(const AKey, ALabel: string);
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    FSiteKey := AKey;
    FSiteLabel := ALabel;
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.NewId;
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    FId := NewLinkId;
    FSiteKey := '';
    FClaimed := False;
    SetLength(FPaired, 0);
    // (a proof of the admin token names the id: the old ones are no proofs)
    FAdopted.Clear;
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetClaimed(AValue: Boolean);
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    if FClaimed <> AValue then
    begin
      FClaimed := AValue;
      SaveOrUndo(Was);
    end;
  finally
    FLock.Leave;
  end;
end;

function TSettings.LocalToken: string;
begin
  FLock.Enter;
  try
    Result := FLocalToken;
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.EnsureLocalToken;
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    if FLocalToken <> '' then
      Exit;
    FLocalToken := NewToken;
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetAdminToken(const AToken: string);
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    if FAdminToken <> Trim(AToken) then
      FAdopted.Clear;
    FAdminToken := Trim(AToken);
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

function TSettings.UseAdoptNonce(const ANonce: string): Boolean;
var
  Was: TSettingsState;
  Nonce: string;
begin
  Nonce := LowerCase(Trim(ANonce));
  if Nonce = '' then
    Exit(False);
  FLock.Enter;
  try
    // looked for and kept in one step: two at once are taken once
    Result := (FAdopted.IndexOf(Nonce) < 0) and (FAdopted.Count < ADOPT_NONCES_MOST);
    if not Result then
      Exit;
    Was := State;
    FAdopted.Add(Nonce);
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

{ AValues into AList: trimmed, no empty lines, no doubles. }
procedure FillList(AList: TStringList; const AValues: array of string);
var
  I: Integer;
  S: string;
begin
  AList.Clear;
  for I := 0 to High(AValues) do
  begin
    S := Trim(AValues[I]);
    if (S <> '') and (AList.IndexOf(S) < 0) then
      AList.Add(S);
  end;
end;

procedure TSettings.SetFolders(const AFolders: array of string);
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    FillList(FFolders, AFolders);
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.SetDirect(const AHosts: array of string);
var
  Was: TSettingsState;
begin
  FLock.Enter;
  try
    Was := State;
    FillList(FDirect, AHosts);
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

function TSettings.FindToken(const AToken: string; out APairing: TPairing): Boolean;
var
  I: Integer;
begin
  Result := False;
  APairing.Id := '';
  APairing.Name := '';
  APairing.Role := '';
  APairing.Token := '';
  APairing.Since := '';
  APairing.How := '';
  APairing.Seen := 0;
  APairing.From := '';
  if AToken = '' then
    Exit;
  FLock.Enter;
  try
    for I := 0 to High(FPaired) do
      if SameSecret(FPaired[I].Token, AToken) then
      begin
        APairing := FPaired[I];
        Exit(True);
      end;
    if SameSecret(FLocalToken, AToken) then
    begin
      APairing.Id := LOCAL_CONTROL_ID;
      APairing.Name := 'the command line';
      APairing.Role := ROLE_ADMIN;
      APairing.Token := FLocalToken;
      Exit(True);
    end;
    if SameSecret(FAdminToken, AToken) then
    begin
      APairing.Id := ADMIN_TOKEN_ID;
      APairing.Name := 'the admin token';
      APairing.Role := ROLE_ADMIN;
      APairing.Token := FAdminToken;
      Result := True;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TSettings.Touch(const AToken, AName, AFrom: string);
var
  I: Integer;
begin
  if AToken = '' then
    Exit;
  FLock.Enter;
  try
    for I := 0 to High(FPaired) do
      if SameSecret(FPaired[I].Token, AToken) then
      begin
        FPaired[I].Seen := Now;
        FPaired[I].From := AFrom;
        // the name it goes by now (kept with the next save)
        if (AName <> '') and (Length(AName) <= 80) then
          FPaired[I].Name := AName;
        Break;
      end;
  finally
    FLock.Leave;
  end;
end;

function TSettings.AddPairing(const AId, AName, ARole, AHow: string): string;
begin
  Result := NewToken;
  SetPairing(AId, AName, ARole, AHow, Result);
end;

procedure TSettings.SetPairing(const AId, AName, ARole, AHow, AToken: string);
var
  Was: TSettingsState;
  I: Integer;
begin
  FLock.Enter;
  try
    Was := State;
    I := IndexOfId(AId);
    if I < 0 then
    begin
      SetLength(FPaired, Length(FPaired) + 1);
      I := High(FPaired);
    end;
    FPaired[I].Id := AId;
    FPaired[I].Name := AName;
    FPaired[I].Role := ARole;
    FPaired[I].Token := AToken;
    FPaired[I].Since := FormatDateTime(STAMP, LocalTimeToUniversal(Now));
    FPaired[I].How := AHow;
    FPaired[I].Seen := 0;
    FPaired[I].From := '';
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

function TSettings.IsPaired(const AId: string): Boolean;
begin
  FLock.Enter;
  try
    Result := IndexOfId(AId) >= 0;
  finally
    FLock.Leave;
  end;
end;

function TSettings.ReaderMayTake(const AId: string): Boolean;
var
  I: Integer;
begin
  if (AId = '') or (AId = ADMIN_TOKEN_ID) or (AId = LOCAL_CONTROL_ID) then
    Exit(False);
  FLock.Enter;
  try
    I := IndexOfId(AId);
    Result := (I < 0) or (FPaired[I].Role <> ROLE_ADMIN);
  finally
    FLock.Leave;
  end;
end;

function TSettings.RemovePairing(const AId: string): Boolean;
var
  Was: TSettingsState;
  I, K: Integer;
begin
  FLock.Enter;
  try
    Was := State;
    I := IndexOfId(AId);
    Result := I >= 0;
    if not Result then
      Exit;
    for K := I to High(FPaired) - 1 do
      FPaired[K] := FPaired[K + 1];
    SetLength(FPaired, Length(FPaired) - 1);
    SaveOrUndo(Was);
  finally
    FLock.Leave;
  end;
end;

function TSettings.PairedJson: TJSONArray;
var
  I: Integer;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  FLock.Enter;
  try
    for I := 0 to High(FPaired) do
    begin
      O := TJSONObject.Create;
      O.Add('id', FPaired[I].Id);
      O.Add('name', FPaired[I].Name);
      O.Add('role', FPaired[I].Role);
      O.Add('since', FPaired[I].Since);
      O.Add('how', FPaired[I].How);
      O.Add('from', FPaired[I].From);
      // seconds since its last call, -1 = none since the server started
      if FPaired[I].Seen = 0 then
        O.Add('idle', -1)
      else
        O.Add('idle', Integer(SecondsBetween(Now, FPaired[I].Seen)));
      Result.Add(O);
    end;
  finally
    FLock.Leave;
  end;
end;

function TSettings.PairedCount: Integer;
begin
  FLock.Enter;
  try
    Result := Length(FPaired);
  finally
    FLock.Leave;
  end;
end;

function TSettings.TokenOfId(const AId: string): string;
var
  I: Integer;
begin
  Result := '';
  if AId = '' then
    Exit;
  FLock.Enter;
  try
    I := IndexOfId(CleanId(AId));
    if I >= 0 then
      Result := FPaired[I].Token;
  finally
    FLock.Leave;
  end;
end;

end.
