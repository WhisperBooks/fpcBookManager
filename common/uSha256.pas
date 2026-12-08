(* SHA-256 and HMAC-SHA256, for the link's proofs (epubunum's
  notes/Link-protocol.md 12 - link 2; delivery 26).

  Free Pascal 3.2.2's own hash package has HMAC for MD5 and SHA-1 only,
  and the server must not need OpenSSL for its link (Windows has none,
  and the Pi's is loaded only for the link site): FIPS 180-4's SHA-256
  written out here. Strings are bytes (UTF-8): a string goes in as it is.

  Sha256SelfTest checks the published vectors and the link's own (the
  server runs it at its start and speaks link 1 when it fails - a wrong
  hash would make every proof wrong); linktest.lpr in server/ prints the
  same. *)
unit uSha256;

{$mode objfpc}{$H+}
// the hash wraps by design: no overflow or range checks here
{$Q-}{$R-}

interface

{ The SHA-256 of AData's bytes.
  @param(AData  the bytes)
  @returns(the 32 bytes of the hash) }
function Sha256(const AData: string): string;

{ The SHA-256 of AData's bytes as 64 lower-case hex digits.
  @param(AData  the bytes)
  @returns(the hash) }
function Sha256Hex(const AData: string): string;

{ HMAC-SHA256 (RFC 2104) of AData with AKey, both as their bytes.
  @param(AKey  the key)
  @param(AData  the text)
  @returns(64 lower-case hex digits) }
function HmacSha256Hex(const AKey, AData: string): string;

{ Bytes as lower-case hex digits.
  @param(ABytes  the bytes)
  @returns(two digits a byte) }
function BytesToHex(const ABytes: string): string;

{ Checks Sha256 and HmacSha256Hex against FIPS 180-4's and RFC 4231's
  vectors.
  @param(AWhy  the first that failed)
  @returns(True when all are right) }
function Sha256SelfTest(out AWhy: string): Boolean;

implementation

uses
  SysUtils;

