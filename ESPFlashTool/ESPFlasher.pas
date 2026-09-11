unit ESPFlasher;

interface

uses
  System.Classes, System.SysUtils, Winapi.Windows;

type
  TLogLevel = (llInfo, llWarning, llError, llSuccess, llDebug);
  TLogEvent = procedure(const Msg: string; Level: TLogLevel) of object;
  TProgressEvent = procedure(Progress: Integer; const Status: string) of object;
  TFlashCompleteEvent = procedure(Success: Boolean; const Message: string) of object;

  TESPChipType = (
    ctESP8266,
    ctESP32,
    ctESP32S2,
    ctESP32S3,
    ctESP32C2,
    ctESP32C3,
    ctESP32C5,
    ctESP32C6,
    ctESP32H2,
    ctESP32P4,
    ctAuto
  );

  TFlashMode = (fmQIO, fmQOUT, fmDIO, fmDOUT, fmKeep);
  TFlashSize = (fs1MB, fs2MB, fs4MB, fs8MB, fs16MB, fsDetect, fsKeep);
  TFlashFreq = (ff40M, ff26M, ff20M, ff80M, ffKeep);

  TFlashSettings = record
    ChipType: TESPChipType;
    ComPort: string;
    BaudRate: Integer;
    FirmwarePath: string;
    FlashAddress: string;
    FlashMode: TFlashMode;
    FlashSize: TFlashSize;
    FlashFreq: TFlashFreq;
    EraseFlash: Boolean;
    Verify: Boolean;
    Compress: Boolean;
  end;

  TESPFlasher = class(TThread)
  private
    FSettings: TFlashSettings;
    FEsptoolPath: string;
    FOnLog: TLogEvent;
    FOnProgress: TProgressEvent;
    FOnComplete: TFlashCompleteEvent;
    FLogMsg: string;
    FLogLevel: TLogLevel;
    FProgress: Integer;
    FProgressStatus: string;
    FSuccess: Boolean;
    FCompleteMsg: string;
    FCancelled: Boolean;
    FProcessHandle: THandle;
    FLastProgress: Integer;
    FLastProgressTime: Cardinal;
    FPendingOutput: string;
    procedure SyncLog;
    procedure SyncProgress;
    procedure SyncComplete;
    procedure DoLog(const Msg: string; Level: TLogLevel);
    procedure DoProgress(Progress: Integer; const Status: string);
    procedure ProcessOutputText(const Text: string);
    procedure ProcessOutputLine(const Line: string);
    procedure FlushPendingOutput;
    function ExecuteCommand(const Cmd: string): Boolean;
    function BuildBaseCommand: string;
    function BuildFlashCommand: string;
    function BuildVerifyCommand: string;
    function GetChipName: string;
    function GetFlashModeName: string;
    function GetFlashSizeName: string;
    function GetFlashFreqName: string;
    function StripAnsiCodes(const Value: string): string;
    function TryExtractPercent(const Line: string; out Percent: Integer): Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const Settings: TFlashSettings; const EsptoolPath: string);
    procedure Cancel;
    property OnLog: TLogEvent read FOnLog write FOnLog;
    property OnProgress: TProgressEvent read FOnProgress write FOnProgress;
    property OnComplete: TFlashCompleteEvent read FOnComplete write FOnComplete;
  end;

const
  ChipTypeNames: array[TESPChipType] of string = (
    'ESP8266 / ESP8285',
    'ESP32',
    'ESP32-S2',
    'ESP32-S3',
    'ESP32-C2',
    'ESP32-C3',
    'ESP32-C5',
    'ESP32-C6',
    'ESP32-H2',
    'ESP32-P4',
    'Auto Detect'
  );

  FlashModeNames: array[TFlashMode] of string = ('QIO', 'QOUT', 'DIO', 'DOUT', 'Keep');
  FlashSizeNames: array[TFlashSize] of string = ('1MB', '2MB', '4MB', '8MB', '16MB', 'Detect', 'Keep');
  FlashFreqNames: array[TFlashFreq] of string = ('40MHz', '26MHz', '20MHz', '80MHz', 'Keep');

implementation

