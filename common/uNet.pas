(* Plain sockets for the link's announcements (UDP port 47820): sending
  them (the server), hearing them (the admin program), and two small
  questions - which address this machine has, whether a port is free.

  The Sockets unit only: no library to ship, the same on Windows, Linux
  (a Raspberry Pi) and macOS. IPv4 only, as the link is. *)
unit uNet;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  { A BookManager heard on the network. }
  TLinkPeer = record
    { "app" of its announcement. }
    App: string;
    { Its name. }
    Name: string;
    { Its id. }
    Id: string;
    { The address the datagram came from. }
    Host: string;
    { Its HTTP port (0 = no server). }
    Port: Integer;
  end;

  { BookManagers heard. }
  TLinkPeers = array of TLinkPeer;

  { A UDP socket that sends datagrams, broadcasts too. Used by one
    thread. }
  TUdpSender = class
  private
    { The socket (-1 = none). }
    FSocket: Longint;
  public
    { Opens the socket. }
    constructor Create;
    { Closes it. }
    destructor Destroy; override;
    { Sends AText to AHost (an IPv4 address in digits; a broadcast
      address too): False when it did not go. }
    function Send(const AHost: string; APort: Word; const AText: string): Boolean;
  end;

  { A UDP socket that hears the link's announcements. Used by one thread. }
  TUdpListener = class
  private
    { The socket (-1 = none, or the port could not be listened on). }
    FSocket: Longint;
  public
    { Listens on UDP port APort of every address of the machine, beside
      whoever else listens there. }
    constructor Create(APort: Word);
    { Closes it. }
    destructor Destroy; override;
    { Whether the port is listened on. }
    function Listening: Boolean;
    { Waits a quarter of a second at most for a datagram: its text and
      the address it came from. False when none came. }
    function Receive(out AText, AHost: string): Boolean;
  end;

{ An announcement's text taken apart (the link's protocol, section 3):
  False when it is not one. AHost is where the datagram came from - never
  what the text says. ABye: it is a goodbye. }
function ParseAnnouncement(const AText, AHost: string; out APeer: TLinkPeer; out ABye: Boolean): Boolean;

{ The IPv4 address this machine reaches other networks from ('' = none).
  Nothing is sent to find it. }
function PrimaryAddress: string;

{ The broadcast address of PrimaryAddress's network, taken as a /24:
  'a.b.c.255' ('' = none). }
function PrimaryBroadcast: string;

{ Whether TCP port APort can be listened on now. }
function PortFree(APort: Word): Boolean;

{ Listens AMilliseconds for the link's announcements and gives every
  program heard once (by id), goodbyes left out. An empty list too when
  the port could not be listened on. }
function ListenForPeers(AMilliseconds: Integer): TLinkPeers;

implementation

uses
  Sockets, fpjson, uLinkCommon;

{ An IPv4 address and port as the sockets want them; False when AHost is
  not an address in digits. }
function MakeAddr(const AHost: string; APort: Word; out AAddr: TInetSockAddr): Boolean;
begin
  AAddr := Default(TInetSockAddr);
  AAddr.sin_family := AF_INET;
  AAddr.sin_port := htons(APort);
  AAddr.sin_addr := StrToNetAddr(AHost);
  Result := AAddr.sin_addr.s_addr <> 0;
end;

{ TUdpSender }

constructor TUdpSender.Create;
var
  Opt: Longint;
begin
  inherited Create;
  FSocket := fpSocket(AF_INET, SOCK_DGRAM, 0);
  if FSocket >= 0 then
  begin
    Opt := 1;
    fpSetSockOpt(FSocket, SOL_SOCKET, SO_BROADCAST, @Opt, SizeOf(Opt));
  end;
end;

destructor TUdpSender.Destroy;
begin
  if FSocket >= 0 then
    CloseSocket(FSocket);
  inherited Destroy;
end;

function TUdpSender.Send(const AHost: string; APort: Word; const AText: string): Boolean;
var
  Addr: TInetSockAddr;
