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

  TSerialDataEvent = procedure (const Data: TBytes; Direction: TDataDirection) of object;
  TSerialErrorEvent = procedure (const ErrorMsg: string) of object;

  TSerialDebuggerCore = class(TThread)
    private 
      FPortName: string;
      FBaudRate: Integer;
      FDataBits: Integer;
      FStopBits: Integer;
      FParity: Integer;
      FHandle: THandle;
      FConnected: Boolean;
      FOnData: TSerialDataEvent;
      FOnError: TSerialErrorEvent;
      FOnConnected: TNotifyEvent;
      FOnDisconnected: TNotifyEvent;
      FSendQueue: TThreadList<TBytes>;
      FStopEvent: TEvent;
      FEncoding: TSerialEncoding;
      FLineEnding: TLineEnding;
      procedure DoData(const Data: TBytes; Direction: TDataDirection);
      procedure DoError(const Msg: string);
      procedure DoConnected;
      procedure DoDisconnected;
      function OpenPort: Boolean;
      procedure ClosePort;
      procedure ProcessSendQueue;
    protected 
      procedure Execute;
      override;
    public 
      constructor Create;
      destructor Destroy;
      override;
      function Connect(const APortName: string; ABaudRate: Integer;
                       ADataBits: Integer = 8; AStopBits: Integer = 0; AParity: Integer = 0): Boolean;
      procedure Disconnect;
      procedure SendData(const Data: TBytes);
      overload;
      procedure SendData(const Text: string);
      overload;
      procedure SendHex(const HexStr: string);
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

                implementation

{ TEncodingHelper }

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