type
  { The hash's eight words. }
  TSha256State = array[0..7] of LongWord;

const
  { The round constants (FIPS 180-4, 4.2.2). }
  ROUND_K: array[0..63] of LongWord = (
    $428a2f98, $71374491, $b5c0fbcf, $e9b5dba5, $3956c25b, $59f111f1, $923f82a4, $ab1c5ed5,
    $d807aa98, $12835b01, $243185be, $550c7dc3, $72be5d74, $80deb1fe, $9bdc06a7, $c19bf174,
    $e49b69c1, $efbe4786, $0fc19dc6, $240ca1cc, $2de92c6f, $4a7484aa, $5cb0a9dc, $76f988da,
    $983e5152, $a831c66d, $b00327c8, $bf597fc7, $c6e00bf3, $d5a79147, $06ca6351, $14292967,
    $27b70a85, $2e1b2138, $4d2c6dfc, $53380d13, $650a7354, $766a0abb, $81c2c92e, $92722c85,
    $a2bfe8a1, $a81a664b, $c24b8b70, $c76c51a3, $d192e819, $d6990624, $f40e3585, $106aa070,
    $19a4c116, $1e376c08, $2748774c, $34b0bcb5, $391c0cb3, $4ed8aa4a, $5b9cca4f, $682e6ff3,
    $748f82ee, $78a5636f, $84c87814, $8cc70208, $90befffa, $a4506ceb, $bef9a3f7, $c67178f2);

  { The first hash value (FIPS 180-4, 5.3.3). }
  START_H: TSha256State = (
    $6a09e667, $bb67ae85, $3c6ef372, $a54ff53a, $510e527f, $9b05688c, $1f83d9ab, $5be0cd19);

  { The hex digits. }
  HEX_DIGITS: string = '0123456789abcdef';

{ X turned right by N bits, as 32 bits. }
function Ror32(X: LongWord; N: Integer): LongWord; inline;
begin
  Result := LongWord((X shr N) or LongWord(X shl (32 - N)));
end;

{ One 64-byte block into AH.
  @param(AH  the state)
  @param(ABlock  the block's first byte) }
procedure Compress(var AH: TSha256State; ABlock: PByte);
var
  W: array[0..63] of LongWord;
  A, B, C, D, E, F, G, H, T1, T2, S0, S1: LongWord;
  I: Integer;
begin
  for I := 0 to 15 do
    W[I] := (LongWord(ABlock[I * 4]) shl 24) or (LongWord(ABlock[I * 4 + 1]) shl 16) or
      (LongWord(ABlock[I * 4 + 2]) shl 8) or LongWord(ABlock[I * 4 + 3]);
  for I := 16 to 63 do
  begin
    S0 := Ror32(W[I - 15], 7) xor Ror32(W[I - 15], 18) xor (W[I - 15] shr 3);
    S1 := Ror32(W[I - 2], 17) xor Ror32(W[I - 2], 19) xor (W[I - 2] shr 10);
    W[I] := LongWord(W[I - 16] + S0 + W[I - 7] + S1);
  end;
  A := AH[0];
  B := AH[1];
  C := AH[2];
  D := AH[3];
  E := AH[4];
  F := AH[5];
  G := AH[6];
  H := AH[7];
  for I := 0 to 63 do
  begin
    S1 := Ror32(E, 6) xor Ror32(E, 11) xor Ror32(E, 25);
    T1 := LongWord(H + S1 + LongWord((E and F) xor (LongWord(not E) and G)) + ROUND_K[I] + W[I]);
    S0 := Ror32(A, 2) xor Ror32(A, 13) xor Ror32(A, 22);
    T2 := LongWord(S0 + LongWord((A and B) xor (A and C) xor (B and C)));
    H := G;
    G := F;
    F := E;
    E := LongWord(D + T1);
    D := C;
    C := B;
    B := A;
    A := LongWord(T1 + T2);
  end;
  AH[0] := LongWord(AH[0] + A);
  AH[1] := LongWord(AH[1] + B);
  AH[2] := LongWord(AH[2] + C);
  AH[3] := LongWord(AH[3] + D);
  AH[4] := LongWord(AH[4] + E);
  AH[5] := LongWord(AH[5] + F);
  AH[6] := LongWord(AH[6] + G);
  AH[7] := LongWord(AH[7] + H);
end;

function Sha256(const AData: string): string;
var
  State: TSha256State;
  Msg: string;
  Bits: QWord;
  I, Pad: Integer;
begin
  State := START_H;
  Bits := QWord(Length(AData)) * 8;
  // the message, a 1 bit, zeros to 56 of 64, the length in bits (big end
  // first)
  Pad := 64 - ((Length(AData) + 9) mod 64);
  if Pad = 64 then
    Pad := 0;
  // set before SetLength: FPC hints at a managed variable not yet set
  Msg := '';
  SetLength(Msg, Length(AData) + 9 + Pad);
  if Length(AData) > 0 then
    Move(AData[1], Msg[1], Length(AData));
  Msg[Length(AData) + 1] := #$80;
  for I := Length(AData) + 2 to Length(Msg) - 8 do
    Msg[I] := #0;
  for I := 0 to 7 do
    Msg[Length(Msg) - I] := Chr(Byte((Bits shr (I * 8)) and $FF));
  I := 1;
  while I <= Length(Msg) do
  begin
    Compress(State, PByte(@Msg[I]));
    Inc(I, 64);
  end;
  Result := '';
  SetLength(Result, 32);
  for I := 0 to 7 do
  begin
    Result[I * 4 + 1] := Chr(Byte((State[I] shr 24) and $FF));
    Result[I * 4 + 2] := Chr(Byte((State[I] shr 16) and $FF));
    Result[I * 4 + 3] := Chr(Byte((State[I] shr 8) and $FF));
    Result[I * 4 + 4] := Chr(Byte(State[I] and $FF));
  end;
end;

function BytesToHex(const ABytes: string): string;
var
  I: Integer;
begin
  Result := '';
  SetLength(Result, Length(ABytes) * 2);
  for I := 1 to Length(ABytes) do
  begin
    Result[I * 2 - 1] := HEX_DIGITS[(Ord(ABytes[I]) shr 4) + 1];
    Result[I * 2] := HEX_DIGITS[(Ord(ABytes[I]) and $0F) + 1];
  end;
end;

function Sha256Hex(const AData: string): string;
begin
  Result := BytesToHex(Sha256(AData));
end;

function HmacSha256Hex(const AKey, AData: string): string;
var
  Key, Inner, Outer: string;
  I: Integer;
begin
  // a key longer than the block is hashed first; then padded with zeros
  Key := AKey;
  if Length(Key) > 64 then
    Key := Sha256(Key);
  Inner := '';
  Outer := '';
  SetLength(Inner, 64);
  SetLength(Outer, 64);
  for I := 1 to 64 do
  begin
    if I <= Length(Key) then
    begin
      Inner[I] := Chr(Ord(Key[I]) xor $36);
      Outer[I] := Chr(Ord(Key[I]) xor $5C);
    end
    else
    begin
      Inner[I] := Chr($36);
      Outer[I] := Chr($5C);
    end;
  end;
  Result := BytesToHex(Sha256(Outer + Sha256(Inner + AData)));
end;

function Sha256SelfTest(out AWhy: string): Boolean;

  { Whether AGot is AWant; AWhy names AWhat when not. }
  function Same(const AWhat, AGot, AWant: string): Boolean;
  begin
    Result := AGot = AWant;
    if not Result then
      AWhy := Format('%s: %s, not %s', [AWhat, AGot, AWant]);
  end;

begin
  AWhy := '';
  Result :=
    Same('SHA-256 of ""', Sha256Hex(''),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855') and
    Same('SHA-256 of "abc"', Sha256Hex('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad') and
    Same('SHA-256 of two blocks', Sha256Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1') and
    Same('HMAC-SHA256, RFC 4231 case 2', HmacSha256Hex('Jefe', 'what do ya want for nothing?'),
      '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843') and
    Same('HMAC-SHA256, RFC 4231 case 6 (a key of 131 bytes)', HmacSha256Hex(StringOfChar(#$AA, 131),
      'Test Using Larger Than Block-Size Key - Hash Key First'),
      '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54');
end;

end.
