
unit ESPFlasher;

interface

uses 
System.SysUtils, System.Classes, Winapi.Windows, System.SyncObjs;

type 
  TLogLevel = (llInfo, llWarning, llError, llSuccess, llDebug);
  TLogEvent = procedure (const Msg: string; Level: TLogLevel) of object;
  TProgressEvent = procedure (Progress: Integer; const Status: string) of object;
  TFlashCompleteEvent = procedure (Success: Boolean; const Message: string) of object;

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

  TFlashMode = (fmQIO, fmQOUT, fmDIO, fmDOUT);
  TFlashSize = (fs1MB, fs2MB, fs4MB, fs8MB, fs16MB, fsDetect);
  TFlashFreq = (ff40M, ff26M, ff20M, ff80M);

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
      procedure SyncLog;
      procedure SyncProgress;
      procedure SyncComplete;
      procedure DoLog(const Msg: string; Level: TLogLevel);
      procedure DoProgress(Progress: Integer; const Status: string);
      function ExecuteCommand(const Cmd: string): Boolean;
      function BuildFlashCommand: string;
      function GetChipName: string;
      function GetFlashModeName: string;
      function GetFlashSizeName: string;
      function GetFlashFreqName: string;
    protected 
      procedure Execute;
      override;
    public 
      constructor Create(const Settings: TFlashSettings; const EsptoolPath: string);
      destructor Destroy;
      override;
      procedure Cancel;
      property OnLog: TLogEvent read FOnLog write FOnLog;
      property OnProgress: TProgressEvent read FOnProgress write FOnProgress;
      property OnComplete: TFlashCompleteEvent read FOnComplete write FOnComplete;
  end;

const 
  ChipTypeNames: array[TESPChipType] of string = (
                                                  'ESP8266', 'ESP32', 'ESP32-S2', 'ESP32-S3', 'ESP32-C2', 'ESP32-C3',
                                                  'ESP32-C5', 'ESP32-C6', 'ESP32-H2', 'ESP32-P4', 'Auto Detect'
                                                 );

  FlashModeNames: array[TFlashMode] of string = ('QIO', 'QOUT', 'DIO', 'DOUT');
  FlashSizeNames: array[TFlashSize] of string = ('1MB', '2MB', '4MB', '8MB', '16MB', 'Detect');
  FlashFreqNames: array[TFlashFreq] of string = ('40MHz', '26MHz', '20MHz', '80MHz');

implementation

{ TESPFlasher }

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
end;

destructor TESPFlasher.Destroy;
begin
  inherited;
end;

procedure TESPFlasher.Cancel;
begin
  FCancelled := True;
  if FProcessHandle <> 0 Then
    TerminateProcess(FProcessHandle, 1);
end;

procedure TESPFlasher.SyncLog;
begin
  if Assigned(FOnLog) Then
    FOnLog(FLogMsg, FLogLevel);
end;

procedure TESPFlasher.SyncProgress;
begin
  if Assigned(FOnProgress) Then
    FOnProgress(FProgress, FProgressStatus);
end;

procedure TESPFlasher.SyncComplete;
begin
  if Assigned(FOnComplete) Then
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
  // Only update if progress increases
  if Progress >= FLastProgress Then
    begin
      // Limit updates to every 50ms to prevent UI issues
      CurrentTime := GetTickCount;
      if (Progress = 100) or (CurrentTime - FLastProgressTime >= 50) Then
        begin
          FLastProgress := Progress;
          FProgress := Progress;
          FProgressStatus := Status;
          Synchronize(SyncProgress);
          FLastProgressTime := CurrentTime;
        end;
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
    ctAuto: Result := 'auto';
  end;
end;

function TESPFlasher.GetFlashModeName: string;
begin
  case FSettings.FlashMode of 
    fmQIO: Result := 'qio';
    fmQOUT: Result := 'qout';
    fmDIO: Result := 'dio';
    fmDOUT: Result := 'dout';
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
  end;
end;

function TESPFlasher.GetFlashFreqName: string;
begin
  case FSettings.FlashFreq of 
    ff40M: Result := '40m';
    ff26M: Result := '26m';
    ff20M: Result := '20m';
    ff80M: Result := '80m';
  end;
end;

function TESPFlasher.BuildFlashCommand: string;
var 
  Cmd: string;
