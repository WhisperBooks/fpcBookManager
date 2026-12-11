{ The Linux kernel's interfaces the panel drives its displays through,
  copied from its C headers: the GPIO character device (v2, linux/gpio.h),
  spidev (linux/spi/spidev.h), KMS/DRM (drm/drm.h, drm/drm_mode.h) and
  evdev (linux/input.h). No library: ioctl, read, write and mmap.

  Copied by hand, so checked: KernelCheck compares every record's size
  with what the C headers give (those sizes are the same on 32-bit and
  64-bit ARM, but for input_event, which carries a C long time), and the
  panel drives no display when it says no. }
unit uPanelKernel;

{$mode objfpc}{$H+}
{$PACKRECORDS C}

interface

uses
  BaseUnix;

const
  { The GPIO v2 flags of a line. }
  GPIO_V2_LINE_FLAG_ACTIVE_LOW = QWord(1) shl 1;
  GPIO_V2_LINE_FLAG_INPUT = QWord(1) shl 2;
  GPIO_V2_LINE_FLAG_OUTPUT = QWord(1) shl 3;
  GPIO_V2_LINE_FLAG_EDGE_RISING = QWord(1) shl 4;
  GPIO_V2_LINE_FLAG_BIAS_PULL_UP = QWord(1) shl 8;
  GPIO_V2_LINE_FLAG_BIAS_PULL_DOWN = QWord(1) shl 9;
  { The attribute that gives outputs their first values. }
  GPIO_V2_LINE_ATTR_ID_OUTPUT_VALUES = 2;

  { evdev's event types and codes. }
  EV_SYN = 0;
  EV_KEY = 1;
  EV_ABS = 3;
  SYN_REPORT = 0;
  BTN_TOUCH = $14A;
  ABS_X = 0;
  ABS_Y = 1;
  ABS_MT_SLOT = $2F;
  ABS_MT_POSITION_X = $35;
  ABS_MT_POSITION_Y = $36;
  ABS_MT_TRACKING_ID = $39;
  ABS_MAX = $3F;

  { DRM: a DPI output; the mode a connector prefers. }
  DRM_MODE_CONNECTOR_DPI = 17;
  DRM_MODE_TYPE_PREFERRED = 1 shl 3;

type
  { struct gpiochip_info. }
  TGpioChipInfo = record
    Name: array[0..31] of Char;
    Label_: array[0..31] of Char;
    Lines: DWord;
  end;

  { struct gpio_v2_line_attribute (its union: the 64 bits of values). }
  TGpioLineAttribute = record
    Id: DWord;
    Padding: DWord;
    Values: QWord;
  end;

  { struct gpio_v2_line_config_attribute. }
  TGpioLineConfigAttribute = record
    Attr: TGpioLineAttribute;
    Mask: QWord;
  end;

  { struct gpio_v2_line_config. }
  TGpioLineConfig = record
    Flags: QWord;
    NumAttrs: DWord;
    Padding: array[0..4] of DWord;
    Attrs: array[0..9] of TGpioLineConfigAttribute;
  end;

  { struct gpio_v2_line_request. }
  TGpioLineRequest = record
    Offsets: array[0..63] of DWord;
    Consumer: array[0..31] of Char;
    Config: TGpioLineConfig;
    NumLines: DWord;
    EventBufferSize: DWord;
    Padding: array[0..4] of DWord;
    Fd: LongInt;
  end;

  { struct gpio_v2_line_values. }
  TGpioLineValues = record
    Bits: QWord;
    Mask: QWord;
  end;

  { struct gpio_v2_line_event. }
  TGpioLineEvent = record
    TimestampNs: QWord;
    Id: DWord;
    Offset: DWord;
    Seqno: DWord;
    LineSeqno: DWord;
    Padding: array[0..5] of DWord;
  end;

  { struct drm_mode_card_res. }
  TDrmCardRes = record
    FbIdPtr, CrtcIdPtr, ConnectorIdPtr, EncoderIdPtr: QWord;
    CountFbs, CountCrtcs, CountConnectors, CountEncoders: DWord;
    MinWidth, MaxWidth, MinHeight, MaxHeight: DWord;
  end;

  { struct drm_mode_modeinfo. }
  TDrmModeInfo = record
    Clock: DWord;
    HDisplay, HSyncStart, HSyncEnd, HTotal, HSkew: Word;
    VDisplay, VSyncStart, VSyncEnd, VTotal, VScan: Word;
    VRefresh: DWord;
    Flags: DWord;
    Type_: DWord;
    Name: array[0..31] of Char;
  end;

  { struct drm_mode_get_connector. }
  TDrmGetConnector = record
    EncodersPtr, ModesPtr, PropsPtr, PropValuesPtr: QWord;
    CountModes, CountProps, CountEncoders: DWord;
    EncoderId, ConnectorId, ConnectorType, ConnectorTypeId: DWord;
    Connection, MmWidth, MmHeight, Subpixel, Pad: DWord;
  end;

  { struct drm_mode_get_encoder. }
  TDrmGetEncoder = record
    EncoderId, EncoderType, CrtcId, PossibleCrtcs, PossibleClones: DWord;
  end;

  { struct drm_mode_crtc. }
  TDrmCrtc = record
    SetConnectorsPtr: QWord;
    CountConnectors, CrtcId, FbId, X, Y, GammaSize, ModeValid: DWord;
    Mode: TDrmModeInfo;
  end;

  { struct drm_mode_create_dumb. }
  TDrmCreateDumb = record
    Height, Width, Bpp, Flags, Handle, Pitch: DWord;
    Size: QWord;
  end;

  { struct drm_mode_fb_cmd. }
  TDrmFbCmd = record
    FbId, Width, Height, Pitch, Bpp, Depth, Handle: DWord;
  end;

  { struct drm_mode_map_dumb. }
  TDrmMapDumb = record
    Handle, Pad: DWord;
    Offset: QWord;
  end;

  { struct drm_mode_destroy_dumb. }
  TDrmDestroyDumb = record
    Handle: DWord;
  end;

  { struct input_event: its time is two C longs. }
  TInputEvent = record
    Sec, Usec: PtrInt;
    Type_: Word;
    Code: Word;
    Value: LongInt;
  end;

  { struct input_absinfo. }
  TInputAbsInfo = record
    Value, Minimum, Maximum, Fuzz, Flat, Resolution: LongInt;
  end;

{ An ioctl's number as Linux makes it (_IOC: asm-generic, as on x86 and
  ARM).
  @param(ADir  0 none, 1 write, 2 read, 3 both)
  @param(AType  its letter)
  @param(ANr  its number)
  @param(ASize  the size of what it passes)
  @returns(the number) }