begin
  Result := False;
  if (FSocket < 0) or (AText = '') or not MakeAddr(AHost, APort, Addr) then
    Exit;
  Result := fpSendTo(FSocket, @AText[1], Length(AText), 0, @Addr, SizeOf(Addr)) > 0;
end;

{ TUdpListener }

constructor TUdpListener.Create(APort: Word);
var
  Opt: Longint;
  Addr: TInetSockAddr;
  {$ifdef windows}
  Wait: LongWord;
  {$else}
  Wait: record
    Seconds: PtrInt;
    Micros: PtrInt;
  end;
  {$endif}
begin
  inherited Create;
  FSocket := fpSocket(AF_INET, SOCK_DGRAM, 0);
  if FSocket < 0 then
    Exit;
  // the admin program's Find, or another BookManager, listens here too
  Opt := 1;
  fpSetSockOpt(FSocket, SOL_SOCKET, SO_REUSEADDR, @Opt, SizeOf(Opt));
  {$ifdef windows}
  Wait := 250;
  {$else}
  Wait.Seconds := 0;
  Wait.Micros := 250000;
  {$endif}
  fpSetSockOpt(FSocket, SOL_SOCKET, SO_RCVTIMEO, @Wait, SizeOf(Wait));
  Addr := Default(TInetSockAddr);
  Addr.sin_family := AF_INET;
  Addr.sin_port := htons(APort);
  if fpBind(FSocket, @Addr, SizeOf(Addr)) <> 0 then
  begin
    CloseSocket(FSocket);
    FSocket := -1;
  end;
end;

destructor TUdpListener.Destroy;
begin
  if FSocket >= 0 then
    CloseSocket(FSocket);
  inherited Destroy;
end;

function TUdpListener.Listening: Boolean;
begin
  Result := FSocket >= 0;
end;

function TUdpListener.Receive(out AText, AHost: string): Boolean;
var
  From: TInetSockAddr;
  FromLen: TSockLen;
  Buffer: array[0..2047] of Char;
  Got: Integer;
begin
  Result := False;
  AText := '';
  AHost := '';
  if FSocket < 0 then
    Exit;
  From := Default(TInetSockAddr);
  FromLen := SizeOf(From);
  Got := fpRecvFrom(FSocket, @Buffer[0], SizeOf(Buffer), 0, @From, @FromLen);
  if Got <= 0 then
    Exit;
  SetString(AText, PChar(@Buffer[0]), Got);
  AHost := NetAddrToStr(From.sin_addr);
  Result := True;
end;

function ParseAnnouncement(const AText, AHost: string; out APeer: TLinkPeer; out ABye: Boolean): Boolean;
var
  O: TJSONObject;
begin
  Result := False;
  ABye := False;
  APeer.App := '';
  APeer.Name := '';
  APeer.Id := '';
  APeer.Host := AHost;
  APeer.Port := 0;
  O := ParseJsonObject(AText);
  if O = nil then
    Exit;
  try
    ABye := JBool(O, 'bye', False);
    APeer.App := JStr(O, 'app');
    APeer.Name := JStr(O, 'name');
    APeer.Id := CleanId(JStr(O, 'id'));
    APeer.Port := JInt(O, 'port', 0);
  finally
    O.Free;
  end;
  Result := (APeer.Id <> '') and (APeer.App <> '') and (APeer.Port >= 0) and (APeer.Port <= 65535);
end;

function PrimaryAddress: string;
var
  S: Longint;
  Addr, Local: TInetSockAddr;
  Len: TSockLen;
begin
  Result := '';
  S := fpSocket(AF_INET, SOCK_DGRAM, 0);
  if S < 0 then
    Exit;
  try
    // "connecting" a UDP socket only chooses the route: nothing is sent.
    // The address is one of the documentation's own (TEST-NET-1)
    if not MakeAddr('192.0.2.1', 9, Addr) then
      Exit;
    if fpConnect(S, @Addr, SizeOf(Addr)) <> 0 then
      Exit;
    Local := Default(TInetSockAddr);
    Len := SizeOf(Local);
    if fpGetSockName(S, @Local, @Len) <> 0 then
      Exit;
    if Local.sin_addr.s_addr <> 0 then
      Result := NetAddrToStr(Local.sin_addr);
  finally
    CloseSocket(S);
  end;
