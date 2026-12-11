(* linktest: checks the link's hashes on this machine before the server
  uses them (delivery 26) - SHA-256 and HMAC-SHA256 against FIPS 180-4's
  and RFC 4231's vectors, then the link's own (epubunum's
  notes/Link-protocol.md 12a and 12c). bookmanagerd runs the same check at
  its start and speaks link 1 when it fails.

  Build and run, in server/:
    Windows (PowerShell):  fpc '-Fu..\common' linktest.lpr ; .\linktest.exe
    Linux:                 fpc -Fu../common linktest.lpr && ./linktest
  It prints each hash and "all right", or what failed; its exit code is 0
  when all are right. *)
program linktest;

{$mode objfpc}{$H+}

uses
  SysUtils, uSha256, uLinkCommon;

var
  { Why the first check failed ('' = none did). }
  Why: string;

begin
  WriteLn('SHA-256 of "abc":                  ', Sha256Hex('abc'));
  WriteLn('HMAC-SHA256 ("Jefe", RFC 4231 2):  ', HmacSha256Hex('Jefe', 'what do ya want for nothing?'));
  WriteLn('link 12a test vector (proof):      ', LinkServerProof('0123456789abcdef0123456789abcdef',
    '6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab', '9e8d7c6b-1111-4222-8333-444455556666',
    '00112233445566778899aabbccddeeff', '192.168.1.20:47821'));
  WriteLn('link 12c test vector (token):      ', LinkTicketToken(
    '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff',
    '6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab', '9e8d7c6b-1111-4222-8333-444455556666'));
  WriteLn('admin calls, a sealed value:       ', LinkSeal('0123456789abcdef0123456789abcdef',
    '00112233445566778899aabbccddeeff', 'ffeeddccbbaa99887766554433221100', 'ask.key', 'ABCD-EFGH-JKMN'));
  WriteLn('admin calls, a pinned address:     ', LinkPinTarget('/admin/browse?path=%2Fetc'));
  if LinkSelfTest(Why) then
  begin
    WriteLn('all right - link 2 can be spoken here');
    ExitCode := 0;
  end
  else
  begin
    WriteLn('FAILED: ', Why);
    ExitCode := 1;
  end;
end.