function Ioc(ADir: DWord; AType: Char; ANr, ASize: DWord): TIOCtlRequest;

{ ioctl, again when a signal interrupted it.
  @returns(its result: -1 with fpGetErrno on failure) }
function KIoctl(AFd: cint; ARequest: TIOCtlRequest; AData: Pointer): cint;

{ GPIO_GET_CHIPINFO_IOCTL. }
function GPIO_GET_CHIPINFO_IOCTL: TIOCtlRequest;
{ GPIO_V2_GET_LINE_IOCTL. }
function GPIO_V2_GET_LINE_IOCTL: TIOCtlRequest;
{ GPIO_V2_LINE_GET_VALUES_IOCTL. }
function GPIO_V2_LINE_GET_VALUES_IOCTL: TIOCtlRequest;
{ GPIO_V2_LINE_SET_VALUES_IOCTL. }
function GPIO_V2_LINE_SET_VALUES_IOCTL: TIOCtlRequest;
{ SPI_IOC_WR_MODE. }
function SPI_IOC_WR_MODE: TIOCtlRequest;
{ SPI_IOC_WR_BITS_PER_WORD. }
function SPI_IOC_WR_BITS_PER_WORD: TIOCtlRequest;
{ SPI_IOC_WR_MAX_SPEED_HZ. }
function SPI_IOC_WR_MAX_SPEED_HZ: TIOCtlRequest;
{ DRM_IOCTL_MODE_GETRESOURCES. }
function DRM_IOCTL_MODE_GETRESOURCES: TIOCtlRequest;
{ DRM_IOCTL_MODE_GETCRTC. }
function DRM_IOCTL_MODE_GETCRTC: TIOCtlRequest;
{ DRM_IOCTL_MODE_SETCRTC. }
function DRM_IOCTL_MODE_SETCRTC: TIOCtlRequest;
{ DRM_IOCTL_MODE_GETENCODER. }
function DRM_IOCTL_MODE_GETENCODER: TIOCtlRequest;
{ DRM_IOCTL_MODE_GETCONNECTOR. }
function DRM_IOCTL_MODE_GETCONNECTOR: TIOCtlRequest;
{ DRM_IOCTL_MODE_ADDFB. }
function DRM_IOCTL_MODE_ADDFB: TIOCtlRequest;
{ DRM_IOCTL_MODE_RMFB. }
function DRM_IOCTL_MODE_RMFB: TIOCtlRequest;
{ DRM_IOCTL_MODE_CREATE_DUMB. }
function DRM_IOCTL_MODE_CREATE_DUMB: TIOCtlRequest;
{ DRM_IOCTL_MODE_MAP_DUMB. }
function DRM_IOCTL_MODE_MAP_DUMB: TIOCtlRequest;
{ DRM_IOCTL_MODE_DESTROY_DUMB. }
function DRM_IOCTL_MODE_DESTROY_DUMB: TIOCtlRequest;
{ EVIOCGNAME(ALen). }
function EVIOCGNAME(ALen: DWord): TIOCtlRequest;
{ EVIOCGBIT(AEv, ALen). }
function EVIOCGBIT(AEv, ALen: DWord): TIOCtlRequest;
{ EVIOCGABS(AAbs). }
function EVIOCGABS(AAbs: DWord): TIOCtlRequest;

