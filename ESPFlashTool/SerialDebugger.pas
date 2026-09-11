unit SerialDebugger;

interface

uses
  System.SysUtils, System.Classes, Winapi.Windows, System.SyncObjs,
  System.Generics.Collections;

type
  TSerialEncoding = (seUTF8, seGBK, seASCII, seUTF16LE, seUTF16BE);
  TLineEnding = (leNone, leCR, leLF, leCRLF);
  TDisplayMode = (dmText, dmHex, dmMixed);
  TDataDirection = (ddReceive, ddSend);
  TSerialFlowControl = (sfNone, sfRTSCTS, sfXONXOFF);

  TSerialDataEvent = procedure(const Data: TBytes; Direction: TDataDirection; TimestampUS: Int64) of object;
  TSerialErrorEvent = procedure(const ErrorMsg: string) of object;

  TSerialDebuggerCore = class(TThread)
  private
    FPortName: string;
    FBaudRate: Integer;
    FDataBits: Integer;
    FStopBits: Integer;
    FParity: Integer;
    FHandle: THandle;
    FConnected: Boolean;
    FThreadStarted: Boolean;
    FOnData: TSerialDataEvent;
    FOnError: TSerialErrorEvent;
    FOnConnected: TNotifyEvent;
    FOnDisconnected: TNotifyEvent;
    FSendQueue: TThreadList<TBytes>;
    FStopEvent: TEvent;
    FEncoding: TSerialEncoding;
    FLineEnding: TLineEnding;
    FControlQueue: TThreadList<Cardinal>;
    FFlowControl: TSerialFlowControl;
    FInitialDTR, FInitialRTS: Boolean;
    FErrorCount, FModemStatus: Longint;
    FQueuedBytes: Integer;
    FSendGeneration: Integer;
    function GetPendingSendBytes: Integer;
    procedure ProcessControls;
    function GetErrorCount: Integer;
    function GetModemStatus: Longint;
    procedure DoData(const Data: TBytes; Direction: TDataDirection);
    procedure DoError(const Msg: string);
    procedure DoConnected;
    procedure DoDisconnected;
    function OpenPort: Boolean;
    procedure ClosePort;
    procedure ProcessSendQueue;
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    function Connect(const APortName: string; ABaudRate: Integer;
      ADataBits: Integer = 8; AStopBits: Integer = 0; AParity: Integer = 0): Boolean;
    procedure Disconnect;
    procedure SendData(const Data: TBytes); overload;
    procedure SendData(const Text: string); overload;
    procedure SendHex(const HexStr: string);
    procedure SetControlLine(IsDTR, Enabled: Boolean);
    procedure CancelPendingSends;
    property PortName: string read FPortName;
    property FlowControl: TSerialFlowControl read FFlowControl write FFlowControl;
    property InitialDTR: Boolean read FInitialDTR write FInitialDTR;
    property InitialRTS: Boolean read FInitialRTS write FInitialRTS;
    property ErrorCount: Integer read GetErrorCount;
    property PendingSendBytes: Integer read GetPendingSendBytes;
    property ModemStatus: Longint read GetModemStatus;
    function DecodeData(const Data: TBytes): string;
    function EncodeText(const Text: string): TBytes;
    class function BytesToHex(const Data: TBytes; Separator: string = ' '): string;
    class function HexToBytes(const HexStr: string): TBytes;
    property Connected: Boolean read FConnected;
    property Encoding: TSerialEncoding read FEncoding write FEncoding;
    property LineEnding: TLineEnding read FLineEnding write FLineEnding;
    property OnData: TSerialDataEvent read FOnData write FOnData;
    property OnError: TSerialErrorEvent read FOnError write FOnError;
    property OnConnected: TNotifyEvent read FOnConnected write FOnConnected;
    property OnDisconnected: TNotifyEvent read FOnDisconnected write FOnDisconnected;
  end;

  TEncodingHelper = class
  public
    class function GetEncodingName(Enc: TSerialEncoding): string;
    class function GetLineEndingName(LE: TLineEnding): string;
    class function GetLineEndingBytes(LE: TLineEnding): TBytes;
  end;

function SerialTimestampUS: Int64;

implementation