begin
  // esptool v5.x uses new command format with dashes instead of underscores
  Cmd := Format('"%s" --chip %s --port %s --baud %d',
         [FEsptoolPath, GetChipName, FSettings.ComPort, FSettings.BaudRate]);

  if FSettings.EraseFlash Then
    Cmd := Cmd + ' erase-flash'
  else
    begin
      Cmd := Cmd + ' write-flash';
      Cmd := Cmd + ' --flash-mode ' + GetFlashModeName;
      if FSettings.FlashSize <> fsDetect Then
        Cmd := Cmd + ' --flash-size ' + GetFlashSizeName;
      Cmd := Cmd + ' --flash-freq ' + GetFlashFreqName;
      if FSettings.Compress Then
        Cmd := Cmd + ' --compress';
      // Note: --verify removed in esptool v5.x, verification is automatic
      Cmd := Cmd + Format(' %s "%s"', [FSettings.FlashAddress, FSettings.FirmwarePath]);
    end;

  Result := Cmd;
end;

function TESPFlasher.ExecuteCommand(const Cmd: string): Boolean;
var 
  SA: TSecurityAttributes;
  SI: TStartupInfo;
  PI: TProcessInformation;
  hReadPipe, hWritePipe: THandle;
  Buffer: array[0..4095] of AnsiChar;
  BytesRead, BytesAvail: DWORD;
  ExitCode: DWORD;
  OutputStr, LineStr: string;
  WaitResult: DWORD;
  AllOutput: string;
  Lines: TArray<string>;
  i: Integer;