constructor TESPFlasher.Create(const Settings: TFlashSettings; const EsptoolPath: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FSettings := Settings;
  FEsptoolPath := EsptoolPath;
  FCancelled := False;
  FProcessHandle := 0;
  FLastProgress := 0;
  FLastProgressTime := 0;
  FPendingOutput := '';
end;

procedure TESPFlasher.Cancel;
begin
  FCancelled := True;
  Terminate;
  if FProcessHandle <> 0 then
    TerminateProcess(FProcessHandle, 1);
end;

procedure TESPFlasher.SyncLog;
begin
  if Assigned(FOnLog) then
    FOnLog(FLogMsg, FLogLevel);
end;

procedure TESPFlasher.SyncProgress;
begin
  if Assigned(FOnProgress) then
    FOnProgress(FProgress, FProgressStatus);
end;

procedure TESPFlasher.SyncComplete;
begin
  if Assigned(FOnComplete) then
    FOnComplete(FSuccess, FCompleteMsg);
end;

procedure TESPFlasher.DoLog(const Msg: string; Level: TLogLevel);
begin
  FLogMsg := Msg;
  FLogLevel := Level;
  Synchronize(SyncLog);
end;

procedure TESPFlasher.DoProgress(Progress: Integer; const Status: string);
var
  CurrentTime: Cardinal;
begin
  if Progress < 0 then
    Progress := 0
  else if Progress > 100 then
    Progress := 100;

  if Progress < FLastProgress then
    Exit;

  CurrentTime := GetTickCount;
  if (Progress = 100) or (CurrentTime - FLastProgressTime >= 50) then
  begin
    FLastProgress := Progress;
    FProgress := Progress;
    FProgressStatus := Status;
    Synchronize(SyncProgress);
    FLastProgressTime := CurrentTime;
  end;
end;

function TESPFlasher.GetChipName: string;
begin
  case FSettings.ChipType of
    ctESP8266: Result := 'esp8266';
    ctESP32: Result := 'esp32';
    ctESP32S2: Result := 'esp32s2';
    ctESP32S3: Result := 'esp32s3';
    ctESP32C2: Result := 'esp32c2';
    ctESP32C3: Result := 'esp32c3';
    ctESP32C5: Result := 'esp32c5';
    ctESP32C6: Result := 'esp32c6';
    ctESP32H2: Result := 'esp32h2';
    ctESP32P4: Result := 'esp32p4';
  else
    Result := '';
  end;
end;

function TESPFlasher.GetFlashModeName: string;
begin
  case FSettings.FlashMode of
    fmQIO: Result := 'qio';
    fmQOUT: Result := 'qout';
    fmDIO: Result := 'dio';
    fmDOUT: Result := 'dout';
  else
    Result := 'keep';
  end;
end;

function TESPFlasher.GetFlashSizeName: string;
begin
  case FSettings.FlashSize of
    fs1MB: Result := '1MB';
    fs2MB: Result := '2MB';
    fs4MB: Result := '4MB';
    fs8MB: Result := '8MB';
    fs16MB: Result := '16MB';
    fsDetect: Result := 'detect';
  else
    Result := 'keep';
  end;
end;

function TESPFlasher.GetFlashFreqName: string;
begin
  case FSettings.FlashFreq of
    ff40M: Result := '40m';
    ff26M: Result := '26m';
    ff20M: Result := '20m';
    ff80M: Result := '80m';
  else
    Result := 'keep';
  end;
end;

function TESPFlasher.BuildBaseCommand: string;
var
  ChipName: string;
begin
  Result := Format('"%s" --port "%s" --baud %d', [FEsptoolPath, FSettings.ComPort, FSettings.BaudRate]);
  ChipName := GetChipName;
  if ChipName <> '' then
    Result := Result + ' --chip ' + ChipName;
end;

function TESPFlasher.BuildFlashCommand: string;
begin
  Result := BuildBaseCommand;
  if FSettings.EraseFlash then
  begin
    Result := Result + ' erase-flash';
    Exit;
  end;

  Result := Result + ' write-flash';
  Result := Result + ' --flash-mode ' + GetFlashModeName;
  Result := Result + ' --flash-size ' + GetFlashSizeName;
  Result := Result + ' --flash-freq ' + GetFlashFreqName;
  if FSettings.Compress then
    Result := Result + ' --compress';
  Result := Result + Format(' %s "%s"', [FSettings.FlashAddress, FSettings.FirmwarePath]);
end;

function TESPFlasher.BuildVerifyCommand: string;
begin
  Result := BuildBaseCommand;
  Result := Result + ' verify-flash --diff';
  Result := Result + ' --flash-mode ' + GetFlashModeName;
  Result := Result + ' --flash-size ' + GetFlashSizeName;
  Result := Result + ' --flash-freq ' + GetFlashFreqName;
  Result := Result + Format(' %s "%s"', [FSettings.FlashAddress, FSettings.FirmwarePath]);
end;

function TESPFlasher.StripAnsiCodes(const Value: string): string;
var
  I: Integer;
begin
  Result := '';
  I := 1;
  while I <= Length(Value) do
  begin
    if Value[I] = #27 then
    begin
      Inc(I);
      if (I <= Length(Value)) and (Value[I] = '[') then
      begin
        Inc(I);
        while (I <= Length(Value)) and not CharInSet(Value[I], ['A'..'Z', 'a'..'z']) do
          Inc(I);
        if I <= Length(Value) then
          Inc(I);
      end;
      Continue;
    end;
    Result := Result + Value[I];
    Inc(I);
  end;
end;

function TESPFlasher.TryExtractPercent(const Line: string; out Percent: Integer): Boolean;
var
  FormatSettings: TFormatSettings;
  PercentPos: Integer;
  StartPos: Integer;
  ValueStr: string;
  PercentValue: Double;
begin
  Result := False;
  Percent := 0;

  PercentPos := Pos('%', Line);
  if PercentPos <= 1 then
    Exit;

  StartPos := PercentPos - 1;
  while (StartPos > 0) and (Line[StartPos] = ' ') do
    Dec(StartPos);
  while (StartPos > 0) and CharInSet(Line[StartPos], ['0'..'9', '.']) do
    Dec(StartPos);
  Inc(StartPos);

  ValueStr := Trim(Copy(Line, StartPos, PercentPos - StartPos));
  if ValueStr = '' then
    Exit;

  FormatSettings := TFormatSettings.Create;
  FormatSettings.DecimalSeparator := '.';
  if not TryStrToFloat(ValueStr, PercentValue, FormatSettings) then
    Exit;

  Percent := Round(PercentValue);
  Result := (Percent >= 0) and (Percent <= 100);
end;

procedure TESPFlasher.ProcessOutputLine(const Line: string);
var
  CleanLine: string;
  LowerLine: string;
  Percent: Integer;
  LogLevel: TLogLevel;
begin
  CleanLine := Trim(StripAnsiCodes(Line));
  if CleanLine = '' then
    Exit;

  LowerLine := LowerCase(CleanLine);
  LogLevel := llInfo;

  if (Pos('warning', LowerLine) = 1) or (Pos('warning:', LowerLine) > 0) then
    LogLevel := llWarning
  else if (Pos('error', LowerLine) = 1) or (Pos('fatal', LowerLine) = 1) or
    (Pos('failed', LowerLine) > 0) then
    LogLevel := llError
  else if (Pos('verified', LowerLine) > 0) or (Pos('hard resetting', LowerLine) > 0) then
    LogLevel := llSuccess;

  DoLog(CleanLine, LogLevel);

  if TryExtractPercent(CleanLine, Percent) then
  begin
    DoProgress(Percent, IntToStr(Percent) + '%');
    Exit;
  end;

  if Pos('connecting', LowerLine) > 0 then
    DoProgress(1, 'Connecting...')
  else if (Pos('detecting chip', LowerLine) > 0) or (Pos('chip is', LowerLine) > 0) then
    DoProgress(2, 'Detecting chip...')
  else if Pos('changing baud rate', LowerLine) > 0 then
    DoProgress(5, 'Switching baud...')
  else if Pos('erase', LowerLine) > 0 then
    DoProgress(10, 'Erasing...')
  else if (Pos('write', LowerLine) > 0) or (Pos('flash will be erased', LowerLine) > 0) then
    DoProgress(15, 'Writing...')
  else if (Pos('verify', LowerLine) > 0) or (Pos('hash of data verified', LowerLine) > 0) then
    DoProgress(99, 'Verifying...')
  else if Pos('hard resetting', LowerLine) > 0 then
    DoProgress(100, 'Done');
end;

procedure TESPFlasher.ProcessOutputText(const Text: string);
var
  BreakPos: Integer;
  DelimLen: Integer;
  Line: string;
begin
  FPendingOutput := FPendingOutput + Text;
  while True do
  begin
    BreakPos := 0;
    DelimLen := 0;

    while BreakPos < Length(FPendingOutput) do
    begin
      Inc(BreakPos);
      if CharInSet(FPendingOutput[BreakPos], [#10, #13]) then
      begin
        DelimLen := 1;
        if (BreakPos < Length(FPendingOutput)) and
          (FPendingOutput[BreakPos + 1] <> FPendingOutput[BreakPos]) and
          CharInSet(FPendingOutput[BreakPos + 1], [#10, #13]) then
          DelimLen := 2;
        Break;
      end;
    end;

    if DelimLen = 0 then
      Break;

    Line := Copy(FPendingOutput, 1, BreakPos - 1);
    Delete(FPendingOutput, 1, BreakPos + DelimLen - 1);
    ProcessOutputLine(Line);
  end;
end;

procedure TESPFlasher.FlushPendingOutput;
begin
  if Trim(FPendingOutput) <> '' then
    ProcessOutputLine(FPendingOutput);
  FPendingOutput := '';
end;

function TESPFlasher.ExecuteCommand(const Cmd: string): Boolean;
var
  SA: TSecurityAttributes;
  SI: TStartupInfo;
  PI: TProcessInformation;
  ReadPipe: THandle;
  WritePipe: THandle;
  Buffer: array[0..4095] of AnsiChar;
  BytesRead: DWORD;
  BytesAvailable: DWORD;
  ExitCode: DWORD;
  WaitResult: DWORD;
  Chunk: AnsiString;
begin
  Result := False;
  ReadPipe := 0;
  WritePipe := 0;
  ZeroMemory(@PI, SizeOf(PI));

  SA.nLength := SizeOf(SA);
  SA.bInheritHandle := True;
  SA.lpSecurityDescriptor := nil;

  if not CreatePipe(ReadPipe, WritePipe, @SA, 0) then
  begin
    DoLog('CreatePipe failed: ' + SysErrorMessage(GetLastError), llError);
    Exit;
  end;

  try
    SetHandleInformation(ReadPipe, HANDLE_FLAG_INHERIT, 0);

    ZeroMemory(@SI, SizeOf(SI));
    SI.cb := SizeOf(SI);
    SI.dwFlags := STARTF_USESHOWWINDOW or STARTF_USESTDHANDLES;
    SI.wShowWindow := SW_HIDE;
    SI.hStdInput := 0;
    SI.hStdOutput := WritePipe;
    SI.hStdError := WritePipe;

    DoLog('Command: ' + Cmd, llDebug);
    if not CreateProcess(nil, PChar(Cmd), nil, nil, True, CREATE_NO_WINDOW, nil, nil, SI, PI) then
    begin
      DoLog('CreateProcess failed: ' + SysErrorMessage(GetLastError), llError);
      Exit;
    end;

    FProcessHandle := PI.hProcess;
    CloseHandle(WritePipe);
    WritePipe := 0;

    try
      repeat
        if FCancelled then
        begin
          DoLog('Cancelled by user', llWarning);
          TerminateProcess(PI.hProcess, 1);
          Break;
        end;

        BytesAvailable := 0;
        if PeekNamedPipe(ReadPipe, nil, 0, nil, @BytesAvailable, nil) and (BytesAvailable > 0) then
        begin
          if BytesAvailable > SizeOf(Buffer) - 1 then
            BytesAvailable := SizeOf(Buffer) - 1;

          BytesRead := 0;
          if ReadFile(ReadPipe, Buffer, BytesAvailable, BytesRead, nil) and (BytesRead > 0) then
          begin
            SetString(Chunk, PAnsiChar(@Buffer[0]), BytesRead);
            ProcessOutputText(string(Chunk));
          end;
        end;

        WaitResult := WaitForSingleObject(PI.hProcess, 50);
      until WaitResult = WAIT_OBJECT_0;

      repeat
        BytesAvailable := 0;
        if not PeekNamedPipe(ReadPipe, nil, 0, nil, @BytesAvailable, nil) or (BytesAvailable = 0) then
          Break;

        if BytesAvailable > SizeOf(Buffer) - 1 then
          BytesAvailable := SizeOf(Buffer) - 1;

        BytesRead := 0;
        if not ReadFile(ReadPipe, Buffer, BytesAvailable, BytesRead, nil) or (BytesRead = 0) then
          Break;

        SetString(Chunk, PAnsiChar(@Buffer[0]), BytesRead);
        ProcessOutputText(string(Chunk));
      until False;

      FlushPendingOutput;

      if not GetExitCodeProcess(PI.hProcess, ExitCode) then
      begin
        DoLog('GetExitCodeProcess failed: ' + SysErrorMessage(GetLastError), llError);
        Exit;
      end;

      DoLog('Exit code: ' + IntToStr(ExitCode), llDebug);
      Result := (ExitCode = 0) and not FCancelled;
    finally
      FProcessHandle := 0;
      if PI.hThread <> 0 then
        CloseHandle(PI.hThread);
      if PI.hProcess <> 0 then
        CloseHandle(PI.hProcess);
    end;
  finally
    if ReadPipe <> 0 then
      CloseHandle(ReadPipe);
    if WritePipe <> 0 then
      CloseHandle(WritePipe);
  end;
end;

procedure TESPFlasher.Execute;
var
  Cmd: string;
begin
  try
    DoLog('========================================', llInfo);
    DoLog('ESP Flash Tool - Start Flashing', llInfo);
    DoLog('========================================', llInfo);
    DoLog('Chip: ' + ChipTypeNames[FSettings.ChipType], llInfo);
    DoLog('Port: ' + FSettings.ComPort, llInfo);
    DoLog('Baud: ' + IntToStr(FSettings.BaudRate), llInfo);

    if FSettings.EraseFlash then
      DoLog('Operation: Erase Flash', llWarning)
    else
    begin
      DoLog('Firmware: ' + FSettings.FirmwarePath, llInfo);
      DoLog('Address: ' + FSettings.FlashAddress, llInfo);
      DoLog('Flash Mode: ' + FlashModeNames[FSettings.FlashMode], llInfo);
      DoLog('Flash Size: ' + FlashSizeNames[FSettings.FlashSize], llInfo);
      DoLog('Flash Freq: ' + FlashFreqNames[FSettings.FlashFreq], llInfo);
      if FSettings.Verify then
        DoLog('Extra verify: enabled', llInfo)
      else
        DoLog('Extra verify: disabled', llInfo);
    end;
    DoLog('----------------------------------------', llInfo);

    DoProgress(0, 'Preparing...');

    if not FileExists(FEsptoolPath) then
    begin
      FSuccess := False;
      FCompleteMsg := 'esptool.exe not found';
      DoLog(FCompleteMsg, llError);
      Synchronize(SyncComplete);
      Exit;
    end;

    if not FSettings.EraseFlash and not FileExists(FSettings.FirmwarePath) then
    begin
      FSuccess := False;
      FCompleteMsg := 'Firmware not found: ' + FSettings.FirmwarePath;
      DoLog(FCompleteMsg, llError);
      Synchronize(SyncComplete);
      Exit;
    end;

    Cmd := BuildFlashCommand;
    if not ExecuteCommand(Cmd) then
    begin
      FSuccess := False;
      if FCancelled then
        FCompleteMsg := 'Operation cancelled'
      else
        FCompleteMsg := 'Flash failed, check log';
      DoLog(FCompleteMsg, llError);
      DoLog('========================================', llInfo);
      Synchronize(SyncComplete);
      Exit;
    end;

    if not FSettings.EraseFlash and FSettings.Verify then
    begin
      DoLog('Starting byte-by-byte verification...', llInfo);
      if FLastProgress > 94 then
        FLastProgress := 94;
      DoProgress(95, 'Verifying...');
      if not ExecuteCommand(BuildVerifyCommand) then
      begin
        FSuccess := False;
        if FCancelled then
          FCompleteMsg := 'Operation cancelled'
        else
          FCompleteMsg := 'Verification failed, check log';
        DoLog(FCompleteMsg, llError);
        DoLog('========================================', llInfo);
        Synchronize(SyncComplete);
        Exit;
      end;
    end;

    FSuccess := True;
    if FSettings.EraseFlash then
      FCompleteMsg := 'Flash erased successfully!'
    else if FSettings.Verify then
      FCompleteMsg := 'Flash completed and verified successfully!'
    else
      FCompleteMsg := 'Flash completed successfully!';

    DoLog(FCompleteMsg, llSuccess);
    DoProgress(100, 'Done');
    DoLog('========================================', llInfo);
    Synchronize(SyncComplete);
  except
    on E: Exception do
    begin
      FSuccess := False;
      FCompleteMsg := 'Exception: ' + E.Message;
      DoLog(FCompleteMsg, llError);
      Synchronize(SyncComplete);
    end;
  end;
end;

end.