function SerialTimestampUS: Int64;
var Counter, Frequency: Int64;
begin
  QueryPerformanceCounter(Counter);
  QueryPerformanceFrequency(Frequency);
  Result := (Counter div Frequency) * 1000000 +
    ((Counter mod Frequency) * 1000000) div Frequency;
end;

class function TEncodingHelper.GetEncodingName(Enc: TSerialEncoding): string;
begin
  case Enc of
    seUTF8: Result := 'UTF-8';
    seGBK: Result := 'GBK';
    seASCII: Result := 'ASCII';
    seUTF16LE: Result := 'UTF-16 LE';
    seUTF16BE: Result := 'UTF-16 BE';
  else
    Result := 'Unknown';
  end;
end;

class function TEncodingHelper.GetLineEndingName(LE: TLineEnding): string;
begin
  case LE of
    leNone: Result := 'None';
    leCR: Result := 'CR (\r)';
    leLF: Result := 'LF (\n)';
    leCRLF: Result := 'CRLF (\r\n)';
  else
    Result := 'Unknown';
  end;
end;

class function TEncodingHelper.GetLineEndingBytes(LE: TLineEnding): TBytes;
begin
  case LE of
    leNone: Result := [];
    leCR: Result := [$0D];
    leLF: Result := [$0A];
    leCRLF: Result := [$0D, $0A];
  else
    Result := [];
  end;
end;

constructor TSerialDebuggerCore.Create;
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FHandle := INVALID_HANDLE_VALUE;
  FConnected := False;
  FThreadStarted := False;
  FSendQueue := TThreadList<TBytes>.Create;
  FControlQueue := TThreadList<Cardinal>.Create;
  FModemStatus := -1;
  FStopEvent := TEvent.Create(nil, True, False, '');
  FEncoding := seUTF8;
  FLineEnding := leCRLF;
  FBaudRate := 115200;
  FDataBits := 8;
  FStopBits := 0;
  FParity := 0;
end;

destructor TSerialDebuggerCore.Destroy;
begin
  Disconnect;
  TThread.RemoveQueuedEvents(Self);
  FControlQueue.Free;
  FSendQueue.Free;
  FStopEvent.Free;
  inherited;
end;

function TSerialDebuggerCore.Connect(const APortName: string; ABaudRate: Integer;
  ADataBits: Integer; AStopBits: Integer; AParity: Integer): Boolean;
begin
  Result := False;

  if FConnected then
    Disconnect;

  if FThreadStarted then
  begin
    DoError('Serial core instance cannot be reused after disconnect');
    Exit;
  end;

  FPortName := APortName;
  FBaudRate := ABaudRate;
  FDataBits := ADataBits;
  FStopBits := AStopBits;
  FParity := AParity;

  FStopEvent.ResetEvent;
  FThreadStarted := True;
  Start;
  Result := True;
end;

procedure TSerialDebuggerCore.Disconnect;
begin
  if not FThreadStarted then
  begin
    ClosePort;
    Exit;
  end;

  FStopEvent.SetEvent;
  Terminate;
  CancelPendingSends;

  if (not Finished) and (GetCurrentThreadId <> ThreadID) then
    WaitFor;

  ClosePort;
end;

function TSerialDebuggerCore.OpenPort: Boolean;
var
  DCB: TDCB;
  Timeouts: TCommTimeouts;
  PortPath: string;
