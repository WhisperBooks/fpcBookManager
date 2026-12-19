(* BookManagerAdmin's window: a headless BookManager (bookmanagerd) set up
  and looked after from another computer.

  Four tabs:
  - Server: find it (it announces itself) or type its address; get the
    right to manage it - by a ticket of https://link.epubunum.com when
    this program and the server are in the same account, or by the admin
    token the server made ("bookmanagerd --admin-token"); this program's
    own place in the account; the server's name.
  - Library: the folders whose books it serves, chosen by walking the
    SERVER's folders.
  - Devices: who is paired; ending a pairing; the readers whose link
    panel is open, asked to pair with the code THEY show typed here; and
    the 6-digit code a reader that asks the server waits for (the server
    has no screen to show it on).
  - Log: the server's log.

  Every call to the server and to the link site is made from the window's
  own thread and blocks it for as long as it takes (milliseconds on the
  home network; the timeouts when something is away). The server is asked
  for its state every 2 s while this program may manage it.

  The settings (this program's id, its key at the link site, the tokens
  the servers gave it) are in BookManagerAdmin.ini in the user's
  configuration folder - on Unix its owner's only (delivery 28).

  LINK 2 (delivery 28): the server proves it holds this program's pairing
  before anything goes to it, and the calls are signed - no token is ever
  sent (uAdminClient). The admin token typed in is proved to the server,
  never sent, and gives a pairing of this program's own; a token kept by a
  build before 28 is taken over the same way the first time. *)
unit uAdminMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ComCtrls, ExtCtrls, IniFiles, fpjson,
  uAdminClient;

