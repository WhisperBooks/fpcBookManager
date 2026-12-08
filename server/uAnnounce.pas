(* The server's announcements: one line of JSON by UDP to port 47820 every
  2 s, so that the readers and the admin program find it by itself (the
  link's protocol, section 3).

  Sent to 255.255.255.255, to the own network's a.b.c.255 (the address
  the machine reaches other networks from, taken as a /24 - looked at
  again every 30 s) and to each address of the settings' "direct". A
  goodbye when the server closes. *)
unit uAnnounce;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uSettings;

type
  { The announcing thread. }
  TAnnouncer = class(TThread)
  private
    { Who the server is. }
    FSettings: TSettings;
    { Its HTTP port. }
    FPort: Integer;
    { An announcement's text, or the goodbye's. }
    function Line(ABye: Boolean): string;
    { One text to everybody. }
    procedure SendAll(const AText, ANet: string);
  protected
    { Announces until terminated. }
    procedure Execute; override;
  public
    { Starts announcing the server of ASettings on HTTP port APort. }
    constructor Create(ASettings: TSettings; APort: Integer);
    { The goodbye, twice: the readers drop the server at once. }
    procedure SayBye;
  end;

implementation

uses
  Types, fpjson, uLinkCommon, uNet;

constructor TAnnouncer.Create(ASettings: TSettings; APort: Integer);
begin
  FSettings := ASettings;
  FPort := APort;
  inherited Create(False);
end;

function TAnnouncer.Line(ABye: Boolean): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('link', LINK_VERSION);
    O.Add('app', APP_SERVER);
    O.Add('name', FSettings.Name);
    // the name readers show it by (delivery 21)
    if FSettings.Nick <> '' then
      O.Add('nick', FSettings.Nick);
    O.Add('id', FSettings.Id);
    if ABye then
    begin
      O.Add('port', 0);
      O.Add('bye', True);
    end
    else
      O.Add('port', FPort);
    Result := O.AsJSON;
  finally
    O.Free;
  end;
end;

procedure TAnnouncer.SendAll(const AText, ANet: string);
var
  Udp: TUdpSender;
  Hosts: TStringDynArray;
  I: Integer;
begin
  Udp := TUdpSender.Create;
  try
    Udp.Send('255.255.255.255', LINK_DISCOVERY_PORT, AText);
    if ANet <> '' then
      Udp.Send(ANet, LINK_DISCOVERY_PORT, AText);
    Hosts := FSettings.Direct;
    for I := 0 to High(Hosts) do
      Udp.Send(Hosts[I], LINK_DISCOVERY_PORT, AText);
  finally
    Udp.Free;
  end;
end;

procedure TAnnouncer.Execute;
var
  Turn: Integer;
  Net: string;
  Next: QWord;
begin
  Turn := 0;
  Net := '';
  while not Terminated do
  begin
    // the network may have changed (a cable, Wi-Fi): every 30 s
    if Turn mod 15 = 0 then
      Net := PrimaryBroadcast;
    Inc(Turn);
    try
      SendAll(Line(False), Net);
    except
      // no network now: next time
    end;
    // the next one by the clock, not by counting naps (delivery 43): under
    // launchd's limits each 100 ms nap took about 210 ms, and the
    // announcements came every 4.3 s - a 3 s Find missed the Mac
    Next := GetTickCount64 + QWord(LINK_ANNOUNCE_SECONDS) * 1000;
    while not Terminated and (GetTickCount64 < Next) do
      Sleep(100);
  end;
end;

procedure TAnnouncer.SayBye;
var
  I: Integer;
begin
  for I := 1 to 2 do
    try
      SendAll(Line(True), PrimaryBroadcast);
    except
      // nobody to tell
    end;
end;

end.