begin
  Result := False;
  FillChar(Timeouts, SizeOf(Timeouts), 0);

  if Pos('\\', FPortName) = 0 then
    PortPath := '\\.\' + FPortName
  else
    PortPath := FPortName;

  FHandle := CreateFile(PChar(PortPath), GENERIC_READ or GENERIC_WRITE,
    0, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);

  if FHandle = INVALID_HANDLE_VALUE then
  begin
    DoError('Cannot open port: ' + FPortName + ' (Error: ' + IntToStr(GetLastError) + ')');
    Exit;
  end;

  FillChar(DCB, SizeOf(DCB), 0);
  DCB.DCBlength := SizeOf(DCB);

  if not GetCommState(FHandle, DCB) then
  begin
    DoError('GetCommState failed (Error: ' + IntToStr(GetLastError) + ')');
    ClosePort;
    Exit;
  end;

  DCB.BaudRate := FBaudRate;
  DCB.ByteSize := FDataBits;
  DCB.StopBits := FStopBits;
  DCB.Parity := FParity;
  DCB.Flags := 1;
  if FInitialDTR then DCB.Flags := DCB.Flags or $10;
  if FInitialRTS then DCB.Flags := DCB.Flags or $1000;
  if FFlowControl = sfRTSCTS then
    DCB.Flags := (DCB.Flags and not $3000) or $2004;
  if FFlowControl = sfXONXOFF then DCB.Flags := DCB.Flags or $300;
  DCB.XonChar := #17;
  DCB.XoffChar := #19;
  DCB.XonLim := 256;
  DCB.XoffLim := 256;
  if FParity <> NOPARITY then
    DCB.Flags := DCB.Flags or 2;

  if not SetCommState(FHandle, DCB) then
  begin
    DoError('SetCommState failed (Error: ' + IntToStr(GetLastError) + ')');
    ClosePort;
    Exit;
  end;

  Timeouts.ReadIntervalTimeout := 20;
  Timeouts.ReadTotalTimeoutMultiplier := 0;
  Timeouts.ReadTotalTimeoutConstant := 20;
  Timeouts.WriteTotalTimeoutMultiplier := 0;
  Timeouts.WriteTotalTimeoutConstant := 1000;

  if not SetCommTimeouts(FHandle, Timeouts) then
  begin
    DoError('SetCommTimeouts failed (Error: ' + IntToStr(GetLastError) + ')');
    ClosePort;
    Exit;
  end;

  SetupComm(FHandle, 65536, 4096);
  PurgeComm(FHandle, PURGE_RXCLEAR or PURGE_TXCLEAR);

  FConnected := True;
  Result := True;
end;

procedure TSerialDebuggerCore.ClosePort;
begin
  if FHandle <> INVALID_HANDLE_VALUE then
  begin
    CloseHandle(FHandle);
    FHandle := INVALID_HANDLE_VALUE;
  end;
  FConnected := False;
end;

procedure TSerialDebuggerCore.Execute;
var
  Buffer: array[0..4095] of Byte;
  BytesRead, BytesToRead, Errors, Modem: DWORD;
  Stat: TComStat;
  Data: TBytes;
  LastPoll: UInt64;
begin
  LastPoll := 0;
  try
    if not OpenPort then Exit;
    TThread.Queue(Self, DoConnected);
    while not Terminated do
    begin
      if FStopEvent.WaitFor(0) = wrSignaled then Break;
      ProcessControls;
      ProcessSendQueue;
      if Terminated then Break;
      FillChar(Stat, SizeOf(Stat), 0);
      Errors := 0;
      if not ClearCommError(FHandle, Errors, @Stat) then
      begin
        DoError('ClearCommError: ' + SysErrorMessage(GetLastError));
        Break;
      end;
      if Errors <> 0 then DoError('UART error flags: 0x' + IntToHex(Errors, 8));
      if GetTickCount64 - LastPoll >= 250 then
      begin
        if GetCommModemStatus(FHandle, Modem) then
          InterlockedExchange(FModemStatus, Longint(Modem))
        else InterlockedExchange(FModemStatus, -1);
        LastPoll := GetTickCount64;
      end;
      BytesToRead := Stat.cbInQue;
      if BytesToRead = 0 then
      begin FStopEvent.WaitFor(2); Continue; end;
      if BytesToRead > SizeOf(Buffer) then BytesToRead := SizeOf(Buffer);
      if not ReadFile(FHandle, Buffer, BytesToRead, BytesRead, nil) then
      begin DoError('Read: ' + SysErrorMessage(GetLastError)); Break; end;
      if BytesRead > 0 then
      begin
        SetLength(Data, BytesRead);
        Move(Buffer[0], Data[0], BytesRead);
        DoData(Data, ddReceive);
      end;
    end;
  finally
    ClosePort;
    TThread.Queue(Self, DoDisconnected);
  end;
end;

procedure TSerialDebuggerCore.ProcessSendQueue;
var
  List: TList<TBytes>;
  Data: TBytes;
  BytesWritten: DWORD;
  Generation: Integer;
  Success: Boolean;