{ TSerialDebuggerCore }

                      constructor TSerialDebuggerCore.Create;
                      begin
                        inherited Create(True);
                        FreeOnTerminate := False;
                        FHandle := INVALID_HANDLE_VALUE;
                        FConnected := False;
                        FSendQueue := TThreadList<TBytes>.Create;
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
                        FSendQueue.Free;
                        FStopEvent.Free;
                        inherited;
                      end;
                      function TSerialDebuggerCore.Connect(const APortName: string; ABaudRate: Integer;
                                                           ADataBits: Integer; AStopBits: Integer; AParity: Integer): Boolean;
                      begin
                        Result := False;
                        if FConnected Then
                          Disconnect;

                        FPortName := APortName;
                        FBaudRate := ABaudRate;
                        FDataBits := ADataBits;
                        FStopBits := AStopBits;
                        FParity := AParity;

                        FStopEvent.ResetEvent;
                        Start;
                        Result := True;
                      end;

                      procedure TSerialDebuggerCore.Disconnect;
                      begin
                        if not FConnected and Finished Then
                          Exit;

                        FStopEvent.SetEvent;
                        if not Finished Then
                          begin
                            Terminate;
                            WaitFor;
                          end;
                        ClosePort;
                      end;

                      function TSerialDebuggerCore.OpenPort: Boolean;
                      var 
                        DCB: TDCB;
                        Timeouts: TCommTimeouts;
                        PortPath: string;
                      begin
                        Result := False;

                        if Pos('\\', FPortName) = 0 Then
                          PortPath := '\\.\' + FPortName
                        else
                          PortPath := FPortName;

                        FHandle := CreateFile(PChar(PortPath), GENERIC_READ or GENERIC_WRITE,
                                   0, nil, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0);

                        if FHandle = INVALID_HANDLE_VALUE Then
                          begin
                            DoError('Cannot open port: ' + FPortName + ' (Error: ' + IntToStr(GetLastError) + ')');
                            Exit;
                          end;

                        FillChar(DCB, SizeOf(DCB), 0);
                        DCB.DCBlength := SizeOf(DCB);

                        // 先获取当前配置
                        if not GetCommState(FHandle, DCB) then
                        begin
                          DoError('GetCommState failed (Error: ' + IntToStr(GetLastError) + ')');
                          ClosePort;
                          Exit;
                        end;

                        // 只修改需要的参数，保持其他设置不变
                        DCB.BaudRate := FBaudRate;
                        DCB.ByteSize := FDataBits;
                        DCB.StopBits := FStopBits;
                        DCB.Parity := FParity;

                        if not SetCommState(FHandle, DCB) Then
                          begin
                            DoError('SetCommState failed (Error: ' + IntToStr(GetLastError) + ')');
                            ClosePort;
                            Exit;
                          end;

                        Timeouts.ReadIntervalTimeout := MAXDWORD;
                        Timeouts.ReadTotalTimeoutMultiplier := 0;
                        Timeouts.ReadTotalTimeoutConstant := 0;
                        Timeouts.WriteTotalTimeoutMultiplier := 0;
                        Timeouts.WriteTotalTimeoutConstant := 1000;

                        if not SetCommTimeouts(FHandle, Timeouts) Then
                          begin
                            DoError('SetCommTimeouts failed');
                            ClosePort;
                            Exit;
                          end;

                        SetupComm(FHandle, 4096, 4096);
                        PurgeComm(FHandle, PURGE_RXCLEAR or PURGE_TXCLEAR);

                        FConnected := True;
                        Result := True;
                      end;

                      procedure TSerialDebuggerCore.ClosePort;
                      begin
                        if FHandle <> INVALID_HANDLE_VALUE Then
                          begin
                            CloseHandle(FHandle);
                            FHandle := INVALID_HANDLE_VALUE;
                          end;
                        FConnected := False;
                      end;
                      procedure TSerialDebuggerCore.Execute;
                      var 
                        Buffer: array[0..1023] of Byte;
                        BytesRead: DWORD;
                        Overlapped: TOverlapped;
                        WaitResult: DWORD;
                        Data: TBytes;
                        Events: array[0..1] of THandle;
                      begin
                        if not OpenPort Then
                          Exit;

                        TThread.Synchronize(nil, DoConnected);

                        FillChar(Overlapped, SizeOf(Overlapped), 0);
                        Overlapped.hEvent := CreateEvent(nil, True, False, nil);

                        Events[0] := FStopEvent.Handle;
                        Events[1] := Overlapped.hEvent;

                        try
                          while not Terminated do
                            begin
                              if FStopEvent.WaitFor(0) = wrSignaled Then
                                Break;

                              ProcessSendQueue;

                              BytesRead := 0;
                              if not ReadFile(FHandle, Buffer, SizeOf(Buffer), BytesRead, @Overlapped) Then
                                begin
                                  if GetLastError <> ERROR_IO_PENDING Then
                                    begin
                                      if GetLastError <> ERROR_OPERATION_ABORTED Then
                                        DoError('Read error: ' + IntToStr(GetLastError));
                                      Break;
                                    end;

                                  WaitResult := WaitForMultipleObjects(2, @Events[0], False, 100);

                                  case WaitResult of 
                                    WAIT_OBJECT_0:
                                                   begin
                                                     CancelIo(FHandle);
                                                     Break;
                                                   end;
                                    WAIT_OBJECT_0 + 1:
                                                       begin
                                                         if not GetOverlappedResult(FHandle, Overlapped, BytesRead, False) Then
                                                           Continue;
                                                       end;
                                    WAIT_TIMEOUT:
                                                  begin
                                                    CancelIo(FHandle);
                                                    Continue;
                                                  end;
                                    else
                                      Break;
                                  end;
                                end;

                              if BytesRead > 0 Then
                                begin
                                  SetLength(Data, BytesRead);
                                  Move(Buffer[0], Data[0], BytesRead);
                                  DoData(Data, ddReceive);
                                end;

                              ResetEvent(Overlapped.hEvent);
                            end;
                        finally
                          CloseHandle(Overlapped.hEvent);
                          ClosePort;
                          TThread.Synchronize(nil, DoDisconnected);
                      end;
                    end;

                    procedure TSerialDebuggerCore.ProcessSendQueue;
                    var 
                      List: TList<TBytes>;
                      Data: TBytes;
                      BytesWritten: DWORD;
                      Overlapped: TOverlapped;
                    begin
                      List := FSendQueue.LockList;
                      try
                        while List.Count > 0 do
                          begin
                            Data := List[0];
                            List.Delete(0);

                            if Length(Data) > 0 Then
                              begin
                                FillChar(Overlapped, SizeOf(Overlapped), 0);
                                Overlapped.hEvent := CreateEvent(nil, True, False, nil);
                                try
                                  if WriteFile(FHandle, Data[0], Length(Data), BytesWritten, @Overlapped) Then
                                    DoData(Data, ddSend)
                                  else if GetLastError = ERROR_IO_PENDING Then
                                         begin
                                           if GetOverlappedResult(FHandle, Overlapped, BytesWritten, True) Then
                                             DoData(Data, ddSend)
                                           else
                                             DoError('Write failed: ' + IntToStr(GetLastError));
                                         end
                                  else
                                    DoError('Write error: ' + IntToStr(GetLastError));
                                finally
                                  CloseHandle(Overlapped.hEvent);
                              end;
                          end;
                    end;
                  finally
                    FSendQueue.UnlockList;
                end;
              end;
              procedure TSerialDebuggerCore.SendData(const Data: TBytes);
              var 
                List: TList<TBytes>;
                SendBytes: TBytes;
                LineEndBytes: TBytes;
              begin
                if not FConnected Then
                  Exit;

                LineEndBytes := TEncodingHelper.GetLineEndingBytes(FLineEnding);
                SetLength(SendBytes, Length(Data) + Length(LineEndBytes));
                if Length(Data) > 0 Then
                  Move(Data[0], SendBytes[0], Length(Data));
                if Length(LineEndBytes) > 0 Then
                  Move(LineEndBytes[0], SendBytes[Length(Data)], Length(LineEndBytes));

                List := FSendQueue.LockList;
                try
                  List.Add(SendBytes);
                finally
                  FSendQueue.UnlockList;
              end;
            end;

            procedure TSerialDebuggerCore.SendData(const Text: string);
            begin
              SendData(EncodeText(Text));
            end;

            procedure TSerialDebuggerCore.SendHex(const HexStr: string);
            var 
              Data: TBytes;
              List: TList<TBytes>;
            begin
              if not FConnected Then
                Exit;

              Data := HexToBytes(HexStr);
              if Length(Data) > 0 Then
                begin
                  List := FSendQueue.LockList;
                  try
                    List.Add(Data);
                  finally
                    FSendQueue.UnlockList;
                end;
            end;
        end;

        function TSerialDebuggerCore.DecodeData(const Data: TBytes): string;
        var 
          Enc: TEncoding;
          NeedFree: Boolean;
        begin
          Result := '';
          if Length(Data) = 0 Then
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
            Result := Enc.GetString(Data);
          except
            Result := '[HEX] ' + BytesToHex(Data);
        end;

        if NeedFree Then
          Enc.Free;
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
          if NeedFree Then
            Enc.Free;
      end;
  end;
  class function TSerialDebuggerCore.BytesToHex(const Data: TBytes; Separator: string): string;
    var 
      I: Integer;
      SB: TStringBuilder;
    begin
      if Length(Data) = 0 Then
        Exit('');

      SB := TStringBuilder.Create;
      try
        for I := 0 to High(Data) do
          begin
            if I > 0 Then
              SB.Append(Separator);
            SB.Append(IntToHex(Data[I], 2));
          end;
        Result := SB.ToString;
      finally
        SB.Free;
    end;
  end;

  class function TSerialDebuggerCore.HexToBytes(const HexStr: string): TBytes;
    var 
      S: string;
      I, Len: Integer;
    begin
      S := '';
      for I := 1 to Length(HexStr) do
        begin
          if CharInSet(HexStr[I], ['0'..'9', 'A'..'F', 'a'..'f']) Then
            S := S + HexStr[I];
        end;

      Len := Length(S) div 2;
      SetLength(Result, Len);

      for I := 0 to Len - 1 do
        begin
          try
            Result[I] := StrToInt('$' + Copy(S, I * 2 + 1, 2));
          except
            Result[I] := 0;
        end;
    end;
  end;

procedure TSerialDebuggerCore.DoData(const Data: TBytes; Direction: TDataDirection);
var 
  LocalData: TBytes;
  LocalDir: TDataDirection;
begin
  LocalData := Copy(Data);
  LocalDir := Direction;
  TThread.Synchronize(nil,
                      procedure
                      begin
                      if Assigned(FOnData) Then
  FOnData(LocalData, LocalDir);
end
);
end;

procedure TSerialDebuggerCore.DoError(const Msg: string);
var 
  LocalMsg: string;
begin
  LocalMsg := Msg;
  TThread.Synchronize(nil,
                      procedure
                      begin
                      if Assigned(FOnError) Then
  FOnError(LocalMsg);
end
);
end;

procedure TSerialDebuggerCore.DoConnected;
begin
  if Assigned(FOnConnected) Then
    FOnConnected(Self);
end;

procedure TSerialDebuggerCore.DoDisconnected;
begin
  if Assigned(FOnDisconnected) Then
    FOnDisconnected(Self);
end;

end.
