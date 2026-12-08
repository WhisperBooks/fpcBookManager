(* Bonjour (DNS-SD over multicast DNS): the server says where it is as a
  service of type _epubunum._tcp, as the Delphi BookManager does
  (epubunum's demos/common/uBonjour.pas, TBonjourAdvert - this is its port
  to Free Pascal). The Apple TV, the iPhone and the iPad find BookManager
  by this ONLY: they take no UDP in and the Apple TV has no typed address
  (the link's protocol, section 4).

  Windows: its own DNS-SD, DnsServiceRegister in dnsapi.dll (Windows 10
  1809 and later; looked up at run time, so an older Windows starts and
  says it cannot). The instance is the server's name with dots made
  hyphens, the TXT record app / id / v. Deregistered at the end: a
  goodbye on the network.

  Linux (delivery 32): avahi-daemon, by its client library
  (libavahi-client.so.3 and libavahi-common.so.3, looked up at run time:
  a machine without them starts and says so - bookmanagerd --avahi still
  prints a service file for it). The same instance name and TXT record as
  on Windows. A thread of this unit runs Avahi's simple poll; every call
  into Avahi and every callback is on that thread. avahi-daemon not
  running, or started again, is waited for (AVAHI_CLIENT_NO_FAIL) and the
  service registered again when it is back. A name already taken (on this
  computer: an Avahi file for this server left in /etc/avahi/services) is
  tried again every BONJOUR_RETRY_MS - never under another name.

  macOS: nothing here yet. *)
unit uBonjour;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  { The service type BookManager is advertised as. }
  BONJOUR_TYPE = '_epubunum._tcp';
  { Its domain (multicast DNS). }
  BONJOUR_DOMAIN = 'local';
  { How long Windows or Avahi is waited for at a registration and at its
    end (ms). }
  BONJOUR_WAIT_MS = 2000;
  { Linux: a name that was taken is tried again after this long (ms). }
  BONJOUR_RETRY_MS = 30000;

type
  { The server on the network as a Bonjour service, while it lives. }
  TBonjourAdvert = class
  private
    { What happened, for the log. }
    FState: string;
    { The name it was made with (the caller sees a rename by it). }
    FName: string;
    {$ifdef windows}
    { The instance Windows made of the service (nil = none). }
    FInstance: Pointer;
    { The register request (kept: the deregistration takes the same one). }
    FRequest: Pointer;
    { What the completion callback sees. }
    FSignal: Pointer;
    { DnsServiceRegister took it. }
    FRegistered: Boolean;
    {$endif}
    {$ifdef linux}
    { The thread that speaks to avahi-daemon (a TAvahiWorker; nil = none). }
    FWorker: TObject;
    {$endif}
  public
    { Advertises at once and waits up to BONJOUR_WAIT_MS for Windows' or
      Avahi's answer. AName is the server's name (UTF-8), APort its HTTP port,
      AKeys / AValues the TXT record. }
    constructor Create(const AName: string; APort: Integer; const AKeys, AValues: array of string);
    { Deregisters (waits up to BONJOUR_WAIT_MS for Windows; on Linux
      until the thread has said goodbye through avahi-daemon). }
    destructor Destroy; override;
    { What happened: on the network as what, or why not (at the end of the
      constructor; on Linux what happens after it is logged by the
      thread, "bonjour: ..."). }
    property State: string read FState;
    { The name it was made with. }
    property Name: string read FName;
  end;

implementation

{$ifdef windows}
uses
  Windows;
{$endif}
{$ifdef linux}
uses
  ctypes, dynlibs, uLog;
{$endif}

// "Parameter not used" (5024) off: off Windows and Linux the constructor
// reads none of its parameters. BELOW the last uses clause (zip 06).
{$warn 5024 off}

{$ifdef windows}
{$packrecords C}

type
  { DNS_SERVICE_INSTANCE (windns.h): one service. }
  PDnsServiceInstance = ^TDnsServiceInstance;
  TDnsServiceInstance = record
    { "name._type._tcp.local". }
    pszInstanceName: PWideChar;
    { The host's name ("PC.local"). }
    pszHostName: PWideChar;
    { Its IPv4 address (nil = Windows' own). }
    ip4Address: Pointer;
    { Its IPv6 address (nil). }
    ip6Address: Pointer;
    { The port. }
    wPort: Word;
    { SRV priority. }
    wPriority: Word;
    { SRV weight. }
    wWeight: Word;
    { TXT entries. }
    dwPropertyCount: DWORD;
    { Their keys. }
    keys: PPWideChar;
    { Their values. }
    values: PPWideChar;
    { The interface (0 = all). }
    dwInterfaceIndex: DWORD;
  end;

  { DNS_SERVICE_REGISTER_COMPLETE: Windows says a registration or its end
    is done - on a thread of its own. }
  TDnsServiceRegisterComplete = procedure(Status: DWORD; pQueryContext: Pointer;
    pInstance: PDnsServiceInstance); stdcall;

  { DNS_SERVICE_REGISTER_REQUEST: what to register and who is told. }
  PDnsServiceRegisterRequest = ^TDnsServiceRegisterRequest;
  TDnsServiceRegisterRequest = record
    { DNS_QUERY_REQUEST_VERSION1. }
    Version: DWORD;
    { 0 = every interface. }
    InterfaceIndex: DWORD;
    { The service. }
    pServiceInstance: PDnsServiceInstance;
    { Told when done. }
    pRegisterCompletionCallback: TDnsServiceRegisterComplete;
    { Passed to it. }
    pQueryContext: Pointer;
    { Not used. }
    hCredentials: THandle;
    { Unicast DNS too (no: multicast only). }
    unicastEnabled: LongBool;
  end;

  { DnsServiceConstructInstance. }
  TDnsServiceConstructInstance = function(pServiceName, pHostName: PWideChar; pIp4, pIp6: Pointer;
    wPort, wPriority, wWeight: Word; dwPropertiesCount: DWORD; keys, values: PPWideChar): PDnsServiceInstance;
    stdcall;
  { DnsServiceRegister and DnsServiceDeRegister. }
  TDnsServiceRegister = function(pRequest: PDnsServiceRegisterRequest; pCancel: Pointer): DWORD; stdcall;
  { DnsServiceFreeInstance. }
  TDnsServiceFreeInstance = procedure(pInstance: PDnsServiceInstance); stdcall;

  { What the completion callback sees: plain values only - it runs on a
    thread Windows made, so it touches no string and writes no log. }
  PAdvertSignal = ^TAdvertSignal;
  TAdvertSignal = record
    { Set at each completion. }
    Done: THandle;
    { The instance the request carries: not freed by the callback. }
    Mine: PDnsServiceInstance;
    { Completions so far (1 = registered, 2 = deregistered too). }
    Came: LongInt;
    { The status of the last completion (0 = done). }
    Status: DWORD;
  end;

const
  { DNS_QUERY_REQUEST_VERSION1. }
  DNS_QUERY_REQUEST_VERSION1 = 1;
  { DnsServiceRegister's "on its way" (DNS_REQUEST_PENDING). }
  DNS_REQUEST_PENDING = 9506;
  { GetComputerNameEx's ComputerNameDnsHostname. }
  COMPUTER_NAME_DNS_HOSTNAME = 1;

var
  { dnsapi.dll (0 = not loaded yet, or not there). }
  GDnsApi: HMODULE = 0;
  { Its DnsServiceConstructInstance (nil = this Windows has none). }
  GConstruct: TDnsServiceConstructInstance = nil;
  { Its DnsServiceRegister. }
  GRegister: TDnsServiceRegister = nil;
  { Its DnsServiceDeRegister. }
  GDeRegister: TDnsServiceRegister = nil;
  { Its DnsServiceFreeInstance. }
  GFreeInstance: TDnsServiceFreeInstance = nil;

{ kernel32's GetComputerNameExW, under a name of its own. }
function WinComputerNameEx(NameType: LongInt; lpBuffer: PWideChar; var nSize: DWORD): BOOL; stdcall;
  external 'kernel32' name 'GetComputerNameExW';

{ dnsapi.dll's DNS-SD functions: True when all four are there. }
function LoadDnsSd: Boolean;
begin
  if GDnsApi = 0 then
  begin
    GDnsApi := LoadLibrary('dnsapi.dll');
    if GDnsApi <> 0 then
    begin
      Pointer(GConstruct) := GetProcAddress(GDnsApi, 'DnsServiceConstructInstance');
      Pointer(GRegister) := GetProcAddress(GDnsApi, 'DnsServiceRegister');
      Pointer(GDeRegister) := GetProcAddress(GDnsApi, 'DnsServiceDeRegister');
      Pointer(GFreeInstance) := GetProcAddress(GDnsApi, 'DnsServiceFreeInstance');
    end;
  end;
  Result := Assigned(GConstruct) and Assigned(GRegister) and Assigned(GDeRegister) and Assigned(GFreeInstance);
end;

{ Windows' answer to a registration or to its end (its own thread): the
  status kept, an instance handed back that is not the request's freed,
  the waiter told. }
procedure RegisterComplete(Status: DWORD; pQueryContext: Pointer; pInstance: PDnsServiceInstance); stdcall;
var
  S: PAdvertSignal;
begin
  S := PAdvertSignal(pQueryContext);
  if S = nil then
    Exit;
  S^.Status := Status;
  if (pInstance <> nil) and (pInstance <> S^.Mine) and Assigned(GFreeInstance) then
    GFreeInstance(pInstance);
  InterlockedIncrement(S^.Came);
  SetEvent(S^.Done);
end;

{ The computer's DNS host name ('PC'; '' when not known). }
function DnsHostName: UnicodeString;
var
  Buf: array [0 .. 255] of WideChar;
  N: DWORD;
begin
  Result := '';
  Buf[0] := #0;
  N := Length(Buf);
  if WinComputerNameEx(COMPUTER_NAME_DNS_HOSTNAME, @Buf[0], N) then
    SetString(Result, PWideChar(@Buf[0]), N);
end;
{$endif}

{$ifdef linux}
type
  { AvahiClientState / AvahiEntryGroupState / AvahiIfIndex ...: C enums. }
  TAvahiInt = cint;
  { AvahiClientCallback. }
  TAvahiClientCallback = procedure(AClient: Pointer; AState: TAvahiInt; AUser: Pointer); cdecl;
  { AvahiEntryGroupCallback. }
  TAvahiGroupCallback = procedure(AGroup: Pointer; AState: TAvahiInt; AUser: Pointer); cdecl;

  { avahi_simple_poll_new. }
  TAvahiPollNew = function: Pointer; cdecl;
  { avahi_simple_poll_get (the AvahiPoll of a simple poll). }
  TAvahiPollGet = function(APoll: Pointer): Pointer; cdecl;
  { avahi_simple_poll_iterate: one turn, ASleep ms at most (-1 = no end). }
  TAvahiPollIterate = function(APoll: Pointer; ASleep: cint): cint; cdecl;
  { avahi_simple_poll_wakeup and avahi_simple_poll_free. }
  TAvahiPollProc = procedure(APoll: Pointer); cdecl;
  { avahi_strerror. }
  TAvahiStrError = function(AError: cint): PChar; cdecl;
  { avahi_string_list_new_from_array. }
  TAvahiListNew = function(AItems: PPChar; ACount: cint): Pointer; cdecl;
  { avahi_string_list_free. }
  TAvahiListFree = procedure(AList: Pointer); cdecl;
  { avahi_client_new. }
  TAvahiClientNew = function(APollApi: Pointer; AFlags: TAvahiInt; ACallback: TAvahiClientCallback;
    AUser: Pointer; AError: pcint): Pointer; cdecl;
  { avahi_client_free. }
  TAvahiClientFree = procedure(AClient: Pointer); cdecl;
  { avahi_client_errno. }
  TAvahiClientErrno = function(AClient: Pointer): cint; cdecl;
  { avahi_entry_group_new. }
  TAvahiGroupNew = function(AClient: Pointer; ACallback: TAvahiGroupCallback; AUser: Pointer): Pointer; cdecl;
  { avahi_entry_group_free / _reset / _commit. }
  TAvahiGroupCall = function(AGroup: Pointer): cint; cdecl;
  { avahi_entry_group_get_client. }
  TAvahiGroupClient = function(AGroup: Pointer): Pointer; cdecl;
  { avahi_entry_group_add_service_strlst. }
  TAvahiAddService = function(AGroup: Pointer; AInterface, AProtocol, AFlags: TAvahiInt;
    AName, AType, ADomain, AHost: PChar; APort: cuint16; ATxt: Pointer): cint; cdecl;

  { The thread that speaks to avahi-daemon: the poll, the client and the
    entry group are its own; only Terminate and the poll's wakeup come
    from outside. }
  TAvahiWorker = class(TThread)
  private
    { The instance name (UTF-8, no dots, 63 bytes at most). }
    FInstance: string;
    { The port. }
    FPort: Word;
    { The TXT record, "key=value" each. }
    FTxt: array of string;
    { Avahi's simple poll (made in the constructor, freed in the
      destructor: the wakeup may come at any time before). }
    FPoll: Pointer;
    { The client (nil = none). }
    FClient: Pointer;
    { The entry group of the service (nil = none yet). }
    FGroup: Pointer;
    { The constructor's waiter: set at the first outcome. }
    FReady: PRTLEvent;
    { 0 = the constructor waits for the first outcome; 2 = the thread gave
      it (FFirst); 1 = the constructor stopped waiting. From 1 or 2 on,
      outcomes are logged by the thread. }
    FSettled: LongInt;
    { The daemon was lost (CONNECTING or FAILURE): the group of before is
      no good when it is back. }
    FLost: Boolean;
    { The client failed (avahi-daemon stopped or started again): the
      thread makes a new one - not inside the client's own callback. }
    FRenew: Boolean;
    { The first outcome, for the constructor (written before FReady). }
    FFirst: string;
    { The last outcome logged (the same one is not logged again). }
    FLast: string;
    { The name was taken: tried again at FRetryAt (GetTickCount64). }
    FTaken: Boolean;
    { When a taken name is tried again. }
    FRetryAt: QWord;
    { The first outcome, or a later one logged. }
    procedure Say(const AText: string);
    { "on the network as ..." in words. }
    function Where: string;
    { A client made (its callback comes inside); False when Avahi made
      none (said). }
    function NewClient: Boolean;
    { The service put into the entry group and committed. }
    procedure AddService;
    { The name is taken: said, and tried again later. }
    procedure Taken;
    { avahi-daemon's word on the client (the callback's). }
    procedure ClientState(AClient: Pointer; AState: TAvahiInt);
    { avahi-daemon's word on the service (the callback's). }
    procedure GroupState(AGroup: Pointer; AState: TAvahiInt);
  protected
    { The client made, the poll turned until Terminate, the service taken
      off the network. }
    procedure Execute; override;
  public
    { Made suspended; AInstance the instance name, APort the port, ATxt
      the TXT record. }
    constructor Create(const AInstance: string; APort: Word; const ATxt: array of string);
    { Frees the poll and the waiter (after WaitFor). }
    destructor Destroy; override;
    { Waits up to AMilliseconds for the first outcome: it, or '' when none
      came in time (then the thread logs it when it comes). }
    function FirstOutcome(AMilliseconds: Integer): string;
    { Ends the poll's wait at once (any thread). }
    procedure Wake;
  end;

const
  { The client library. }
  AVAHI_CLIENT_LIB = 'libavahi-client.so.3';
  { The common library (the poll, the string lists, the error texts). }
  AVAHI_COMMON_LIB = 'libavahi-common.so.3';
  { AvahiClientFlags: wait for a daemon that is not there (yet / again). }
  AVAHI_CLIENT_NO_FAIL = 2;
  { AvahiClientState values. }
  AVAHI_CLIENT_S_REGISTERING = 1;
  { The daemon's host records are up: services may be added. }
  AVAHI_CLIENT_S_RUNNING = 2;
  { The daemon's host name collided. }
  AVAHI_CLIENT_S_COLLISION = 3;
  { The client failed. }
  AVAHI_CLIENT_FAILURE = 100;
  { Waiting for avahi-daemon (only with AVAHI_CLIENT_NO_FAIL). }
  AVAHI_CLIENT_CONNECTING = 101;
  { AvahiEntryGroupState values. }
  AVAHI_ENTRY_GROUP_ESTABLISHED = 2;
  { The name is taken on the network. }
  AVAHI_ENTRY_GROUP_COLLISION = 3;
  { The group failed. }
  AVAHI_ENTRY_GROUP_FAILURE = 4;
  { Every interface / every protocol. }
  AVAHI_UNSPEC = -1;
  { avahi's "name collision" error. }
  AVAHI_ERR_COLLISION = -8;
  { The bytes of one DNS label at most. }
  DNS_LABEL_MOST = 63;

var
  { libavahi-common (NilHandle = not loaded yet, or not there). }
  GAvahiCommon: TLibHandle = NilHandle;
  { libavahi-client. }
  GAvahiClient: TLibHandle = NilHandle;
  { Both were looked for. }
  GAvahiTried: Boolean = False;
  { The functions (nil = not there). }
  avahi_simple_poll_new: TAvahiPollNew = nil;
  { See TAvahiPollGet. }
  avahi_simple_poll_get: TAvahiPollGet = nil;
  { See TAvahiPollIterate. }
  avahi_simple_poll_iterate: TAvahiPollIterate = nil;
  { See TAvahiPollProc. }
  avahi_simple_poll_wakeup: TAvahiPollProc = nil;
  { See TAvahiPollProc. }
  avahi_simple_poll_free: TAvahiPollProc = nil;
  { See TAvahiStrError. }
  avahi_strerror: TAvahiStrError = nil;
  { See TAvahiListNew. }
  avahi_string_list_new_from_array: TAvahiListNew = nil;
  { See TAvahiListFree. }
  avahi_string_list_free: TAvahiListFree = nil;
  { See TAvahiClientNew. }
  avahi_client_new: TAvahiClientNew = nil;
  { See TAvahiClientFree. }
  avahi_client_free: TAvahiClientFree = nil;
  { See TAvahiClientErrno. }
  avahi_client_errno: TAvahiClientErrno = nil;
  { See TAvahiGroupNew. }
  avahi_entry_group_new: TAvahiGroupNew = nil;
  { See TAvahiGroupCall. }
  avahi_entry_group_free: TAvahiGroupCall = nil;
  { See TAvahiGroupCall. }
  avahi_entry_group_reset: TAvahiGroupCall = nil;
  { See TAvahiGroupCall. }
  avahi_entry_group_commit: TAvahiGroupCall = nil;
  { See TAvahiGroupClient. }
  avahi_entry_group_get_client: TAvahiGroupClient = nil;
  { See TAvahiAddService. }
  avahi_entry_group_add_service_strlst: TAvahiAddService = nil;

{ Both libraries and every function: True when all are there (looked for
  once; the main thread only - the constructor). }
function LoadAvahi: Boolean;
begin
  if not GAvahiTried then
  begin
    GAvahiTried := True;
    GAvahiCommon := LoadLibrary(AVAHI_COMMON_LIB);
    GAvahiClient := LoadLibrary(AVAHI_CLIENT_LIB);
    if (GAvahiCommon <> NilHandle) and (GAvahiClient <> NilHandle) then
    begin
      Pointer(avahi_simple_poll_new) := GetProcedureAddress(GAvahiCommon, 'avahi_simple_poll_new');
      Pointer(avahi_simple_poll_get) := GetProcedureAddress(GAvahiCommon, 'avahi_simple_poll_get');
      Pointer(avahi_simple_poll_iterate) := GetProcedureAddress(GAvahiCommon, 'avahi_simple_poll_iterate');
      Pointer(avahi_simple_poll_wakeup) := GetProcedureAddress(GAvahiCommon, 'avahi_simple_poll_wakeup');
      Pointer(avahi_simple_poll_free) := GetProcedureAddress(GAvahiCommon, 'avahi_simple_poll_free');
      Pointer(avahi_strerror) := GetProcedureAddress(GAvahiCommon, 'avahi_strerror');
      Pointer(avahi_string_list_new_from_array) := GetProcedureAddress(GAvahiCommon,
        'avahi_string_list_new_from_array');
      Pointer(avahi_string_list_free) := GetProcedureAddress(GAvahiCommon, 'avahi_string_list_free');
      Pointer(avahi_client_new) := GetProcedureAddress(GAvahiClient, 'avahi_client_new');
      Pointer(avahi_client_free) := GetProcedureAddress(GAvahiClient, 'avahi_client_free');
      Pointer(avahi_client_errno) := GetProcedureAddress(GAvahiClient, 'avahi_client_errno');
      Pointer(avahi_entry_group_new) := GetProcedureAddress(GAvahiClient, 'avahi_entry_group_new');
      Pointer(avahi_entry_group_free) := GetProcedureAddress(GAvahiClient, 'avahi_entry_group_free');
      Pointer(avahi_entry_group_reset) := GetProcedureAddress(GAvahiClient, 'avahi_entry_group_reset');
      Pointer(avahi_entry_group_commit) := GetProcedureAddress(GAvahiClient, 'avahi_entry_group_commit');
      Pointer(avahi_entry_group_get_client) := GetProcedureAddress(GAvahiClient, 'avahi_entry_group_get_client');
      Pointer(avahi_entry_group_add_service_strlst) := GetProcedureAddress(GAvahiClient,
        'avahi_entry_group_add_service_strlst');
    end;
  end;
  Result := Assigned(avahi_simple_poll_new) and Assigned(avahi_simple_poll_get) and
    Assigned(avahi_simple_poll_iterate) and Assigned(avahi_simple_poll_wakeup) and
    Assigned(avahi_simple_poll_free) and Assigned(avahi_strerror) and
    Assigned(avahi_string_list_new_from_array) and Assigned(avahi_string_list_free) and
    Assigned(avahi_client_new) and Assigned(avahi_client_free) and Assigned(avahi_client_errno) and
    Assigned(avahi_entry_group_new) and Assigned(avahi_entry_group_free) and
    Assigned(avahi_entry_group_reset) and Assigned(avahi_entry_group_commit) and
    Assigned(avahi_entry_group_get_client) and Assigned(avahi_entry_group_add_service_strlst);
end;

{ Avahi's words for an error code. }
function AvahiError(ACode: cint): string;
var
  P: PChar;
begin
  P := avahi_strerror(ACode);
  if P = nil then
    Result := Format('error %d', [ACode])
  else
    Result := Format('%s (%d)', [string(P), ACode]);
end;

{ AText cut to AMost bytes at a character, not inside one (UTF-8). }
function CutUtf8(const AText: string; AMost: Integer): string;
var
  N: Integer;
begin
  if Length(AText) <= AMost then
    Exit(AText);
  N := AMost;
  // a continuation byte is 10xxxxxx: step back to the character's start
  while (N > 0) and ((Ord(AText[N + 1]) and $C0) = $80) do
    Dec(N);
  Result := Copy(AText, 1, N);
end;

{ AText as valid UTF-8: every byte that is not part of a well-formed
  character (overlong, a surrogate, past U+10FFFF, cut short) becomes '?',
  a control character a blank. libdbus ABORTS THE PROCESS on a string that
  is not UTF-8 (seen: a name typed in a shell without a UTF-8 locale). }
function CleanUtf8(const AText: string): string;
var
  I, J, N, Len: Integer;
  B: Byte;
  C: LongWord;
  Good: Boolean;
begin
  Result := '';
  Len := Length(AText);
  I := 1;
  while I <= Len do
  begin
    B := Ord(AText[I]);
    if B < $80 then
    begin
      if B < $20 then
        Result := Result + ' '
      else
        Result := Result + AText[I];
      Inc(I);
      Continue;
    end;
    // the lead byte: how many follow, and the bits it gives
    if (B >= $C2) and (B <= $DF) then
    begin
      N := 1;
      C := B and $1F;
    end
    else if (B >= $E0) and (B <= $EF) then
    begin
      N := 2;
      C := B and $0F;
    end
    else if (B >= $F0) and (B <= $F4) then
    begin
      N := 3;
      C := B and $07;
    end
    else
      N := 0;
    Good := (N > 0) and (I + N <= Len);
    J := 1;
    while Good and (J <= N) do
    begin
      if (Ord(AText[I + J]) and $C0) <> $80 then
        Good := False
      else
        C := (C shl 6) or (Ord(AText[I + J]) and $3F);
      Inc(J);
    end;
    // no overlong form, no surrogate, nothing past U+10FFFF
    if Good then
      Good := not (((N = 2) and (C < $800)) or ((N = 3) and (C < $10000)) or
        ((C >= $D800) and (C <= $DFFF)) or (C > $10FFFF));
    if Good then
    begin
      Result := Result + Copy(AText, I, N + 1);
      Inc(I, N + 1);
    end
    else
    begin
      Result := Result + '?';
      Inc(I);
    end;
  end;
end;

{ The client's callback: on the worker's thread (inside avahi_client_new
  or the poll), the first time before avahi_client_new has answered. }
procedure ClientCallback(AClient: Pointer; AState: TAvahiInt; AUser: Pointer); cdecl;
begin
  try
    TAvahiWorker(AUser).ClientState(AClient, AState);
  except
    // nothing may go back into C
  end;
end;

{ The entry group's callback: on the worker's thread, the first time
  before avahi_entry_group_new has answered. }
procedure GroupCallback(AGroup: Pointer; AState: TAvahiInt; AUser: Pointer); cdecl;
begin
  try
    TAvahiWorker(AUser).GroupState(AGroup, AState);
  except
    // nothing may go back into C
  end;
end;

constructor TAvahiWorker.Create(const AInstance: string; APort: Word; const ATxt: array of string);
var
  I: Integer;
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FInstance := AInstance;
  FPort := APort;
  FTxt := nil;
  SetLength(FTxt, Length(ATxt));
  for I := 0 to High(ATxt) do
    FTxt[I] := ATxt[I];
  FReady := RTLEventCreate;
  FPoll := avahi_simple_poll_new();
end;

destructor TAvahiWorker.Destroy;
begin
  if FPoll <> nil then
    avahi_simple_poll_free(FPoll);
  RTLEventDestroy(FReady);
  inherited Destroy;
end;

procedure TAvahiWorker.Wake;
begin
  if FPoll <> nil then
    avahi_simple_poll_wakeup(FPoll);
end;

function TAvahiWorker.FirstOutcome(AMilliseconds: Integer): string;
begin
  RTLEventWaitFor(FReady, AMilliseconds);
  // 2: the thread has said it (FFirst written before); 0 -> 1: nothing
  // came in time, and the thread logs what comes
  if InterlockedCompareExchange(FSettled, 1, 0) = 2 then
    Result := FFirst
  else
    Result := '';
end;

procedure TAvahiWorker.Say(const AText: string);
begin
  if AText = FLast then
    Exit;
  FLast := AText;
  if FSettled = 0 then
  begin
    FFirst := AText;
    // 0 -> 2: the constructor takes FFirst; it may have stopped waiting a
    // moment ago (0 -> 1), and then the line is logged here
    if InterlockedCompareExchange(FSettled, 2, 0) = 0 then
    begin
      RTLEventSetEvent(FReady);
      Exit;
    end;
  end;
  Log('bonjour: %s', [AText]);
end;

function TAvahiWorker.Where: string;
begin
  Result := Format('"%s.%s.%s" on port %d (by avahi-daemon)', [FInstance, BONJOUR_TYPE, BONJOUR_DOMAIN, FPort]);
end;

procedure TAvahiWorker.AddService;
var
  Items: array of PChar;
  I: Integer;
  List: Pointer;
  R: cint;
begin
  if FClient = nil then
    Exit;
  if FGroup = nil then
  begin
    FGroup := avahi_entry_group_new(FClient, @GroupCallback, Self);
    if FGroup = nil then
    begin
      Say('not advertised: Avahi made no entry group - ' + AvahiError(avahi_client_errno(FClient)));
      Exit;
    end;
  end
  else
    avahi_entry_group_reset(FGroup);
  Items := nil;
  SetLength(Items, Length(FTxt));
  for I := 0 to High(FTxt) do
    Items[I] := PChar(FTxt[I]);
  if Length(Items) = 0 then
    List := nil
  else
    List := avahi_string_list_new_from_array(@Items[0], Length(Items));
  // nil domain and host: "local" and this machine's own (Avahi copies all)
  R := avahi_entry_group_add_service_strlst(FGroup, AVAHI_UNSPEC, AVAHI_UNSPEC, 0, PChar(FInstance),
    PChar(BONJOUR_TYPE), nil, nil, FPort, List);
  if List <> nil then
    avahi_string_list_free(List);
  if R = AVAHI_ERR_COLLISION then
  begin
    Taken;
    Exit;
  end;
  if R < 0 then
  begin
    Say('not advertised: Avahi refused ' + Where + ' - ' + AvahiError(R));
    Exit;
  end;
  R := avahi_entry_group_commit(FGroup);
  if R < 0 then
    Say('not advertised: Avahi did not commit ' + Where + ' - ' + AvahiError(R));
  // ESTABLISHED comes by the group's callback (after Avahi's probes)
end;

procedure TAvahiWorker.Taken;
begin
  if FGroup <> nil then
    avahi_entry_group_reset(FGroup);
  FTaken := True;
  FRetryAt := GetTickCount64 + BONJOUR_RETRY_MS;
  Say(Format('not advertised: the name "%s" is taken - on this computer most likely by an Avahi file for ' +
    'this server in /etc/avahi/services, which is no longer needed: delete it (the server tries again ' +
    'every %d s, and does not take another name)', [FInstance, BONJOUR_RETRY_MS div 1000]));
end;

procedure TAvahiWorker.ClientState(AClient: Pointer; AState: TAvahiInt);
begin
  FClient := AClient;
  case AState of
    AVAHI_CLIENT_S_RUNNING:
      // the daemon is up (at the start, or back again): a group of a
      // connection before is no good any more
      begin
        if FLost and (FGroup <> nil) then
        begin
          avahi_entry_group_free(FGroup);
          FGroup := nil;
        end;
        FLost := False;
        FTaken := False;
        AddService;
      end;
    AVAHI_CLIENT_S_REGISTERING, AVAHI_CLIENT_S_COLLISION:
      // the daemon's host name changes: the service is added again at
      // RUNNING
      if FGroup <> nil then
        avahi_entry_group_reset(FGroup);
    AVAHI_CLIENT_CONNECTING:
      begin
        FLost := True;
        Say('waiting for avahi-daemon (not running) - advertised as soon as it is');
      end;
    AVAHI_CLIENT_FAILURE:
      // AVAHI_CLIENT_NO_FAIL waits for a daemon that is not there at the
      // start only: one that stops (or is restarted) fails the client -
      // Avahi 0.8, seen. A new client then waits for it (CONNECTING).
      begin
        FLost := True;
        FRenew := True;
        Say('not advertised: lost avahi-daemon - ' + AvahiError(avahi_client_errno(AClient)) +
          ' - advertised again when it is back');
      end;
  end;
end;

procedure TAvahiWorker.GroupState(AGroup: Pointer; AState: TAvahiInt);
begin
  case AState of
    AVAHI_ENTRY_GROUP_ESTABLISHED:
      begin
        FTaken := False;
        Say('on the network as ' + Where);
      end;
    AVAHI_ENTRY_GROUP_COLLISION:
      Taken;
    AVAHI_ENTRY_GROUP_FAILURE:
      Say('not advertised: Avahi failed - ' + AvahiError(avahi_client_errno(avahi_entry_group_get_client(AGroup))));
  end;
end;

function TAvahiWorker.NewClient: Boolean;
var
  Error: cint;
begin
  Error := 0;
  FGroup := nil;
  FRenew := False;
  // the callback comes inside this call already (FClient set by it)
  FClient := avahi_client_new(avahi_simple_poll_get(FPoll), AVAHI_CLIENT_NO_FAIL, @ClientCallback, Self, @Error);
  Result := FClient <> nil;
  if not Result then
    Say('not advertised: Avahi made no client - ' + AvahiError(Error));
end;

procedure TAvahiWorker.Execute;
var
  R: cint;
begin
  if FPoll = nil then
  begin
    Say('not advertised: Avahi made no poll');
    Exit;
  end;
  if not NewClient then
    Exit;
  while not Terminated do
  begin
    R := avahi_simple_poll_iterate(FPoll, 500);
    if R <> 0 then
    begin
      if R < 0 then
        Say(Format('not advertised any more: Avahi''s poll failed (%d)', [R]));
      Break;
    end;
    // the daemon was lost: a new client (it frees the group with it)
    if FRenew then
    begin
      avahi_client_free(FClient);
      FClient := nil;
      if not NewClient then
        Break;
    end;
    // once: Taken sets it again if the name is still taken (it stayed set
    // while the add went through, and every turn reset the group)
    if FTaken and (GetTickCount64 >= FRetryAt) then
    begin
      FTaken := False;
      AddService;
    end;
  end;
  // the goodbye: the daemon takes the records off the network
  if FClient <> nil then
  begin
    if FGroup <> nil then
      avahi_entry_group_free(FGroup);
    avahi_client_free(FClient);
  end;
  FGroup := nil;
  FClient := nil;
end;
{$endif}

constructor TBonjourAdvert.Create(const AName: string; APort: Integer; const AKeys, AValues: array of string);
{$ifdef windows}
var
  Full, Host: UnicodeString;
  KeyText, ValueText: array of UnicodeString;
  Keys, Values: array of PWideChar;
  I: Integer;
  Req: PDnsServiceRegisterRequest;
  S: PAdvertSignal;
  R: DWORD;
{$endif}
{$ifdef linux}
var
  Instance, First: string;
  Txt: array of string;
  W: TAvahiWorker;
  I: Integer;
{$endif}
begin
  inherited Create;
  FName := AName;
  {$ifdef windows}
  if not LoadDnsSd then
  begin
    FState := 'not advertised: this Windows has no DNS-SD (Windows 10 1809 and later have it)';
    Exit;
  end;
  // a dot ends a DNS label
  Full := UTF8Decode(StringReplace(AName, '.', '-', [rfReplaceAll])) + '.' + BONJOUR_TYPE + '.' + BONJOUR_DOMAIN;
  Host := DnsHostName;
  if Host = '' then
  begin
    FState := 'not advertised: this computer''s host name is not known';
    Exit;
  end;
  Host := Host + '.' + BONJOUR_DOMAIN;
  KeyText := nil;
  ValueText := nil;
  Keys := nil;
  Values := nil;
  SetLength(KeyText, Length(AKeys));
  SetLength(ValueText, Length(AKeys));
  SetLength(Keys, Length(AKeys));
  SetLength(Values, Length(AKeys));
  for I := 0 to High(AKeys) do
  begin
    KeyText[I] := UTF8Decode(AKeys[I]);
    if I <= High(AValues) then
      ValueText[I] := UTF8Decode(AValues[I])
    else
      ValueText[I] := '';
    Keys[I] := PWideChar(KeyText[I]);
    Values[I] := PWideChar(ValueText[I]);
  end;
  // Windows copies the strings; nil addresses = its own for the host
  if Length(Keys) = 0 then
    FInstance := GConstruct(PWideChar(Full), PWideChar(Host), nil, nil, APort, 0, 0, 0, nil, nil)
  else
    FInstance := GConstruct(PWideChar(Full), PWideChar(Host), nil, nil, APort, 0, 0, Length(Keys), @Keys[0],
      @Values[0]);
  if FInstance = nil then
  begin
    FState := Format('not advertised: DnsServiceConstructInstance failed (error %d)', [GetLastError]);
    Exit;
  end;
  New(S);
  S^.Done := CreateEvent(nil, False, False, nil);
  S^.Mine := PDnsServiceInstance(FInstance);
  S^.Came := 0;
  S^.Status := 0;
  FSignal := S;
  New(Req);
  Req^ := Default(TDnsServiceRegisterRequest);
  Req^.Version := DNS_QUERY_REQUEST_VERSION1;
  Req^.InterfaceIndex := 0;
  Req^.pServiceInstance := PDnsServiceInstance(FInstance);
  Req^.pRegisterCompletionCallback := @RegisterComplete;
  Req^.pQueryContext := S;
  Req^.unicastEnabled := False;
  FRequest := Req;
  R := GRegister(Req, nil);
  if R <> DNS_REQUEST_PENDING then
  begin
    FState := Format('not advertised: DnsServiceRegister failed (error %d)', [R]);
    Exit;
  end;
  FRegistered := True;
  FState := Format('"%s" (host %s) on port %d', [UTF8Encode(Full), UTF8Encode(Host), APort]);
  if WaitForSingleObject(S^.Done, BONJOUR_WAIT_MS) <> WAIT_OBJECT_0 then
    FState := 'asked for as ' + FState + ' - Windows has not answered yet'
  else if S^.Status = 0 then
    FState := 'on the network as ' + FState
  else
    FState := Format('not advertised: Windows refused %s (error %d)', [FState, S^.Status]);
  {$endif}
  {$ifdef linux}
  if not LoadAvahi then
  begin
    FState := 'not advertised: Avahi''s client library is not here (' + AVAHI_CLIENT_LIB + ' - `sudo apt ' +
      'install avahi-daemon libavahi-client3`), or bookmanagerd --avahi prints a service file for avahi-daemon';
    Exit;
  end;
  // a dot ends a DNS label; one label is 63 bytes at most; libdbus aborts
  // on what is not UTF-8
  Instance := TrimRight(CutUtf8(CleanUtf8(StringReplace(AName, '.', '-', [rfReplaceAll])), DNS_LABEL_MOST));
  Txt := nil;
  SetLength(Txt, Length(AKeys));
  for I := 0 to High(AKeys) do
    if I <= High(AValues) then
      Txt[I] := CleanUtf8(AKeys[I] + '=' + AValues[I])
    else
      Txt[I] := CleanUtf8(AKeys[I] + '=');
  W := TAvahiWorker.Create(Instance, APort, Txt);
  FWorker := W;
  W.Start;
  First := W.FirstOutcome(BONJOUR_WAIT_MS);
  if First <> '' then
    FState := First
  else
    FState := Format('asked for as "%s.%s.%s" on port %d - avahi-daemon has not answered yet (what it says ' +
      'is logged)', [Instance, BONJOUR_TYPE, BONJOUR_DOMAIN, APort]);
  {$endif}
  {$if not defined(windows) and not defined(linux)}
  FState := 'not advertised: only Windows and Linux are advertised from here so far';
  {$endif}
end;

destructor TBonjourAdvert.Destroy;
{$ifdef windows}
var
  S: PAdvertSignal;
  Answered: Boolean;
  I: Integer;
{$endif}
begin
  {$ifdef windows}
  S := PAdvertSignal(FSignal);
  Answered := True;
  if FRegistered then
  begin
    // the registration's own answer first
    if S^.Came < 1 then
      WaitForSingleObject(S^.Done, BONJOUR_WAIT_MS);
    ResetEvent(S^.Done);
    // the goodbye on the network; Windows answers on its thread
    if GDeRegister(PDnsServiceRegisterRequest(FRequest), nil) = DNS_REQUEST_PENDING then
    begin
      // BOTH answers must have come before anything they touch is freed
      // (delivery 29): the event alone said "one came" - a registration's
      // answer that came late was taken for the deregistration's, and the
      // signal and the instance freed under the answer still to come
      for I := 1 to BONJOUR_WAIT_MS div 50 do
      begin
        if S^.Came >= 2 then
          Break;
        WaitForSingleObject(S^.Done, 50);
      end;
      Answered := S^.Came >= 2;
    end
    else
      // no deregistration on its way: only the registration's answer
      Answered := S^.Came >= 1;
  end;
  // a callback still to come must find its signal and its instance: both
  // are left behind then (a few bytes, once)
  if Answered then
  begin
    if FInstance <> nil then
      GFreeInstance(PDnsServiceInstance(FInstance));
    if FRequest <> nil then
      Dispose(PDnsServiceRegisterRequest(FRequest));
    if S <> nil then
    begin
      CloseHandle(S^.Done);
      Dispose(S);
    end;
  end;
  {$endif}
  {$ifdef linux}
  if FWorker <> nil then
  begin
    TAvahiWorker(FWorker).Terminate;
    TAvahiWorker(FWorker).Wake;
    TAvahiWorker(FWorker).WaitFor;
    FreeAndNil(FWorker);
  end;
  {$endif}
  inherited Destroy;
end;

end.