begin
  List := FSendQueue.LockList;
  try
    if List.Count = 0 then Exit;
    Data := List[0];
    List.Delete(0);
    Dec(FQueuedBytes, Length(Data));
    Generation := FSendGeneration;
  finally FSendQueue.UnlockList; end;
  if Terminated then Exit;
  BytesWritten := 0;
  Success := WriteFile(FHandle, Data[0], Length(Data), BytesWritten, nil);
  if BytesWritten > 0 then DoData(Copy(Data, 0, BytesWritten), ddSend);
  if not Success then
  begin
    DoError('Write: ' + SysErrorMessage(GetLastError)); Terminate; Exit;
  end;
  if BytesWritten = 0 then
  begin DoError('Write timeout: no bytes transmitted'); Terminate; Exit; end;
  if BytesWritten < DWORD(Length(Data)) then
  begin
    List := FSendQueue.LockList;
    try
      if Generation = FSendGeneration then
      begin
        Data := Copy(Data, BytesWritten, Length(Data) - Integer(BytesWritten));
        List.Insert(0, Data); Inc(FQueuedBytes, Length(Data));
      end;
    finally FSendQueue.UnlockList; end;
  end;
end;

procedure TSerialDebuggerCore.SendData(const Data: TBytes);
var List: TList<TBytes>; Offset, Count: Integer;
begin
  if not FConnected or Terminated then
    raise EInvalidOpException.Create('Serial port is not connected');
  if Length(Data) = 0 then Exit;
  List := FSendQueue.LockList;
  try
    if Length(Data) > 8 * 1024 * 1024 - FQueuedBytes then
      raise EInvalidOpException.Create('Serial send queue exceeds 8 MiB');
    Offset := 0;
    // Small writes let the receive path run between transmission slices.
    while Offset < Length(Data) do
    begin
      Count := Length(Data) - Offset;
      if Count > 128 then Count := 128;
      List.Add(Copy(Data, Offset, Count));
      Inc(Offset, Count);
    end;
    Inc(FQueuedBytes, Length(Data));
  finally FSendQueue.UnlockList; end;
end;

procedure TSerialDebuggerCore.CancelPendingSends;
var List: TList<TBytes>;
begin
  List := FSendQueue.LockList;
  try
    List.Clear; FQueuedBytes := 0; Inc(FSendGeneration);
  finally FSendQueue.UnlockList; end;
end;

function TSerialDebuggerCore.GetPendingSendBytes: Integer;
begin
  FSendQueue.LockList;
  try Result := FQueuedBytes; finally FSendQueue.UnlockList; end;
end;

procedure TSerialDebuggerCore.SetControlLine(IsDTR, Enabled: Boolean);
var List: TList<Cardinal>; Code: Cardinal;
begin
  if not FConnected then Exit;
  if not IsDTR and (FFlowControl = sfRTSCTS) then
    raise EInvalidOpException.Create('RTS is managed by hardware flow control');
  if IsDTR then
  begin if Enabled then Code := SETDTR else Code := CLRDTR; end
  else
    if Enabled then Code := SETRTS else Code := CLRRTS;
  List := FControlQueue.LockList;
  try List.Add(Code); finally FControlQueue.UnlockList; end;
end;

procedure TSerialDebuggerCore.ProcessControls;
var List: TList<Cardinal>; Code: Cardinal;
begin
  List := FControlQueue.LockList;
  try
    for Code in List do
      if not EscapeCommFunction(FHandle, Code) then
        DoError('Control line: ' + SysErrorMessage(GetLastError));
    List.Clear;
  finally FControlQueue.UnlockList; end;
end;

function TSerialDebuggerCore.GetErrorCount: Integer;
begin Result := InterlockedCompareExchange(FErrorCount, 0, 0); end;

function TSerialDebuggerCore.GetModemStatus: Longint;
begin Result := InterlockedCompareExchange(FModemStatus, 0, 0); end;

procedure TSerialDebuggerCore.SendData(const Text: string);
var
  Data: TBytes;
  LineEndBytes: TBytes;
  SendBytes: TBytes;
begin
  Data := EncodeText(Text);
  LineEndBytes := TEncodingHelper.GetLineEndingBytes(FLineEnding);
  SetLength(SendBytes, Length(Data) + Length(LineEndBytes));
  if Length(Data) > 0 then
    Move(Data[0], SendBytes[0], Length(Data));
  if Length(LineEndBytes) > 0 then
    Move(LineEndBytes[0], SendBytes[Length(Data)], Length(LineEndBytes));
  SendData(SendBytes);
