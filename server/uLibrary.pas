(* The books the server serves: every .epub in its folders and their sub
  folders, listed for /books and checked for /book and /slice.

  The folders are looked through again when a list is asked for and the
  last look is older than LIBRARY_SECONDS (a reader asks every 20 s; a
  Raspberry Pi's card should not be walked for each of several readers).
  A book is never opened here: title, author and cover are the reader's
  to find in the book itself, as with the Delphi BookManager.

  Any thread may call. *)
unit uLibrary;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, SyncObjs, fpjson;

const
  { A list is this many seconds old at most. }
  LIBRARY_SECONDS = 15;
  { Sub folders are followed this deep. }
  LIBRARY_DEPTH = 24;

type
  { The books. }
  TLibrary = class
  private
    { Guards the fields below. }
    FLock: TCriticalSection;
    { One look through the folders at a time. }
    FScanLock: TCriticalSection;
    { The folders. }
    FFolders: TStringDynArray;
    { The last list, as /books answers it ('' = none yet). }
    FList: string;
    { When it was made. }
    FListAt: TDateTime;
    { The books in it. }
    FCount: Integer;
    { Their bytes. }
    FBytes: Int64;
    { Looks through the folders and keeps the list. }
    procedure Scan;
  public
    { No folders yet. }
    constructor Create;
    { Frees it. }
    destructor Destroy; override;
    { The folders to serve; the list is made again at the next call. }
    procedure SetFolders(const AFolders: TStringDynArray);
    { The folders. }
    function Folders: TStringDynArray;
    { /books' answer: the books (path, name, folder, size, modified,
      downloadable, streamable) and no offers. }
    function BooksJson: string;
    { Whether APath is a book that may be read: an .epub that exists in
      one of the folders or their sub folders. }
    function MayGet(const APath: string): Boolean;
    { How many books the last list had, and their bytes; the folders are
      looked through first when the list is old. }
    procedure Totals(out ACount: Integer; out ABytes: Int64);
  end;

{ The bytes free for a user's files on the volume AFolder is on (-1 =
  not known). }
function FreeSpace(const AFolder: string): Int64;

