(* HTTPS on macOS by the system's own NSURLSession (Foundation) - the
  link site's calls there (delivery 37), as WinHTTP is on Windows: the
  certificate is checked by macOS against the system's trust store, the
  name against the host; TLS, proxies and the like are the system's.

  Only Foundation is linked: a launchd daemon must not link AppKit (or
  CoreGraphics and the like that FPC's Foundation unit brings), so the few
  classes used are declared here, in the implementation, over FPC's own
  objcbase (NSObject).

  NSURLSession answers by a block on a thread of its own (GCD's, not Free
  Pascal's): the block keeps the answer's objects (retained) and sets an
  event - no string, no exception, no memory of Free Pascal's heap there.
  The caller waits for it. A call that has had no answer when its time is
  up is cancelled; its context is left behind should the block still come
  (a few bytes, once). *)
unit uMacHttps;

{$mode objfpc}{$H+}
{$modeswitch objectivec1}
{$modeswitch cblocks}

interface

{ POSTs ABody to AUrl with the given Content-Type and User-Agent, ATimeoutMs
  for the connection and as long again for the answer; the answer read to
  AMost bytes.
  @returns(True when the server answered (AStatus its HTTP status, AAnswer
    its body); False when not: AError the system's words, ANotTrusted when
    it was the certificate (or the secure connection)) }
function MacHttpsPost(const AUrl, AAgent, AContentType, ABody: string; ATimeoutMs, AMost: Integer;
  out AStatus: Integer; out AAnswer, AError: string; out ANotTrusted: Boolean): Boolean;

implementation

uses
  // objcbase (NSObject) comes by itself with the objectivec1 modeswitch
  SysUtils, ctypes;

{$linkframework Foundation}

type
  { Seconds, as a double. }
  NSTimeInterval = cdouble;

  { NSString: made from UTF-8, read as UTF-8. }
  NSString = objcclass external (NSObject)
  public
    { A new string (autoreleased) of a C string in UTF-8; nil when it is
      not UTF-8. }
    class function stringWithUTF8String(AText: PChar): NSString; message 'stringWithUTF8String:';
    { Its UTF-8 (lives as long as the string). }
    function UTF8String: PChar; message 'UTF8String';
  end;

  { NSData: bytes. }
  NSData = objcclass external (NSObject)
  public
    { A new data object (autoreleased) with a copy of the bytes. }
    class function dataWithBytes_length(ABytes: Pointer; ALength: NSUInteger): NSData; message 'dataWithBytes:length:';
    { Its bytes. }
    function bytes: Pointer; message 'bytes';
    { How many. }
    function length: NSUInteger; message 'length';
  end;

  { NSURL. }
  NSURL = objcclass external (NSObject)
  public
    { The address of a string (autoreleased); nil when it is none. }
    class function URLWithString(AText: NSString): NSURL; message 'URLWithString:';
  end;

  { NSMutableURLRequest (its NSURLRequest above it is not needed here). }
  NSMutableURLRequest = objcclass external (NSObject)
  public
    { A new GET request of the address (autoreleased). }
    class function requestWithURL(AUrl: NSURL): NSMutableURLRequest; message 'requestWithURL:';
    { The method ("POST"). }
    procedure setHTTPMethod(AMethod: NSString); message 'setHTTPMethod:';
    { A header. }
    procedure setValue_forHTTPHeaderField(AValue: NSString; AField: NSString); message 'setValue:forHTTPHeaderField:';
    { The body. }
    procedure setHTTPBody(ABody: NSData); message 'setHTTPBody:';
    { How long it may wait without a byte (seconds). }
    procedure setTimeoutInterval(ASeconds: NSTimeInterval); message 'setTimeoutInterval:';
  end;

  { NSURLResponse. }
  NSURLResponse = objcclass external (NSObject)
  end;

  { NSHTTPURLResponse: an answer over HTTP. }
  NSHTTPURLResponse = objcclass external (NSURLResponse)
  public
    { The HTTP status. }
    function statusCode: NSInteger; message 'statusCode';
  end;

  { NSError. }
  NSError = objcclass external (NSObject)
  public
    { "NSURLErrorDomain" and the like. }
    function domain: NSString; message 'domain';
    { The code in its domain. }
    function code: NSInteger; message 'code';
    { In words. }
    function localizedDescription: NSString; message 'localizedDescription';
  end;

  { NSURLSessionConfiguration. }
  NSURLSessionConfiguration = objcclass external (NSObject)
  public
    { No cache, no cookies, nothing kept on disk (autoreleased). }
    class function ephemeralSessionConfiguration: NSURLSessionConfiguration;
      message 'ephemeralSessionConfiguration';
    { How long a request may wait without a byte (seconds). }
    procedure setTimeoutIntervalForRequest(ASeconds: NSTimeInterval); message 'setTimeoutIntervalForRequest:';
    { How long a request may take in all (seconds). }
    procedure setTimeoutIntervalForResource(ASeconds: NSTimeInterval); message 'setTimeoutIntervalForResource:';
  end;

  { NSURLSessionDataTask. }
  NSURLSessionDataTask = objcclass external (NSObject)
  public
    { Starts it. }
    procedure resume; message 'resume';
    { Stops it: its block comes with NSURLErrorCancelled. }
    procedure cancel; message 'cancel';
  end;

  { The block a data task answers with (on a thread of the system's). }
  TMacDataDone = reference to procedure(AData: NSData; AResponse: NSURLResponse; AError: NSError); cdecl; cblock;

  { NSURLSession. }
  NSURLSession = objcclass external (NSObject)
  public
    { A session of the configuration (autoreleased). }
    class function sessionWithConfiguration(AConfiguration: NSURLSessionConfiguration): NSURLSession;
      message 'sessionWithConfiguration:';
    { A task for the request, answering by the block (not started). }
    function dataTaskWithRequest_completionHandler(ARequest: NSMutableURLRequest;
      ADone: TMacDataDone): NSURLSessionDataTask; message 'dataTaskWithRequest:completionHandler:';
    { No new tasks; the session goes when its tasks have ended. }
    procedure finishTasksAndInvalidate; message 'finishTasksAndInvalidate';
  end;

  { NSAutoreleasePool: what was autoreleased on this thread goes with it. }
  NSAutoreleasePool = objcclass external (NSObject)
  public
    { Releases it and what it holds. }
    procedure drain; message 'drain';
  end;

  { One call: what the block left, and the event it set. }
  TMacCall = class
  private
    { Set by the block. }
    FReady: PRTLEvent;
    { 1 once the block has come. }
    FCame: LongInt;
    { The answer's body (retained; nil = none). }
    FData: NSData;
    { What went wrong (retained; nil = nothing). }
    FError: NSError;
    { The HTTP status (0 = none). }
    FStatus: NSInteger;
  public
    { The event made. }
    constructor Create;
    { The event freed, and what the block retained released. }
    destructor Destroy; override;
    { The block: on the system's thread - objects retained, numbers kept,
      the event set; nothing else. }
    procedure Done(AData: NSData; AResponse: NSURLResponse; AError: NSError); cdecl;
    { Waits AMilliseconds at most: True when the block has come. }
    function Wait(AMilliseconds: Integer): Boolean;
  end;

const
  { NSURLErrorDomain. }
  URL_ERROR_DOMAIN = 'NSURLErrorDomain';
  { NSURLErrorClientCertificateRequired .. NSURLErrorSecureConnectionFailed:
    the secure connection or the certificate. }
  URL_ERROR_TRUST_FIRST = -1206;
  { See URL_ERROR_TRUST_FIRST. }
  URL_ERROR_TRUST_LAST = -1200;
  { NSURLErrorAppTransportSecurityRequiresSecureConnection: http where
    macOS wants https. }
  URL_ERROR_ATS = -1022;
  { How long a cancelled call is waited for (ms). }
  CANCEL_WAIT_MS = 5000;

{ An NSString of a Pascal string (autoreleased; nil when it is not UTF-8). }
function NSStr(const AText: string): NSString;
begin
  Result := NSString.stringWithUTF8String(PChar(AText));
end;

{ A Pascal string of an NSString ('' for nil). }
function PasStr(AText: NSString): string;
var
  P: PChar;
begin
  Result := '';
  if AText = nil then
    Exit;
  P := AText.UTF8String;
  if P <> nil then
    Result := string(P);
end;

constructor TMacCall.Create;
begin
  inherited Create;
  FReady := RTLEventCreate;
end;

destructor TMacCall.Destroy;
begin
  if FData <> nil then
    FData.release;
  if FError <> nil then
    FError.release;
  RTLEventDestroy(FReady);
  inherited Destroy;
end;

procedure TMacCall.Done(AData: NSData; AResponse: NSURLResponse; AError: NSError); cdecl;
begin
  // no string, no exception, no Free Pascal heap: a thread of the system's
  if AData <> nil then
    FData := NSData(AData.retain);
  if AError <> nil then
    FError := NSError(AError.retain);
  if (AResponse <> nil) and AResponse.respondsToSelector(objcselector('statusCode')) then
    FStatus := NSHTTPURLResponse(AResponse).statusCode;
  FCame := 1;
  RTLEventSetEvent(FReady);
end;

function TMacCall.Wait(AMilliseconds: Integer): Boolean;
begin
  if FCame = 0 then
    RTLEventWaitFor(FReady, AMilliseconds);
  Result := FCame = 1;
end;

function MacHttpsPost(const AUrl, AAgent, AContentType, ABody: string; ATimeoutMs, AMost: Integer;
  out AStatus: Integer; out AAnswer, AError: string; out ANotTrusted: Boolean): Boolean;
var
  Pool: NSAutoreleasePool;
  Url: NSURL;
  Request: NSMutableURLRequest;
  Configuration: NSURLSessionConfiguration;
  Session: NSURLSession;
  Task: NSURLSessionDataTask;
  Call: TMacCall;
  Block: TMacDataDone;
  Came: Boolean;
  Size: NSUInteger;
  Code: NSInteger;
begin
  Result := False;
  AStatus := 0;
  AAnswer := '';
  AError := '';
  ANotTrusted := False;
  // this thread is Free Pascal's: what the calls below autorelease goes
  // with the pool
  Pool := NSAutoreleasePool(NSAutoreleasePool.alloc.init);
  try
    Url := NSURL.URLWithString(NSStr(AUrl));
    if Url = nil then
    begin
      AError := 'not an address: ' + AUrl;
      Exit;
    end;
    Request := NSMutableURLRequest.requestWithURL(Url);
    Request.setHTTPMethod(NSStr('POST'));
    Request.setValue_forHTTPHeaderField(NSStr(AContentType), NSStr('Content-Type'));
    Request.setValue_forHTTPHeaderField(NSStr(AAgent), NSStr('User-Agent'));
    Request.setTimeoutInterval(ATimeoutMs / 1000);
    Request.setHTTPBody(NSData.dataWithBytes_length(PChar(ABody), Length(ABody)));
    Configuration := NSURLSessionConfiguration.ephemeralSessionConfiguration;
    Configuration.setTimeoutIntervalForRequest(ATimeoutMs / 1000);
    Configuration.setTimeoutIntervalForResource(2 * ATimeoutMs / 1000);
    Session := NSURLSession.sessionWithConfiguration(Configuration);
    Call := TMacCall.Create;
    // the block holds Call; the session copies it
    Block := @Call.Done;
    Task := Session.dataTaskWithRequest_completionHandler(Request, Block);
    if Task = nil then
    begin
      Session.finishTasksAndInvalidate;
      Call.Free;
      AError := 'macOS made no task for the request';
      Exit;
    end;
    Task.resume;
    Came := Call.Wait(2 * ATimeoutMs + CANCEL_WAIT_MS);
    if not Came then
    begin
      Task.cancel;
      Came := Call.Wait(CANCEL_WAIT_MS);
    end;
    Session.finishTasksAndInvalidate;
    if not Came then
    begin
      // the block may still come: Call is left to it
      AError := 'no answer in time';
      Exit;
    end;
    try
      if Call.FError <> nil then
      begin
        Code := Call.FError.code;
        AError := Format('%s (%s %d)', [PasStr(Call.FError.localizedDescription),
          PasStr(Call.FError.domain), Int64(Code)]);
        ANotTrusted := (PasStr(Call.FError.domain) = URL_ERROR_DOMAIN) and
          (((Code >= URL_ERROR_TRUST_FIRST) and (Code <= URL_ERROR_TRUST_LAST)) or (Code = URL_ERROR_ATS));
        Exit;
      end;
      AStatus := Integer(Call.FStatus);
      if Call.FData <> nil then
      begin
        Size := Call.FData.length;
        if Size > NSUInteger(AMost) then
        begin
          AStatus := 0;
          AError := Format('the answer is longer than %d bytes', [AMost]);
          Exit;
        end;
        if Size > 0 then
          SetString(AAnswer, PChar(Call.FData.bytes), Size);
      end;
      Result := AStatus > 0;
      if not Result then
        AError := 'the answer was not HTTP';
    finally
      Call.Free;
    end;
  finally
    Pool.drain;
  end;
end;

end.
