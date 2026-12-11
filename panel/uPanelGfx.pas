{ Pictures for the panel: an RGB image, shapes, text by FreeType (the
  DejaVu fonts, through fcl-image's binding), a canvas in the screens' own
  320 x 240 coordinates drawn at a scale (2 on the HyperPixel: sharp, not
  blown up), and PNG files (the simulation). }
unit uPanelGfx;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, freetypeh;

type
  { Code points. }
  TCodePoints = array of Cardinal;
  { A colour. }
  TRgb = record
    R, G, B: Byte;
  end;
  { A colour or none (a box with no fill). }
  PRgb = ^TRgb;

const
  { The panel's colours. }
  C_BG: TRgb = (R: 14; G: 16; B: 22);
  C_PANEL: TRgb = (R: 30; G: 34; B: 44);
  C_SELECT: TRgb = (R: 40; G: 92; B: 160);
  C_TEXT: TRgb = (R: 236; G: 238; B: 243);
  C_DIM: TRgb = (R: 140; G: 146; B: 162);
  C_ACCENT: TRgb = (R: 96; G: 172; B: 255);
  C_GREEN: TRgb = (R: 84; G: 204; B: 124);
  C_RED: TRgb = (R: 238; G: 92; B: 92);
  C_AMBER: TRgb = (R: 244; G: 184; B: 64);
  C_BLACK: TRgb = (R: 0; G: 0; B: 0);

type
  { A picture: W x H pixels, three bytes each, row by row. }
  TPanelImage = class
  public
    { Its size. }
    W, H: Integer;
    { Its pixels. }
    Px: array of Byte;
    { An image of AW x AH in AColour. }
    constructor Create(AW, AH: Integer; const AColour: TRgb);
    { Every pixel AColour. }
    procedure Fill(const AColour: TRgb);
    { One pixel AColour laid over at AAlpha (0 - 255); nothing outside. }
    procedure Blend(X, Y: Integer; const AColour: TRgb; AAlpha: Integer);
    { The pixels of row Y from X0 to X1 (both in) AColour. }
    procedure Span(Y, X0, X1: Integer; const AColour: TRgb);
    { AOther copied in at X, Y. }
    procedure Paste(AOther: TPanelImage; X, Y: Integer);
    { Whether it is the same picture as AOther. }
    function Same(AOther: TPanelImage): Boolean;
    { Written as a PNG (stored, not compressed). False when it was not. }
    function SavePng(const APath: string): Boolean;
  end;

  { One glyph's coverage and where it goes. }
  TGlyph = class
  public
    W, H, Left, Top: Integer;
    Advance: Double;
    A: array of Byte;
  end;

  { A font at a size in pixels: FreeType's face, its glyphs kept. }
  TPanelFont = class
  private
    { The face. }
    FFace: PFT_Face;
    { Its size, and its ascender, in pixels. }
    FPx, FAscender: Integer;
    { The glyphs made, by code point. }
    FGlyphs: TList;
    { Their code points, in FGlyphs' order. }
    FCodes: array of Cardinal;
    { The glyphs of the first 256 code points, straight by code (nil = not
      made yet; delivery 64: every glyph was looked for down the list). }
    FLow: array[0..255] of TGlyph;
    { The glyph of ACode (made once). }
    function Glyph(ACode: Cardinal): TGlyph;
  public
    { The first of ANames found, at APx pixels. Raises when none is. }
    constructor Create(const ANames: array of string; APx: Integer);
    { Lets the face go. }
    destructor Destroy; override;
    { How wide AText is, in pixels. }
    function Width(const AText: string): Double;
    { AText drawn on AImage with its top (the ascender line) at X, Y. }
    procedure Draw(AImage: TPanelImage; X, Y: Double; const AText: string; const AColour: TRgb);
    { Its size in pixels. }
    property Px: Integer read FPx;
  end;

  { The fonts the screens use, at a scale (their sizes are the screens'
    own). }
  TPanelFonts = class
  public
    { Button hints and small print; the letters in the button circles; list
      rows and text; a row's value; titles; the log; a pairing code; a
      digit being typed. }
    Small, Key, Body, Value, Title, Mono, Code, Digit: TPanelFont;
    { Loads them for drawing at AScale. }
    constructor Create(AScale: Integer);
    { Lets them go. }
    destructor Destroy; override;
  end;

  { Drawing in the screens' own coordinates (320 x 240) at a scale. }
  TPanelCanvas = class
  private
    { The image, the scale. }
    FImage: TPanelImage;
    FScale: Integer;
  public
    { Draws on AImage (320 * AScale x 240 * AScale). }
    constructor Create(AImage: TPanelImage; AScale: Integer);
    { Text with its top at X, Y. }
    procedure Text(X, Y: Double; const AText: string; AFont: TPanelFont; const AColour: TRgb);
    { How wide AText is, in the screens' coordinates. }
    function TextLength(const AText: string; AFont: TPanelFont): Double;
    { A box, both corners in. }
    procedure Rectangle(X0, Y0, X1, Y1: Double; const AFill: TRgb);
    { A rounded box: filled (AFill not nil), its outline (AOutline not nil)
      AWidth wide. }
    procedure RoundedRectangle(X0, Y0, X1, Y1, ARadius: Double; AFill: PRgb; AOutline: PRgb = nil;
      AWidth: Double = 1);
    { A level line. }
    procedure HLine(X0, X1, Y: Double; const AColour: TRgb);
    { A filled ellipse in the box. }
    procedure Ellipse(X0, Y0, X1, Y1: Double; const AColour: TRgb);
    { The scale. }
    property Scale: Integer read FScale;
  end;

{ A rounded box in pixels: filled (AFill not nil), an outline AW pixels. }
procedure RoundedBox(AImage: TPanelImage; X0, Y0, X1, Y1, R: Integer; AFill, AOutline: PRgb; AW: Integer);
{ A filled triangle in pixels. }
procedure Triangle(AImage: TPanelImage; AX, AY, BX, BY, CX, CY: Double; const AColour: TRgb);
{ AText cut to AWidth with '...' (from the left for a path). }
function FitText(ACanvas: TPanelCanvas; const AText: string; AFont: TPanelFont; AWidth: Double;
  AFromLeft: Boolean = False): string;
{ AText broken into lines that fit AWidth (a word longer than that is
  broken too). }
function WrapText(ACanvas: TPanelCanvas; const AText: string; AFont: TPanelFont; AWidth: Double): TStringList;
{ The code points of a UTF-8 text. }
function Utf8Codes(const AText: string): TCodePoints;
{ AText without its last character (a whole UTF-8 sequence). }
function Utf8DropLast(const AText: string): string;
{ AText without its first character. }
function Utf8DropFirst(const AText: string): string;
{ Whether two colours are the same. }
function SameRgb(const A, B: TRgb): Boolean;

implementation

uses
  Math;

var
  { FreeType, started once. }
  GLibrary: PFT_Library = nil;

const
  { The folders fonts are looked for in. }
  FONT_FOLDERS: array[0..4] of string = ('/usr/share/fonts/truetype/dejavu', '/usr/share/fonts/TTF',
    '/usr/share/fonts/dejavu', '/usr/share/fonts/truetype/freefont', '/usr/share/fonts');

function SameRgb(const A, B: TRgb): Boolean;
begin
  Result := (A.R = B.R) and (A.G = B.G) and (A.B = B.B);
end;

{ ------------------------------------------------------------- TPanelImage }

constructor TPanelImage.Create(AW, AH: Integer; const AColour: TRgb);
begin
  inherited Create;
  W := AW;
  H := AH;
  SetLength(Px, W * H * 3);
  Fill(AColour);
end;

procedure TPanelImage.Fill(const AColour: TRgb);
var
  I: Integer;
begin
  I := 0;
  while I < Length(Px) do
  begin
    Px[I] := AColour.R;
    Px[I + 1] := AColour.G;
    Px[I + 2] := AColour.B;
    Inc(I, 3);
  end;
end;

procedure TPanelImage.Blend(X, Y: Integer; const AColour: TRgb; AAlpha: Integer);
var
  P: Integer;
begin
  if (X < 0) or (Y < 0) or (X >= W) or (Y >= H) or (AAlpha <= 0) then
    Exit;
  P := (Y * W + X) * 3;
  if AAlpha >= 255 then
  begin
    Px[P] := AColour.R;
    Px[P + 1] := AColour.G;
    Px[P + 2] := AColour.B;
    Exit;
  end;
  Px[P] := (AColour.R * AAlpha + Px[P] * (255 - AAlpha)) div 255;
  Px[P + 1] := (AColour.G * AAlpha + Px[P + 1] * (255 - AAlpha)) div 255;
  Px[P + 2] := (AColour.B * AAlpha + Px[P + 2] * (255 - AAlpha)) div 255;
end;

procedure TPanelImage.Span(Y, X0, X1: Integer; const AColour: TRgb);
var
  X, P: Integer;
begin
  if (Y < 0) or (Y >= H) then
    Exit;
  if X0 < 0 then
    X0 := 0;
  if X1 > W - 1 then
    X1 := W - 1;
  P := (Y * W + X0) * 3;
  for X := X0 to X1 do
  begin
    Px[P] := AColour.R;
    Px[P + 1] := AColour.G;
    Px[P + 2] := AColour.B;
    Inc(P, 3);
  end;
end;

procedure TPanelImage.Paste(AOther: TPanelImage; X, Y: Integer);
var
  R, N, X0, X1: Integer;
begin
  X0 := Max(0, X);
  X1 := Min(W, X + AOther.W);
  N := (X1 - X0) * 3;
  if N <= 0 then
    Exit;
  for R := 0 to AOther.H - 1 do
    if (Y + R >= 0) and (Y + R < H) then
      Move(AOther.Px[(R * AOther.W + (X0 - X)) * 3], Px[((Y + R) * W + X0) * 3], N);
end;

function TPanelImage.Same(AOther: TPanelImage): Boolean;
begin
  Result := (AOther <> nil) and (AOther.W = W) and (AOther.H = H) and
    (CompareByte(Px[0], AOther.Px[0], Length(Px)) = 0);
end;

{ A CRC-32 of PNG's over ALen bytes at AData, going on from ACrc. }
var
  { PNG's CRC table, and whether it is made. }
  GCrcTable: array[0..255] of Cardinal;
  GCrcMade: Boolean = False;

function Crc32(ACrc: Cardinal; AData: PByte; ALen: SizeInt): Cardinal;
var
  I, K: Integer;
  C: Cardinal;
begin
  if not GCrcMade then
  begin
    for I := 0 to 255 do
    begin
      C := I;
      for K := 0 to 7 do
        if (C and 1) <> 0 then
          C := $EDB88320 xor (C shr 1)
        else
          C := C shr 1;
      GCrcTable[I] := C;
    end;
    GCrcMade := True;
  end;
  ACrc := ACrc xor $FFFFFFFF;
  for I := 0 to ALen - 1 do
    ACrc := GCrcTable[(ACrc xor AData[I]) and $FF] xor (ACrc shr 8);
  Result := ACrc xor $FFFFFFFF;
end;

{ AValue as four bytes, the highest first, onto AStream. }
procedure Be32(AStream: TStream; AValue: Cardinal);
var
  B: array[0..3] of Byte;
begin
  B[0] := AValue shr 24;
  B[1] := (AValue shr 16) and $FF;
  B[2] := (AValue shr 8) and $FF;
  B[3] := AValue and $FF;
  AStream.WriteBuffer(B, 4);
end;

{ A PNG chunk onto AStream. }
procedure Chunk(AStream: TStream; const AType: string; AData: TMemoryStream);
var
  Body: TMemoryStream;
begin
  Body := TMemoryStream.Create;
  try
    Body.WriteBuffer(AType[1], 4);
    if (AData <> nil) and (AData.Size > 0) then
      Body.WriteBuffer(AData.Memory^, AData.Size);
    Be32(AStream, Body.Size - 4);
    AStream.WriteBuffer(Body.Memory^, Body.Size);
    Be32(AStream, Crc32(0, Body.Memory, Body.Size));
  finally
    Body.Free;
  end;
end;

function TPanelImage.SavePng(const APath: string): Boolean;
const
  SIG: array[0..7] of Byte = ($89, $50, $4E, $47, $0D, $0A, $1A, $0A);
var
  F: TFileStream;
  Head, Z: TMemoryStream;
  Raw: array of Byte;
  Y, Row, N: Integer;
  Off: SizeInt;
  A, B: Cardinal;
  I: SizeInt;
  Hdr: array[0..4] of Byte;
  Temp: string;
begin
  Result := False;
  Row := W * 3 + 1;
  SetLength(Raw, H * Row);
  for Y := 0 to H - 1 do
  begin
    Raw[Y * Row] := 0;
    if W > 0 then
      Move(Px[Y * W * 3], Raw[Y * Row + 1], W * 3);
  end;
  Head := TMemoryStream.Create;
  Z := TMemoryStream.Create;
  Temp := APath + '.tmp';
  try
    Be32(Head, W);
    Be32(Head, H);
    Hdr[0] := 8;
    Hdr[1] := 2;
    Hdr[2] := 0;
    Hdr[3] := 0;
    Hdr[4] := 0;
    Head.WriteBuffer(Hdr, 5);
    // zlib's stored blocks, its Adler-32 at the end
    Hdr[0] := $78;
    Hdr[1] := $01;
    Z.WriteBuffer(Hdr, 2);
    A := 1;
    B := 0;
    for I := 0 to High(Raw) do
    begin
      A := (A + Raw[I]) mod 65521;
      B := (B + A) mod 65521;
    end;
    Off := 0;
    repeat
      N := Min(65535, Length(Raw) - Off);
      if Off + N >= Length(Raw) then
        Hdr[0] := 1
      else
        Hdr[0] := 0;
      Hdr[1] := N and $FF;
      Hdr[2] := N shr 8;
      Hdr[3] := (not N) and $FF;
      Hdr[4] := ((not N) shr 8) and $FF;
      Z.WriteBuffer(Hdr, 5);
      if N > 0 then
        Z.WriteBuffer(Raw[Off], N);
      Inc(Off, N);
    until Off >= Length(Raw);
    Be32(Z, (B shl 16) or A);
    try
      F := TFileStream.Create(Temp, fmCreate);
      try
        F.WriteBuffer(SIG, 8);
        Chunk(F, 'IHDR', Head);
        Chunk(F, 'IDAT', Z);
        Chunk(F, 'IEND', nil);
      finally
        F.Free;
      end;
      Result := RenameFile(Temp, APath);
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Head.Free;
    Z.Free;
  end;
end;

{ ---------------------------------------------------------------- text }

function Utf8Codes(const AText: string): TCodePoints;
var
  I, K, N, Count: Integer;
  C: Byte;
  Code: Cardinal;
begin
  Result := nil;
  SetLength(Result, Length(AText));
  Count := 0;
  I := 1;
  while I <= Length(AText) do
  begin
    C := Ord(AText[I]);
    if C < $80 then
    begin
      Code := C;
      N := 1;
    end
    else if (C and $E0) = $C0 then
    begin
      Code := C and $1F;
      N := 2;
    end
    else if (C and $F0) = $E0 then
    begin
      Code := C and $0F;
      N := 3;
    end
    else if (C and $F8) = $F0 then
    begin
      Code := C and $07;
      N := 4;
    end
    else
    begin
      Code := Ord('?');
      N := 1;
    end;
    if I + N - 1 > Length(AText) then
    begin
      Code := Ord('?');
      N := Length(AText) - I + 1;
    end
    else
      for K := 1 to N - 1 do
        Code := (Code shl 6) or (Ord(AText[I + K]) and $3F);
    Result[Count] := Code;
    Inc(Count);
    Inc(I, N);
  end;
  SetLength(Result, Count);
end;

function Utf8DropLast(const AText: string): string;
var
  I: Integer;
begin
  if AText = '' then
    Exit('');
  I := Length(AText);
  while (I > 1) and ((Ord(AText[I]) and $C0) = $80) do
    Dec(I);
  Result := Copy(AText, 1, I - 1);
end;

function Utf8DropFirst(const AText: string): string;
var
  I: Integer;
begin
  if AText = '' then
    Exit('');
  I := 2;
  while (I <= Length(AText)) and ((Ord(AText[I]) and $C0) = $80) do
    Inc(I);
  Result := Copy(AText, I, MaxInt);
end;

constructor TPanelFont.Create(const ANames: array of string; APx: Integer);
var
  Name, Folder, Path: string;
  Face: PFT_Face;
begin
  inherited Create;
  FPx := APx;
  FGlyphs := TList.Create;
  if (GLibrary = nil) and (FT_Init_FreeType(GLibrary) <> 0) then
    raise Exception.Create('FreeType could not be started');
  for Name in ANames do
    for Folder in FONT_FOLDERS do
    begin
      Path := Folder + '/' + Name;
      if not FileExists(Path) then
        Continue;
      Face := nil;
      if FT_New_Face(GLibrary, PChar(Path), 0, Face) <> 0 then
        Continue;
      FT_Set_Pixel_Sizes(Face, 0, APx);
      FFace := Face;
      FAscender := (Face^.size^.metrics.ascender + 32) div 64;
      Exit;
    end;
  raise Exception.CreateFmt('no font found (%s) - sudo apt install fonts-dejavu-core', [ANames[0]]);
end;

destructor TPanelFont.Destroy;
var
  I: Integer;
begin
  for I := 0 to FGlyphs.Count - 1 do
    TGlyph(FGlyphs[I]).Free;
  FGlyphs.Free;
  if FFace <> nil then
    FT_Done_Face(FFace);
  inherited Destroy;
end;

function TPanelFont.Glyph(ACode: Cardinal): TGlyph;
var
  I, R, C: Integer;
  Index: FT_UInt;
  Slot: PFT_GlyphSlot;
  Row: PByte;
begin
  if (ACode <= High(FLow)) and (FLow[ACode] <> nil) then
    Exit(FLow[ACode]);
  if ACode > High(FLow) then
    for I := 0 to High(FCodes) do
      if FCodes[I] = ACode then
        Exit(TGlyph(FGlyphs[I]));
  Result := TGlyph.Create;
  Index := FT_Get_Char_Index(FFace, ACode);
  if (Index = 0) and (ACode <> Ord('?')) then
    Index := FT_Get_Char_Index(FFace, Ord('?'));
  if FT_Load_Glyph(FFace, Index, FT_LOAD_RENDER) = 0 then
  begin
    Slot := FFace^.glyph;
    Result.W := Slot^.bitmap.width;
    Result.H := Slot^.bitmap.rows;
    Result.Left := Slot^.bitmap_left;
    Result.Top := Slot^.bitmap_top;
    Result.Advance := Slot^.advance.x / 64;
    SetLength(Result.A, Result.W * Result.H);
    for R := 0 to Result.H - 1 do
    begin
      Row := PByte(Slot^.bitmap.buffer) + R * Slot^.bitmap.pitch;
      for C := 0 to Result.W - 1 do
        Result.A[R * Result.W + C] := Row[C];
    end;
  end;
  // (in the list either way: freed from there)
  FGlyphs.Add(Result);
  SetLength(FCodes, Length(FCodes) + 1);
  FCodes[High(FCodes)] := ACode;
  if ACode <= High(FLow) then
    FLow[ACode] := Result;
end;

function TPanelFont.Width(const AText: string): Double;
var
  Code: Cardinal;
begin
  Result := 0;
  for Code in Utf8Codes(AText) do
    Result := Result + Glyph(Code).Advance;
end;

procedure TPanelFont.Draw(AImage: TPanelImage; X, Y: Double; const AText: string; const AColour: TRgb);
var
  Base, GX, GY, R, K: Integer;
  Pen: Double;
  Code: Cardinal;
  G: TGlyph;
begin
  Base := Round(Y) + FAscender;
  Pen := X;
  for Code in Utf8Codes(AText) do
  begin
    G := Glyph(Code);
    GX := Round(Pen) + G.Left;
    GY := Base - G.Top;
    for R := 0 to G.H - 1 do
      for K := 0 to G.W - 1 do
        AImage.Blend(GX + K, GY + R, AColour, G.A[R * G.W + K]);
    Pen := Pen + G.Advance;
  end;
end;

constructor TPanelFonts.Create(AScale: Integer);
begin
  inherited Create;
  Small := TPanelFont.Create(['DejaVuSans.ttf', 'FreeSans.ttf'], 13 * AScale);
  Key := TPanelFont.Create(['DejaVuSans-Bold.ttf', 'FreeSansBold.ttf'], 12 * AScale);
  Body := TPanelFont.Create(['DejaVuSans.ttf', 'FreeSans.ttf'], 16 * AScale);
  Value := TPanelFont.Create(['DejaVuSans.ttf', 'FreeSans.ttf'], 15 * AScale);
  Title := TPanelFont.Create(['DejaVuSans-Bold.ttf', 'FreeSansBold.ttf'], 19 * AScale);
  Mono := TPanelFont.Create(['DejaVuSansMono.ttf', 'FreeMono.ttf'], 11 * AScale);
  Code := TPanelFont.Create(['DejaVuSansMono-Bold.ttf', 'FreeMonoBold.ttf'], 52 * AScale);
  Digit := TPanelFont.Create(['DejaVuSansMono-Bold.ttf', 'FreeMonoBold.ttf'], 34 * AScale);
end;

destructor TPanelFonts.Destroy;
begin
  Small.Free;
  Key.Free;
  Body.Free;
  Value.Free;
  Title.Free;
  Mono.Free;
  Code.Free;
  Digit.Free;
  inherited Destroy;
end;

{ ---------------------------------------------------------------- shapes }

{ How far a rounded box's row Y is in from its sides. }
function CornerInset(Y, Y0, Y1, R: Integer): Double;
var
  DY, RR: Double;
begin
  if Y < Y0 + R then
    DY := (Y0 + R) - Y - 0.5
  else if Y > Y1 - R then
    DY := Y - (Y1 - R) + 0.5
  else
    Exit(0);
  RR := R * R - DY * DY;
  if RR < 0 then
    RR := 0;
  Result := R - Sqrt(RR);
end;

procedure RoundedBox(AImage: TPanelImage; X0, Y0, X1, Y1, R: Integer; AFill, AOutline: PRgb; AW: Integer);
var
  IX0, IY0, IX1, IY1, IR, Y, D, ID, OX0, OX1, In0, In1: Integer;
begin
  R := Max(0, Min(R, Min((X1 - X0) div 2, (Y1 - Y0) div 2)));
  IX0 := X0 + AW;
  IY0 := Y0 + AW;
  IX1 := X1 - AW;
  IY1 := Y1 - AW;
  IR := Max(0, R - AW);
  for Y := Y0 to Y1 do
  begin
    D := Round(CornerInset(Y, Y0, Y1, R));
    OX0 := X0 + D;
    OX1 := X1 - D;
    if AOutline = nil then
    begin
      if AFill <> nil then
        AImage.Span(Y, OX0, OX1, AFill^);
      Continue;
    end;
    if (Y < IY0) or (Y > IY1) or (IX1 < IX0) then
    begin
      AImage.Span(Y, OX0, OX1, AOutline^);
      Continue;
    end;
    ID := Round(CornerInset(Y, IY0, IY1, IR));
    In0 := IX0 + ID;
    In1 := IX1 - ID;
    AImage.Span(Y, OX0, In0 - 1, AOutline^);
    AImage.Span(Y, In1 + 1, OX1, AOutline^);
    if AFill <> nil then
      AImage.Span(Y, In0, In1, AFill^);
  end;
end;

procedure Triangle(AImage: TPanelImage; AX, AY, BX, BY, CX, CY: Double; const AColour: TRgb);
var
  E: array[0..2, 0..3] of Double;
  Y, K, Top, Bottom: Integer;
  YC, Lo, Hi, X: Double;
begin
  E[0, 0] := AX; E[0, 1] := AY; E[0, 2] := BX; E[0, 3] := BY;
  E[1, 0] := BX; E[1, 1] := BY; E[1, 2] := CX; E[1, 3] := CY;
  E[2, 0] := CX; E[2, 1] := CY; E[2, 2] := AX; E[2, 3] := AY;
  Top := Floor(Min(AY, Min(BY, CY)));
  Bottom := Ceil(Max(AY, Max(BY, CY)));
  for Y := Top to Bottom do
  begin
    YC := Y + 0.5;
    Lo := 1E9;
    Hi := -1E9;
    for K := 0 to 2 do
    begin
      if (E[K, 1] = E[K, 3]) or (YC < Min(E[K, 1], E[K, 3])) or (YC > Max(E[K, 1], E[K, 3])) then
        Continue;
      X := E[K, 0] + (YC - E[K, 1]) * (E[K, 2] - E[K, 0]) / (E[K, 3] - E[K, 1]);
      Lo := Min(Lo, X);
      Hi := Max(Hi, X);
    end;
    if Lo <= Hi then
      AImage.Span(Y, Round(Lo), Round(Hi) - 1, AColour);
  end;
end;

{ -------------------------------------------------------------- TPanelCanvas }

constructor TPanelCanvas.Create(AImage: TPanelImage; AScale: Integer);
begin
  inherited Create;
  FImage := AImage;
  FScale := AScale;
end;

procedure TPanelCanvas.Text(X, Y: Double; const AText: string; AFont: TPanelFont; const AColour: TRgb);
begin
  AFont.Draw(FImage, X * FScale, Y * FScale, AText, AColour);
end;

function TPanelCanvas.TextLength(const AText: string; AFont: TPanelFont): Double;
begin
  Result := AFont.Width(AText) / FScale;
end;

procedure TPanelCanvas.Rectangle(X0, Y0, X1, Y1: Double; const AFill: TRgb);
var
  Y: Integer;
begin
  for Y := Round(Y0 * FScale) to Round(Y1 * FScale) do
    FImage.Span(Y, Round(X0 * FScale), Round(X1 * FScale), AFill);
end;

procedure TPanelCanvas.RoundedRectangle(X0, Y0, X1, Y1, ARadius: Double; AFill: PRgb; AOutline: PRgb;
  AWidth: Double);
begin
  RoundedBox(FImage, Round(X0 * FScale), Round(Y0 * FScale), Round(X1 * FScale), Round(Y1 * FScale),
    Round(ARadius * FScale), AFill, AOutline, Max(1, Round(AWidth * FScale)));
end;

procedure TPanelCanvas.HLine(X0, X1, Y: Double; const AColour: TRgb);
var
  K: Integer;
begin
  for K := 0 to FScale - 1 do
    FImage.Span(Round(Y * FScale) + K, Round(X0 * FScale), Round(X1 * FScale), AColour);
end;

procedure TPanelCanvas.Ellipse(X0, Y0, X1, Y1: Double; const AColour: TRgb);
var
  CX, CY, RX, RY, DY, DX: Double;
  Y: Integer;
begin
  X0 := X0 * FScale;
  Y0 := Y0 * FScale;
  X1 := X1 * FScale;
  Y1 := Y1 * FScale;
  CX := (X0 + X1) / 2;
  CY := (Y0 + Y1) / 2;
  RX := (X1 - X0) / 2 + 0.5;
  RY := (Y1 - Y0) / 2 + 0.5;
  for Y := Floor(Y0) to Ceil(Y1) do
  begin
    DY := (Y - CY) / RY;
    if DY * DY > 1 then
      Continue;
    DX := RX * Sqrt(1 - DY * DY);
    FImage.Span(Y, Round(CX - DX), Round(CX + DX) - 1, AColour);
  end;
end;

{ ------------------------------------------------------------ text helpers }

function FitText(ACanvas: TPanelCanvas; const AText: string; AFont: TPanelFont; AWidth: Double;
  AFromLeft: Boolean): string;
var
  T: string;

  { T with its dots. }
  function Dotted: string;
  begin
    if AFromLeft then
      Result := '...' + T
    else
      Result := T + '...';
  end;

begin
  if ACanvas.TextLength(AText, AFont) <= AWidth then
    Exit(AText);
  T := AText;
  while (T <> '') and (ACanvas.TextLength(Dotted, AFont) > AWidth) do
    if AFromLeft then
      T := Utf8DropFirst(T)
    else
      T := Utf8DropLast(T);
  Result := Dotted;
end;

{ AText split at ASep: every part, an empty one too (one part for '').
  Quotes are nothing special (TStringList's DelimitedText takes them). }
function SplitAt(const AText: string; ASep: Char): TStringArray;
var
  I, Start, N: Integer;
begin
  Result := nil;
  N := 0;
  Start := 1;
  for I := 1 to Length(AText) + 1 do
    if (I > Length(AText)) or (AText[I] = ASep) then
    begin
      SetLength(Result, N + 1);
      Result[N] := Copy(AText, Start, I - Start);
      Inc(N);
      Start := I + 1;
    end;
end;

function WrapText(ACanvas: TPanelCanvas; const AText: string; AFont: TPanelFont; AWidth: Double): TStringList;
var
  Para, Word, Line, Cand, Cut: string;
begin
  Result := TStringList.Create;
  for Para in SplitAt(AText, #10) do
  begin
    Line := '';
    for Word in SplitAt(Para, ' ') do
    begin
      if Line = '' then
        Cand := Word
      else
        Cand := Line + ' ' + Word;
      if ACanvas.TextLength(Cand, AFont) <= AWidth then
      begin
        Line := Cand;
        Continue;
      end;
      if Line <> '' then
        Result.Add(Line);
      Line := Word;
      while (Line <> '') and (ACanvas.TextLength(Line, AFont) > AWidth) do
      begin
        Cut := Line;
        while (Length(Utf8Codes(Cut)) > 1) and (ACanvas.TextLength(Cut, AFont) > AWidth) do
          Cut := Utf8DropLast(Cut);
        Result.Add(Cut);
        Delete(Line, 1, Length(Cut));
      end;
    end;
    Result.Add(Line);
  end;
end;

end.
