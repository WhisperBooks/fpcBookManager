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

  Linux and macOS: nothing here yet (bookmanagerd --avahi prints a service
  file for Avahi). *)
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
  { How long Windows is waited for at a registration and at its end (ms). }
  BONJOUR_WAIT_MS = 2000;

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
  public
    { Advertises at once and waits up to BONJOUR_WAIT_MS for Windows'
      answer. AName is the server's name (UTF-8), APort its HTTP port,
      AKeys / AValues the TXT record. }
    constructor Create(const AName: string; APort: Integer; const AKeys, AValues: array of string);
    { Deregisters (waits up to BONJOUR_WAIT_MS for Windows). }
    destructor Destroy; override;
    { What happened: on the network as what, or why not. }
    property State: string read FState;
    { The name it was made with. }
    property Name: string read FName;
  end;

implementation

{$ifdef windows}
uses
  Windows;
{$endif}

// "Parameter not used" (5024) off: off Windows the constructor reads none
// of its parameters. BELOW the last uses clause (zip 06).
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
  {$else}
  FState := 'not advertised: only Windows is advertised from here so far (see --avahi)';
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
  inherited Destroy;
end;

end.