begin
  Result := False;

  SA.nLength := SizeOf(TSecurityAttributes);
  SA.bInheritHandle := True;
  SA.lpSecurityDescriptor := nil;

  if not CreatePipe(hReadPipe, hWritePipe, @SA, 0) Then
    begin
      DoLog('CreatePipe failed: ' + SysErrorMessage(GetLastError), llError);
      Exit;
    end;

  try
    SetHandleInformation(hReadPipe, HANDLE_FLAG_INHERIT, 0);

    ZeroMemory(@SI, SizeOf(TStartupInfo));
    SI.cb := SizeOf(TStartupInfo);
    SI.dwFlags := STARTF_USESHOWWINDOW or STARTF_USESTDHANDLES;
    SI.wShowWindow := SW_HIDE;
    SI.hStdOutput := hWritePipe;
    SI.hStdError := hWritePipe;
    SI.hStdInput := 0;

    ZeroMemory(@PI, SizeOf(TProcessInformation));

    DoLog('Cmd: ' + Cmd, llDebug);

    if not CreateProcess(nil, PChar(Cmd), nil, nil, True,
       CREATE_NO_WINDOW, nil, nil, SI, PI) Then
      begin
        DoLog('CreateProcess failed: ' + SysErrorMessage(GetLastError), llError);
        Exit;
      end;

    FProcessHandle := PI.hProcess;
    CloseHandle(hWritePipe);
    hWritePipe := 0;

    AllOutput := '';

    // Read output while process is running
    repeat
      if FCancelled Then
        begin
          DoLog('Cancelled by user', llWarning);
          TerminateProcess(PI.hProcess, 1);
          Break;
        end;

      // Check if data available
      BytesAvail := 0;
      if PeekNamedPipe(hReadPipe, nil, 0, nil, @BytesAvail, nil) and (BytesAvail > 0) Then
        begin
          BytesRead := 0;
          if ReadFile(hReadPipe, Buffer, SizeOf(Buffer) - 1, BytesRead, nil) and (BytesRead > 0) Then
            begin
              Buffer[BytesRead] := #0;
              OutputStr := string(AnsiString(Buffer));
              AllOutput := AllOutput + OutputStr;

              // Log each line
              Lines := OutputStr.Split([#10, #13]);
              for i := 0 to High(Lines) do
                begin
                  LineStr := Trim(Lines[i]);
                  if LineStr <> '' Then
                    begin
                      DoLog(LineStr, llInfo);

                      // Parse progress - look for percentage anywhere in line (e.g. "74.9%")
                      var PercentPos := Pos('%', LineStr);
                        if PercentPos > 1 Then
                          begin
                            var PercentStr := '';
                            var j := PercentPos - 1;
                              // Skip spaces before %
                              while (j > 0) and (LineStr[j] = ' ') do
                                Dec(j);
                              // Get digits and decimal point (e.g. "74.9" or "100")
                              while (j > 0) and CharInSet(LineStr[j], ['0'..'9', '.']) do
                                begin
                                  PercentStr := LineStr[j] + PercentStr;
                                  Dec(j);
                                end;
                              if PercentStr <> '' Then
                                begin
                                  // Parse as float and round to integer
                                  var PctFloat := StrToFloatDef(PercentStr, -1);
                                  var Pct := Round(PctFloat);
                                    if (Pct >= 0) and (Pct <= 100) Then
                                      DoProgress(Pct, IntToStr(Pct) + '%');
                                  end;
                                end
                              else if Pos('Connecting', LineStr) > 0 Then
                                     DoProgress(1, 'Connecting...')
                              else if Pos('Chip is', LineStr) > 0 Then
                                     DoProgress(2, 'Chip detected')
                              else if Pos('Erasing', LineStr) > 0 Then
                                     DoProgress(3, 'Erasing...')
                              else if Pos('Hash of data verified', LineStr) > 0 Then
                                     DoProgress(99, 'Verified!')
                              else if Pos('Hard resetting', LineStr) > 0 Then
                                     DoProgress(100, 'Done!');
                            end;
                          end;
                      end;
                    end;

                  WaitResult := WaitForSingleObject(PI.hProcess, 100);
                until WaitResult = WAIT_OBJECT_0;

              // Read any remaining output
              repeat
                BytesAvail := 0;
                if PeekNamedPipe(hReadPipe, nil, 0, nil, @BytesAvail, nil) and (BytesAvail > 0) Then
                  begin
                    BytesRead := 0;
                    if ReadFile(hReadPipe, Buffer, SizeOf(Buffer) - 1, BytesRead, nil) and (BytesRead > 0) Then
                      begin
                        Buffer[BytesRead] := #0;
                        OutputStr := string(AnsiString(Buffer));
                        AllOutput := AllOutput + OutputStr;

                        Lines := OutputStr.Split([#10, #13]);
                        for i := 0 to High(Lines) do
                          begin
                            LineStr := Trim(Lines[i]);
                            if LineStr <> '' Then
                              DoLog(LineStr, llInfo);
                          end;
                      end
                    else
                      Break;
                  end
                else
                  Break;
              until False;

              GetExitCodeProcess(PI.hProcess, ExitCode);
              DoLog('Exit code: ' + IntToStr(ExitCode), llDebug);
              Result := (ExitCode = 0) and not FCancelled;

              FProcessHandle := 0;
              CloseHandle(PI.hProcess);
              CloseHandle(PI.hThread);
            finally
              CloseHandle(hReadPipe);
              if hWritePipe <> 0 Then
                CloseHandle(hWritePipe);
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
        if not FSettings.EraseFlash Then
          begin
            DoLog('Firmware: ' + FSettings.FirmwarePath, llInfo);
            DoLog('Address: ' + FSettings.FlashAddress, llInfo);
            DoLog('Flash Mode: ' + FlashModeNames[FSettings.FlashMode], llInfo);
            DoLog('Flash Size: ' + FlashSizeNames[FSettings.FlashSize], llInfo);
            DoLog('Flash Freq: ' + FlashFreqNames[FSettings.FlashFreq], llInfo);
          end
        else
          DoLog('Operation: Erase Flash', llWarning);
        DoLog('----------------------------------------', llInfo);

        DoProgress(0, 'Preparing...');

        if not FileExists(FEsptoolPath) Then
          begin
            FSuccess := False;
            FCompleteMsg := 'esptool.exe not found';
            DoLog(FCompleteMsg, llError);
            Synchronize(SyncComplete);
            Exit;
          end;

        if not FSettings.EraseFlash and not FileExists(FSettings.FirmwarePath) Then
          begin
            FSuccess := False;
            FCompleteMsg := 'Firmware not found: ' + FSettings.FirmwarePath;
            DoLog(FCompleteMsg, llError);
            Synchronize(SyncComplete);
            Exit;
          end;

        Cmd := BuildFlashCommand;
        DoLog('Command: ' + Cmd, llDebug);

        if ExecuteCommand(Cmd) Then
          begin
            FSuccess := True;
            FCompleteMsg := 'Flash completed successfully!';
            DoLog(FCompleteMsg, llSuccess);
            DoProgress(100, 'Done');
          end
        else
          begin
            FSuccess := False;
            if FCancelled Then
              FCompleteMsg := 'Operation cancelled'
            else
              FCompleteMsg := 'Flash failed, check log';
            DoLog(FCompleteMsg, llError);
          end;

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