{ Whether the records above are as the C headers have them: '' when they
  are, else which is not. }
function KernelCheck: string;

implementation

uses
  SysUtils;

function Ioc(ADir: DWord; AType: Char; ANr, ASize: DWord): TIOCtlRequest;
begin
  Result := TIOCtlRequest((ADir shl 30) or (ASize shl 16) or (DWord(Ord(AType)) shl 8) or ANr);
end;

function KIoctl(AFd: cint; ARequest: TIOCtlRequest; AData: Pointer): cint;
begin
  repeat
    Result := FpIOCtl(AFd, ARequest, AData);
  until (Result >= 0) or ((fpGetErrno <> ESysEINTR) and (fpGetErrno <> ESysEAGAIN));
end;

function GPIO_GET_CHIPINFO_IOCTL: TIOCtlRequest;
begin
  Result := Ioc(2, #$B4, $01, SizeOf(TGpioChipInfo));
end;

function GPIO_V2_GET_LINE_IOCTL: TIOCtlRequest;
begin
  Result := Ioc(3, #$B4, $07, SizeOf(TGpioLineRequest));
end;

function GPIO_V2_LINE_GET_VALUES_IOCTL: TIOCtlRequest;
begin
  Result := Ioc(3, #$B4, $0E, SizeOf(TGpioLineValues));
end;

function GPIO_V2_LINE_SET_VALUES_IOCTL: TIOCtlRequest;
begin
  Result := Ioc(3, #$B4, $0F, SizeOf(TGpioLineValues));
end;

function SPI_IOC_WR_MODE: TIOCtlRequest;
begin
  Result := Ioc(1, 'k', 1, 1);
end;

function SPI_IOC_WR_BITS_PER_WORD: TIOCtlRequest;
begin
  Result := Ioc(1, 'k', 3, 1);
end;

function SPI_IOC_WR_MAX_SPEED_HZ: TIOCtlRequest;
begin
  Result := Ioc(1, 'k', 4, 4);
end;

function DRM_IOCTL_MODE_GETRESOURCES: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $A0, SizeOf(TDrmCardRes));
end;

function DRM_IOCTL_MODE_GETCRTC: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $A1, SizeOf(TDrmCrtc));
end;

function DRM_IOCTL_MODE_SETCRTC: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $A2, SizeOf(TDrmCrtc));
end;

function DRM_IOCTL_MODE_GETENCODER: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $A6, SizeOf(TDrmGetEncoder));
end;

function DRM_IOCTL_MODE_GETCONNECTOR: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $A7, SizeOf(TDrmGetConnector));
end;

function DRM_IOCTL_MODE_ADDFB: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $AE, SizeOf(TDrmFbCmd));
end;

function DRM_IOCTL_MODE_RMFB: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $AF, 4);
end;

function DRM_IOCTL_MODE_CREATE_DUMB: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $B2, SizeOf(TDrmCreateDumb));
end;

function DRM_IOCTL_MODE_MAP_DUMB: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $B3, SizeOf(TDrmMapDumb));
end;

function DRM_IOCTL_MODE_DESTROY_DUMB: TIOCtlRequest;
begin
  Result := Ioc(3, 'd', $B4, SizeOf(TDrmDestroyDumb));