{ Where choosing a folder starts: '/' and the user's own folder; on
  Windows the drives ('C:\'). }
function BrowseRoots: TStringDynArray;

{ The sub folders of AFolder (their names, sorted, hidden ones left out)
  into ADirs, and how many .epub files are in AFolder itself: False when
  it is not a folder that can be read. }
function BrowseFolder(const AFolder: string; ADirs: TStrings; out ABooks: Integer): Boolean;

implementation

uses
  DateUtils, {$ifdef windows} Windows, {$endif} {$ifdef unix} BaseUnix, Unix, {$endif} uLog;

function FreeSpace(const AFolder: string): Int64;
{$ifdef windows}
var
  Avail, Total, Unused: LARGE_INTEGER;
  W: UnicodeString;
{$endif}
{$ifdef unix}
var
  Info: TStatFS;
{$endif}
begin
  Result := -1;
  if (AFolder = '') or not DirectoryExists(AFolder) then
    Exit;
  {$ifdef windows}
  W := UTF8Decode(IncludeTrailingPathDelimiter(AFolder));
  if GetDiskFreeSpaceExW(PWideChar(W), @Avail, @Total, @Unused) then
    Result := Avail.QuadPart;
  {$endif}
  {$ifdef unix}
  if fpStatFS(PChar(AFolder), @Info) = 0 then
    Result := Int64(Info.bavail) * Int64(Info.bsize);
  {$endif}
end;

function BrowseRoots: TStringDynArray;
{$ifdef windows}
var
  Mask: LongWord;
  I: Integer;
{$else}
var
  Home: string;
{$endif}
begin
  Result := nil;
  {$ifdef windows}
  Mask := GetLogicalDrives;
  for I := 0 to 25 do
    if (Mask and (LongWord(1) shl I)) <> 0 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Chr(Ord('A') + I) + ':\';
    end;
  {$else}
  SetLength(Result, 1);
  Result[0] := '/';
  Home := ExcludeTrailingPathDelimiter(GetUserDir);
  if (Home <> '') and (Home <> '/') and DirectoryExists(Home) then
  begin
    SetLength(Result, 2);
    Result[1] := Home;
  end;
  {$endif}
end;

function BrowseFolder(const AFolder: string; ADirs: TStrings; out ABooks: Integer): Boolean;
var
  Rec: TSearchRec;
  Names: TStringList;
begin
  ABooks := 0;
  ADirs.Clear;
  Result := (AFolder <> '') and (Pos(#0, AFolder) = 0) and DirectoryExists(AFolder);
  if not Result then
    Exit;
  Names := TStringList.Create;
  try
    if FindFirst(IncludeTrailingPathDelimiter(AFolder) + '*', faAnyFile, Rec) = 0 then
      try
        repeat
          if (Rec.Name = '') or (Rec.Name[1] = '.') then
            Continue;
          if (Rec.Attr and faDirectory) <> 0 then
            Names.Add(Rec.Name)
          else if SameText(ExtractFileExt(Rec.Name), '.epub') then
            Inc(ABooks);
        until FindNext(Rec) <> 0;
      finally
        SysUtils.FindClose(Rec);
      end;
    Names.Sort;
    ADirs.AddStrings(Names);
  finally
    Names.Free;
  end;
end;

{ Whether a path begins with a folder's (which ends with a delimiter):
  capitals do not count where the file system does not count them. }
function Inside(const AFolder, APath: string): Boolean;
begin
  if Length(APath) <= Length(AFolder) then
    Exit(False);
  {$ifdef windows}
  Result := SameText(AFolder, Copy(APath, 1, Length(AFolder)));
  {$else}
  Result := AFolder = Copy(APath, 1, Length(AFolder));
  {$endif}
end;

{ TLibrary }

constructor TLibrary.Create;
begin
  inherited Create;
  // (the Windows unit has a TCriticalSection record of its own)
  FLock := SyncObjs.TCriticalSection.Create;
  FScanLock := SyncObjs.TCriticalSection.Create;
end;

destructor TLibrary.Destroy;
begin
  FScanLock.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TLibrary.SetFolders(const AFolders: TStringDynArray);
begin
  FLock.Enter;
  try
    FFolders := Copy(AFolders);
    FList := '';
  finally
    FLock.Leave;
  end;
end;

function TLibrary.Folders: TStringDynArray;
begin
  FLock.Enter;
  try
    Result := Copy(FFolders);
  finally
    FLock.Leave;
  end;
end;

procedure TLibrary.Scan;
var
  Root: TJSONObject;
  Books: TJSONArray;
  Seen: TStringList;
  List: TStringDynArray;
  Count: Integer;
  Bytes: Int64;
  Text, Top: string;
  I: Integer;

  { The books of ADir and, ADepth levels further, of its sub folders. }
  procedure Walk(const ADir: string; ADepth: Integer);
  var
    Rec: TSearchRec;
    Path: string;
    O: TJSONObject;
    Subs: TStringList;
    K: Integer;
  begin
    Subs := TStringList.Create;
    try
      if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, Rec) = 0 then
        try
          repeat
            if (Rec.Name = '.') or (Rec.Name = '..') then
              Continue;
            Path := IncludeTrailingPathDelimiter(ADir) + Rec.Name;
            if (Rec.Attr and faDirectory) <> 0 then
            begin
              // a link to a folder is not followed: it may lead back here
              {$warn symbol_platform off}
              if (Rec.Attr and faSymLink) = 0 then
                Subs.Add(Path);
              {$warn symbol_platform on}
              Continue;
            end;
            if not SameText(ExtractFileExt(Rec.Name), '.epub') then
              Continue;
            if Seen.IndexOf(ExpandFileName(Path)) >= 0 then
              Continue;
            Seen.Add(ExpandFileName(Path));
            O := TJSONObject.Create;
            O.Add('path', Path);
            O.Add('name', Rec.Name);
            O.Add('folder', Top);
            O.Add('size', Int64(Rec.Size));
            O.Add('modified', FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss".000Z"',
              LocalTimeToUniversal(FileDateToDateTime(Rec.Time))));
            // what a reader may do with it (the link's protocol, section
            // 7): the owner's own books - kept whole, and streamed
            O.Add('downloadable', 'always');
            O.Add('streamable', True);
            Books.Add(O);
            Inc(Count);
            Inc(Bytes, Rec.Size);
          until FindNext(Rec) <> 0;
        finally
          // (the Windows unit has a FindClose of its own)
          SysUtils.FindClose(Rec);
        end;
      if ADepth > 0 then
        for K := 0 to Subs.Count - 1 do
          Walk(Subs[K], ADepth - 1);
    finally
      Subs.Free;
    end;
  end;

begin
  List := Folders;
  Count := 0;
  Bytes := 0;
  Root := TJSONObject.Create;
  Seen := TStringList.Create;
  try
    {$ifdef windows}
    Seen.CaseSensitive := False;
    {$else}
    Seen.CaseSensitive := True;
    {$endif}
    Seen.Sorted := True;
    Books := TJSONArray.Create;
    Root.Add('books', Books);
    for I := 0 to High(List) do
    begin
      Top := List[I];
      if (Top <> '') and DirectoryExists(Top) then
        try
          Walk(Top, LIBRARY_DEPTH);
        except
          on E: Exception do
            Log('library: %s could not be read whole: %s', [Top, E.Message]);
        end;
    end;
    // nothing is offered to a reader yet (Send to device: not built)
    Root.Add('offers', TJSONArray.Create);
    Text := Root.AsJSON;
  finally
    Seen.Free;
    Root.Free;
  end;
  FLock.Enter;
  try
    FList := Text;
    FListAt := Now;
    FCount := Count;
    FBytes := Bytes;
  finally
    FLock.Leave;
  end;
end;

function TLibrary.BooksJson: string;
var
  Fresh: Boolean;
begin
  FLock.Enter;
  try
    Fresh := (FList <> '') and (SecondsBetween(Now, FListAt) < LIBRARY_SECONDS);
    Result := FList;
  finally
    FLock.Leave;
  end;
  if Fresh then
    Exit;
  FScanLock.Enter;
  try
    // whoever waited here finds the list another caller just made
    FLock.Enter;
    try
      Fresh := (FList <> '') and (SecondsBetween(Now, FListAt) < LIBRARY_SECONDS);
    finally
      FLock.Leave;
    end;
    if not Fresh then
      Scan;
  finally
    FScanLock.Leave;
  end;
  FLock.Enter;
  try
    Result := FList;
  finally
    FLock.Leave;
  end;
end;

function TLibrary.MayGet(const APath: string): Boolean;
var
  Full: string;
  List: TStringDynArray;
  I: Integer;
begin
  Result := False;
  if (APath = '') or (Pos(#0, APath) > 0) or not SameText(ExtractFileExt(APath), '.epub') then
    Exit;
  Full := ExpandFileName(APath);
  if not FileExists(Full) then
    Exit;
  List := Folders;
  for I := 0 to High(List) do
    if (List[I] <> '') and Inside(IncludeTrailingPathDelimiter(ExpandFileName(List[I])), Full) then
      Exit(True);
end;

procedure TLibrary.Totals(out ACount: Integer; out ABytes: Int64);
begin
  // the list is made again when it is old
  BooksJson;
  FLock.Enter;
  try
    ACount := FCount;
    ABytes := FBytes;
  finally
    FLock.Leave;
  end;
end;

end.
