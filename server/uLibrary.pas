(* The books the server serves: every .epub and, since delivery 81, every
  audiobook's file (.m4b, .m4a, .mp3) in its folders and their sub folders,
  listed for /books and checked for /book and /slice.

  AN AUDIOBOOK (epubunum's notes/ui-audio-only.md) is listed as any book: no
  field of /books says which kind one is, the reader knows it by its name's
  end. A folder of .mp3 files is an entry a file - the reader puts them
  together, by tags that only it reads. BookTypeOf is the one place that
  says what is a book.

  The folders are looked through again when a list is asked for and the
  last look is older than LIBRARY_SECONDS (a reader asks every 20 s; a
  Raspberry Pi's card should not be walked for each of several readers).
  A book is never opened here: title, author and cover are the reader's
  to find in the book itself, as with the Delphi BookManager.

  A name that begins with a dot is neither listed nor served (delivery
  29), a file or a folder: the "._Title.epub" a Mac leaves beside each
  book on a USB drive is no book, and ".Trash-1000" holds the ones thrown
  away. A book folder itself may be so named.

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
  { Totals has the folders looked through again, behind its answer, when
    the list is this many seconds old. }
  TOTALS_SECONDS = 60;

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
    { Those of them that are audiobooks. }
    FAudio: Integer;
    { Their bytes. }
    FBytes: Int64;
    { Counts the calls of SetFolders: a look begun before one is not
      kept after it. }
    FGeneration: Integer;
    { A look for Totals is on its way in a thread of its own. }
    FRefreshing: Boolean;
    { Looks through the folders and keeps the list. }
    procedure Scan;
    { One look. False, and nothing kept, when the folders were set while
      it went on - unless AKeep. }
    function ScanOnce(AKeep: Boolean): Boolean;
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
    { Whether APath is a book that may be read: a file BookTypeOf knows that
      exists in one of the folders or their sub folders. AFull: the path that was
      looked at, whole - THE ONE TO OPEN (delivery 29: the path as the
      caller wrote it was opened, which is not the same text - "~", a
      backslash and ".." are taken apart on the way to AFull); '' when
      the answer is False. }
    function MayGet(const APath: string; out AFull: string): Boolean;
    { How many books the last list had, how many of those are audiobooks
      (AAudio; the .mp3 files of one folder count as ONE: most often they
      are - the server does not read the tags that would say), and the
      bytes of them all - at once: the
      folders are looked through first only when there is no list (the
      start, SetFolders); an old list is made again in a thread of its
      own, for the next call (delivery 24: the admin program asks every
      2 s and waits 4). }
    procedure Totals(out ACount, AAudio: Integer; out ABytes: Int64);
  end;

{ The type a book's file is sent as, by its name's end (any case):
  application/epub+zip for an .epub, audio/mp4 for an .m4b or .m4a,
  audio/mpeg for an .mp3; '' = no book. The kinds are those of epubunum's
  IsAudioBookName and of PicoPanel's catalog_type. }
function BookTypeOf(const AFileName: string): string;

{ The bytes free for a user's files on the volume AFolder is on (-1 =
  not known). }
function FreeSpace(const AFolder: string): Int64;

{ Where choosing a folder starts: '/' and the user's own folder; on
  Windows the drives ('C:\'). }
function BrowseRoots: TStringDynArray;

{ The sub folders of AFolder (their names, sorted, hidden ones left out)
  into ADirs, and how many books are in AFolder itself (its .mp3 files
  count as one, as in TLibrary.Totals): False when it is not a folder that
  can be read. }
function BrowseFolder(const AFolder: string; ADirs: TStrings; out ABooks: Integer): Boolean;

implementation

uses
  // Unix gives fpStatFS and its TStatFS (BaseUnix was named too: unused -
  // the compiler's hint, delivery 48)
  DateUtils, {$ifdef windows} Windows, {$endif} {$ifdef unix} Unix, {$endif} uLog;

function BookTypeOf(const AFileName: string): string;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(AFileName));
  if Ext = '.epub' then
    Result := 'application/epub+zip'
  else if (Ext = '.m4b') or (Ext = '.m4a') then
    Result := 'audio/mp4'
  else if Ext = '.mp3' then
    Result := 'audio/mpeg'
  else
    Result := '';
end;

{ Whether a book's file is one of an .mp3 book's, which may have many. }
function IsMp3(const AFileName: string): Boolean;
begin
  Result := SameText(ExtractFileExt(AFileName), '.mp3');
end;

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
  Mp3: Boolean;
begin
  ABooks := 0;
  Mp3 := False;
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
          else if IsMp3(Rec.Name) then
          begin
            // a folder's .mp3 files: one book
            if not Mp3 then
              Inc(ABooks);
            Mp3 := True;
          end
          else if BookTypeOf(Rec.Name) <> '' then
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

{$warn symbol_platform off}
const
  { What FindFirst is asked for: everything, links too. Without faSymLink
    FPC's FindFirst on Unix stat()s each entry - it follows a link and
    never says it is one, so the walk below followed links to folders
    whatever it meant (delivery 28). }
  FIND_ALL = faAnyFile or faSymLink;
{$warn symbol_platform on}

{$ifdef windows}
{ Whether a reparse point's tag (winnt.h) makes it a link: a junction or
  mounted folder, a symbolic link, WSL's. Others are not - OneDrive's files
  and folders above all, which are reparse points too. }
function TagIsLink(ATag: DWORD): Boolean;
begin
  Result := (ATag = $A0000003) or (ATag = $A000000C) or (ATag = $A000001D);
end;
{$endif}

{ Whether an entry FindFirst / FindNext found (asked with FIND_ALL) is a
  link, to a folder or to a file. }
function RecIsLink(const ARec: TSearchRec): Boolean;
begin
  {$warn symbol_platform off}
  Result := (ARec.Attr and faSymLink) <> 0;
  {$warn symbol_platform on}
  {$ifdef windows}
  if Result then
    Result := TagIsLink(ARec.FindData.dwReserved0);
  {$endif}
end;

{ Whether APath is a link (its own entry, not what it leads to) - or is
  not there: True then too. }
function PathIsLink(const APath: string): Boolean;
{$ifdef windows}
var
  Rec: TSearchRec;
{$else}
var
  Attr: Longint;
{$endif}
begin
  Result := True;
  {$ifdef windows}
  // (no name on Windows has a * or a ?: FindFirst finds this one entry)
  if FindFirst(APath, FIND_ALL, Rec) <> 0 then
    Exit;
  try
    Result := RecIsLink(Rec);
  finally
    SysUtils.FindClose(Rec);
  end;
  {$else}
  // FPC's FileGetAttr lstat()s on Unix: a link says faSymLink
  Attr := FileGetAttr(APath);
  {$warn symbol_platform off}
  Result := (Attr = -1) or ((Attr and faSymLink) <> 0);
  {$warn symbol_platform on}
  {$endif}
end;

{ Whether no part of APath below the folder ATop (which ends with a
  delimiter, and which APath is inside) is a link, and every part is
  there. The folder itself may be one (a drive mounted elsewhere). }
function NoLinkBelow(const ATop, APath: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := Length(ATop) + 1 to Length(APath) + 1 do
    if ((I > Length(APath)) or (APath[I] = PathDelim)) and PathIsLink(Copy(APath, 1, I - 1)) then
      Exit;
  Result := True;
end;

{ Whether no part of APath below the folder ATop (which ends with a
  delimiter, and which APath is inside) has a name that begins with a dot:
  what the walk leaves out is not served either (delivery 29). }
function NoHiddenBelow(const ATop, APath: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := Length(ATop) + 1 to Length(APath) do
    if (APath[I] = '.') and (APath[I - 1] = PathDelim) then
      Exit;
  Result := True;
end;

type
  { One look through the folders behind Totals' back (freed when done). }
  TRefreshThread = class(TThread)
  private
    { Whose books. }
    FOwner: TLibrary;
  protected
    { Looks. }
    procedure Execute; override;
  public
    { Starts looking through AOwner's folders. }
    constructor Create(AOwner: TLibrary);
  end;

constructor TRefreshThread.Create(AOwner: TLibrary);
begin
  FOwner := AOwner;
  // not Start from in here (delivery 29): a thread that is done at once
  // freed itself before this constructor had come back. Free Pascal starts
  // a thread made so once it is whole (TThread.AfterConstruction)
  FreeOnTerminate := True;
  inherited Create(False);
end;

procedure TRefreshThread.Execute;
begin
  try
    try
      FOwner.BooksJson;
    except
      on E: Exception do
        Log('library: %s', [E.Message]);
    end;
  finally
    FOwner.FLock.Enter;
    try
      FOwner.FRefreshing := False;
    finally
      FOwner.FLock.Leave;
    end;
  end;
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
    Inc(FGeneration);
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
  Turn: Integer;
begin
  // a look the folders were set under is made again; the third is kept
  // whatever happened (somebody waits for a list)
  for Turn := 1 to 3 do
    if ScanOnce(Turn = 3) then
      Break;
end;

function TLibrary.ScanOnce(AKeep: Boolean): Boolean;
var
  Root: TJSONObject;
  Books: TJSONArray;
  Seen: TStringList;
  List: TStringDynArray;
  Count, Audio: Integer;
  Bytes: Int64;
  Text, Top: string;
  I, Generation: Integer;

  { The books of ADir and, ADepth levels further, of its sub folders. }
  procedure Walk(const ADir: string; ADepth: Integer);
  var
    Rec: TSearchRec;
    Path: string;
    O: TJSONObject;
    Subs: TStringList;
    K: Integer;
    Mp3: Boolean;
  begin
    // an .mp3 file of this folder was counted: the others are its book's
    Mp3 := False;
    Subs := TStringList.Create;
    try
      if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', FIND_ALL, Rec) = 0 then
        try
          repeat
            // '.' and '..' - and every name that begins with a dot, a file's
            // or a folder's (delivery 29: a Mac's "._Title.epub", the bin)
            if (Rec.Name = '') or (Rec.Name[1] = '.') then
              Continue;
            Path := IncludeTrailingPathDelimiter(ADir) + Rec.Name;
            // a link is neither followed nor listed: a folder's may lead
            // back here, and what is listed is what MayGet serves, which
            // takes no link (delivery 28)
            if RecIsLink(Rec) then
              Continue;
            if (Rec.Attr and faDirectory) <> 0 then
            begin
              Subs.Add(Path);
              Continue;
            end;
            if BookTypeOf(Rec.Name) = '' then
              Continue;
            if Seen.IndexOf(ExpandFileName(Path)) >= 0 then
              Continue;
            Seen.Add(ExpandFileName(Path));
            O := TJSONObject.Create;
            O.Add('path', Path);
            O.Add('name', Rec.Name);
            O.Add('folder', Top);
            O.Add('size', Int64(Rec.Size));
            // TimeStamp, not FileDateToDateTime(Time): Time is deprecated
            // from FPC 3.2.4 (the Mac's), TimeStamp is in 3.2.2 already
            O.Add('modified', FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss".000Z"',
              LocalTimeToUniversal(Rec.TimeStamp)));
            // what a reader may do with it (the link's protocol, section
            // 7): the owner's own books - kept whole, and streamed
            O.Add('downloadable', 'always');
            O.Add('streamable', True);
            Books.Add(O);
            Inc(Bytes, Rec.Size);
            if IsMp3(Rec.Name) then
            begin
              if Mp3 then
                Continue;
              Mp3 := True;
            end;
            Inc(Count);
            if not SameText(ExtractFileExt(Rec.Name), '.epub') then
              Inc(Audio);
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
  FLock.Enter;
  try
    List := Copy(FFolders);
    Generation := FGeneration;
  finally
    FLock.Leave;
  end;
  Count := 0;
  Audio := 0;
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
    // the folders were set meanwhile: this is the list of the old ones
    Result := AKeep or (Generation = FGeneration);
    if Result then
    begin
      FList := Text;
      FListAt := Now;
      FCount := Count;
      FAudio := Audio;
      FBytes := Bytes;
    end;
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

function TLibrary.MayGet(const APath: string; out AFull: string): Boolean;
var
  Full, Top: string;
  List: TStringDynArray;
  I: Integer;
begin
  Result := False;
  AFull := '';
  if (APath = '') or (Pos(#0, APath) > 0) or (BookTypeOf(APath) = '') then
    Exit;
  Full := ExpandFileName(APath);
  if not FileExists(Full) then
    Exit;
  List := Folders;
  for I := 0 to High(List) do
    if List[I] <> '' then
    begin
      Top := IncludeTrailingPathDelimiter(ExpandFileName(List[I]));
      // inside a book folder by its name AND by what it is: by the name
      // alone a link in a book folder (one named x.epub, or a folder linked
      // to "/") served any file the server's user can read - its own
      // settings, with every token, too (delivery 28)
      if Inside(Top, Full) and NoHiddenBelow(Top, Full) and NoLinkBelow(Top, Full) then
      begin
        AFull := Full;
        Exit(True);
      end;
    end;
end;

procedure TLibrary.Totals(out ACount, AAudio: Integer; out ABytes: Int64);
var
  None, Old: Boolean;
begin
  Old := False;
  FLock.Enter;
  try
    None := FList = '';
    if not None and not FRefreshing and (SecondsBetween(Now, FListAt) >= TOTALS_SECONDS) then
    begin
      Old := True;
      FRefreshing := True;
    end;
  finally
    FLock.Leave;
  end;
  if None then
    // no list yet (the start, the folders just set, a rescan): now
    BooksJson
  else if Old then
    try
      TRefreshThread.Create(Self);
    except
      // no thread to be had: asked for again next time
      FLock.Enter;
      try
        FRefreshing := False;
      finally
        FLock.Leave;
      end;
    end;
  FLock.Enter;
  try
    ACount := FCount;
    AAudio := FAudio;
    ABytes := FBytes;
  finally
    FLock.Leave;
  end;
end;

end.