end;

procedure TSerialDebuggerCore.SendHex(const HexStr: string);
var
  Data: TBytes;
begin
  if not FConnected then
    Exit;

  Data := HexToBytes(HexStr);
  if Length(Data) > 0 then
    SendData(Data);
end;

function TSerialDebuggerCore.DecodeData(const Data: TBytes): string;
var
  Enc: TEncoding;
  NeedFree: Boolean;
begin
  Result := '';
  if Length(Data) = 0 then
    Exit;

  NeedFree := False;
  case FEncoding of
    seUTF8:
      Enc := TEncoding.UTF8;
    seGBK:
      begin
        Enc := TEncoding.GetEncoding(936);
        NeedFree := True;
      end;
    seASCII:
      Enc := TEncoding.ASCII;
    seUTF16LE:
      Enc := TEncoding.Unicode;
    seUTF16BE:
      Enc := TEncoding.BigEndianUnicode;
  else
    Enc := TEncoding.Default;
  end;

  try
    try
      Result := Enc.GetString(Data);
    except
      Result := '[HEX] ' + BytesToHex(Data);
    end;
  finally
    if NeedFree then
      Enc.Free;
  end;
end;

function TSerialDebuggerCore.EncodeText(const Text: string): TBytes;
var
  Enc: TEncoding;
  NeedFree: Boolean;
begin
  NeedFree := False;
  case FEncoding of
    seUTF8:
      Enc := TEncoding.UTF8;
    seGBK:
      begin
        Enc := TEncoding.GetEncoding(936);
        NeedFree := True;
      end;
    seASCII:
      Enc := TEncoding.ASCII;
    seUTF16LE:
      Enc := TEncoding.Unicode;
    seUTF16BE:
      Enc := TEncoding.BigEndianUnicode;
  else
    Enc := TEncoding.Default;
  end;

  try
    Result := Enc.GetBytes(Text);
  finally
    if NeedFree then
      Enc.Free;
  end;
end;

class function TSerialDebuggerCore.BytesToHex(const Data: TBytes; Separator: string): string;
var
  I: Integer;
  SB: TStringBuilder;
begin
  if Length(Data) = 0 then
    Exit('');

  SB := TStringBuilder.Create;
  try
    for I := 0 to High(Data) do
    begin
      if I > 0 then
        SB.Append(Separator);
      SB.Append(IntToHex(Data[I], 2));
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

class function TSerialDebuggerCore.HexToBytes(const HexStr: string): TBytes;
var S: string; I: Integer; Ch: Char;
begin
  S := '';
  for Ch in HexStr do
    if CharInSet(Ch, ['0'..'9', 'A'..'F', 'a'..'f']) then S := S + Ch
    else if not CharInSet(Ch, [' ', #9, #10, #13, ',', ':', '-']) then
      raise EConvertError.Create('Invalid HEX character: ' + Ch);
  if Odd(Length(S)) then raise EConvertError.Create('HEX requires two digits per byte');
  SetLength(Result, Length(S) div 2);
  for I := 0 to High(Result) do
    Result[I] := StrToInt('$' + Copy(S, I * 2 + 1, 2));
end;

procedure TSerialDebuggerCore.DoData(const Data: TBytes; Direction: TDataDirection);
var
  LocalData: TBytes;
  LocalDir: TDataDirection;
  Stamp: Int64;
begin
  LocalData := Copy(Data);
  LocalDir := Direction;
  Stamp := SerialTimestampUS;
  TThread.Queue(Self,
    procedure
    begin
      if Assigned(FOnData) then
        FOnData(LocalData, LocalDir, Stamp);
    end);
end;

procedure TSerialDebuggerCore.DoError(const Msg: string);
var
  LocalMsg: string;
begin
  InterlockedIncrement(FErrorCount);
  LocalMsg := Msg;
  TThread.Queue(Self,
    procedure
    begin
      if Assigned(FOnError) then
        FOnError(LocalMsg);
    end);
end;

procedure TSerialDebuggerCore.DoConnected;
begin
  if Assigned(FOnConnected) then
    FOnConnected(Self);
end;

procedure TSerialDebuggerCore.DoDisconnected;
begin
  if Assigned(FOnDisconnected) then
    FOnDisconnected(Self);
end;

end.