type
  { The window. }
  TAdminForm = class(TForm)
    ButtonActivate: TButton;
    ButtonAddFolder: TButton;
    ButtonAddTyped: TButton;
    ButtonBrowseUp: TButton;
    ButtonConfirmReader: TButton;
    ButtonConnect: TButton;
    ButtonFind: TButton;
    ButtonJoin: TButton;
    ButtonOpenSite: TButton;
    ButtonPair: TButton;
    ButtonPairReader: TButton;
    ButtonRefuse: TButton;
    ButtonRemoveFolder: TButton;
    ButtonRename: TButton;
    ButtonRescan: TButton;
    ButtonUnpair: TButton;
    ButtonUseToken: TButton;
    CheckCode: TCheckBox;
    ClaimTimer: TTimer;
    EditActivate: TEdit;
    EditAddress: TEdit;
    EditFolder: TEdit;
    EditName: TEdit;
    EditReaderCode: TEdit;
    EditToken: TEdit;
    GroupAccount: TGroupBox;
    GroupAuth: TGroupBox;
    GroupFind: TGroupBox;
    GroupName: TGroupBox;
    GroupServerAccount: TGroupBox;
    LabelAccount: TLabel;
    LabelActivate: TLabel;
    LabelAddress: TLabel;
    LabelAuth: TLabel;
    LabelBooks: TLabel;
    LabelBrowse: TLabel;
    LabelCode: TLabel;
    LabelFolders: TLabel;
    LabelPairing: TLabel;
    LabelReaderCode: TLabel;
    LabelReaders: TLabel;
    LabelServer: TLabel;
    LabelToken: TLabel;
    LabelTyped: TLabel;
    ListBrowse: TListBox;
    ListDevices: TListView;
    ListFolders: TListBox;
    ListFound: TListBox;
    ListReaders: TListBox;
    MemoLog: TMemo;
    Pages: TPageControl;
    PanelCode: TPanel;
    PollTimer: TTimer;
    StatusBar: TStatusBar;
    TabDevices: TTabSheet;
    TabLibrary: TTabSheet;
    TabLog: TTabSheet;
    TabServer: TTabSheet;
    procedure ButtonActivateClick(Sender: TObject);
    procedure ButtonAddFolderClick(Sender: TObject);
    procedure ButtonAddTypedClick(Sender: TObject);
    procedure ButtonBrowseUpClick(Sender: TObject);
    procedure ButtonConfirmReaderClick(Sender: TObject);
    { Enter in the reader's code box is the Pair button. }
    procedure EditReaderCodeKeyPress(Sender: TObject; var Key: char);
    procedure ButtonConnectClick(Sender: TObject);
    procedure ButtonFindClick(Sender: TObject);
    procedure ButtonJoinClick(Sender: TObject);
    procedure ButtonOpenSiteClick(Sender: TObject);
    procedure ButtonPairClick(Sender: TObject);
    procedure ButtonPairReaderClick(Sender: TObject);
    procedure ButtonRefuseClick(Sender: TObject);
    procedure ButtonRemoveFolderClick(Sender: TObject);
    procedure ButtonRenameClick(Sender: TObject);
    procedure ButtonRescanClick(Sender: TObject);
    procedure ButtonUnpairClick(Sender: TObject);
    procedure ButtonUseTokenClick(Sender: TObject);
    procedure CheckCodeClick(Sender: TObject);
    procedure ClaimTimerTimer(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure ListBrowseDblClick(Sender: TObject);
    procedure ListFoundClick(Sender: TObject);
    procedure PollTimerTimer(Sender: TObject);
  private
    { This program's settings. }
    FIni: TIniFile;
    { This program's id: its install id at the link site. }
    FId: string;
    { Its key at the link site ('' = not made known). }
    FSiteKey: string;
    { Whether an account has it. }
    FClaimed: Boolean;
    { The page the code shown is typed on. }
    FCodeUrl: string;
    { The code shown works until then. }
    FClaimUntil: TDateTime;
    { The server connected to (nil = none). }
    FClient: TAdminClient;
    { Its id. }
    FServerId: string;
    { Its name. }
    FServerName: string;
    { The name readers show it by ('' = none: its name; delivery 21). }
    FServerNick: string;
    { Whether it takes tickets of the link site. }
    FServerTickets: Boolean;
    { Whether this program may manage it. }
    FAdmin: Boolean;
    { The next line of its log to ask for. }
    FLogNext: Integer;
    { Calls in a row it did not answer. }
    FFails: Integer;
    { Timer ticks since the last call. }
    FTicks: Integer;
    { Its book folders, as they are named there. }
    FFolders: TStringList;
    { What ListFolders shows was made from. }
    FFoldersShown: string;
    { The ids of ListDevices' rows. }
    FDeviceIds: TStringList;
    { What ListDevices shows was made from. }
    FDevicesShown: string;
    { The ids of ListReaders' rows. }
    FReaderIds: TStringList;
    { What ListReaders shows was made from. }
    FReadersShown: string;
    { The reader asked to pair last: the one a code typed is for. }
    FAskedReader: string;
    { The folder of the server ListBrowse shows ('' = where choosing
      starts). }
    FBrowsePath: string;
    { Its parent ('' = where choosing starts). }
    FBrowseParent: string;
    { The paths of ListBrowse's rows. }
    FBrowsePaths: TStringList;
    { The addresses of ListFound's rows. }
    FFoundAddresses: TStringList;
    { Set while the window is filled from the server's state: a click
      event then is not the user's. }
    FUpdating: Boolean;
    { The name this program calls under. }
    function ClientName: string;
    { A line in the status bar. }
    procedure Say(const ALine: string);
    { What a call that did not work means for the window. }
    procedure Failed(E: Exception);
    { Finds the server at the address typed and looks whether this
      program may manage it. }
    procedure Connect;
    { Has the server prove the pairing kept, then asks its state: sets
      FAdmin. A token kept by a build before 28 that the server does not
      hold as a pairing is taken to be its admin token: proved (never
      sent), and the pairing it gives kept in its place. }
    procedure TryAdmin;
    { The pairing's token made with the server, kept for it (and in
      FClient) - and marked as a pairing's own, which is never offered as
      an admin token (delivery 29). '' takes both away. }
    procedure KeepToken(const AToken: string);
    { Which buttons can be pressed now. }
    procedure UpdateEnabled;
    { The account group's text. }
    procedure UpdateAccount;
    { The window from /admin/status' answer. }
    procedure ShowStatus(AStatus: TJSONObject);
    { The server's state and the new lines of its log. }
    procedure Poll;
    { ListBrowse shows the server's folder APath ('' = where choosing
      starts). }
    procedure Browse(const APath: string);
    { Sends FFolders as the server's folders. }
    procedure SendFolders;
    { Sends one setting: ABody is /admin/config's JSON. }
    procedure SendConfig(const ABody: string);
  public
  end;

var
  { The window. }
  AdminForm: TAdminForm;

implementation

{$R *.lfm}

uses
  {$ifdef unix} BaseUnix, {$endif} DateUtils, LCLIntf, uLinkCommon, uLinkSite, uNet, uVersion;

// "Parameter not used" (5024) is off from here: an event handler has its
// Sender whether it reads it or not.
// BELOW the last uses clause - above it the compiler forgot the setting when it
// went off to compile a used unit (zip 06)
{$warn 5024 off}

{ Bytes as a text: '12.3 GB'. }
function SizeText(ABytes: Int64): string;
begin
  if ABytes < 0 then
    Result := '?'
  else if ABytes >= 1073741824 then
    Result := Format('%.1f GB', [ABytes / 1073741824])
  else
    Result := Format('%.0f MB', [ABytes / 1048576]);
end;

{ How long ago a paired program called. }
function IdleText(ASeconds: Int64): string;
begin
  if ASeconds < 0 then
    Result := 'not since the server started'
  else if ASeconds < 60 then
    Result := 'now'
  else if ASeconds < 7200 then
    Result := Format('%d min ago', [ASeconds div 60])
  else
    Result := Format('%d h ago', [ASeconds div 3600]);
end;

{ TAdminForm }

procedure TAdminForm.FormCreate(Sender: TObject);
var
  IniName: string;
begin
  FFolders := TStringList.Create;
  FDeviceIds := TStringList.Create;
  FReaderIds := TStringList.Create;
  FBrowsePaths := TStringList.Create;
  FFoundAddresses := TStringList.Create;
  ForceDirectories(GetAppConfigDir(False));
  IniName := IncludeTrailingPathDelimiter(GetAppConfigDir(False)) + 'BookManagerAdmin.ini';
  {$ifdef unix}
  // its owner's only, from its first byte (delivery 28): its key at the
  // link site gets a ticket - the right to manage - for every server of
  // the account. TIniFile writes the file in place, so the mode stays
  fpChmod(ExcludeTrailingPathDelimiter(GetAppConfigDir(False)), &700);
  if not FileExists(IniName) then
    TFileStream.Create(IniName, fmCreate, &600).Free;
  fpChmod(IniName, &600);
  {$endif}
  FIni := TIniFile.Create(IniName);
  FId := CleanId(FIni.ReadString('Admin', 'Id', ''));
  if FId = '' then
  begin
    FId := NewLinkId;
    FIni.WriteString('Admin', 'Id', FId);
  end;
  FSiteKey := FIni.ReadString('Admin', 'SiteKey', '');
  FClaimed := FIni.ReadBool('Admin', 'Claimed', False) and (FSiteKey <> '');
  EditAddress.Text := FIni.ReadString('Server', 'Address', '');
  Caption := 'BookManager Admin ' + VersionText;
  Pages.ActivePage := TabServer;
  PanelCode.Visible := False;
  LabelCode.Caption := '';
  LabelServer.Caption := 'Not connected.';
  LabelAuth.Caption := '';
  LabelBooks.Caption := '';
  UpdateAccount;
  UpdateEnabled;
  // the server of last time
  if Trim(EditAddress.Text) <> '' then
    Connect;
end;

procedure TAdminForm.FormDestroy(Sender: TObject);
begin
  PollTimer.Enabled := False;
  ClaimTimer.Enabled := False;
  FreeAndNil(FClient);
  FreeAndNil(FIni);
  FreeAndNil(FFoundAddresses);
  FreeAndNil(FBrowsePaths);
  FreeAndNil(FReaderIds);
  FreeAndNil(FDeviceIds);
  FreeAndNil(FFolders);
end;

function TAdminForm.ClientName: string;
var
  Machine: string;
begin
  Machine := MachineName;
  if Machine <> '' then
    Result := 'BookManager Admin on ' + Machine
  else
    Result := 'BookManager Admin';
end;

procedure TAdminForm.Say(const ALine: string);
begin
  StatusBar.SimpleText := ALine;
end;

procedure TAdminForm.Failed(E: Exception);
begin
  if E is EAdmin then
    case EAdmin(E).Status of
      0:
        Say(E.Message);
      401:
        begin
          // the server does not know the token (any more)
          FAdmin := False;
          if FClient <> nil then
            FClient.Token := '';
          LabelAuth.Caption := 'The server does not know this program (any more): pair with it.';
          Say('This program may not manage the server: pair with it.');
          UpdateEnabled;
        end;
      403:
        begin
          Say(E.Message);
          MessageDlg(E.Message, mtWarning, [mbOK], 0);
        end;
    else
      Say(E.Message);
      MessageDlg(E.Message, mtWarning, [mbOK], 0);
    end
  else
  begin
    Say(E.Message);
    MessageDlg(E.Message, mtWarning, [mbOK], 0);
  end;
end;

procedure TAdminForm.UpdateEnabled;
var
  Connected: Boolean;
begin
  Connected := FClient <> nil;
  ButtonPair.Enabled := Connected and not FAdmin;
  ButtonUseToken.Enabled := Connected and not FAdmin;
  EditToken.Enabled := Connected and not FAdmin;
  // a server that is in an account needs no key
  ButtonActivate.Visible := not FServerTickets;
  EditActivate.Visible := not FServerTickets;
  ButtonActivate.Enabled := Connected and FAdmin;
  EditActivate.Enabled := Connected and FAdmin;
  if not Connected then
    LabelActivate.Caption := 'Not connected.'
  else if FServerTickets then
    LabelActivate.Caption := 'The server is in your account.'
  else
    LabelActivate.Caption := 'The server is in NO account. A key made on the site:';
  ButtonRename.Enabled := Connected and FAdmin;
  EditName.Enabled := Connected and FAdmin;
  TabLibrary.Enabled := Connected and FAdmin;
  TabDevices.Enabled := Connected and FAdmin;
  ButtonOpenSite.Enabled := FCodeUrl <> '';
  PollTimer.Enabled := Connected and FAdmin;
  // drawn again whole: a button disabled from inside the timer was left as
  // a grey block without its caption (the owner's screenshot, zip 07)
  Invalidate;
end;

procedure TAdminForm.UpdateAccount;
begin
  if FSiteKey = '' then
    LabelAccount.Caption := 'This program is not in an account yet. In an account, it manages the servers ' +
      'of that account without a token.'
  else if FClaimed then
    LabelAccount.Caption := 'This program is in your account.'
  else
    LabelAccount.Caption := 'The link site knows this program, but no account has it yet.';
  if FClaimed then
    ButtonJoin.Caption := 'Check again'
  else
    ButtonJoin.Caption := 'Join my account...';
end;

procedure TAdminForm.Connect;
var
  Host, Address, Line: string;
  Port: Integer;
  Info: TJSONObject;
begin
  if not SplitAddress(EditAddress.Text, Host, Port) then
  begin
    Say('Type the server''s address, or press Find.');
    Exit;
  end;
  PollTimer.Enabled := False;
  FreeAndNil(FClient);
  FAdmin := False;
  FLogNext := 0;
  FFails := 0;
  FFoldersShown := '';
  FDevicesShown := '';
  FReadersShown := '';
  FAskedReader := '';
  MemoLog.Clear;
  Info := nil;
  Screen.Cursor := crHourGlass;
  try
    Say('Looking for a BookManager at ' + Host + ' ...');
    Application.ProcessMessages;
    // the address in digits: the server's proof is made for the address
    // called (link 2, delivery 28)
    Address := ResolveIPv4(Host);
    if Address <> '' then
      Port := FindServerPort(Address, Port, ClientName, Info)
    else
      Port := 0;
  finally
    Screen.Cursor := crDefault;
  end;
  if Port = 0 then
  begin
    LabelServer.Caption := 'Not connected.';
    LabelAuth.Caption := '';
    Say('No BookManager answered at ' + Host + '.');
    UpdateEnabled;
    Exit;
  end;
  try
    FServerId := CleanId(JStr(Info, 'id'));
    FServerName := JStr(Info, 'name');
    FServerTickets := JBool(Info, 'ticket', False);
    Line := Format('%s'#13#10'at %s:%d, version %s', [FServerName, Address, Port, JStr(Info, 'version', '?')]);
    if not JBool(Info, 'headless', False) then
      Line := Line + #13#10'This is a BookManager with a window of its own: it cannot be managed from here.';
  finally
    Info.Free;
  end;
  LabelServer.Caption := Line;
  FClient := TAdminClient.Create(Address, Port, ClientName, FId, FServerId);
  FClient.Token := FIni.ReadString('Tokens', FServerId, '');
  FIni.WriteString('Server', 'Address', Format('%s:%d', [Host, Port]));
  Say('Connected to ' + FServerName + '.');
  TryAdmin;
end;

procedure TAdminForm.KeepToken(const AToken: string);
begin
  if FClient <> nil then
    FClient.Token := AToken;
  if AToken = '' then
  begin
    FIni.DeleteKey('Tokens', FServerId);
    FIni.DeleteKey('Link2', FServerId);
  end
  else
  begin
    FIni.WriteString('Tokens', FServerId, AToken);
    // a pairing of link 2: not a token of a build before 28, which may be
    // the server's admin token itself (TryAdmin)
    FIni.WriteString('Link2', FServerId, '1');
  end;
end;

procedure TAdminForm.TryAdmin;
var
  Status: TJSONObject;
  Proved: TProveResult;
  Kept: string;
begin
  FAdmin := False;
  if FClient = nil then
  begin
    UpdateEnabled;
    Exit;
  end;
  if FClient.Token = '' then
  begin
    if FServerTickets then
      LabelAuth.Caption := 'This program may not manage the server yet. Pair through your account, or use ' +
        'the server''s admin token.'
    else
      LabelAuth.Caption := 'This program may not manage the server yet, and the server is in no account: ' +
        'use its admin token (on the server: bookmanagerd --admin-token), then activate it below.';
    Say('Connected to ' + FServerName + '. This program may not manage it yet.');
    UpdateEnabled;
    Exit;
  end;
  try
    // the server proves it holds our pairing before anything goes to it
    Proved := FClient.Prove;
    if (Proved = prNotPaired) and (FIni.ReadString('Link2', FServerId, '') = '') then
    begin
      // a token a build before 28 kept may be the server's admin token
      // itself: proved, never sent - its pairing takes its place. Tried
      // once (delivery 29: it was tried at every start, with a pairing's
      // token too)
      Kept := FClient.Token;
      try
        FClient.Adopt(Kept);
        KeepToken(FClient.Token);
        Proved := FClient.Prove;
      except
        on E: EAdmin do
          if E.Status = 0 then
            raise
          else
          begin
            FIni.WriteString('Link2', FServerId, '1');
            Proved := prNotPaired;
          end;
      end;
    end;
    case Proved of
      prProved:
        ; // on below
      prNotPaired:
        begin
          // THE TOKEN STAYS KEPT (delivery 29): "not paired" is the word of
          // whatever answers at the address with the server's id, before
          // it has proved anything - a stranger that said so made this
          // program throw its pairing with the real server away. A new
          // pairing takes its place; it is never sent
          FClient.Token := '';
          LabelAuth.Caption := 'The server says it holds no pairing with this program (any more): pair with it.';
          Say('Connected to ' + FServerName + '. This program may not manage it yet.');
          UpdateEnabled;
          Exit;
        end;
      prRefused:
        begin
          // the token stays kept: it was not sent, and this may be a
          // stranger at the address - or a server to update
          FClient.Token := FIni.ReadString('Tokens', FServerId, '');
          LabelAuth.Caption := FClient.Why;
          Say('Nothing was sent to ' + FClient.Host + '.');
          UpdateEnabled;
          Exit;
        end;
    end;
    Status := FClient.Call('GET', '/admin/status');
    try
      FAdmin := True;
      LabelAuth.Caption := 'This program may manage the server.';
      Say('Managing ' + FServerName + '.');
      ShowStatus(Status);
    finally
      Status.Free;
    end;
  except
    on E: EAdmin do
      if E.Status = 403 then
      begin
        LabelAuth.Caption := 'The server knows this program as a reader only: pair through your account, ' +
          'or use its admin token.';
        Say('Connected to ' + FServerName + '. This program may not manage it.');
      end
      else
        Failed(E);
  end;
  UpdateEnabled;
  if FAdmin then
  begin
    Browse('');
    Poll;
  end;
end;

procedure TAdminForm.ShowStatus(AStatus: TJSONObject);
var
  List: TJSONData;
  O: TJSONObject;
  I, Kept: Integer;
  Shown, KeptId, Line: string;
  Item: TListItem;
  Site: TJSONData;
begin
  FUpdating := True;
  try
    FServerName := JStr(AStatus, 'name', FServerName);
    FServerNick := JStr(AStatus, 'nick', '');
    // the name readers show it by: its nick, else its name (delivery 21)
    if not EditName.Focused then
      if FServerNick <> '' then
        EditName.Text := FServerNick
      else
        EditName.Text := FServerName;
    CheckCode.Checked := JBool(AStatus, 'codePairing', True);

    Line := Format('%s'#13#10'at %s:%d, version %s, %s', [FServerName, FClient.Host, FClient.Port,
      JStr(AStatus, 'version', '?'), JStr(AStatus, 'os')]);
    Site := AStatus.Find('site', jtObject);
    if Site <> nil then
    begin
      FServerTickets := JBool(TJSONObject(Site), 'tickets', False);
      if FServerTickets then
        Line := Line + #13#10'The server is in an account at the link site.'
      else if JBool(TJSONObject(Site), 'registered', False) then
        Line := Line + #13#10'The link site knows the server, but no account has it: it needs a key (below).'
      else
        Line := Line + #13#10'The server is in no account yet: it needs a key (below).';
    end;
    LabelServer.Caption := Line;
    // the server's box follows what the site said of it
    UpdateEnabled;

    // the folders
    Shown := '';
    List := AStatus.Find('folders', jtArray);
    if List <> nil then
      Shown := List.AsJSON;
    if Shown <> FFoldersShown then
    begin
      FFoldersShown := Shown;
      Kept := ListFolders.ItemIndex;
      FFolders.Clear;
      ListFolders.Items.BeginUpdate;
      try
        ListFolders.Items.Clear;
        if List <> nil then
          for I := 0 to List.Count - 1 do
            if List.Items[I] is TJSONObject then
            begin
              O := TJSONObject(List.Items[I]);
              FFolders.Add(JStr(O, 'path'));
              if JBool(O, 'exists', True) then
                ListFolders.Items.Add(Format('%s   (%s free)', [JStr(O, 'path'), SizeText(JInt(O, 'free', -1))]))
              else
                ListFolders.Items.Add(JStr(O, 'path') + '   (NOT THERE NOW)');
            end;
      finally
        ListFolders.Items.EndUpdate;
      end;
      if Kept < ListFolders.Items.Count then
        ListFolders.ItemIndex := Kept;
    end;
    // (a server before 81 says no "audiobooks" and serves none)
    if JInt(AStatus, 'audiobooks', 0) > 0 then
      LabelBooks.Caption := Format('%d book(s) (%d audiobooks), %s', [JInt(AStatus, 'books', 0),
        JInt(AStatus, 'audiobooks', 0), SizeText(JInt(AStatus, 'bytes', 0))])
    else
      LabelBooks.Caption := Format('%d book(s), %s', [JInt(AStatus, 'books', 0), SizeText(JInt(AStatus, 'bytes', 0))]);

    // who is paired
    Shown := '';
    List := AStatus.Find('paired', jtArray);
    if List <> nil then
      for I := 0 to List.Count - 1 do
        if List.Items[I] is TJSONObject then
        begin
          O := TJSONObject(List.Items[I]);
          Shown := Shown + JStr(O, 'id') + '|' + JStr(O, 'name') + '|' + JStr(O, 'role') + '|' + JStr(O, 'how') +
            '|' + IdleText(JInt(O, 'idle', -1)) + '|' + JStr(O, 'from') + #10;
        end;
    if Shown <> FDevicesShown then
    begin
      FDevicesShown := Shown;
      KeptId := '';
      if (ListDevices.Selected <> nil) and (ListDevices.Selected.Index < FDeviceIds.Count) then
        KeptId := FDeviceIds[ListDevices.Selected.Index];
      FDeviceIds.Clear;
      ListDevices.Items.BeginUpdate;
      try
        ListDevices.Items.Clear;
        if List <> nil then
          for I := 0 to List.Count - 1 do
            if List.Items[I] is TJSONObject then
            begin
              O := TJSONObject(List.Items[I]);
              FDeviceIds.Add(JStr(O, 'id'));
              Item := ListDevices.Items.Add;
              Item.Caption := JStr(O, 'name');
              if JStr(O, 'role') = ROLE_ADMIN then
                Item.SubItems.Add('manages')
              else
                Item.SubItems.Add('reads');
              Item.SubItems.Add(JStr(O, 'how'));
              Item.SubItems.Add(IdleText(JInt(O, 'idle', -1)));
              Item.SubItems.Add(JStr(O, 'from'));
              if JStr(O, 'id') = KeptId then
                Item.Selected := True;
            end;
      finally
        ListDevices.Items.EndUpdate;
      end;
    end;

    // the readers whose link panel is open: those that show a code
    Shown := '';
    List := AStatus.Find('readers', jtArray);
    if List <> nil then
      Shown := List.AsJSON;
    if not JBool(AStatus, 'hearing', True) then
      LabelReaders.Caption := 'The server cannot hear readers (UDP port 47820 is taken): close the other ' +
        'BookManager on its machine and start the server again.'
    else
      LabelReaders.Caption := 'Readers with their link panel open now - choose one, ask it, type the code it shows:';
    if Shown <> FReadersShown then
    begin
      FReadersShown := Shown;
      KeptId := '';
      if (ListReaders.ItemIndex >= 0) and (ListReaders.ItemIndex < FReaderIds.Count) then
        KeptId := FReaderIds[ListReaders.ItemIndex];
      FReaderIds.Clear;
      ListReaders.Items.BeginUpdate;
      try
        ListReaders.Items.Clear;
        if List <> nil then
          for I := 0 to List.Count - 1 do
            if List.Items[I] is TJSONObject then
            begin
              O := TJSONObject(List.Items[I]);
              FReaderIds.Add(JStr(O, 'id'));
              if JBool(O, 'paired', False) then
                Line := '   (paired - asking again pairs it anew)'
              else
                Line := '   (not paired)';
              ListReaders.Items.Add(Format('%s   -   %s:%d%s', [JStr(O, 'name'), JStr(O, 'host'),
                JInt(O, 'port', 0), Line]));
            end;
      finally
        ListReaders.Items.EndUpdate;
      end;
      ListReaders.ItemIndex := FReaderIds.IndexOf(KeptId);
      // the only one there is the one meant
      if (ListReaders.ItemIndex < 0) and (ListReaders.Items.Count = 1) then
        ListReaders.ItemIndex := 0;
    end;

    // a reader waiting for its code
    O := TJSONObject(AStatus.Find('pairing', jtObject));
    if O <> nil then
    begin
      LabelPairing.Caption := Format('%s asks to pair. Type this code on it:   %s   (%d s left)',
        [JStr(O, 'name', 'A reader'), JStr(O, 'code'), JInt(O, 'seconds', 0)]);
      if not PanelCode.Visible then
      begin
        PanelCode.Visible := True;
        // it is why the owner is at this window now
        Pages.ActivePage := TabDevices;
      end;
    end
    else
      PanelCode.Visible := False;
  finally
    FUpdating := False;
  end;
end;

procedure TAdminForm.Poll;
var
  Status, Answer: TJSONObject;
  Lines: TJSONData;
  I: Integer;
begin
  if (FClient = nil) or not FAdmin then
    Exit;
  try
    Status := FClient.Call('GET', '/admin/status');
    try
      ShowStatus(Status);
    finally
      Status.Free;
    end;
    Answer := FClient.Call('GET', '/admin/log?from=' + IntToStr(FLogNext));
    try
      Lines := Answer.Find('lines', jtArray);
      if (Lines <> nil) and (Lines.Count > 0) then
      begin
        MemoLog.Lines.BeginUpdate;
        try
          for I := 0 to Lines.Count - 1 do
            MemoLog.Lines.Add(Lines.Items[I].AsString);
          while MemoLog.Lines.Count > 2000 do
            MemoLog.Lines.Delete(0);
        finally
          MemoLog.Lines.EndUpdate;
        end;
        MemoLog.SelStart := Length(MemoLog.Text);
      end;
      // (a server started again counts from 0)
      FLogNext := JInt(Answer, 'next', FLogNext);
    finally
      Answer.Free;
    end;
    if FFails > 0 then
      Say('Connected to ' + FServerName + ' again.');
    FFails := 0;
  except
    on E: EAdmin do
    begin
      if E.Status = 0 then
      begin
        Inc(FFails);
        Say(Format('%s does not answer (%s)', [FServerName, E.Message]));
      end
      else if (E.Status = 401) or (E.Status = 403) then
      begin
        FAdmin := False;
        if E.Status = 401 then
          FClient.Token := '';
        LabelAuth.Caption := 'The server no longer lets this program manage it: pair again.';
        // (the line before was "does not answer" when the server had just
        // been started again: it answers now, with a no)
        Say(FServerName + ' answers, but no longer lets this program manage it.');
        FFails := 0;
        UpdateEnabled;
      end
      else
        Say(E.Message);
    end;
  end;
end;

procedure TAdminForm.PollTimerTimer(Sender: TObject);
begin
  Inc(FTicks);
  // a server that does not answer is asked less often: each try holds
  // the window for the timeout
  if (FFails > 0) and (FTicks mod 5 <> 0) then
    Exit;
  Poll;
end;

procedure TAdminForm.Browse(const APath: string);
var
  Answer, O: TJSONObject;
  Dirs: TJSONData;
  I: Integer;
begin
  if (FClient = nil) or not FAdmin then
    Exit;
  try
    Answer := FClient.Call('GET', '/admin/browse?path=' + UrlEncode(APath));
    try
      FBrowsePath := JStr(Answer, 'path');
      FBrowseParent := JStr(Answer, 'parent');
      FBrowsePaths.Clear;
      ListBrowse.Items.BeginUpdate;
      try
        ListBrowse.Items.Clear;
        Dirs := Answer.Find('dirs', jtArray);
        if Dirs <> nil then
          for I := 0 to Dirs.Count - 1 do
            if Dirs.Items[I] is TJSONObject then
            begin
              O := TJSONObject(Dirs.Items[I]);
              FBrowsePaths.Add(JStr(O, 'path'));
              ListBrowse.Items.Add(JStr(O, 'name'));
            end;
      finally
        ListBrowse.Items.EndUpdate;
      end;
      if FBrowsePath = '' then
        LabelBrowse.Caption := 'On the server - double-click to open a folder:'
      else
        LabelBrowse.Caption := Format('%s   (%d book(s) in it, sub folders not counted)', [FBrowsePath,
          JInt(Answer, 'books', 0)]);
      ButtonBrowseUp.Enabled := FBrowsePath <> '';
      ButtonAddFolder.Enabled := FBrowsePath <> '';
    finally
      Answer.Free;
    end;
  except
    on E: EAdmin do
      // a folder that cannot be read: the list stays where it was
      Say(E.Message);
  end;
end;

procedure TAdminForm.SendConfig(const ABody: string);
var
  Status: TJSONObject;
begin
  if (FClient = nil) or not FAdmin then
    Exit;
  try
    Status := FClient.Call('POST', '/admin/config', ABody);
    try
      ShowStatus(Status);
    finally
      Status.Free;
    end;
  except
    on E: EAdmin do
      Failed(E);
  end;
end;

procedure TAdminForm.SendFolders;
var
  O: TJSONObject;
  A: TJSONArray;
  I: Integer;
begin
  O := TJSONObject.Create;
  try
    A := TJSONArray.Create;
    O.Add('folders', A);
    for I := 0 to FFolders.Count - 1 do
      A.Add(FFolders[I]);
    SendConfig(O.AsJSON);
  finally
    O.Free;
  end;
end;

procedure TAdminForm.ButtonConnectClick(Sender: TObject);
begin
  Connect;
end;

procedure TAdminForm.ButtonFindClick(Sender: TObject);
var
  Peers: TLinkPeers;
  I: Integer;
begin
  ListFound.Items.Clear;
  FFoundAddresses.Clear;
  Screen.Cursor := crHourGlass;
  try
    Say('Listening for BookManagers ...');
    Application.ProcessMessages;
    // an announcement every 2 s: three seconds hear everyone once
    Peers := ListenForPeers(3000);
  finally
    Screen.Cursor := crDefault;
  end;
  for I := 0 to High(Peers) do
    if (Peers[I].App = APP_SERVER) and (Peers[I].Port > 0) then
    begin
      FFoundAddresses.Add(Format('%s:%d', [Peers[I].Host, Peers[I].Port]));
      ListFound.Items.Add(Format('%s   -   %s:%d', [Peers[I].Name, Peers[I].Host, Peers[I].Port]));
    end;
  if ListFound.Items.Count = 0 then
    Say('No BookManager was heard. Type its address (the server''s log shows it).')
  else
    Say(Format('%d heard: click one, then Connect.', [ListFound.Items.Count]));
  if ListFound.Items.Count = 1 then
  begin
    ListFound.ItemIndex := 0;
    EditAddress.Text := FFoundAddresses[0];
  end;
end;

procedure TAdminForm.ListFoundClick(Sender: TObject);
begin
  if (ListFound.ItemIndex >= 0) and (ListFound.ItemIndex < FFoundAddresses.Count) then
    EditAddress.Text := FFoundAddresses[ListFound.ItemIndex];
end;

procedure TAdminForm.ButtonPairClick(Sender: TObject);
var
  Site: TLinkSite;
  Ticket, Secret: string;
begin
  if FClient = nil then
    Exit;
  if (FSiteKey = '') or not FClaimed then
  begin
    MessageDlg('This program is not in your account yet: press "Join my account..." below first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  Ticket := '';
  Secret := '';
  // nothing is asked of the site for a server this program cannot pair
  // with by link 2
  try
    if not FClient.Check then
    begin
      MessageDlg(FClient.Why, mtWarning, [mbOK], 0);
      Exit;
    end;
  except
    on E: EAdmin do
    begin
      Failed(E);
      Exit;
    end;
  end;
  Screen.Cursor := crHourGlass;
  try
    Site := TLinkSite.Create(APP_ADMIN, FId, FSiteKey);
    try
      try
        // the site's word that this program and the server are of one
        // account, good for two minutes, once - and its secret, which the
        // server is given too: the pairing's token is made from it at
        // both ends (12c)
        Ticket := Site.Ticket(FServerId, Secret);
      except
        on E: ELinkSite do
        begin
          Screen.Cursor := crDefault;
          if E.Status = 403 then
            MessageDlg('The link site gave no ticket: ' + E.Message + #13#10#13#10 +
              'The server must be in the same account as this program (on the server: ' +
              'bookmanagerd --activate KEY, with a key made on the site).', mtWarning, [mbOK], 0)
          else
            MessageDlg(E.Message, mtWarning, [mbOK], 0);
          Exit;
        end;
      end;
    finally
      Site.Free;
    end;
    try
      // with a nonce: a proof comes back, never a token (link 2, 12c)
      FClient.PairTicket(Ticket, Secret);
      KeepToken(FClient.Token);
    except
      on E: EAdmin do
      begin
        Screen.Cursor := crDefault;
        MessageDlg('The server did not take the ticket: ' + E.Message, mtWarning, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
  TryAdmin;
end;

procedure TAdminForm.ButtonUseTokenClick(Sender: TObject);
var
  Typed: string;
begin
  if (FClient = nil) or (Trim(EditToken.Text) = '') then
    Exit;
  // read before anything can change the box (delivery 8)
  Typed := Trim(EditToken.Text);
  try
    // proved to the server, never sent (delivery 28): the pairing it gives
    // is this program's own, and is what is kept - not the admin token
    FClient.Adopt(Typed);
  except
    on E: EAdmin do
    begin
      FClient.Token := FIni.ReadString('Tokens', FServerId, '');
      LabelAuth.Caption := 'The server did not take that token: ' + E.Message;
      Say(E.Message);
      Exit;
    end;
  end;
  KeepToken(FClient.Token);
  EditToken.Text := '';
  TryAdmin;
end;

procedure TAdminForm.ButtonJoinClick(Sender: TObject);
var
  Site: TLinkSite;
  Code: TLinkSiteCode;
  Others: TLinkSiteInstalls;
begin
  Screen.Cursor := crHourGlass;
  Site := nil;
  try
    try
      if FSiteKey = '' then
      begin
        // made known, once
        Site := TLinkSite.Create(APP_ADMIN, FId, '');
        try
          FSiteKey := Site.Register('');
        except
          on E: ELinkSite do
          begin
            if E.Status <> 409 then
              raise;
            // the site knows this id and its key was lost: a new id
            FId := NewLinkId;
            FIni.WriteString('Admin', 'Id', FId);
            FreeAndNil(Site);
            Site := TLinkSite.Create(APP_ADMIN, FId, '');
            FSiteKey := Site.Register('');
          end;
        end;
        FIni.WriteString('Admin', 'SiteKey', FSiteKey);
        FreeAndNil(Site);
      end;
      Site := TLinkSite.Create(APP_ADMIN, FId, FSiteKey);
      if Site.Status(Others) then
      begin
        FClaimed := True;
        FIni.WriteBool('Admin', 'Claimed', True);
        ClaimTimer.Enabled := False;
        FCodeUrl := '';
        LabelCode.Caption := '';
      end
      else
      begin
        FClaimed := False;
        FIni.WriteBool('Admin', 'Claimed', False);
        Code := Site.AskCode;
        FCodeUrl := Code.Url;
        LabelCode.Caption := Format('Sign in at %s and type this code there:   %s', [Code.Site, Code.Code]);
        FClaimUntil := IncSecond(Now, Code.ExpiresIn);
        ClaimTimer.Interval := Code.Interval * 1000;
        ClaimTimer.Enabled := True;
      end;
    except
      on E: Exception do
      begin
        Screen.Cursor := crDefault;
        MessageDlg(E.Message, mtWarning, [mbOK], 0);
      end;
    end;
  finally
    Site.Free;
    Screen.Cursor := crDefault;
  end;
  UpdateAccount;
  UpdateEnabled;
end;

procedure TAdminForm.ClaimTimerTimer(Sender: TObject);
var
  Site: TLinkSite;
  Others: TLinkSiteInstalls;
begin
  if Now > FClaimUntil then
  begin
    ClaimTimer.Enabled := False;
    FCodeUrl := '';
    LabelCode.Caption := 'The code ran out: press "Join my account..." for a new one.';
    UpdateEnabled;
    Exit;
  end;
  Site := TLinkSite.Create(APP_ADMIN, FId, FSiteKey);
  try
    try
      if Site.Status(Others) then
      begin
        ClaimTimer.Enabled := False;
        FClaimed := True;
        FIni.WriteBool('Admin', 'Claimed', True);
        FCodeUrl := '';
        LabelCode.Caption := '';
        UpdateAccount;
        UpdateEnabled;
      end;
    except
      on E: Exception do
        // asked again at the next tick
        Say(E.Message);
    end;
  finally
    Site.Free;
  end;
end;

procedure TAdminForm.ButtonOpenSiteClick(Sender: TObject);
const
  PLAIN = ['A'..'Z', 'a'..'z', '0'..'9', ':', '/', '?', '&', '=', '.', '_', '-', '%', '#'];
var
  I: Integer;
begin
  // only a page of the link site itself, made of plain characters: the
  // address came in the site's answer and goes to the system
  if (FCodeUrl <> LINK_SITE_URL) and (Copy(FCodeUrl, 1, Length(LINK_SITE_URL) + 1) <> LINK_SITE_URL + '/') then
    Exit;
  if Length(FCodeUrl) > 200 then
    Exit;
  for I := 1 to Length(FCodeUrl) do
    if not (FCodeUrl[I] in PLAIN) then
      Exit;
  OpenURL(FCodeUrl);
end;

procedure TAdminForm.ButtonActivateClick(Sender: TObject);
var
  Status: TJSONObject;
  Typed, CallPath, Question: string;
  Turn: Integer;
begin
  if (FClient = nil) or not FAdmin or (Trim(EditActivate.Text) = '') then
    Exit;
  // read before a dialog can let the poll run (delivery 8)
  Typed := Trim(EditActivate.Text);
  // the key goes SEALED (delivery 65): it is the way into the owner's
  // account at the site, and went in the clear in the call's address
  CallPath := '/admin/site/activate';
  // twice at most: the second time with the owner's yes to a new id
  for Turn := 1 to 2 do
  begin
    Question := '';
    Screen.Cursor := crHourGlass;
    try
      try
        // the server asks the link site itself: it is given the site's time
        // (delivery 29 - it had 4 s, and the window said "not reached" of
        // a server that then joined the account)
        Status := FClient.CallSealed('POST', CallPath, 'key', Typed, ADMIN_TIMEOUT_SITE);
        try
          ShowStatus(Status);
          EditActivate.Text := '';
          Say('The server joined the account.');
        finally
          Status.Free;
        end;
      except
        on E: EAdmin do
        begin
          Screen.Cursor := crDefault;
          // 409: the site knows the server's id and the server has lost its
          // key - only a new id helps, and that is asked, never done
          // unasked (delivery 29)
          if (E.Status = 409) and (Turn = 1) then
            Question := E.Message
          else
            Failed(E);
        end;
      end;
    finally
      Screen.Cursor := crDefault;
    end;
    if Question = '' then
      Exit;
    if MessageDlg('The link site knows this server''s id already, and the server no longer has the key the site ' +
      'gave it (its settings were reset, or an earlier try''s answer was lost).' + #13#10#13#10 +
      'Give the server a NEW ID and join the account with it? Every reader paired with this server - and this ' +
      'program - must then pair again.', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    begin
      Say('The server was not changed.');
      Exit;
    end;
    if (FClient = nil) or not FAdmin then
      Exit;
    CallPath := CallPath + '?newid=1';
  end;
end;

procedure TAdminForm.ButtonRenameClick(Sender: TObject);
var
  O: TJSONObject;
  Wanted: string;
begin
  // the name readers SHOW the server by (delivery 21 - the owner, 2026-12-04:
  // "There is no need to rename a server. This is only the displayed name,
  // it's nickname"): its name, and every pairing, stay as they are. The
  // text is taken now - the state's next answer may set the box back
  Wanted := Trim(EditName.Text);
  // its own name, or nothing: no nick
  if (Wanted = '') or (Wanted = FServerName) then
    Wanted := '';
  if Wanted = FServerNick then
    Exit;
  O := TJSONObject.Create;
  try
    O.Add('nick', Wanted);
    SendConfig(O.AsJSON);
  finally
    O.Free;
  end;
  if FServerNick = Wanted then
  begin
    if Wanted = '' then
      Say('Readers show the server as ' + FServerName + '.')
    else
      Say('Readers show the server as ' + FServerNick + ' (it is still ' + FServerName + ' to them).');
  end
  else
    Say('The server did not take the name.');
end;

procedure TAdminForm.ButtonRemoveFolderClick(Sender: TObject);
begin
  if (ListFolders.ItemIndex < 0) or (ListFolders.ItemIndex >= FFolders.Count) then
    Exit;
  FFolders.Delete(ListFolders.ItemIndex);
  SendFolders;
end;

procedure TAdminForm.ButtonRescanClick(Sender: TObject);
var
  Status: TJSONObject;
begin
  if (FClient = nil) or not FAdmin then
    Exit;
  try
    Status := FClient.Call('POST', '/admin/rescan');
    try
      ShowStatus(Status);
    finally
      Status.Free;
    end;
  except
    on E: EAdmin do
      Failed(E);
  end;
end;

procedure TAdminForm.ListBrowseDblClick(Sender: TObject);
begin
  if (ListBrowse.ItemIndex >= 0) and (ListBrowse.ItemIndex < FBrowsePaths.Count) then
    Browse(FBrowsePaths[ListBrowse.ItemIndex]);
end;

procedure TAdminForm.ButtonBrowseUpClick(Sender: TObject);
begin
  Browse(FBrowseParent);
end;

procedure TAdminForm.ButtonAddFolderClick(Sender: TObject);
begin
  if FBrowsePath = '' then
    Exit;
  if FFolders.IndexOf(FBrowsePath) < 0 then
  begin
    FFolders.Add(FBrowsePath);
    SendFolders;
  end;
end;

procedure TAdminForm.ButtonAddTypedClick(Sender: TObject);
begin
  if Trim(EditFolder.Text) = '' then
    Exit;
  if FFolders.IndexOf(Trim(EditFolder.Text)) < 0 then
  begin
    FFolders.Add(Trim(EditFolder.Text));
    SendFolders;
  end;
  EditFolder.Text := '';
end;

procedure TAdminForm.ButtonRefuseClick(Sender: TObject);
var
  Status: TJSONObject;
begin
  if (FClient = nil) or not FAdmin then
    Exit;
  try
    Status := FClient.Call('POST', '/admin/pair/refuse');
    try
      ShowStatus(Status);
    finally
      Status.Free;
    end;
  except
    on E: EAdmin do
      Failed(E);
  end;
end;

procedure TAdminForm.ButtonPairReaderClick(Sender: TObject);
var
  Status: TJSONObject;
  Id, Who: string;
begin
  if (FClient = nil) or not FAdmin then
    Exit;
  if (ListReaders.ItemIndex < 0) or (ListReaders.ItemIndex >= FReaderIds.Count) then
  begin
    Say('Open the reader''s link panel ("Get books from BookManager"), then choose it in the list.');
    Exit;
  end;
  Id := FReaderIds[ListReaders.ItemIndex];
  Who := ListReaders.Items[ListReaders.ItemIndex];
  try
    // (the server asks the reader: it is given the reader's time - delivery 29)
    Status := FClient.Call('POST', '/admin/reader/pair?id=' + UrlEncode(Id), '', ADMIN_TIMEOUT_READER);
    try
      ShowStatus(Status);
    finally
      Status.Free;
    end;
    FAskedReader := Id;
    EditReaderCode.Text := '';
    EditReaderCode.SetFocus;
    Say('Asked ' + Copy(Who, 1, Pos('   -   ', Who + '   -   ') - 1) + '. Type the code it shows, then Pair.');
  except
    on E: EAdmin do
      Failed(E);
  end;
end;

procedure TAdminForm.EditReaderCodeKeyPress(Sender: TObject; var Key: char);
begin
  if Key <> #13 then
    Exit;
  // taken: no beep, and nothing else acts on it
  Key := #0;
  if ButtonConfirmReader.Enabled then
    ButtonConfirmReaderClick(ButtonConfirmReader);
end;

procedure TAdminForm.ButtonConfirmReaderClick(Sender: TObject);
var
  Status: TJSONObject;
  Code: string;
begin
  if (FClient = nil) or not FAdmin then
    Exit;
  // (taken now: a dialog below would let the poll run - zip 08's rule)
  Code := Trim(EditReaderCode.Text);
  if FAskedReader = '' then
  begin
    Say('Ask a reader first: choose it in the list and press "Ask it to pair".');
    Exit;
  end;
  if Code = '' then
  begin
    Say('Type the code the reader shows.');
    Exit;
  end;
  try
    // the code goes sealed (delivery 65): it pairs with the reader
    Status := FClient.CallSealed('POST', '/admin/reader/confirm?id=' + UrlEncode(FAskedReader), 'code', Code,
      ADMIN_TIMEOUT_READER);
    try
      ShowStatus(Status);
    finally
      Status.Free;
    end;
    FAskedReader := '';
    EditReaderCode.Text := '';
    Say('Paired. The reader closes its panel by itself and lists the server''s books.');
  except
    on E: EAdmin do
      Failed(E);
  end;
end;

procedure TAdminForm.ButtonUnpairClick(Sender: TObject);
var
  Status: TJSONObject;
  Id, Who: string;
begin
  if (FClient = nil) or not FAdmin or (ListDevices.Selected = nil) or
    (ListDevices.Selected.Index >= FDeviceIds.Count) then
    Exit;
  Id := FDeviceIds[ListDevices.Selected.Index];
  Who := ListDevices.Selected.Caption;
  if MessageDlg('End the pairing of "' + Who + '"? It will have to pair again to read books from this server.',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  try
    Status := FClient.Call('POST', '/admin/unpair?id=' + UrlEncode(Id));
    try
      ShowStatus(Status);
    finally
      Status.Free;
    end;
  except
    on E: EAdmin do
      Failed(E);
  end;
  // this program's own pairing may have been the one ended
  if FAdmin then
    Poll;
end;

procedure TAdminForm.CheckCodeClick(Sender: TObject);
begin
  if FUpdating then
    Exit;
  if CheckCode.Checked then
    SendConfig('{"codePairing":true}')
  else
    SendConfig('{"codePairing":false}');
end;

end.
