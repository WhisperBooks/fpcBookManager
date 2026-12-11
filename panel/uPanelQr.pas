(* A QR code of a short text (ISO/IEC 18004): byte mode, error
  correction level M (15 % of it may be lost), versions 1 - 10 (up to 213
  bytes) - the link site's address with a code in it is about 45. Nothing
  beyond Free Pascal: the Reed-Solomon code, the placing and the eight
  masks with their penalties are here (delivery 59, the panel's "Join an
  account"). *)
unit uPanelQr;

{$mode objfpc}{$H+}

interface

type
  { A QR code: Size x Size modules, row by row; True = dark. No quiet zone
    (4 modules of light are to be drawn around it). }
  TQrCode = record
    { Modules a side (21 for version 1, 4 more each version). }
    Size: Integer;
    { The modules, Dark[Y * Size + X]. }
    Dark: array of Boolean;
  end;

{ AText (its bytes, UTF-8 as they are) as a QR code; False when it is too
  long for version 10 (213 bytes). }
function QrEncode(const AText: string; out ACode: TQrCode): Boolean;

{ Whether the module at X, Y of ACode is dark (outside: light). }
function QrDark(const ACode: TQrCode; X, Y: Integer): Boolean;

implementation

const
  { The highest version made. }
  QR_MAX_VERSION = 10;
  { Level M, by version: error correction codewords a block; the blocks of
    the first group and their data codewords; of the second group. }
  EC_PER_BLOCK: array[1..QR_MAX_VERSION] of Integer = (10, 16, 26, 18, 24, 16, 18, 22, 22, 26);
  G1_BLOCKS: array[1..QR_MAX_VERSION] of Integer = (1, 1, 1, 2, 2, 4, 4, 2, 3, 4);
  G1_DATA: array[1..QR_MAX_VERSION] of Integer = (16, 28, 44, 32, 43, 27, 31, 38, 36, 43);
  G2_BLOCKS: array[1..QR_MAX_VERSION] of Integer = (0, 0, 0, 0, 0, 0, 0, 2, 2, 1);
  G2_DATA: array[1..QR_MAX_VERSION] of Integer = (0, 0, 0, 0, 0, 0, 0, 39, 37, 44);
  { The centres of the alignment patterns, by version (0 = none more). }
  ALIGN: array[1..QR_MAX_VERSION, 0..2] of Integer = (
    (0, 0, 0), (6, 18, 0), (6, 22, 0), (6, 26, 0), (6, 30, 0),
    (6, 34, 0), (6, 22, 38), (6, 24, 42), (6, 26, 46), (6, 28, 50));
  { Level M's two bits in the format information. }
  ECL_M_BITS = 0;

type
  { Bytes. }
  TBytesQ = array of Byte;

var
  { The code being made: its modules, which of them are patterns (not
    data), its size. Only QrEncode uses them, one call at a time. }
  Modules, IsFunc: array of Boolean;
  Size: Integer;

{ ------------------------------------------------------------ Reed-Solomon }

{ A times B in GF(256), modulo x^8 + x^4 + x^3 + x^2 + 1. }
function GfMul(A, B: Integer): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 7 downto 0 do
  begin
    Result := (Result shl 1) xor ((Result shr 7) * $11D);
    Result := Result xor (((B shr I) and 1) * A);
  end;
  Result := Result and $FF;
end;

{ The generator polynomial of ADegree (its coefficients, highest first,
  the leading 1 left out). }
function RsDivisor(ADegree: Integer): TBytesQ;
var
  I, J, Root: Integer;
begin
  Result := nil;
  SetLength(Result, ADegree);
  for I := 0 to ADegree - 1 do
    Result[I] := 0;
  Result[ADegree - 1] := 1;
  Root := 1;
  for I := 0 to ADegree - 1 do
  begin
    for J := 0 to ADegree - 1 do
    begin
      Result[J] := GfMul(Result[J], Root);
      if J + 1 < ADegree then
        Result[J] := Result[J] xor Result[J + 1];
    end;
    Root := GfMul(Root, 2);
  end;
end;

{ The error correction codewords of AData by ADivisor. }
function RsRemainder(const AData, ADivisor: TBytesQ): TBytesQ;
var
  B, I, Factor: Integer;
begin
  Result := nil;
  SetLength(Result, Length(ADivisor));
  for I := 0 to High(Result) do
    Result[I] := 0;
  for B := 0 to High(AData) do
  begin
    Factor := AData[B] xor Result[0];
    for I := 0 to High(Result) - 1 do
      Result[I] := Result[I + 1];
    Result[High(Result)] := 0;
    for I := 0 to High(Result) do
      Result[I] := Result[I] xor GfMul(ADivisor[I], Factor);
  end;
end;

{ ---------------------------------------------------------------- modules }

{ A pattern's module at X, Y. }
procedure SetFunc(X, Y: Integer; ADark: Boolean);
begin
  if (X < 0) or (Y < 0) or (X >= Size) or (Y >= Size) then
    Exit;
  Modules[Y * Size + X] := ADark;
  IsFunc[Y * Size + X] := True;
end;

{ Bit AIndex of AValue. }
function Bit(AValue, AIndex: LongInt): Boolean;
begin
  Result := ((AValue shr AIndex) and 1) <> 0;
end;

{ A finder pattern (with its light border) centred at X, Y. }
procedure DrawFinder(X, Y: Integer);
var
  DX, DY, D: Integer;
begin
  for DY := -4 to 4 do
    for DX := -4 to 4 do
    begin
      D := Abs(DX);
      if Abs(DY) > D then
        D := Abs(DY);
      SetFunc(X + DX, Y + DY, (D <> 2) and (D <> 4));
    end;
end;

{ An alignment pattern centred at X, Y. }
procedure DrawAlignment(X, Y: Integer);
var
  DX, DY, D: Integer;
begin
  for DY := -2 to 2 do
    for DX := -2 to 2 do
    begin
      D := Abs(DX);
      if Abs(DY) > D then
        D := Abs(DY);
      SetFunc(X + DX, Y + DY, D <> 1);
    end;
end;

{ The format information for level M and AMask, both copies. }
procedure DrawFormat(AMask: Integer);
var
  Data, Rem, Bits, I: LongInt;
begin
  Data := (ECL_M_BITS shl 3) or AMask;
  Rem := Data;
  for I := 0 to 9 do
    Rem := (Rem shl 1) xor ((Rem shr 9) * $537);
  Bits := ((Data shl 10) or Rem) xor $5412;
  for I := 0 to 5 do
    SetFunc(8, I, Bit(Bits, I));
  SetFunc(8, 7, Bit(Bits, 6));
  SetFunc(8, 8, Bit(Bits, 7));
  SetFunc(7, 8, Bit(Bits, 8));
  for I := 9 to 14 do
    SetFunc(14 - I, 8, Bit(Bits, I));
  for I := 0 to 7 do
    SetFunc(Size - 1 - I, 8, Bit(Bits, I));
  for I := 8 to 14 do
    SetFunc(8, Size - 15 + I, Bit(Bits, I));
  // the module that is always dark
  SetFunc(8, Size - 8, True);
end;

{ The version information (versions 7 and up), both copies. }
procedure DrawVersion(AVersion: Integer);
var
  Rem, Bits, I, A, B: LongInt;
begin
  if AVersion < 7 then
    Exit;
  Rem := AVersion;
  for I := 0 to 11 do
    Rem := (Rem shl 1) xor ((Rem shr 11) * $1F25);
  Bits := (AVersion shl 12) or Rem;
  for I := 0 to 17 do
  begin
    A := Size - 11 + I mod 3;
    B := I div 3;
    SetFunc(A, B, Bit(Bits, I));
    SetFunc(B, A, Bit(Bits, I));
  end;
end;

{ Every pattern of AVersion: timing, finders, alignment, format (mask 0
  for now), version. }
procedure DrawPatterns(AVersion: Integer);
var
  I, J, N, Last: Integer;
begin
  for I := 0 to Size - 1 do
  begin
    SetFunc(6, I, I mod 2 = 0);
    SetFunc(I, 6, I mod 2 = 0);
  end;
  DrawFinder(3, 3);
  DrawFinder(Size - 4, 3);
  DrawFinder(3, Size - 4);
  N := 0;
  while (N <= 2) and (ALIGN[AVersion, N] <> 0) do
    Inc(N);
  Last := N - 1;
  for I := 0 to Last do
    for J := 0 to Last do
      // not on the three finders
      if not (((I = 0) and (J = 0)) or ((I = 0) and (J = Last)) or ((I = Last) and (J = 0))) then
        DrawAlignment(ALIGN[AVersion, I], ALIGN[AVersion, J]);
  DrawFormat(0);
  DrawVersion(AVersion);
end;

{ The codewords into the modules that are not patterns, in the zigzag
  from the bottom right. }
procedure DrawCodewords(const AData: TBytesQ);
var
  I, Right, Vert, J, X, Y: Integer;
  Upward: Boolean;
begin
  I := 0;
  Right := Size - 1;
  while Right >= 1 do
  begin
    if Right = 6 then
      Right := 5;
    for Vert := 0 to Size - 1 do
      for J := 0 to 1 do
      begin
        X := Right - J;
        Upward := ((Right + 1) and 2) = 0;
        if Upward then
          Y := Size - 1 - Vert
        else
          Y := Vert;
        if (not IsFunc[Y * Size + X]) and (I < Length(AData) * 8) then
        begin
          Modules[Y * Size + X] := Bit(AData[I shr 3], 7 - (I and 7));
          Inc(I);
        end;
      end;
    Dec(Right, 2);
  end;
end;

{ Mask AMask applied to the data modules (applied twice: undone). }
procedure ApplyMask(AMask: Integer);
var
  X, Y: Integer;
  Flip: Boolean;
begin
  for Y := 0 to Size - 1 do
    for X := 0 to Size - 1 do
    begin
      case AMask of
        0: Flip := (X + Y) mod 2 = 0;
        1: Flip := Y mod 2 = 0;
        2: Flip := X mod 3 = 0;
        3: Flip := (X + Y) mod 3 = 0;
        4: Flip := (X div 3 + Y div 2) mod 2 = 0;
        5: Flip := (X * Y) mod 2 + (X * Y) mod 3 = 0;
        6: Flip := ((X * Y) mod 2 + (X * Y) mod 3) mod 2 = 0;
      else
        Flip := ((X + Y) mod 2 + (X * Y) mod 3) mod 2 = 0;
      end;
      if Flip and not IsFunc[Y * Size + X] then
        Modules[Y * Size + X] := not Modules[Y * Size + X];
    end;
end;

{ The module at X, Y (row by row when ARows, else column by column). }
function At(ARows: Boolean; A, B: Integer): Boolean;
begin
  if ARows then
    Result := Modules[A * Size + B]
  else
    Result := Modules[B * Size + A];
end;

{ How bad the modules are to read (the standard's four rules). }
function Penalty: Integer;
const
  { 1011101 with four light modules on one side. }
  PAT_A: array[0..10] of Boolean = (True, False, True, True, True, False, True, False, False, False, False);
  PAT_B: array[0..10] of Boolean = (False, False, False, False, True, False, True, True, True, False, True);
var
  Rows: Boolean;
  A, B, Run, K, Dark, Total: Integer;
  Same, MatchA, MatchB: Boolean;
begin
  Result := 0;
  for Rows := False to True do
    for A := 0 to Size - 1 do
    begin
      // rule 1: five or more of one colour in a row
      Run := 1;
      for B := 1 to Size - 1 do
      begin
        if At(Rows, A, B) = At(Rows, A, B - 1) then
        begin
          Inc(Run);
          if Run = 5 then
            Inc(Result, 3)
          else if Run > 5 then
            Inc(Result);
        end
        else
          Run := 1;
      end;
      // rule 3: a finder's look-alike
      for B := 0 to Size - 11 do
      begin
        MatchA := True;
        MatchB := True;
        for K := 0 to 10 do
        begin
          Same := At(Rows, A, B + K);
          if Same <> PAT_A[K] then
            MatchA := False;
          if Same <> PAT_B[K] then
            MatchB := False;
        end;
        if MatchA then
          Inc(Result, 40);
        if MatchB then
          Inc(Result, 40);
      end;
    end;
  // rule 2: blocks of 2 x 2 of one colour
  for A := 0 to Size - 2 do
    for B := 0 to Size - 2 do
      if (Modules[A * Size + B] = Modules[A * Size + B + 1]) and
        (Modules[A * Size + B] = Modules[(A + 1) * Size + B]) and
        (Modules[A * Size + B] = Modules[(A + 1) * Size + B + 1]) then
        Inc(Result, 3);
  // rule 4: dark and light out of balance, by 5 % steps
  Dark := 0;
  for A := 0 to High(Modules) do
    if Modules[A] then
      Inc(Dark);
  Total := Size * Size;
  Inc(Result, 10 * (Abs(Dark * 100 div Total - 50) div 5));
end;

{ ------------------------------------------------------------------ encode }

function QrEncode(const AText: string; out ACode: TQrCode): Boolean;
var
  Version, Capacity, DataLen, CountBits, I, J, K, Mask, Best, BestMask, Blocks, MaxData, Total: Integer;
  Bits: array of Boolean;
  Data, Divisor, Final: TBytesQ;
  BlockData, BlockEcc: array of TBytesQ;

  { N bits of AValue, highest first. }
  procedure AddBits(AValue: LongInt; N: Integer);
  var
    Q: Integer;
  begin
    for Q := N - 1 downto 0 do
    begin
      SetLength(Bits, Length(Bits) + 1);
      Bits[High(Bits)] := Bit(AValue, Q);
    end;
  end;

begin
  ACode.Size := 0;
  ACode.Dark := nil;
  // the smallest version that holds it
  Version := 0;
  for I := 1 to QR_MAX_VERSION do
  begin
    DataLen := G1_BLOCKS[I] * G1_DATA[I] + G2_BLOCKS[I] * G2_DATA[I];
    if I < 10 then
      CountBits := 8
    else
      CountBits := 16;
    Capacity := (DataLen * 8 - 4 - CountBits) div 8;
    if Length(AText) <= Capacity then
    begin
      Version := I;
      Break;
    end;
  end;
  if Version = 0 then
    Exit(False);
  DataLen := G1_BLOCKS[Version] * G1_DATA[Version] + G2_BLOCKS[Version] * G2_DATA[Version];
  // the bits: byte mode, the count, the bytes, the end, padding
  Bits := nil;
  AddBits(4, 4);
  AddBits(Length(AText), CountBits);
  for I := 1 to Length(AText) do
    AddBits(Ord(AText[I]), 8);
  I := DataLen * 8 - Length(Bits);
  if I > 4 then
    I := 4;
  AddBits(0, I);
  while Length(Bits) mod 8 <> 0 do
    AddBits(0, 1);
  SetLength(Data, DataLen);
  for I := 0 to Length(Bits) div 8 - 1 do
  begin
    K := 0;
    for J := 0 to 7 do
      K := (K shl 1) or Ord(Bits[I * 8 + J]);
    Data[I] := K;
  end;
  J := 0;
  for I := Length(Bits) div 8 to DataLen - 1 do
  begin
    if J = 0 then
      Data[I] := $EC
    else
      Data[I] := $11;
    J := 1 - J;
  end;
  // the blocks, each with its error correction, then interleaved
  Blocks := G1_BLOCKS[Version] + G2_BLOCKS[Version];
  SetLength(BlockData, Blocks);
  SetLength(BlockEcc, Blocks);
  Divisor := RsDivisor(EC_PER_BLOCK[Version]);
  K := 0;
  MaxData := 0;
  for I := 0 to Blocks - 1 do
  begin
    if I < G1_BLOCKS[Version] then
      SetLength(BlockData[I], G1_DATA[Version])
    else
      SetLength(BlockData[I], G2_DATA[Version]);
    for J := 0 to High(BlockData[I]) do
    begin
      BlockData[I][J] := Data[K];
      Inc(K);
    end;
    if Length(BlockData[I]) > MaxData then
      MaxData := Length(BlockData[I]);
    BlockEcc[I] := RsRemainder(BlockData[I], Divisor);
  end;
  Total := DataLen + Blocks * EC_PER_BLOCK[Version];
  SetLength(Final, Total);
  K := 0;
  for J := 0 to MaxData - 1 do
    for I := 0 to Blocks - 1 do
      if J < Length(BlockData[I]) then
      begin
        Final[K] := BlockData[I][J];
        Inc(K);
      end;
  for J := 0 to EC_PER_BLOCK[Version] - 1 do
    for I := 0 to Blocks - 1 do
    begin
      Final[K] := BlockEcc[I][J];
      Inc(K);
    end;
  // the modules
  Size := Version * 4 + 17;
  SetLength(Modules, Size * Size);
  SetLength(IsFunc, Size * Size);
  for I := 0 to High(Modules) do
  begin
    Modules[I] := False;
    IsFunc[I] := False;
  end;
  DrawPatterns(Version);
  DrawCodewords(Final);
  // the mask that reads best
  Best := MaxInt;
  BestMask := 0;
  for Mask := 0 to 7 do
  begin
    ApplyMask(Mask);
    DrawFormat(Mask);
    K := Penalty;
    if K < Best then
    begin
      Best := K;
      BestMask := Mask;
    end;
    ApplyMask(Mask);
  end;
  ApplyMask(BestMask);
  DrawFormat(BestMask);
  ACode.Size := Size;
  ACode.Dark := Copy(Modules, 0, Length(Modules));
  Result := True;
end;

function QrDark(const ACode: TQrCode; X, Y: Integer): Boolean;
begin
  if (X < 0) or (Y < 0) or (X >= ACode.Size) or (Y >= ACode.Size) then
    Exit(False);
  Result := ACode.Dark[Y * ACode.Size + X];
end;

end.