end;

function EVIOCGNAME(ALen: DWord): TIOCtlRequest;
begin
  Result := Ioc(2, 'E', $06, ALen);
end;

function EVIOCGBIT(AEv, ALen: DWord): TIOCtlRequest;
begin
  Result := Ioc(2, 'E', $20 + AEv, ALen);
end;

function EVIOCGABS(AAbs: DWord): TIOCtlRequest;
begin
  Result := Ioc(2, 'E', $40 + AAbs, SizeOf(TInputAbsInfo));
end;

function KernelCheck: string;

  { One size: '' when it is AWant. }
  function Size(const AName: string; AHave, AWant: SizeInt): string;
  begin
    if AHave = AWant then
      Result := ''
    else
      Result := Format('%s is %d bytes here, %d in the kernel''s headers; ', [AName, AHave, AWant]);
  end;

begin
  Result := Size('gpiochip_info', SizeOf(TGpioChipInfo), 68) +
    Size('gpio_v2_line_attribute', SizeOf(TGpioLineAttribute), 16) +
    Size('gpio_v2_line_config', SizeOf(TGpioLineConfig), 272) +
    Size('gpio_v2_line_request', SizeOf(TGpioLineRequest), 592) +
    Size('gpio_v2_line_values', SizeOf(TGpioLineValues), 16) +
    Size('gpio_v2_line_event', SizeOf(TGpioLineEvent), 48) +
    Size('drm_mode_card_res', SizeOf(TDrmCardRes), 64) +
    Size('drm_mode_modeinfo', SizeOf(TDrmModeInfo), 68) +
    Size('drm_mode_get_connector', SizeOf(TDrmGetConnector), 80) +
    Size('drm_mode_get_encoder', SizeOf(TDrmGetEncoder), 20) +
    Size('drm_mode_crtc', SizeOf(TDrmCrtc), 104) +
    Size('drm_mode_create_dumb', SizeOf(TDrmCreateDumb), 32) +
    Size('drm_mode_fb_cmd', SizeOf(TDrmFbCmd), 28) +
    Size('drm_mode_map_dumb', SizeOf(TDrmMapDumb), 16) +
    // (the kernel's own: 24 on 64-bit, 16 on 32-bit - even with a 64-bit
    // time_t, its uapi header keeps two kernel longs; a number of its own, not
    // one made from our record, so a wrong record shows - delivery 64)
    Size('input_event', SizeOf(TInputEvent), {$ifdef CPU64} 24 {$else} 16 {$endif}) +
    Size('input_absinfo', SizeOf(TInputAbsInfo), 24);
  // where the C headers put them (gcc's offsetof) - (known when compiled:
  // the compiler says so when they are right)
  {$push}{$warn 6018 off}
  if PtrUInt(@TGpioLineRequest(nil^).Config) <> 288 then
    Result := Result + 'gpio_v2_line_request.config is not at 288; ';
  if PtrUInt(@TGpioLineRequest(nil^).Fd) <> 588 then
    Result := Result + 'gpio_v2_line_request.fd is not at 588; ';
  if PtrUInt(@TDrmCrtc(nil^).Mode) <> 36 then
    Result := Result + 'drm_mode_crtc.mode is not at 36; ';
  if PtrUInt(@TDrmGetConnector(nil^).Connection) <> 60 then
    Result := Result + 'drm_mode_get_connector.connection is not at 60; ';
  if PtrUInt(@TInputEvent(nil^).Value) <> 2 * SizeOf(PtrInt) + 4 then
    Result := Result + 'input_event.value is not where the kernel has it; ';
  // and the numbers made of them, as gcc made them on x86-64
  {$ifdef CPU64}
  if (GPIO_V2_GET_LINE_IOCTL <> $C250B407) or (DRM_IOCTL_MODE_SETCRTC <> $C06864A2) or
    (DRM_IOCTL_MODE_GETCONNECTOR <> $C05064A7) or (EVIOCGABS(ABS_MT_POSITION_X) <> $80184575) or
    (SPI_IOC_WR_MAX_SPEED_HZ <> $40046B04) or (GPIO_GET_CHIPINFO_IOCTL <> $8044B401) then
    Result := Result + 'an ioctl number is not the kernel''s; ';
  {$endif}
  {$pop}
  if Result <> '' then
    SetLength(Result, Length(Result) - 2);
end;

end.