end;

function PrimaryBroadcast: string;
var
  A: string;
  P, I: Integer;
begin
  Result := '';
  A := PrimaryAddress;
  P := 0;
  for I := Length(A) downto 1 do
    if A[I] = '.' then
    begin
      P := I;
      Break;
    end;
  if (P > 0) and (Copy(A, 1, 4) <> '127.') then
    Result := Copy(A, 1, P) + '255';
end;

function PortFree(APort: Word): Boolean;
var
  S: Longint;
  Addr: TInetSockAddr;
  {$ifdef unix}
  Opt: Longint;
  {$endif}
begin
  Result := False;
  S := fpSocket(AF_INET, SOCK_STREAM, 0);
  if S < 0 then
    Exit;
  try
    {$ifdef unix}
    // as fphttpserver binds on Unix: a port whose last connections are
    // still closing (a server just stopped - up to a minute) is free; one
    // with a listener is not. Not on Windows: there this option takes a
    // port from a running listener
    Opt := 1;
    fpSetSockOpt(S, SOL_SOCKET, SO_REUSEADDR, @Opt, SizeOf(Opt));
    {$endif}
    Addr := Default(TInetSockAddr);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(APort);
    // every address of the machine (0.0.0.0)
    Result := fpBind(S, @Addr, SizeOf(Addr)) = 0;
  finally
    CloseSocket(S);
  end;
end;

function ListenForPeers(AMilliseconds: Integer): TLinkPeers;
var
  S: Longint;
  Addr, From: TInetSockAddr;
  FromLen: TSockLen;
  Opt: Longint;
  {$ifdef windows}
  Wait: LongWord;
  {$else}
  Wait: record
    Seconds: PtrInt;
    Micros: PtrInt;
  end;
  {$endif}
  Buffer: array[0..2047] of Char;
  Got, I: Integer;
  Text: string;
  O: TJSONObject;
  Peer: TLinkPeer;
  Known: Boolean;
  Until_: QWord;
begin
  Result := nil;
  S := fpSocket(AF_INET, SOCK_DGRAM, 0);
  if S < 0 then
    Exit;
  try
    // a BookManager of the same machine listens here too
    Opt := 1;
    fpSetSockOpt(S, SOL_SOCKET, SO_REUSEADDR, @Opt, SizeOf(Opt));
    // wake up every quarter of a second to look at the clock
    {$ifdef windows}
    Wait := 250;
    {$else}
    Wait.Seconds := 0;
    Wait.Micros := 250000;
    {$endif}
    fpSetSockOpt(S, SOL_SOCKET, SO_RCVTIMEO, @Wait, SizeOf(Wait));
    Addr := Default(TInetSockAddr);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(LINK_DISCOVERY_PORT);
    if fpBind(S, @Addr, SizeOf(Addr)) <> 0 then
      Exit;
    Until_ := GetTickCount64 + QWord(AMilliseconds);
    while GetTickCount64 < Until_ do
    begin
      From := Default(TInetSockAddr);
      FromLen := SizeOf(From);
      Got := fpRecvFrom(S, @Buffer[0], SizeOf(Buffer), 0, @From, @FromLen);
      if Got <= 0 then
        Continue;
      SetString(Text, PChar(@Buffer[0]), Got);
      O := ParseJsonObject(Text);
      if O = nil then
        Continue;
      try
        if JBool(O, 'bye', False) then
          Continue;
        Peer.App := JStr(O, 'app');
        Peer.Name := JStr(O, 'name');
        Peer.Id := CleanId(JStr(O, 'id'));
        Peer.Port := JInt(O, 'port', 0);
        Peer.Host := NetAddrToStr(From.sin_addr);
      finally
        O.Free;
      end;
      if (Peer.Id = '') or (Peer.App = '') then
        Continue;
      Known := False;
      for I := 0 to High(Result) do
        if Result[I].Id = Peer.Id then
        begin
          Result[I] := Peer;
          Known := True;
          Break;
        end;
      if not Known then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Peer;
      end;
    end;
  finally
    CloseSocket(S);
  end;
end;

end.
