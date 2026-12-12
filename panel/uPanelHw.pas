{ The panel's displays: Pimoroni's Display HAT Mini (its ST7789 by spidev,
  its buttons and LED by the GPIO character device) and HyperPixel 4 (a
  KMS/DRM dumb buffer, the Goodix touch panel by evdev), each looked for
  before it is used; and a simulation that writes PNG files.

  THE DISPLAY IS LOOKED FOR AT EVERY START (FindDisplay), and none is
  ENoDisplay with every reason:
  - HyperPixel 4: its overlay in the device tree ("pimoroni,hyperpixel4")
    AND its touch panel answering the kernel (only the board does).
  - Display HAT Mini: SPI on, and the ST7789's tearing signal (GPIO 25)
    pulsing once turned on - the HAT has no ID chip and its display
    cannot be read back. Never looked for while the HyperPixel's overlay
    has its pins.
  - Else a desktop window, when there is a desktop (DISPLAY: a monitor's,
    VNC's, ssh -X's) - the HyperPixel's layout, clicked; also when the
    desktop itself runs on the HyperPixel (and so has it). }
unit uPanelHw;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uPanelGfx;

const
  { The screens' own size. }
  PANEL_WIDTH = 320;
  PANEL_HEIGHT = 240;
  { How long Y is held to go back to the start, s. }
  LONG_PRESS = 0.8;

type
  { The four places of the buttons: top left, bottom left, top right,
    bottom right. }
  TRole = (roUp, roDown, roOk, roBack);
  { Roles. }
  TRoleSet = set of TRole;
  { The buttons' words by role ('' = the button does nothing). }
  THints = array[TRole] of string;
  { Button letters. }
  TLetters = set of Char;
  { A touch between the buttons, in the screens' coordinates. }
  TTap = record
    X, Y: Double;
  end;
  { Touches. }
  TTaps = array of TTap;

  { Neither display is here (or the one here cannot be used): the reasons,
    one a line. }
  ENoDisplay = class(Exception);
  { The display is here but another program has it (fpcReader on the
    HyperPixel). }
  EDisplayBusy = class(Exception);
  { A simulation's script has ended. }
  ESimulationEnd = class(Exception);

  { A display with its buttons. }
  TPanelDisplay = class
  public
    { What it is called. }
    function Name: string; virtual; abstract;
    { The screens' pixels per their coordinate (1 the HAT, 2 the HyperPixel). }
    function Scale: Integer; virtual;
    { Whether the buttons' words are drawn in the picture's corners. }
    function HintsInFrame: Boolean; virtual;
    { Whether the buttons are where they are drawn (--flip does not apply). }
    function FixedButtons: Boolean; virtual;
    { The letters of the buttons held now. }
    function Pressed: TLetters; virtual; abstract;
    { The touches between the buttons since the last look. }
    function Taps: TTaps; virtual;
    { The picture on the screen, with what the buttons do and which are held. }
    procedure Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet); virtual; abstract;
    { The backlight on or off. }
    procedure Backlight(AOn: Boolean); virtual; abstract;
    { The LED (none: nothing). }
    procedure Led(AR, AG, AB: Boolean); virtual;
  end;

  { How the display is looked for and set. }
  TDisplayOptions = record
    { 'auto' (looked for), 'hat', 'hyperpixel' or 'desktop' (taken without
      the look). }
    Display: string;
    { The HAT turned round. }
    Flip: Boolean;
    { The HyperPixel's picture turned (90 or 270), and its touches ('same'
      or 0, 90, 180, 270). }
    Rotate: Integer;
    TouchRotate: string;
  end;

{ The display on this Pi (see the unit's head). Raises ENoDisplay with
  every reason, or EDisplayBusy. }
function FindDisplay(const AOptions: TDisplayOptions): TPanelDisplay;
{ A simulation: frames to APng; AScript (nil: the keyboard) of keys and
  wait:S, shot:NAME, tap:X:Y steps; shots to AFrames; AKind 'hat' or
  'hyperpixel'. }
function MakeSimulation(const APng: string; AScript: TStrings; const AFrames, AKind: string): TPanelDisplay;
{ The letter drawn for a role where the buttons are drawn (the HyperPixel). }
function ScreenLetter(ARole: TRole): Char;
{ Seconds since some start. }
function Monotonic: Double;

implementation

uses
  BaseUnix, Math, ctypes, termio, uPanelKernel, uPanelX11;

function Monotonic: Double;
begin
  Result := GetTickCount64 / 1000;
end;

function ScreenLetter(ARole: TRole): Char;
const
  L: array[TRole] of Char = ('A', 'B', 'X', 'Y');
begin
  Result := L[ARole];
end;

{ Sleeps ASeconds. }
procedure Pause(ASeconds: Double);
begin
  Sleep(Round(ASeconds * 1000));
end;

{ ------------------------------------------------------------ TPanelDisplay }

function TPanelDisplay.Scale: Integer;
begin
  Result := 1;
end;

function TPanelDisplay.HintsInFrame: Boolean;
begin
  Result := True;
end;

function TPanelDisplay.FixedButtons: Boolean;
begin
  Result := False;
end;

function TPanelDisplay.Taps: TTaps;
begin
  Result := nil;
end;

procedure TPanelDisplay.Led(AR, AG, AB: Boolean);
begin
end;

{ ------------------------------------------------------------------ GPIO }

{ The GPIO chip of the 40-pin header: its fd (-1 = none, AWhy says why). }
function OpenHeaderChip(out AWhy: string): cint;
var
  N, Rank, BestRank: Integer;
  Fd: cint;
  Path, Lbl: string;
  Info: TGpioChipInfo;
begin
  Result := -1;
  AWhy := '';
  BestRank := 99;
  for N := 0 to 15 do
  begin
    Path := '/dev/gpiochip' + IntToStr(N);
    Fd := FpOpen(Path, O_RDWR);
    if Fd < 0 then
    begin
      if fpGetErrno = ESysEACCES then
        AWhy := Path + ': permission denied (the user in the group gpio?)';
      Continue;
    end;
    FillChar(Info, SizeOf(Info), 0);
    if KIoctl(Fd, GPIO_GET_CHIPINFO_IOCTL, @Info) < 0 then
    begin
      FpClose(Fd);
      Continue;
    end;
    Lbl := StrPas(PChar(@Info.Label_[0]));
    // the Pi's own, as Pimoroni's gpiodevice looks for them
    if (Lbl = 'pinctrl-bcm2835') or (Lbl = 'pinctrl-bcm2711') or (Lbl = 'pinctrl-rp1') then
      Rank := 0
    else if (Copy(Lbl, 1, 8) = 'pinctrl-') and (Info.Lines >= 28) then
      Rank := 1
    else
      Rank := 99;
    if Rank < BestRank then
    begin
      if Result >= 0 then
        FpClose(Result);
      Result := Fd;
      BestRank := Rank;
    end
    else
      FpClose(Fd);
  end;
  if (Result < 0) and (AWhy = '') then
    AWhy := 'no GPIO chip of the 40-pin header';
end;

type
  { The kernel did not give the lines asked for; Errno says why. }
  EGpioLines = class(Exception)
  public
    { The errno of the request. }
    Errno: cint;
  end;

  { Some lines of a chip, taken: read, set, or watched for edges. }
  TGpioLines = class
  private
    { The request's fd, and how many lines. }
    FFd: cint;
    FCount: Integer;
  public
    { AOffsets of AChip taken with AFlags as AConsumer; outputs start at
      AValues (a bit a line). Raises when they cannot be. }
    constructor Create(AChip: cint; const AOffsets: array of DWord; AFlags: QWord; const AConsumer: string;
      AValues: QWord = 0);
    { Lets them go. }
    destructor Destroy; override;
    { A bit for each line. }
    function Mask: QWord;
    { Their values now (active = 1). }
    function Get: QWord;
    { Their values set. }
    procedure SetValues(ABits: QWord);
    { The edges seen within ASeconds (stops at AMost). }
    function Edges(ASeconds: Double; AMost: Integer): Integer;
  end;

constructor TGpioLines.Create(AChip: cint; const AOffsets: array of DWord; AFlags: QWord; const AConsumer: string;
  AValues: QWord);
var
  Req: TGpioLineRequest;
  I: Integer;
  E: EGpioLines;
  Err: cint;
begin
  inherited Create;
  FFd := -1;
  FCount := Length(AOffsets);
  FillChar(Req, SizeOf(Req), 0);
  for I := 0 to High(AOffsets) do
    Req.Offsets[I] := AOffsets[I];
  Req.NumLines := FCount;
  Move(AConsumer[1], Req.Consumer[0], Min(Length(AConsumer), 31));
  Req.Config.Flags := AFlags;
  if (AFlags and GPIO_V2_LINE_FLAG_OUTPUT) <> 0 then
  begin
    Req.Config.NumAttrs := 1;
    Req.Config.Attrs[0].Attr.Id := GPIO_V2_LINE_ATTR_ID_OUTPUT_VALUES;
    Req.Config.Attrs[0].Attr.Values := AValues;
    Req.Config.Attrs[0].Mask := Mask;
  end;
  if KIoctl(AChip, GPIO_V2_GET_LINE_IOCTL, @Req) < 0 then
  begin
    Err := fpGetErrno;
    E := EGpioLines.CreateFmt('GPIO lines not had (error %d)', [Err]);
    E.Errno := Err;
    raise E;
  end;
  FFd := Req.Fd;
end;

destructor TGpioLines.Destroy;
begin
  if FFd >= 0 then
    FpClose(FFd);
  inherited Destroy;
end;

function TGpioLines.Mask: QWord;
begin
  Result := (QWord(1) shl FCount) - 1;
end;

function TGpioLines.Get: QWord;
var
  V: TGpioLineValues;
begin
  V.Bits := 0;
  V.Mask := Mask;
  if KIoctl(FFd, GPIO_V2_LINE_GET_VALUES_IOCTL, @V) < 0 then
    Exit(0);
  Result := V.Bits;
end;

procedure TGpioLines.SetValues(ABits: QWord);
var
  V: TGpioLineValues;
begin
  V.Bits := ABits;
  V.Mask := Mask;
  KIoctl(FFd, GPIO_V2_LINE_SET_VALUES_IOCTL, @V);
end;

function TGpioLines.Edges(ASeconds: Double; AMost: Integer): Integer;
var
  Ends, Left: Double;
  P: TPollFd;
  Ev: array[0..15] of TGpioLineEvent;
  R: TSsize;
begin
  Result := 0;
  Ends := Monotonic + ASeconds;
  while Result < AMost do
  begin
    Left := Ends - Monotonic;
    if Left <= 0 then
      Break;
    P.fd := FFd;
    P.events := POLLIN;
    P.revents := 0;
    if FpPoll(@P, 1, Round(Left * 1000) + 1) <= 0 then
      Break;
    R := FpRead(FFd, Ev, SizeOf(Ev));
    if R > 0 then
      Inc(Result, R div SizeOf(TGpioLineEvent));
  end;
end;

{ ------------------------------------------------------------------ the HAT }

type
  { Pimoroni's Display HAT Mini. }
  THat = class(TPanelDisplay)
  private
    { The picture as Pimoroni's rotation 0 (flip) or 180. }
    FFlip: Boolean;
    { The chip, SPI; D/C's state, the backlight's. }
    FChip, FSpi: cint;
    FDc, FLight: Boolean;
    { D/C + backlight, the buttons, the LED. }
    FDcBl, FButtons, FLeds: TGpioLines;
    { D/C and the backlight set. }
    procedure SetPins(ADc: Boolean);
    { One command. }
    procedure Command(ACommand: Byte);
    { Its data. }
    procedure Data(const ABytes: array of Byte);
    { Bytes to SPI, 4096 at a time (spidev's buffer). }
    procedure WriteAll(P: PByte; N: SizeInt);
    { Pimoroni's st7789 module's start, as its displayhatmini sets it up. }
    procedure Init;
    { Whether the display pulses its tearing signal once told to. }
    function Answers: Boolean;
    { Every line and SPI given back. }
    procedure LetGo;
  public
    { Takes the HAT: AFlip turns the picture round; AProbe looks for the
      tearing signal first (ENoDisplay when there is none). }
    constructor Create(AFlip, AProbe: Boolean);
    { Gives it back. }
    destructor Destroy; override;
    function Name: string; override;
    function Pressed: TLetters; override;
    procedure Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet); override;
    procedure Backlight(AOn: Boolean); override;
    procedure Led(AR, AG, AB: Boolean); override;
  end;

const
  { The HAT's pins (BCM): buttons A B X Y; the LED's red green blue (lit
    when low); the display's D/C, backlight and tearing signal. }
  HAT_BA = 5;
  HAT_BB = 6;
  HAT_BX = 16;
  HAT_BY = 24;
  HAT_LR = 17;
  HAT_LG = 27;
  HAT_LB = 22;
  HAT_DC = 9;
  HAT_BL = 13;
  HAT_TE = 25;

constructor THat.Create(AFlip, AProbe: Boolean);
var
  Why: string;
  Mode, Bits: Byte;
  Speed: DWord;
begin
  inherited Create;
  FFlip := AFlip;
  FSpi := -1;
  FChip := OpenHeaderChip(Why);
  if FChip < 0 then
    raise ENoDisplay.Create('no Display HAT Mini: ' + Why);
  try
    try
      FDcBl := TGpioLines.Create(FChip, [HAT_DC, HAT_BL], GPIO_V2_LINE_FLAG_OUTPUT, 'bookpanel-lcd', 0);
    except
      // seen on the Zero 2 W, 2026-12-12 (delivery 67): with dtparam=spi=on
      // SPI0 has GPIO 9 as its MISO and the kernel refuses it with EINVAL -
      // the HAT wires it as the display's D/C
      on E: EGpioLines do
        if E.Errno = ESysEINVAL then
          raise ENoDisplay.CreateFmt('no Display HAT Mini: GPIO %d is refused (error %d) - SPI0 has it as its ' +
            'MISO, and the HAT wires it as the display''s D/C: dtoverlay=spi0-2cs,no_miso in ' +
            '/boot/firmware/config.txt, then a reboot (sudo sh install.sh adds it)', [HAT_DC, E.Errno])
        else
          raise;
    end;
    FSpi := FpOpen('/dev/spidev0.1', O_RDWR);
    if FSpi < 0 then
      raise Exception.CreateFmt('/dev/spidev0.1: error %d', [fpGetErrno]);
    Mode := 0;
    Bits := 8;
    Speed := 60000000;
    KIoctl(FSpi, SPI_IOC_WR_MODE, @Mode);
    KIoctl(FSpi, SPI_IOC_WR_BITS_PER_WORD, @Bits);
    KIoctl(FSpi, SPI_IOC_WR_MAX_SPEED_HZ, @Speed);
    Pause(0.1);
    FLight := True;
    SetPins(False);
    Init;
    if AProbe and not Answers then
    begin
      FLight := False;
      SetPins(False);
      raise ENoDisplay.CreateFmt('no Display HAT Mini: its display does not answer (no tearing signal on GPIO %d)',
        [HAT_TE]);
    end;
    FButtons := TGpioLines.Create(FChip, [HAT_BA, HAT_BB, HAT_BX, HAT_BY], GPIO_V2_LINE_FLAG_INPUT or
      GPIO_V2_LINE_FLAG_BIAS_PULL_UP or GPIO_V2_LINE_FLAG_ACTIVE_LOW, 'bookpanel-buttons');
    FLeds := TGpioLines.Create(FChip, [HAT_LR, HAT_LG, HAT_LB], GPIO_V2_LINE_FLAG_OUTPUT or
      GPIO_V2_LINE_FLAG_ACTIVE_LOW, 'bookpanel-led', 0);
  except
    LetGo;
    raise;
  end;
end;

destructor THat.Destroy;
begin
  LetGo;
  inherited Destroy;
end;

procedure THat.LetGo;
begin
  FreeAndNil(FButtons);
  FreeAndNil(FLeds);
  FreeAndNil(FDcBl);
  if FSpi >= 0 then
    FpClose(FSpi);
  if FChip >= 0 then
    FpClose(FChip);
  FSpi := -1;
  FChip := -1;
end;

function THat.Name: string;
begin
  Result := 'Display HAT Mini';
end;

procedure THat.SetPins(ADc: Boolean);
var
  V: QWord;
begin
  FDc := ADc;
  V := 0;
  if ADc then
    V := V or 1;
  if FLight then
    V := V or 2;
  FDcBl.SetValues(V);
end;

procedure THat.WriteAll(P: PByte; N: SizeInt);
var
  Off, K: SizeInt;
begin
  Off := 0;
  while Off < N do
  begin
    K := Min(4096, N - Off);
    if FpWrite(FSpi, P[Off], K) < 0 then
      Exit;
    Inc(Off, K);
  end;
end;

procedure THat.Command(ACommand: Byte);
begin
  SetPins(False);
  WriteAll(@ACommand, 1);
end;

procedure THat.Data(const ABytes: array of Byte);
begin
  SetPins(True);
  if Length(ABytes) > 0 then
    WriteAll(@ABytes[0], Length(ABytes));
end;

procedure THat.Init;
begin
  Command($01); // SWRESET
  Pause(0.15);
  Command($36); // MADCTL
  Data([$70]);
  Command($B2); // FRMCTR2
  Data([$0C, $0C, $00, $33, $33]);
  Command($3A); // COLMOD: 16 bits
  Data([$05]);
  Command($B7); // GCTRL
  Data([$14]);
  Command($BB); // VCOMS
  Data([$37]);
  Command($C0); // LCMCTRL
  Data([$2C]);
  Command($C2); // VDVVRHEN
  Data([$01]);
  Command($C3); // VRHS
  Data([$12]);
  Command($C4); // VDVS
  Data([$20]);
  Command($D0);
  Data([$A4, $A1]);
  Command($C6); // FRCTRL2: 60 Hz
  Data([$0F]);
  Command($E0); // gamma +
  Data([$D0, $04, $0D, $11, $13, $2B, $3F, $54, $4C, $18, $0D, $0B, $1F, $23]);
  Command($E1); // gamma -
  Data([$D0, $04, $0C, $11, $13, $2C, $3F, $44, $51, $2F, $1F, $1F, $20, $23]);
  Command($21); // INVON
  Command($11); // SLPOUT
  Command($29); // DISPON
  Pause(0.1);
end;

function THat.Answers: Boolean;
var
  Te: TGpioLines;
  Pulses: Integer;
begin
  Command($35); // TEON, V-blank only
  Data([$00]);
  Pulses := 0;
  try
    Te := TGpioLines.Create(FChip, [HAT_TE], GPIO_V2_LINE_FLAG_INPUT or GPIO_V2_LINE_FLAG_EDGE_RISING or
      GPIO_V2_LINE_FLAG_BIAS_PULL_DOWN, 'bookpanel-te');
    try
      Pulses := Te.Edges(0.3, 5);
    finally
      Te.Free;
    end;
  except
    Pulses := 0;
  end;
  Command($34); // TEOFF
  Result := Pulses >= 3;
end;

function THat.Pressed: TLetters;
const
  L: array[0..3] of Char = ('A', 'B', 'X', 'Y');
var
  V: QWord;
  I: Integer;
begin
  Result := [];
  V := FButtons.Get;
  for I := 0 to 3 do
    if (V and (QWord(1) shl I)) <> 0 then
      Include(Result, L[I]);
end;

procedure THat.Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet);
var
  Buf: array of Byte;
  I, N, Src: Integer;
  V: Word;
begin
  // RGB565, the highest byte first; turned round (Pimoroni's 180) by
  // sending the pixels last first
  N := PANEL_WIDTH * PANEL_HEIGHT;
  SetLength(Buf, N * 2);
  for I := 0 to N - 1 do
  begin
    if FFlip then
      Src := I * 3
    else
      Src := (N - 1 - I) * 3;
    V := ((AFrame.Px[Src] and $F8) shl 8) or ((AFrame.Px[Src + 1] and $FC) shl 3) or (AFrame.Px[Src + 2] shr 3);
    Buf[I * 2] := V shr 8;
    Buf[I * 2 + 1] := V and $FF;
  end;
  Command($2A); // CASET
  Data([0, 0, (PANEL_WIDTH - 1) shr 8, (PANEL_WIDTH - 1) and $FF]);
  Command($2B); // RASET
  Data([0, 0, (PANEL_HEIGHT - 1) shr 8, (PANEL_HEIGHT - 1) and $FF]);
  Command($2C); // RAMWR
  SetPins(True);
  WriteAll(@Buf[0], Length(Buf));
end;

procedure THat.Backlight(AOn: Boolean);
begin
  FLight := AOn;
  SetPins(FDc);
end;

procedure THat.Led(AR, AG, AB: Boolean);
begin
  FLeds.SetValues(Ord(AR) or (Ord(AG) shl 1) or (Ord(AB) shl 2));
end;

{ ------------------------------------------------------------ the HyperPixel }

const
  { The HyperPixel's screen turned to lie wide, and a column of buttons. }
  HP_WIDTH = 800;
  HP_HEIGHT = 480;
  HP_SIDE = (HP_WIDTH - 2 * PANEL_WIDTH) div 2;

type
  { Where a button is. }
  TBox = record
    Left, Top, Right, Bottom: Integer;
  end;

const
  { The four buttons at the sides. }
  HP_BUTTONS: array[TRole] of TBox = (
    (Left: 0; Top: 0; Right: HP_SIDE; Bottom: HP_HEIGHT div 2),
    (Left: 0; Top: HP_HEIGHT div 2; Right: HP_SIDE; Bottom: HP_HEIGHT),
    (Left: HP_WIDTH - HP_SIDE; Top: 0; Right: HP_WIDTH; Bottom: HP_HEIGHT div 2),
    (Left: HP_WIDTH - HP_SIDE; Top: HP_HEIGHT div 2; Right: HP_WIDTH; Bottom: HP_HEIGHT));

{ What a touch at X, Y of the wide screen is on: True and ARole for a
  button, else False and ATap in the screens' coordinates. }
function HpHit(X, Y: Double; out ARole: TRole; out ATap: TTap): Boolean;
var
  R: TRole;
begin
  ARole := roUp;
  for R := Low(TRole) to High(TRole) do
    if (X >= HP_BUTTONS[R].Left) and (X < HP_BUTTONS[R].Right) and (Y >= HP_BUTTONS[R].Top) and
      (Y < HP_BUTTONS[R].Bottom) then
    begin
      ARole := R;
      Exit(True);
    end;
  ATap.X := (X - HP_SIDE) / 2;
  ATap.Y := Y / 2;
  Result := False;
end;

type
  { The fonts of the HyperPixel's buttons: the words at a few sizes,
    largest first. }
  THpFonts = class
  public
    Words: array[0..4] of TPanelFont;
    { Loads them. }
    constructor Create;
    { Lets them go. }
    destructor Destroy; override;
  end;

constructor THpFonts.Create;
const
  SIZES: array[0..4] of Integer = (28, 24, 20, 17, 14);
var
  I: Integer;
begin
  inherited Create;
  for I := 0 to 4 do
    Words[I] := TPanelFont.Create(['DejaVuSans-Bold.ttf', 'FreeSansBold.ttf'], SIZES[I]);
end;

destructor THpFonts.Destroy;
var
  I: Integer;
begin
  for I := 0 to 4 do
    Words[I].Free;
  inherited Destroy;
end;

{ The wide screen: AFrame (640 x 480) between the four buttons with their
  words (none: not drawn), a held one lit. The caller frees it. }
function HpCompose(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet; AFonts: THpFonts): TPanelImage;
var
  R: TRole;
  Fill: TRgb;
  CX, CY: Double;
  Tip, I: Integer;
  Font: TPanelFont;
  Box: TBox;
begin
  Result := TPanelImage.Create(HP_WIDTH, HP_HEIGHT, C_BG);
  Result.Paste(AFrame, HP_SIDE, 0);
  for R := Low(TRole) to High(TRole) do
  begin
    if AHints[R] = '' then
      Continue;
    Box := HP_BUTTONS[R];
    begin
      if R in AHeld then
        Fill := C_SELECT
      else
        Fill := C_PANEL;
      RoundedBox(Result, Box.Left + 6, Box.Top + 6, Box.Right - 6, Box.Bottom - 6, 14, @Fill, @C_ACCENT, 2);
      CX := (Box.Left + Box.Right) / 2;
      CY := (Box.Top + Box.Bottom) / 2;
      if R in [roUp, roDown] then
      begin
        // an arrow above the words
        if R = roUp then
          Tip := -1
        else
          Tip := 1;
        Triangle(Result, CX - 18, CY - 22 - 9 * Tip, CX + 18, CY - 22 - 9 * Tip, CX, CY - 22 + 13 * Tip, C_ACCENT);
        CY := CY + 22;
      end;
      Font := AFonts.Words[4];
      for I := 0 to 4 do
        if AFonts.Words[I].Width(AHints[R]) <= Box.Right - Box.Left - 16 then
        begin
          Font := AFonts.Words[I];
          Break;
        end;
      Font.Draw(Result, CX - Font.Width(AHints[R]) / 2, CY - Font.Px * 0.6, AHints[R], C_TEXT);
    end;
  end;
end;

type
  { A finger on the wide screen: where it is, where it came down. }
  TFinger = record
    Key: Integer;
    X, Y, X0, Y0: Double;
  end;

  { The fingers on the wide screen, made into buttons held and taps. }
  TFingers = class
  private
    FFingers: array of TFinger;
    FTaps: TTaps;
    { Buttons pressed and let go again before Held was asked: held for
      that one look (else a quick tap between two looks is lost). }
    FPulse: TLetters;
    { The index of AKey (-1 = none). }
    function Find(AKey: Integer): Integer;
  public
    { A finger AKey down at X, Y. }
    procedure Down(AKey: Integer; X, Y: Double);
    { ... moved. }
    procedure Move(AKey: Integer; X, Y: Double);
    { ... up: a tap when it came down between the buttons and hardly moved. }
    procedure Up(AKey: Integer; X, Y: Double);
    { The buttons a finger is on (that came down on a button). }
    function Held: TLetters;
    { The taps since the last look. }
    function TakeTaps: TTaps;
  end;

function TFingers.Find(AKey: Integer): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FFingers) do
    if FFingers[I].Key = AKey then
      Exit(I);
  Result := -1;
end;

procedure TFingers.Down(AKey: Integer; X, Y: Double);
var
  I: Integer;
begin
  I := Find(AKey);
  if I < 0 then
  begin
    I := Length(FFingers);
    SetLength(FFingers, I + 1);
  end;
  FFingers[I].Key := AKey;
  FFingers[I].X := X;
  FFingers[I].Y := Y;
  FFingers[I].X0 := X;
  FFingers[I].Y0 := Y;
end;

procedure TFingers.Move(AKey: Integer; X, Y: Double);
var
  I: Integer;
begin
  I := Find(AKey);
  if I >= 0 then
  begin
    FFingers[I].X := X;
    FFingers[I].Y := Y;
  end;
end;

procedure TFingers.Up(AKey: Integer; X, Y: Double);
var
  I: Integer;
  F: TFinger;
  Role: TRole;
  Tap: TTap;
begin
  I := Find(AKey);
  if I < 0 then
    Exit;
  F := FFingers[I];
  Delete(FFingers, I, 1);
  if HpHit(F.X0, F.Y0, Role, Tap) then
    Include(FPulse, ScreenLetter(Role))
  else if (Abs(X - F.X0) < 24) and (Abs(Y - F.Y0) < 24) then
  begin
    SetLength(FTaps, Length(FTaps) + 1);
    FTaps[High(FTaps)] := Tap;
  end;
end;

function TFingers.Held: TLetters;
var
  I: Integer;
  Now_, Down_: TRole;
  Tap: TTap;
begin
  Result := FPulse;
  FPulse := [];
  for I := 0 to High(FFingers) do
    if HpHit(FFingers[I].X, FFingers[I].Y, Now_, Tap) and HpHit(FFingers[I].X0, FFingers[I].Y0, Down_, Tap) then
      Include(Result, ScreenLetter(Now_));
end;

function TFingers.TakeTaps: TTaps;
begin
  Result := FTaps;
  FTaps := nil;
end;

type
  { A touch slot of multi-touch protocol B. }
  TSlot = record
    Id, X, Y: Integer;
    Down: Boolean;
  end;

  { Pimoroni's HyperPixel 4 (800 x 480, touch): a KMS/DRM dumb buffer on
    its DPI output (no desktop), the picture turned to lie wide, the four
    buttons drawn at its sides; the Goodix touch panel by evdev; the
    backlight by sysfs (else the screen made black). No LED. }
  THyperPixel = class(TPanelDisplay)
  private
    { DRM: the card, connector, CRTC, buffer, its map. }
    FFd: cint;
    FConn, FCrtc, FFb, FHandle, FPitch: DWord;
    FSize: QWord;
    FMap: PByte;
    { The CRTC as it was found, put back at the end. }
    FSaved: TDrmCrtc;
    { The panel's own size (480 x 800 upright), the turns. }
    FNW, FNH, FRotate, FTouchRotate: Integer;
    { The touch panel: its fd, multi-touch, the axes' ranges, the slots. }
    FTouch: cint;
    FMt: Boolean;
    FXMin, FXMax, FYMin, FYMax: Integer;
    FSlots: array[0..9] of TSlot;
    FSlot: Integer;
    { The fingers; the buttons' fonts. }
    FFingers: TFingers;
    FFonts: THpFonts;
    { The backlight's folder ('' = none), whether the screen is made black. }
    FLight: string;
    FDark: Boolean;
    { The backlight's level when on: as it was found, or its most when it
      was found off (sysfs keeps it after we end - delivery 57). }
    FOnLevel: string;
    { The first card with a connected DPI output: its mode set on a buffer. }
    procedure OpenDrm;
    { Whether card AFd has one; if so it is taken. }
    function UseCard(AFd: cint): Boolean;
    { The screen given back as it was found. }
    procedure CloseDrm;
    { The wide picture turned onto the panel (XRGB8888). }
    procedure Blit(AWide: TPanelImage);
    { The Goodix touch panel's event device, by its name. }
    procedure OpenTouch;
    { A touch at the device's X, Y on the wide screen. }
    procedure Wide(RX, RY: Integer; out X, Y: Double);
    { The touch panel's events taken in. }
    procedure ReadTouch;
    { One event. }
    procedure Take(const E: TInputEvent);
    { The first backlight whose brightness can be written ('' = none). }
    function FindBacklight: string;
    { File AName of the backlight's folder, its first line ('' = unread). }
    function ReadLight(const AName: string): string;
    { The backlight's brightness written; False when it could not be. }
    function WriteLight(const ALevel: string): Boolean;
  public
    { Takes the screen and the touch panel. ARotate: how the wide picture
      is turned onto the upright panel; ATouchRotate: the touches ('same'
      or 0, 90, 180, 270). EDisplayBusy when another program has it. }
    constructor Create(ARotate: Integer; const ATouchRotate: string);
    { Gives it back. }
    destructor Destroy; override;
    function Name: string; override;
    function Scale: Integer; override;
    function HintsInFrame: Boolean; override;
    function FixedButtons: Boolean; override;
    function Pressed: TLetters; override;
    function Taps: TTaps; override;
    procedure Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet); override;
    procedure Backlight(AOn: Boolean); override;
  end;

constructor THyperPixel.Create(ARotate: Integer; const ATouchRotate: string);
var
  Upright: Boolean;
begin
  inherited Create;
  FFd := -1;
  FTouch := -1;
  FFingers := TFingers.Create;
  OpenDrm;
  try
    OpenTouch;
  except
    CloseDrm;
    raise;
  end;
  ARotate := ((ARotate mod 360) + 360) mod 360;
  Upright := FNW < FNH;
  if Upright and ((ARotate = 0) or (ARotate = 180)) then
    ARotate := 90;
  if not Upright and ((ARotate = 90) or (ARotate = 270)) then
    ARotate := 0;
  FRotate := ARotate;
  if ATouchRotate = 'same' then
    FTouchRotate := ARotate
  else
    FTouchRotate := ((StrToIntDef(ATouchRotate, 0) mod 360) + 360) mod 360;
  FFonts := THpFonts.Create;
  FLight := FindBacklight;
  if FLight <> '' then
  begin
    // an earlier run's end, or anything else, may have left it off
    FOnLevel := ReadLight('brightness');
    if StrToIntDef(FOnLevel, 0) <= 0 then
      FOnLevel := ReadLight('max_brightness');
    if StrToIntDef(FOnLevel, 0) <= 0 then
      FOnLevel := '1';
  end;
  Backlight(True);
end;

destructor THyperPixel.Destroy;
begin
  if FTouch >= 0 then
    FpClose(FTouch);
  CloseDrm;
  // the console is shown again: lit, as it was found (not as TPanel.Close left it)
  if FLight <> '' then
    WriteLight(FOnLevel);
  FFingers.Free;
  FFonts.Free;
  inherited Destroy;
end;

function THyperPixel.Name: string;
begin
  Result := 'HyperPixel 4';
end;

function THyperPixel.Scale: Integer;
begin
  Result := 2;
end;

function THyperPixel.HintsInFrame: Boolean;
begin
  Result := False;
end;

function THyperPixel.FixedButtons: Boolean;
begin
  Result := True;
end;

procedure THyperPixel.OpenDrm;
var
  N: Integer;
  Path, Why: string;
  Fd: cint;
begin
  Why := 'no DPI screen found by KMS/DRM';
  for N := 0 to 7 do
  begin
    Path := '/dev/dri/card' + IntToStr(N);
    Fd := FpOpen(Path, O_RDWR);
    if Fd < 0 then
    begin
      if fpGetErrno = ESysEACCES then
        Why := Path + ': permission denied (the user in the groups video and render?)';
      Continue;
    end;
    try
      if UseCard(Fd) then
        Exit;
    except
      if FFd < 0 then
        FpClose(Fd)
      else
        CloseDrm;
      raise;
    end;
    FpClose(Fd);
  end;
  raise ENoDisplay.Create('the HyperPixel 4 cannot be opened: ' + Why);
end;

function THyperPixel.UseCard(AFd: cint): Boolean;
var
  Res: TDrmCardRes;
  Crtcs, Conns, Encs, Fbs, Props, CEncs, Try_: array of DWord;
  Vals: array of QWord;
  Modes: array of TDrmModeInfo;
  C: TDrmGetConnector;
  Enc: TDrmGetEncoder;
  Mode: TDrmModeInfo;
  Cd: TDrmCreateDumb;
  Fb: TDrmFbCmd;
  Md: TDrmMapDumb;
  SetC: TDrmCrtc;
  Id, Crtc, E: DWord;
  I, K, Wide_, Tall: Integer;
  P: Pointer;
begin
  Result := False;
  FillChar(Res, SizeOf(Res), 0);
  if KIoctl(AFd, DRM_IOCTL_MODE_GETRESOURCES, @Res) < 0 then
    Exit;
  SetLength(Crtcs, Res.CountCrtcs + 1);
  SetLength(Conns, Res.CountConnectors + 1);
  SetLength(Encs, Res.CountEncoders + 1);
  SetLength(Fbs, Res.CountFbs + 1);
  Res.CrtcIdPtr := PtrUInt(@Crtcs[0]);
  Res.ConnectorIdPtr := PtrUInt(@Conns[0]);
  Res.EncoderIdPtr := PtrUInt(@Encs[0]);
  Res.FbIdPtr := PtrUInt(@Fbs[0]);
  if KIoctl(AFd, DRM_IOCTL_MODE_GETRESOURCES, @Res) < 0 then
    Exit;
  for I := 0 to Integer(Res.CountConnectors) - 1 do
  begin
    Id := Conns[I];
    FillChar(C, SizeOf(C), 0);
    C.ConnectorId := Id;
    if KIoctl(AFd, DRM_IOCTL_MODE_GETCONNECTOR, @C) < 0 then
      Continue;
    if (C.ConnectorType <> DRM_MODE_CONNECTOR_DPI) or (C.CountModes = 0) then
      Continue;
    SetLength(Modes, C.CountModes + 1);
    SetLength(Props, C.CountProps + 1);
    SetLength(Vals, C.CountProps + 1);
    SetLength(CEncs, C.CountEncoders + 1);
    C.ModesPtr := PtrUInt(@Modes[0]);
    C.PropsPtr := PtrUInt(@Props[0]);
    C.PropValuesPtr := PtrUInt(@Vals[0]);
    C.EncodersPtr := PtrUInt(@CEncs[0]);
    if (KIoctl(AFd, DRM_IOCTL_MODE_GETCONNECTOR, @C) < 0) or (C.Connection <> 1) or (C.CountModes = 0) then
      Continue;
    Mode := Modes[0];
    for K := 0 to Integer(C.CountModes) - 1 do
      if (Modes[K].Type_ and DRM_MODE_TYPE_PREFERRED) <> 0 then
        Mode := Modes[K];
    // the CRTC: the encoder's, else one it can use
    Crtc := 0;
    Try_ := nil;
    if C.EncoderId <> 0 then
    begin
      SetLength(Try_, 1);
      Try_[0] := C.EncoderId;
    end;
    for K := 0 to Integer(C.CountEncoders) - 1 do
    begin
      SetLength(Try_, Length(Try_) + 1);
      Try_[High(Try_)] := CEncs[K];
    end;
    for E in Try_ do
    begin
      FillChar(Enc, SizeOf(Enc), 0);
      Enc.EncoderId := E;
      if KIoctl(AFd, DRM_IOCTL_MODE_GETENCODER, @Enc) < 0 then
        Continue;
      if Enc.CrtcId <> 0 then
      begin
        Crtc := Enc.CrtcId;
        Break;
      end;
      for K := 0 to Integer(Res.CountCrtcs) - 1 do
        if (Enc.PossibleCrtcs and (DWord(1) shl K)) <> 0 then
        begin
          Crtc := Crtcs[K];
          Break;
        end;
      if Crtc <> 0 then
        Break;
    end;
    if Crtc = 0 then
      Continue;
    FFd := AFd;
    FConn := Id;
    FCrtc := Crtc;
    FNW := Mode.HDisplay;
    FNH := Mode.VDisplay;
    Wide_ := Max(FNW, FNH);
    Tall := Min(FNW, FNH);
    if (Wide_ <> HP_WIDTH) or (Tall <> HP_HEIGHT) then
    begin
      FFd := -1;
      raise ENoDisplay.CreateFmt('the screen found is %d x %d, not a HyperPixel 4''s 800 x 480', [FNW, FNH]);
    end;
    FillChar(FSaved, SizeOf(FSaved), 0);
    FSaved.CrtcId := Crtc;
    KIoctl(AFd, DRM_IOCTL_MODE_GETCRTC, @FSaved);
    FillChar(Cd, SizeOf(Cd), 0);
    Cd.Width := FNW;
    Cd.Height := FNH;
    Cd.Bpp := 32;
    if KIoctl(AFd, DRM_IOCTL_MODE_CREATE_DUMB, @Cd) < 0 then
      raise ENoDisplay.CreateFmt('the HyperPixel 4''s buffer (error %d)', [fpGetErrno]);
    FHandle := Cd.Handle;
    FPitch := Cd.Pitch;
    FSize := Cd.Size;
    FillChar(Fb, SizeOf(Fb), 0);
    Fb.Width := Cd.Width;
    Fb.Height := Cd.Height;
    Fb.Pitch := Cd.Pitch;
    Fb.Bpp := 32;
    Fb.Depth := 24;
    Fb.Handle := Cd.Handle;
    if KIoctl(AFd, DRM_IOCTL_MODE_ADDFB, @Fb) < 0 then
      raise ENoDisplay.CreateFmt('the HyperPixel 4''s frame buffer (error %d)', [fpGetErrno]);
    FFb := Fb.FbId;
    FillChar(Md, SizeOf(Md), 0);
    Md.Handle := Cd.Handle;
    if KIoctl(AFd, DRM_IOCTL_MODE_MAP_DUMB, @Md) < 0 then
      raise ENoDisplay.Create('the HyperPixel 4''s buffer is not mapped');
    P := Fpmmap(nil, FSize, PROT_READ or PROT_WRITE, MAP_SHARED, AFd, Md.Offset);
    if (P = nil) or (P = Pointer(-1)) then
      raise ENoDisplay.Create('the HyperPixel 4''s buffer is not mapped');
    FMap := P;
    FillChar(FMap^, FSize, 0);
    FillChar(SetC, SizeOf(SetC), 0);
    SetC.CrtcId := Crtc;
    SetC.FbId := FFb;
    SetC.SetConnectorsPtr := PtrUInt(@FConn);
    SetC.CountConnectors := 1;
    SetC.Mode := Mode;
    SetC.ModeValid := 1;
    if KIoctl(AFd, DRM_IOCTL_MODE_SETCRTC, @SetC) < 0 then
      raise EDisplayBusy.CreateFmt('the HyperPixel 4 is in use by another program (fpcReader?) (error %d)',
        [fpGetErrno]);
    Exit(True);
  end;
end;

procedure THyperPixel.CloseDrm;
var
  D: TDrmDestroyDumb;
begin
  if FFd < 0 then
    Exit;
  if (FSaved.FbId <> 0) and (FSaved.ModeValid <> 0) then
  begin
    FSaved.SetConnectorsPtr := PtrUInt(@FConn);
    FSaved.CountConnectors := 1;
    KIoctl(FFd, DRM_IOCTL_MODE_SETCRTC, @FSaved);
  end;
  if FMap <> nil then
    Fpmunmap(FMap, FSize);
  if FFb <> 0 then
    KIoctl(FFd, DRM_IOCTL_MODE_RMFB, @FFb);
  if FHandle <> 0 then
  begin
    D.Handle := FHandle;
    KIoctl(FFd, DRM_IOCTL_MODE_DESTROY_DUMB, @D);
  end;
  FpClose(FFd);
  FFd := -1;
  FMap := nil;
end;

procedure THyperPixel.Blit(AWide: TPanelImage);
var
  U, V, X, Y: Integer;
  Row, D: PByte;
  S: Integer;
begin
  for V := 0 to FNH - 1 do
  begin
    Row := FMap + V * FPitch;
    for U := 0 to FNW - 1 do
    begin
      // the panel's pixel U, V shows the wide picture's X, Y (turned
      // counter-clockwise by FRotate)
      case FRotate of
        90: begin X := HP_WIDTH - 1 - V; Y := U; end;
        180: begin X := HP_WIDTH - 1 - U; Y := HP_HEIGHT - 1 - V; end;
        270: begin X := V; Y := HP_HEIGHT - 1 - U; end;
      else
        X := U;
        Y := V;
      end;
      S := (Y * HP_WIDTH + X) * 3;
      D := Row + U * 4;
      D[0] := AWide.Px[S + 2];
      D[1] := AWide.Px[S + 1];
      D[2] := AWide.Px[S];
      D[3] := 0;
    end;
  end;
end;

procedure THyperPixel.OpenTouch;
var
  N, K: Integer;
  Path, Nm: string;
  Fd: cint;
  NameBuf: array[0..255] of Char;
  Bits: array[0..(ABS_MAX + 64) div 64 - 1] of QWord;
  AX, AY: TInputAbsInfo;
begin
  for N := 0 to 31 do
  begin
    Path := '/dev/input/event' + IntToStr(N);
    Fd := FpOpen(Path, O_RDONLY or O_NONBLOCK);
    if Fd < 0 then
      Continue;
    FillChar(NameBuf, SizeOf(NameBuf), 0);
    KIoctl(Fd, EVIOCGNAME(SizeOf(NameBuf)), @NameBuf);
    Nm := LowerCase(StrPas(PChar(@NameBuf[0])));
    if Pos('goodix', Nm) = 0 then
    begin
      FpClose(Fd);
      Continue;
    end;
    FillChar(Bits, SizeOf(Bits), 0);
    KIoctl(Fd, EVIOCGBIT(EV_ABS, SizeOf(Bits)), @Bits);
    FMt := (Bits[ABS_MT_POSITION_X div 64] and (QWord(1) shl (ABS_MT_POSITION_X mod 64))) <> 0;
    FillChar(AX, SizeOf(AX), 0);
    FillChar(AY, SizeOf(AY), 0);
    if FMt then
    begin
      KIoctl(Fd, EVIOCGABS(ABS_MT_POSITION_X), @AX);
      KIoctl(Fd, EVIOCGABS(ABS_MT_POSITION_Y), @AY);
    end
    else
    begin
      KIoctl(Fd, EVIOCGABS(ABS_X), @AX);
      KIoctl(Fd, EVIOCGABS(ABS_Y), @AY);
    end;
    FXMin := AX.Minimum;
    FXMax := Max(AX.Maximum, AX.Minimum + 1);
    FYMin := AY.Minimum;
    FYMax := Max(AY.Maximum, AY.Minimum + 1);
    for K := 0 to High(FSlots) do
      FSlots[K].Id := -1;
    FTouch := Fd;
    Exit;
  end;
  raise ENoDisplay.Create('the HyperPixel 4''s touch panel cannot be opened (the user in the group input?)');
end;

procedure THyperPixel.Wide(RX, RY: Integer; out X, Y: Double);
var
  U, V: Double;
begin
  U := (RX - FXMin) / (FXMax - FXMin) * FNW;
  V := (RY - FYMin) / (FYMax - FYMin) * FNH;
  case FTouchRotate of
    90: begin X := HP_WIDTH - 1 - V; Y := U; end;
    180: begin X := HP_WIDTH - 1 - U; Y := HP_HEIGHT - 1 - V; end;
    270: begin X := V; Y := HP_HEIGHT - 1 - U; end;
  else
    X := U;
    Y := V;
  end;
end;

procedure THyperPixel.ReadTouch;
var
  Ev: array[0..63] of TInputEvent;
  R: TSsize;
  I: Integer;
begin
  repeat
    R := FpRead(FTouch, Ev, SizeOf(Ev));
    if R <= 0 then
      Break;
    for I := 0 to R div SizeOf(TInputEvent) - 1 do
      Take(Ev[I]);
  until False;
end;

procedure THyperPixel.Take(const E: TInputEvent);
var
  S: Integer;
  X, Y: Double;
begin
  if E.Type_ = EV_ABS then
  begin
    if E.Code = ABS_MT_SLOT then
      FSlot := Max(0, Min(9, E.Value))
    else if E.Code = ABS_MT_TRACKING_ID then
      FSlots[FSlot].Id := E.Value
    else if (E.Code = ABS_MT_POSITION_X) or (not FMt and (E.Code = ABS_X)) then
      FSlots[FSlot].X := E.Value
    else if (E.Code = ABS_MT_POSITION_Y) or (not FMt and (E.Code = ABS_Y)) then
      FSlots[FSlot].Y := E.Value;
  end
  else if (E.Type_ = EV_KEY) and (E.Code = BTN_TOUCH) and not FMt then
  begin
    if E.Value <> 0 then
      FSlots[0].Id := 1
    else
      FSlots[0].Id := -1;
  end
  else if (E.Type_ = EV_SYN) and (E.Code = SYN_REPORT) then
    for S := 0 to High(FSlots) do
    begin
      Wide(FSlots[S].X, FSlots[S].Y, X, Y);
      if (FSlots[S].Id >= 0) and not FSlots[S].Down then
      begin
        FFingers.Down(S, X, Y);
        FSlots[S].Down := True;
      end
      else if FSlots[S].Id >= 0 then
        FFingers.Move(S, X, Y)
      else if FSlots[S].Down then
      begin
        FFingers.Up(S, X, Y);
        FSlots[S].Down := False;
      end;
    end;
end;

function THyperPixel.FindBacklight: string;
var
  SR: TSearchRec;
  Names: TStringList;
  N: string;
begin
  Result := '';
  Names := TStringList.Create;
  try
    if FindFirst('/sys/class/backlight/*', faAnyFile, SR) = 0 then
    begin
      repeat
        if (SR.Name <> '.') and (SR.Name <> '..') then
          Names.Add(SR.Name);
      until FindNext(SR) <> 0;
      FindClose(SR);
    end;
    Names.Sort;
    for N in Names do
      if FpAccess('/sys/class/backlight/' + N + '/brightness', W_OK) = 0 then
        Exit('/sys/class/backlight/' + N);
    if Names.Count > 0 then
      WriteLn(StdErr, Format('bookpanel: the backlight cannot be switched (/sys/class/backlight/%s is root''s) - ' +
        'the screen is made black instead; panel/README.md has the udev rule', [Names[0]]));
  finally
    Names.Free;
  end;
end;

function THyperPixel.Pressed: TLetters;
begin
  ReadTouch;
  Result := FFingers.Held;
end;

function THyperPixel.Taps: TTaps;
begin
  Result := FFingers.TakeTaps;
end;

procedure THyperPixel.Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet);
var
  W: TPanelImage;
begin
  if FDark then
    Exit;
  W := HpCompose(AFrame, AHints, AHeld, FFonts);
  try
    Blit(W);
  finally
    W.Free;
  end;
end;

function THyperPixel.ReadLight(const AName: string): string;
var
  F: TextFile;
begin
  Result := '';
  try
    AssignFile(F, FLight + '/' + AName);
    Reset(F);
    try
      ReadLn(F, Result);
    finally
      CloseFile(F);
    end;
  except
    Result := '';
  end;
  Result := Trim(Result);
end;

function THyperPixel.WriteLight(const ALevel: string): Boolean;
var
  F: TextFile;
begin
  try
    AssignFile(F, FLight + '/brightness');
    Rewrite(F);
    try
      WriteLn(F, ALevel);
    finally
      CloseFile(F);
    end;
    Result := True;
  except
    Result := False;
  end;
end;

procedure THyperPixel.Backlight(AOn: Boolean);
var
  Level: string;
begin
  if FLight <> '' then
  begin
    if AOn then
      Level := FOnLevel
    else
      Level := '0';
    if WriteLight(Level) then
      Exit;
    FLight := '';
  end;
  FDark := not AOn;
  if not AOn then
    FillChar(FMap^, FSize, 0);
end;

{ ----------------------------------------------------------- the desktop }

type
  { A window on the desktop (a monitor's, VNC's, ssh -X's): the
    HyperPixel's wide screen, its buttons clicked, a row or a digit
    clicked; the keys too - Up/a, Down/b, Enter/Right/space/x (OK),
    Esc/Backspace/Left/y (Back). Xlib loaded when it is used (uPanelX11). }
  TDesktop = class(TPanelDisplay)
  private
    { The display, the window, its GC, the image over FBuf, the atom of
      "close the window". }
    FDpy: Pointer;
    FWin: TXWindow;
    FGc: Pointer;
    FImage: PXImage;
    FBuf: array of LongWord;
    FWmDelete: culong;
    { Where each colour goes in a pixel. }
    FRShift, FGShift, FBShift: Integer;
    { The keys held, and those pressed since the last look (held for it,
      even when let go again); the mouse as a finger; the buttons' fonts. }
    FKeys, FPulse: TLetters;
    FFingers: TFingers;
    FFonts: THpFonts;
    { The screen black (asleep); the window closed. }
    FDark, FClosed: Boolean;
    { FBuf to the window. }
    procedure Put;
  public
    { The window opened on $DISPLAY. ENoDisplay when it cannot be. }
    constructor Create;
    { Closes it. }
    destructor Destroy; override;
    function Name: string; override;
    function Scale: Integer; override;
    function HintsInFrame: Boolean; override;
    function FixedButtons: Boolean; override;
    function Pressed: TLetters; override;
    function Taps: TTaps; override;
    procedure Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet); override;
    procedure Backlight(AOn: Boolean); override;
  end;

{ The lowest bit set in AMask (its shift). }
function ShiftOf(AMask: culong): Integer;
begin
  Result := 0;
  if AMask = 0 then
    Exit;
  while (AMask and 1) = 0 do
  begin
    AMask := AMask shr 1;
    Inc(Result);
  end;
end;

constructor TDesktop.Create;
var
  Why, Where: string;
  Scr, Depth: cint;
  Vis: PVisual;
  Hints: TXSizeHints;
begin
  inherited Create;
  FFingers := TFingers.Create;
  Where := GetEnvironmentVariable('DISPLAY');
  Why := X11Load;
  if Why <> '' then
    raise ENoDisplay.Create('no desktop window: ' + Why);
  FDpy := XOpenDisplay(nil);
  if FDpy = nil then
    raise ENoDisplay.CreateFmt('no desktop window: the desktop (DISPLAY=%s) cannot be opened - from ssh, run it ' +
      'in a terminal on the desktop, or ssh -X', [Where]);
  Scr := XDefaultScreen(FDpy);
  Vis := XDefaultVisual(FDpy, Scr);
  Depth := XDefaultDepth(FDpy, Scr);
  if (Vis = nil) or (Vis^.Class_ <> TrueColor) or (Depth < 24) then
  begin
    XCloseDisplay(FDpy);
    FDpy := nil;
    raise ENoDisplay.Create('no desktop window: the desktop is not in true colour (24 bits)');
  end;
  FRShift := ShiftOf(Vis^.RedMask);
  FGShift := ShiftOf(Vis^.GreenMask);
  FBShift := ShiftOf(Vis^.BlueMask);
  FWin := XCreateSimpleWindow(FDpy, XRootWindow(FDpy, Scr), 0, 0, HP_WIDTH, HP_HEIGHT, 0, XBlackPixel(FDpy, Scr),
    XBlackPixel(FDpy, Scr));
  XStoreName(FDpy, FWin, 'bookpanel');
  // a fixed size: the picture is drawn for it
  FillChar(Hints, SizeOf(Hints), 0);
  Hints.Flags := PMinSize or PMaxSize;
  Hints.MinWidth := HP_WIDTH;
  Hints.MaxWidth := HP_WIDTH;
  Hints.MinHeight := HP_HEIGHT;
  Hints.MaxHeight := HP_HEIGHT;
  XSetWMNormalHints(FDpy, FWin, @Hints);
  FWmDelete := XInternAtom(FDpy, 'WM_DELETE_WINDOW', 0);
  XSetWMProtocols(FDpy, FWin, @FWmDelete, 1);
  XSelectInput(FDpy, FWin, KeyPressMask or KeyReleaseMask or ButtonPressMask or ButtonReleaseMask or
    Button1MotionMask or ExposureMask or StructureNotifyMask or FocusChangeMask);
  if Assigned(XkbSetDetectableAutoRepeat) then
    // a held key: one press, one release - not a release and a press each
    // repeat (which would never be "held")
    XkbSetDetectableAutoRepeat(FDpy, 1, nil);
  XMapWindow(FDpy, FWin);
  FGc := XCreateGC(FDpy, FWin, 0, nil);
  SetLength(FBuf, HP_WIDTH * HP_HEIGHT);
  FImage := XCreateImage(FDpy, Vis, Depth, ZPixmap, 0, PChar(@FBuf[0]), HP_WIDTH, HP_HEIGHT, 32, 0);
  if FImage = nil then
    raise ENoDisplay.Create('no desktop window: its image could not be made');
  {$ifdef ENDIAN_LITTLE}
  // the pixels are written as this machine's longwords
  FImage^.ByteOrder := LSBFirst;
  {$endif}
  FFonts := THpFonts.Create;
  XFlush(FDpy);
end;

destructor TDesktop.Destroy;
begin
  // (the image's pixels are FBuf's: XDestroyImage would free them - the
  // image goes with the connection)
  if FDpy <> nil then
    XCloseDisplay(FDpy);
  FFingers.Free;
  FFonts.Free;
  inherited Destroy;
end;

function TDesktop.Name: string;
begin
  Result := 'a desktop window (DISPLAY=' + GetEnvironmentVariable('DISPLAY') + ')';
end;

function TDesktop.Scale: Integer;
begin
  Result := 2;
end;

function TDesktop.HintsInFrame: Boolean;
begin
  Result := False;
end;

function TDesktop.FixedButtons: Boolean;
begin
  Result := True;
end;

procedure TDesktop.Put;
begin
  if FClosed then
    Exit;
  XPutImage(FDpy, FWin, FGc, FImage, 0, 0, 0, 0, HP_WIDTH, HP_HEIGHT);
  XFlush(FDpy);
end;

function TDesktop.Pressed: TLetters;
var
  E: TXEvent;
  L: Char;
begin
  while XPending(FDpy) > 0 do
  begin
    XNextEvent(FDpy, @E);
    case E.Type_ of
      X_KeyPress, X_KeyRelease:
        begin
          case XLookupKeysym(@E, 0) of
            XK_Up, XK_a: L := 'A';
            XK_Down, XK_b: L := 'B';
            XK_Return, XK_KP_Enter, XK_Right, XK_space, XK_x: L := 'X';
            XK_Escape, XK_BackSpace, XK_Left, XK_y: L := 'Y';
          else
            L := #0;
          end;
          if L <> #0 then
            if E.Type_ = X_KeyPress then
            begin
              Include(FKeys, L);
              Include(FPulse, L);
            end
            else
              Exclude(FKeys, L);
        end;
      X_ButtonPress:
        if E.Button.Button = 1 then
          FFingers.Down(-1, E.Button.X, E.Button.Y);
      X_MotionNotify:
        FFingers.Move(-1, E.Button.X, E.Button.Y);
      X_ButtonRelease:
        if E.Button.Button = 1 then
          FFingers.Up(-1, E.Button.X, E.Button.Y);
      X_FocusOut:
        // nothing stays held behind another window's back
        FKeys := [];
      X_Expose:
        Put;
      X_ClientMessage:
        if culong(E.Client.Data[0]) = FWmDelete then
        begin
          FClosed := True;
          raise ESimulationEnd.Create('the window was closed');
        end;
      X_DestroyNotify:
        begin
          // taken away by another program: nothing to draw on any more
          FClosed := True;
          raise ESimulationEnd.Create('the window was destroyed');
        end;
    end;
  end;
  Result := FKeys + FPulse + FFingers.Held;
  FPulse := [];
end;

function TDesktop.Taps: TTaps;
begin
  Result := FFingers.TakeTaps;
end;

procedure TDesktop.Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet);
var
  W: TPanelImage;
  I, S: Integer;
begin
  if FDark or FClosed then
    Exit;
  W := HpCompose(AFrame, AHints, AHeld, FFonts);
  try
    S := 0;
    for I := 0 to High(FBuf) do
    begin
      FBuf[I] := (LongWord(W.Px[S]) shl FRShift) or (LongWord(W.Px[S + 1]) shl FGShift) or
        (LongWord(W.Px[S + 2]) shl FBShift);
      Inc(S, 3);
    end;
  finally
    W.Free;
  end;
  Put;
end;

procedure TDesktop.Backlight(AOn: Boolean);
begin
  FDark := not AOn;
  if FDark then
  begin
    FillDWord(FBuf[0], Length(FBuf), 0);
    Put;
  end;
end;

{ ------------------------------------------------------------- detection }

{ The "compatible" names of the device tree's nodes under ADir that are
  not disabled, added to AOut. }
procedure Compatibles(const ADir: string; AOut: TStrings; ADepth: Integer);
var
  SR: TSearchRec;
  Subs: TStringList;
  Status, C, Text: string;
  F: TFileStream;
  S: string;
begin
  if ADepth > 12 then
    Exit;
  Subs := TStringList.Create;
  try
    if FindFirst(ADir + '/*', faAnyFile or faDirectory, SR) = 0 then
    begin
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then
          Continue;
        // (the device tree has no links; the depth is bounded anyway)
        if (SR.Attr and faDirectory) <> 0 then
          Subs.Add(SR.Name);
      until FindNext(SR) <> 0;
      FindClose(SR);
    end;
    if FileExists(ADir + '/compatible') then
    begin
      Status := '';
      try
        if FileExists(ADir + '/status') then
        begin
          F := TFileStream.Create(ADir + '/status', fmOpenRead or fmShareDenyNone);
          try
            SetLength(S, 64);
            SetLength(S, F.Read(S[1], 64));
          finally
            F.Free;
          end;
          Status := Trim(StringReplace(S, #0, '', [rfReplaceAll]));
        end;
        if (Status <> 'disabled') and (Status <> 'fail') then
        begin
          F := TFileStream.Create(ADir + '/compatible', fmOpenRead or fmShareDenyNone);
          try
            SetLength(Text, 4096);
            SetLength(Text, F.Read(Text[1], 4096));
          finally
            F.Free;
          end;
          for C in Text.Split([#0]) do
            if C <> '' then
              AOut.Add(C);
        end;
      except
        // a node that cannot be read is no display
      end;
    end;
    for S in Subs do
      Compatibles(ADir + '/' + S, AOut, ADepth + 1);
  finally
    Subs.Free;
  end;
end;

{ The names of the input devices the kernel has, one a line. }
function InputNames: string;
var
  L: TStringList;
  Line: string;
begin
  Result := '';
  L := TStringList.Create;
  try
    try
      L.LoadFromFile('/proc/bus/input/devices');
    except
      Exit;
    end;
    for Line in L do
      if Copy(Line, 1, 8) = 'N: Name=' then
        Result := Result + LowerCase(Copy(Line, 9, MaxInt)) + LineEnding;
  finally
    L.Free;
  end;
end;

function FindDisplay(const AOptions: TDisplayOptions): TPanelDisplay;
var
  Why, Compat: TStringList;
  Want, Base, KCheck, Busy: string;
  DpiPins, HpSet, HpSquare: Boolean;
begin
  Result := nil;
  Want := AOptions.Display;
  if Want = '' then
    Want := 'auto';
  if Want = 'desktop' then
    Exit(TDesktop.Create);
  KCheck := KernelCheck;
  if KCheck <> '' then
    raise ENoDisplay.Create('this build''s copy of the kernel''s structures is wrong (' + KCheck +
      ') - nothing is driven');
  Why := TStringList.Create;
  Compat := TStringList.Create;
  Busy := '';
  DpiPins := False;
  try
    for Base in ['/sys/firmware/devicetree/base', '/proc/device-tree'] do
      if DirectoryExists(Base) then
      begin
        Compatibles(Base, Compat, 0);
        Break;
      end;
    // whatever was asked for: a HyperPixel's overlay has the HAT's pins
    // (delivery 64 - "--display hat", which is kept, drove them before)
    HpSet := Compat.IndexOf('pimoroni,hyperpixel4') >= 0;
    HpSquare := Compat.IndexOf('pimoroni,hyperpixel4square') >= 0;
    DpiPins := HpSet or HpSquare;
    if (Want = 'auto') or (Want = 'hyperpixel') then
    begin
      if HpSet or (Want = 'hyperpixel') then
      begin
        if (Pos('goodix', InputNames) > 0) or (Want = 'hyperpixel') then
          try
            Exit(THyperPixel.Create(AOptions.Rotate, AOptions.TouchRotate));
          except
            on E: EDisplayBusy do
            begin
              // the desktop has it (or fpcReader): a window there, if there is one
              if Want = 'hyperpixel' then
                raise;
              Busy := E.Message;
              Why.Add(E.Message);
            end;
            on E: ENoDisplay do
              if Want = 'hyperpixel' then
                raise
              else
                Why.Add(E.Message);
          end
        else
          Why.Add('a HyperPixel 4 is set up (dtoverlay=vc4-kms-dpi-hyperpixel4) but its touch panel does not ' +
            'answer: the board is not on, or it is the one without touch');
      end
      else if HpSquare then
        Why.Add('a HyperPixel 4 Square is set up: bookpanel draws for the 800 x 480 one only')
      else
        Why.Add('no HyperPixel 4: its overlay is not in the device tree (dtoverlay=vc4-kms-dpi-hyperpixel4 in ' +
          '/boot/firmware/config.txt)');
    end;
    // (never the HAT's pins while a HyperPixel's overlay has them - not even
    // when the HAT is named)
    if (Want = 'hat') and DpiPins then
      Why.Add('no Display HAT Mini: --display hat is set, but a HyperPixel 4''s overlay is in the device tree ' +
        'and has the HAT''s pins - they are never driven while it is there (bookpanel --display auto, or the ' +
        'overlay taken out of config.txt)')
    else if ((Want = 'auto') or (Want = 'hat')) and not DpiPins then
    begin
      if not FileExists('/dev/spidev0.1') then
        Why.Add('no Display HAT Mini: SPI is off (/dev/spidev0.1 is not there - sudo raspi-config nonint do_spi 0, ' +
          'then a reboot)')
      else
        try
          Exit(THat.Create(AOptions.Flip, Want = 'auto'));
        except
          on E: ENoDisplay do
            Why.Add(E.Message);
          on E: Exception do
            Why.Add('no Display HAT Mini: ' + E.Message);
        end;
    end;
    if Want = 'auto' then
    begin
      if GetEnvironmentVariable('DISPLAY') = '' then
        Why.Add('no desktop window: DISPLAY is not set (it is in a terminal on the desktop; the service has none)')
      else
        try
          Exit(TDesktop.Create);
        except
          on E: ENoDisplay do
            Why.Add(E.Message);
        end;
    end;
    if Busy <> '' then
      raise EDisplayBusy.Create(Busy);
    raise ENoDisplay.Create(TrimRight(Why.Text));
  finally
    Why.Free;
    Compat.Free;
  end;
end;

{ ------------------------------------------------------------ simulation }

type
  { No display: each new frame written to a PNG, the buttons from the
    keyboard (a b x y; Y = Y held) or from a script. }
  TSimulation = class(TPanelDisplay)
  private
    { Where the screen goes; the script (nil: the keyboard); where shots go. }
    FPng: string;
    FScript: TStringList;
    FFrames: string;
    { Whether it stands for the HyperPixel; its buttons' fonts. }
    FHp: Boolean;
    FFonts: THpFonts;
    { The letter held (#0 = none), until when; the next step's time. }
    FHeld: Char;
    FUntil, FNext: Double;
    { Touches between the buttons; the last picture. }
    FTaps: TTaps;
    FLast: TPanelImage;
    { The terminal as it was. }
    FTerm: Termios;
    FRestore: Boolean;
    { AKey held for ASeconds. }
    procedure Press(AKey: Char; ASeconds: Double);
    { The screen as it is now, to FFrames/AName.png. }
    procedure Shot(const AName: string);
  public
    { As MakeSimulation. }
    constructor Create(const APng: string; AScript: TStrings; const AFrames, AKind: string);
    { The terminal as it was. }
    destructor Destroy; override;
    function Name: string; override;
    function Scale: Integer; override;
    function HintsInFrame: Boolean; override;
    function FixedButtons: Boolean; override;
    function Pressed: TLetters; override;
    function Taps: TTaps; override;
    procedure Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet); override;
    procedure Backlight(AOn: Boolean); override;
  end;

constructor TSimulation.Create(const APng: string; AScript: TStrings; const AFrames, AKind: string);
var
  Raw: Termios;
begin
  inherited Create;
  FPng := APng;
  FFrames := AFrames;
  FHp := AKind = 'hyperpixel';
  if FHp then
    FFonts := THpFonts.Create;
  if AScript <> nil then
  begin
    FScript := TStringList.Create;
    FScript.Assign(AScript);
  end;
  FNext := Monotonic + 1.0;
  if (FScript = nil) and (IsATTY(0) = 1) then
  begin
    TCGetAttr(0, FTerm);
    Raw := FTerm;
    Raw.c_lflag := Raw.c_lflag and not (ICANON or ECHO);
    TCSetAttr(0, TCSANOW, Raw);
    FRestore := True;
  end;
end;

destructor TSimulation.Destroy;
begin
  if FRestore then
    TCSetAttr(0, TCSANOW, FTerm);
  FScript.Free;
  FFonts.Free;
  FLast.Free;
  inherited Destroy;
end;

function TSimulation.Name: string;
begin
  if FHp then
    Result := 'HyperPixel 4 (simulated)'
  else
    Result := 'Display HAT Mini (simulated)';
end;

function TSimulation.Scale: Integer;
begin
  if FHp then
    Result := 2
  else
    Result := 1;
end;

function TSimulation.HintsInFrame: Boolean;
begin
  Result := not FHp;
end;

function TSimulation.FixedButtons: Boolean;
begin
  Result := FHp;
end;

procedure TSimulation.Press(AKey: Char; ASeconds: Double);
begin
  FHeld := AKey;
  FUntil := Monotonic + ASeconds;
end;

procedure TSimulation.Shot(const AName: string);
begin
  if (FFrames = '') or (FLast = nil) then
    Exit;
  ForceDirectories(FFrames);
  FLast.SavePng(FFrames + '/' + AName + '.png');
end;

function TSimulation.Pressed: TLetters;
var
  Now_: Double;
  Step: string;
  Parts: TStringArray;
  Role: TRole;
  Tap: TTap;
  P: TPollFd;
  Ch: Char;
begin
  Result := [];
  Now_ := Monotonic;
  if (FHeld <> #0) and (Now_ >= FUntil) then
  begin
    FHeld := #0;
    Exit;
  end;
  if FHeld <> #0 then
    Exit([FHeld]);
  if FScript <> nil then
  begin
    if (FScript.Count = 0) or (Now_ < FNext) then
      Exit;
    Step := FScript[0];
    FScript.Delete(0);
    FNext := Now_ + 0.25;
    if Copy(Step, 1, 5) = 'wait:' then
      FNext := Now_ + StrToFloatDef(Copy(Step, 6, MaxInt), 0, DefaultFormatSettings)
    else if Copy(Step, 1, 5) = 'shot:' then
      Shot(Copy(Step, 6, MaxInt))
    else if Copy(Step, 1, 4) = 'tap:' then
    begin
      Parts := Step.Split([':']);
      if Length(Parts) = 3 then
        if HpHit(StrToFloatDef(Parts[1], 0), StrToFloatDef(Parts[2], 0), Role, Tap) then
          Press(ScreenLetter(Role), 0.06)
        else
        begin
          SetLength(FTaps, Length(FTaps) + 1);
          FTaps[High(FTaps)] := Tap;
        end;
    end
    else if Step = 'Y!' then
    begin
      Press('Y', LONG_PRESS + 0.3);
      FNext := Now_ + LONG_PRESS + 0.6;
    end
    else if (Length(Step) = 1) and (Step[1] in ['A', 'B', 'X', 'Y']) then
      Press(Step[1], 0.06)
    else if Step = 'quit' then
      raise ESimulationEnd.Create('the script has ended');
    Exit;
  end;
  P.fd := 0;
  P.events := POLLIN;
  P.revents := 0;
  if (FpPoll(@P, 1, 0) > 0) and (FpRead(0, Ch, 1) = 1) then
    case Ch of
      'a', 'b', 'x', 'y': Press(UpCase(Ch), 0.06);
      'Y': Press('Y', LONG_PRESS + 0.3);
      'q': raise ESimulationEnd.Create('quit');
    end;
end;

function TSimulation.Taps: TTaps;
begin
  Result := FTaps;
  FTaps := nil;
end;

procedure TSimulation.Show(AFrame: TPanelImage; const AHints: THints; AHeld: TRoleSet);
begin
  FreeAndNil(FLast);
  if FHp then
    FLast := HpCompose(AFrame, AHints, AHeld, FFonts)
  else
  begin
    FLast := TPanelImage.Create(AFrame.W, AFrame.H, C_BG);
    FLast.Paste(AFrame, 0, 0);
  end;
  FLast.SavePng(FPng);
end;

procedure TSimulation.Backlight(AOn: Boolean);
begin
end;

function MakeSimulation(const APng: string; AScript: TStrings; const AFrames, AKind: string): TPanelDisplay;
begin
  Result := TSimulation.Create(APng, AScript, AFrames, AKind);
end;

end.
