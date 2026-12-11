{ What the panel's desktop window needs of X11 (a monitor's desktop, VNC,
  ssh -X; Raspberry Pi OS's Wayland desktop through XWayland) - loaded
  when it is used, never linked: FPC's xlib unit makes libX11 a library
  the program needs to start, and Raspberry Pi OS Lite has none.

  The few records are copied from Xlib.h and checked (X11Check) against
  what gcc gives, as uPanelKernel's are. }
unit uPanelX11;

{$mode objfpc}{$H+}
{$PACKRECORDS C}

interface

uses
  ctypes;

const
  { Event masks. }
  KeyPressMask = 1;
  KeyReleaseMask = 2;
  ButtonPressMask = 4;
  ButtonReleaseMask = 8;
  Button1MotionMask = 256;
  ExposureMask = 32768;
  StructureNotifyMask = 131072;
  FocusChangeMask = 2097152;
  { Event types. }
  X_KeyPress = 2;
  X_KeyRelease = 3;
  X_ButtonPress = 4;
  X_ButtonRelease = 5;
  X_MotionNotify = 6;
  X_FocusOut = 10;
  X_Expose = 12;
  X_DestroyNotify = 17;
  X_ClientMessage = 33;
  { An image's format and byte order; a visual's class. }
  ZPixmap = 2;
  LSBFirst = 0;
  TrueColor = 4;
  { XSizeHints' flags. }
  PMinSize = 16;
  PMaxSize = 32;
  { The keys the panel takes. }
  XK_space = $20;
  XK_a = $61;
  XK_b = $62;
  XK_x = $78;
  XK_y = $79;
  XK_BackSpace = $FF08;
  XK_Return = $FF0D;
  XK_Escape = $FF1B;
  XK_Left = $FF51;
  XK_Up = $FF52;
  XK_Right = $FF53;
  XK_Down = $FF54;
  XK_KP_Enter = $FF8D;

type
  { A window (an XID). }
  TXWindow = culong;

  { XButtonEvent (XKeyEvent and XMotionEvent are laid out the same as far
    as the panel reads them: x, y, state, then button or keycode). }
  TXButtonEvent = record
    Type_: cint;
    Serial: culong;
    SendEvent: cint;
    Display: Pointer;
    Window, Root, Subwindow: TXWindow;
    Time: culong;
    X, Y, XRoot, YRoot: cint;
    State: cuint;
    Button: cuint;
    SameScreen: cint;
  end;

  { XClientMessageEvent. }
  TXClientMessageEvent = record
    Type_: cint;
    Serial: culong;
    SendEvent: cint;
    Display: Pointer;
    Window: TXWindow;
    MessageType: culong;
    Format: cint;
    Data: array[0..4] of clong;
  end;

  { XEvent: 24 longs, read as what its type says. }
  TXEvent = record
    case Integer of
      0: (Type_: cint);
      1: (Button: TXButtonEvent);
      2: (Client: TXClientMessageEvent);
      3: (Pad: array[0..23] of clong);
  end;

  { XImage, as far as the panel sets it. }
  TXImage = record
    Width, Height, XOffset, Format: cint;
    Data: PChar;
    ByteOrder, BitmapUnit, BitmapBitOrder, BitmapPad, Depth, BytesPerLine, BitsPerPixel: cint;
    RedMask, GreenMask, BlueMask: culong;
    ObData: Pointer;
    Funcs: array[0..5] of Pointer;
  end;
  PXImage = ^TXImage;

  { Visual, as far as the panel reads it. }
  TVisual = record
    ExtData: Pointer;
    VisualId: culong;
    Class_: cint;
    RedMask, GreenMask, BlueMask: culong;
    BitsPerRgb, MapEntries: cint;
  end;
  PVisual = ^TVisual;

  { XSizeHints. }
  TXSizeHints = record
    Flags: clong;
    X, Y, Width, Height, MinWidth, MinHeight, MaxWidth, MaxHeight, WidthInc, HeightInc: cint;
    MinAspectX, MinAspectY, MaxAspectX, MaxAspectY: cint;
    BaseWidth, BaseHeight, WinGravity: cint;
  end;

var
  { Xlib's functions, once X11Load has loaded them. }
  XOpenDisplay: function(AName: PChar): Pointer; cdecl;
  XCloseDisplay: function(ADpy: Pointer): cint; cdecl;
  XDefaultScreen: function(ADpy: Pointer): cint; cdecl;
  XRootWindow: function(ADpy: Pointer; AScreen: cint): TXWindow; cdecl;
  XDefaultVisual: function(ADpy: Pointer; AScreen: cint): PVisual; cdecl;
  XDefaultDepth: function(ADpy: Pointer; AScreen: cint): cint; cdecl;
  XBlackPixel: function(ADpy: Pointer; AScreen: cint): culong; cdecl;
  XCreateSimpleWindow: function(ADpy: Pointer; AParent: TXWindow; X, Y: cint; W, H, ABorder: cuint;
    ABorderPixel, ABackground: culong): TXWindow; cdecl;
  XStoreName: function(ADpy: Pointer; AWin: TXWindow; AName: PChar): cint; cdecl;
  XSelectInput: function(ADpy: Pointer; AWin: TXWindow; AMask: clong): cint; cdecl;
  XMapWindow: function(ADpy: Pointer; AWin: TXWindow): cint; cdecl;
  XCreateGC: function(ADpy: Pointer; ADrawable: TXWindow; AMask: culong; AValues: Pointer): Pointer; cdecl;
  XCreateImage: function(ADpy: Pointer; AVisual: PVisual; ADepth: cuint; AFormat, AOffset: cint; AData: PChar;
    W, H: cuint; ABitmapPad, ABytesPerLine: cint): PXImage; cdecl;
  XPutImage: function(ADpy: Pointer; ADrawable: TXWindow; AGc: Pointer; AImage: PXImage; SX, SY, DX, DY: cint;
    W, H: cuint): cint; cdecl;
  XPending: function(ADpy: Pointer): cint; cdecl;
  XNextEvent: function(ADpy: Pointer; AEvent: Pointer): cint; cdecl;
  XInternAtom: function(ADpy: Pointer; AName: PChar; AOnlyIfExists: cint): culong; cdecl;
  XSetWMProtocols: function(ADpy: Pointer; AWin: TXWindow; AAtoms: Pointer; ACount: cint): cint; cdecl;
  XSetWMNormalHints: procedure(ADpy: Pointer; AWin: TXWindow; AHints: Pointer); cdecl;
  XLookupKeysym: function(AEvent: Pointer; AIndex: cint): culong; cdecl;
  XFlush: function(ADpy: Pointer): cint; cdecl;
  { (optional: without it a held key repeats as presses) }
  XkbSetDetectableAutoRepeat: function(ADpy: Pointer; ADetectable: cint; ASupported: Pointer): cint; cdecl;

{ libX11 loaded and its functions found: '' when they are, else why not. }
function X11Load: string;
{ Whether the records above are as Xlib.h has them: '' when they are. }
function X11Check: string;

implementation

uses
  SysUtils, dynlibs;

var
  { libX11 (NilHandle = not loaded). }
  GLib: TLibHandle = NilHandle;

function X11Check: string;

  { One size: '' when it is AWant. }
  function Size(const AName: string; AHave, AWant: SizeInt): string;
  begin
    if AHave = AWant then
      Result := ''
    else
      Result := Format('%s is %d bytes here, %d in Xlib.h; ', [AName, AHave, AWant]);
  end;

begin
  // XEvent is 24 longs on every Linux; the rest as gcc gives them on a
  // 64-bit one (the Pi 5, a 64-bit Zero 2 W, x86-64)
  Result := Size('XEvent', SizeOf(TXEvent), 24 * SizeOf(clong));
  {$push}{$warn 6018 off}
  {$ifdef CPU64}
  if (SizeOf(TXButtonEvent) <> 96) or (PtrUInt(@TXButtonEvent(nil^).X) <> 64) or
    (PtrUInt(@TXButtonEvent(nil^).Button) <> 84) then
    Result := Result + 'XButtonEvent is not as Xlib.h has it; ';
  if (SizeOf(TXClientMessageEvent) <> 96) or (PtrUInt(@TXClientMessageEvent(nil^).Data) <> 56) then
    Result := Result + 'XClientMessageEvent is not as Xlib.h has it; ';
  if (PtrUInt(@TXImage(nil^).Data) <> 16) or (PtrUInt(@TXImage(nil^).ByteOrder) <> 24) or
    (PtrUInt(@TXImage(nil^).BitsPerPixel) <> 48) or (PtrUInt(@TXImage(nil^).Funcs) <> 88) then
    Result := Result + 'XImage is not as Xlib.h has it; ';
  if (PtrUInt(@TVisual(nil^).Class_) <> 16) or (PtrUInt(@TVisual(nil^).RedMask) <> 24) or
    (PtrUInt(@TVisual(nil^).BlueMask) <> 40) then
    Result := Result + 'Visual is not as Xlib.h has it; ';
  if (SizeOf(TXSizeHints) <> 80) or (PtrUInt(@TXSizeHints(nil^).MinWidth) <> 24) or
    (PtrUInt(@TXSizeHints(nil^).WinGravity) <> 72) then
    Result := Result + 'XSizeHints is not as Xlib.h has it; ';
  {$endif}
  {$pop}
  if Result <> '' then
    SetLength(Result, Length(Result) - 2);
end;

function X11Load: string;

  { One function: nil when libX11 has none of that name. }
  function Get(const AName: string): Pointer;
  begin
    Result := GetProcedureAddress(GLib, AName);
  end;

  { One function that must be there. }
  procedure Need(var AProc; const AName: string; var AMissing: string);
  begin
    Pointer(AProc) := Get(AName);
    if Pointer(AProc) = nil then
      AMissing := AMissing + ' ' + AName;
  end;

var
  Missing: string;
begin
  Result := X11Check;
  if Result <> '' then
    Exit('this build''s copy of Xlib''s records is wrong (' + Result + ')');
  if GLib = NilHandle then
    GLib := LoadLibrary('libX11.so.6');
  if GLib = NilHandle then
    Exit('libX11 is not installed');
  Missing := '';
  Need(XOpenDisplay, 'XOpenDisplay', Missing);
  Need(XCloseDisplay, 'XCloseDisplay', Missing);
  Need(XDefaultScreen, 'XDefaultScreen', Missing);
  Need(XRootWindow, 'XRootWindow', Missing);
  Need(XDefaultVisual, 'XDefaultVisual', Missing);
  Need(XDefaultDepth, 'XDefaultDepth', Missing);
  Need(XBlackPixel, 'XBlackPixel', Missing);
  Need(XCreateSimpleWindow, 'XCreateSimpleWindow', Missing);
  Need(XStoreName, 'XStoreName', Missing);
  Need(XSelectInput, 'XSelectInput', Missing);
  Need(XMapWindow, 'XMapWindow', Missing);
  Need(XCreateGC, 'XCreateGC', Missing);
  Need(XCreateImage, 'XCreateImage', Missing);
  Need(XPutImage, 'XPutImage', Missing);
  Need(XPending, 'XPending', Missing);
  Need(XNextEvent, 'XNextEvent', Missing);
  Need(XInternAtom, 'XInternAtom', Missing);
  Need(XSetWMProtocols, 'XSetWMProtocols', Missing);
  Need(XSetWMNormalHints, 'XSetWMNormalHints', Missing);
  Need(XLookupKeysym, 'XLookupKeysym', Missing);
  Need(XFlush, 'XFlush', Missing);
  Pointer(XkbSetDetectableAutoRepeat) := Get('XkbSetDetectableAutoRepeat');
  if Missing <> '' then
    Result := 'libX11 lacks' + Missing
  else
    Result := '';
end;

end.
