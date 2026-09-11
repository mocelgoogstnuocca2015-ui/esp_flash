program SerialWorkbenchTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  SerialDebugger in '..\ESPFlashTool\SerialDebugger.pas',
  SerialWorkbench in '..\ESPFlashTool\SerialWorkbench.pas',
  AnsiLog in '..\ESPFlashTool\AnsiLog.pas',
  ModbusCRC in '..\ESPFlashTool\ModbusCRC.pas';

var Checks: Integer; Captured: TSerialSamples; Metadata, CapturePath, ReportPath: string;

procedure Check(Value: Boolean; const Name: string);
begin
  Inc(Checks);
  if not Value then raise Exception.Create(Name);
end;

function Samples(const Data: TBytes; Split: Integer): TSerialSamples;
begin
  SetLength(Result, 2);
  Result[0].Data := Copy(Data, 0, Split); Result[0].Direction := ddReceive; Result[0].TimeUS := 1000;
  Result[1].Data := Copy(Data, Split, Length(Data) - Split); Result[1].Direction := ddReceive; Result[1].TimeUS := 2000;
end;

function View(const S: TSerialSamples; Encoding: TSerialEncoding; Mode: TDisplayMode;
  Rule: TFrameRule = frStream): string;
begin
  Result := BuildSerialView(S, Encoding, Mode, Rule, nil, 8, 50, False, True, False, False);
end;

procedure TestText;
var Text, Expected, Actual: string; Data: TBytes; Enc: TSerialEncoding;
  I, J: Integer; D: TSerialDecoder; S: TSerialSamples; Mode: TDisplayMode;
begin
  Text := '  A'#9'B'#13#10#13#10'C'#10#10'D'#13'E  '#13#10;
  Check(NormalizeSerialText(Text, False) = '  A'#9'B'#13#13'C'#13#13'D'#13'E  '#13, 'Whitespace is preserved');
  Check(NormalizeSerialText(#0#1#127, False) = '\x00\x01\x7F', 'Controls are visible, not discarded');
  Check(NormalizeSerialText(#13#10#13#10, True) = '[CRLF]'#13'[CRLF]'#13, 'Repeated CRLF markers');
  Text := Text + #$4E2D#$6587 + ' ' + #$D83D#$DE00;
  for Enc := Low(TSerialEncoding) to High(TSerialEncoding) do
  begin
    Data := EncodeSerialText(Text, Enc);
    D := TSerialDecoder.Create(Enc);
    try Expected := D.Push(Data, True); finally D.Free; end;
    for I := 0 to Length(Data) do
    begin
      D := TSerialDecoder.Create(Enc);
      try
        Actual := D.Push(Copy(Data, 0, I)) + D.Push(Copy(Data, I, Length(Data) - I));
        Check(Actual = Expected, Format('Decoder split %d encoding %d', [I, Ord(Enc)]));
      finally D.Free; end;
      Check(View(Samples(Data, I), Enc, dmText) = NormalizeSerialText(Expected, False), 'Stream split invariance');
      Check(View(Samples(Data, I), Enc, dmText, frLine) = NormalizeSerialText(Expected, False), 'Text line split invariance');
    end;
    SetLength(S, Length(Data));
    for J := 0 to High(Data) do
    begin S[J].Data := [Data[J]]; S[J].Direction := ddReceive; S[J].TimeUS := J; end;
    Check(View(S, Enc, dmText) = NormalizeSerialText(Expected, False), 'Bytewise decoding');
  end;
  SetLength(Data, 64);
  for I := 0 to High(Data) do Data[I] := I;
  for Mode := dmHex to dmMixed do
  begin
    Expected := View(Samples(Data, Length(Data)), seUTF8, Mode);
    for I := 0 to Length(Data) do Check(View(Samples(Data, I), seUTF8, Mode) = Expected, 'HEX/mixed stable rows');
  end;
  Check(View(Samples(TEncoding.UTF8.GetBytes('AT'), 1), seUTF8, dmText) = 'AT', 'Short text retained');
end;

procedure TestInvalidUTF8;
var Data: TBytes; D: TSerialDecoder; S: TSerialSamples; Doc: TStyledLog;
  Expected, Actual: string; I, J: Integer;

  procedure CheckSplit(const Bytes: TBytes; const Text: string);
  var Split: Integer; Decoder: TSerialDecoder; Decoded: string;
  begin
    for Split := 0 to Length(Bytes) do
    begin
      Decoder := TSerialDecoder.Create(seUTF8);
      try
        Decoded := Decoder.Push(Copy(Bytes, 0, Split)) +
          Decoder.Push(Copy(Bytes, Split, Length(Bytes) - Split), True);
        Check(Decoded = Text, 'Malformed UTF-8 is visible and packet invariant');
      finally Decoder.Free; end;
    end;
  end;

begin
  Data := TEncoding.UTF8.GetBytes('jump to UBOOT') + [$FD] +
    TEncoding.UTF8.GetBytes(#13#10'U-Boot'#13#10#27'[35mREADY '#$4E2D#$6587#27'[m');
  Expected := 'jump to UBOOT\xFD'#13'U-Boot'#13'READY '#$4E2D#$6587;
  for I := 0 to Length(Data) do
  begin
    Doc := BuildStyledSerialView(Samples(Data, I), seUTF8, dmText, frStream,
      nil, 8, 50, False, True, False, False, True);
    Check(Doc.Text = Expected, 'Invalid FD never freezes subsequent boot logs or ANSI');
  end;
  SetLength(S, Length(Data));
  for I := 0 to High(Data) do
  begin S[I].Data := [Data[I]]; S[I].Direction := ddReceive; S[I].TimeUS := I; end;
  Check(BuildStyledSerialView(S, seUTF8, dmText, frStream, nil, 8, 50,
    False, True, False, False, True).Text = Expected, 'Live bytewise malformed UTF-8 recovery');

  CheckSplit([$C0,$AF,$ED,$A0,$80,$F4,$90,$80,$80,$FE,$FF,65],
    '\xC0\xAF\xED\xA0\x80\xF4\x90\x80\x80\xFE\xFFA');
  CheckSplit([$E2,$82,65,$F0,$9F,$92], '\xE2\x82A\xF0\x9F\x92');
  CheckSplit([$E0,$80], '\xE0\x80');
  CheckSplit([$F0,$80], '\xF0\x80');
  CheckSplit([$C2,$80,$DF,$BF,$E0,$A0,$80,$ED,$9F,$BF,$F4,$8F,$BF,$BF],
    #$0080#$07FF#$0800#$D7FF#$DBFF#$DFFF);
  D := TSerialDecoder.Create(seUTF8);
  try
    Check(D.Push([$E4,$B8]) = '', 'Valid incomplete UTF-8 remains buffered');
    Check(D.Push([$AD]) = #$4E2D, 'Pending UTF-8 completes without replacement');
    Check(D.Push([$ED,$A0]) = '\xED\xA0', 'Already-invalid prefix is not buffered');
    Check(D.Push(TEncoding.UTF8.GetBytes('AFTER')) = 'AFTER', 'Same decoder continues after invalid data');
  finally D.Free; end;
  for I := 0 to 255 do
  begin
    if I < 128 then Actual := Char(I) else Actual := '\x' + IntToHex(I,2);
    CheckSplit([Byte(I)], Actual);
  end;
  SetLength(Data, 8192);
  J := 17;
  for I := 0 to High(Data) do
  begin J := (J * 25173 + 13849) and $FFFF; Data[I] := J shr 8; end;
  D := TSerialDecoder.Create(seUTF8);
  try Expected := D.Push(Data, True); finally D.Free; end;
  D := TSerialDecoder.Create(seUTF8);
  try
    Actual := '';
    for I := 0 to High(Data) do Actual := Actual + D.Push([Data[I]]);
    Actual := Actual + D.Push(nil, True);
    Check(Actual = Expected, 'Binary noise decoding is invariant under bytewise fragmentation');
  finally D.Free; end;
end;

procedure TestFrames;
var Rule: TFrameRule; F: TSerialFramer; Parts: TList<TBytes>; Data, Part: TBytes;
  Combined, Expected: string; I, J: Integer;
begin
  Data := TEncoding.ASCII.GetBytes('A'#13#10#13#10'B'#13'C'#10'END');
  Expected := TSerialDebuggerCore.BytesToHex(Data);
  for Rule := frLine to frModbus do
    for I := 0 to Length(Data) do
    begin
      F := TSerialFramer.Create(Rule, [13,10], 3, 5000);
      Parts := TList<TBytes>.Create;
      try
        F.Push(Copy(Data, 0, I), 0, Parts);
        F.Push(Copy(Data, I, Length(Data) - I), 1000, Parts);
        F.Flush(Parts); Combined := '';
        for Part in Parts do
          for J := 0 to High(Part) do
          begin if Combined <> '' then Combined := Combined + ' '; Combined := Combined + IntToHex(Part[J], 2); end;
        Check(Combined = Expected, 'Framing never loses bytes');
      finally F.Free; Parts.Free; end;
    end;
  F := TSerialFramer.Create(frIdle, nil, 8, 5000); Parts := TList<TBytes>.Create;
  try
    F.Push([1,2], 0, Parts); F.Push([3], 1000, Parts);
    Check(Parts.Count = 0, 'No idle boundary yet');
    F.Push([4], 7000, Parts);
    Check((Parts.Count = 1) and (Length(Parts[0]) = 3), 'Idle boundary spans chunks');
  finally F.Free; Parts.Free; end;
  Check(CRC16Modbus(TEncoding.ASCII.GetBytes('123456789')) = $4B37, 'CRC standard check vector');
  Data := TSerialDebuggerCore.HexToBytes('01 03 00 00 00 0A C5 CD');
  Check(CRC16Modbus(Data) = 0, 'CRC request residue');
  Check(Pos('CRC OK', ModbusSummary(Data)) > 0, 'Request decode');
  for I := 1 to High(Data) do
  begin
    F := TSerialFramer.Create(frModbus, nil, 8, 50000); Parts := TList<TBytes>.Create;
    try
      F.Push(Copy(Data, 0, I), 0, Parts);
      Check(Parts.Count = 0, 'Partial RTU held');
      F.Push(Copy(Data, I, Length(Data) - I), 1000, Parts);
      Check((Parts.Count = 1) and (CRC16Modbus(Parts[0]) = 0), 'RTU split reconstruction');
      F.Push(Data, 2000, Parts);
      Check(Parts.Count = 2, 'RTU sticky packets');
    finally F.Free; Parts.Free; end;
  end;
  Data[7] := Data[7] xor 1;
  Check(Pos('CRC ERROR', ModbusSummary(Data)) > 0, 'Bad CRC exposed');
  Check(ModbusFrameLength(Data, 0) = 0, 'Bad CRC not identified as valid frame');
end;

procedure TestCapture;
var Path, Meta, ReportText: string; Stream: TFileStream; S, Loaded: TSerialSamples; I: Integer; Rejected: Boolean;
begin
  Path := TPath.Combine(ExtractFilePath(ParamStr(0)), 'test_capture.jsonl');
  SetLength(S, 2); SetLength(S[0].Data, 256);
  for I := 0 to 255 do S[0].Data[I] := I;
  S[0].Direction := ddReceive; S[0].TimeUS := 123456;
  S[1].Data := [13,10,0,255]; S[1].Direction := ddSend; S[1].TimeUS := 234567;
  Stream := TFileStream.Create(Path, fmCreate);
  try WriteCaptureHeader(Stream, 'port=TEST; baud=115200');
    for I := 0 to High(S) do WriteCaptureSample(Stream, S[I]);
  finally Stream.Free; end;
  try
    Loaded := LoadSerialCapture(Path, Meta);
    Check(Length(Loaded) = 2, 'Capture count');
    Check(Pos('port=TEST', Meta) > 0, 'Capture metadata');
    for I := 0 to 1 do
    begin
      Check(Loaded[I].TimeUS = S[I].TimeUS, 'Timestamp roundtrip');
      Check(Loaded[I].Direction = S[I].Direction, 'Direction roundtrip');
      Check(TSerialDebuggerCore.BytesToHex(Loaded[I].Data) = TSerialDebuggerCore.BytesToHex(S[I].Data), 'Binary capture roundtrip');
    end;
    TFile.WriteAllText(Path, '', TEncoding.UTF8);
    Rejected := False;
    try LoadSerialCapture(Path, Meta); except on E: Exception do Rejected := True; end;
    Check(Rejected, 'Empty JSONL rejected');
    TFile.WriteAllText(Path, '{"format":"espserial","version":1}'#10'{bad', TEncoding.UTF8);
    Rejected := False;
    try LoadSerialCapture(Path, Meta); except on E: Exception do Rejected := True; end;
    Check(Rejected, 'Truncated capture is not silently accepted');
  finally TFile.Delete(Path); end;
  Path := ChangeFileExt(Path, '.bin');
  TFile.WriteAllBytes(Path, S[0].Data);
  try
    Loaded := LoadSerialCapture(Path, Meta);
    Check(Pos('timing=unknown', Meta) > 0, 'Legacy BIN timing unknown');
    Check(Length(Loaded[0].Data) = 256, 'Legacy binary exact');
  finally TFile.Delete(Path); end;
  S := Samples(TEncoding.ASCII.GetBytes('A'#13#10#13#10'B'), 2);
  ReportText := AnalyzeSerialSamples(S, 'test');
  Check(Pos('CRLF=2', ReportText) > 0, 'Cross-chunk analysis CRLF');
end;

procedure TestTimestampLayout;
var S: TSerialSamples; Data: TBytes; Text, Expected, Prefix: string; I: Integer;
begin
  Data := TEncoding.UTF8.GetBytes('A'#13#10#13#10'  B'#10'C');
  Prefix := '[00:01:38.113]      ';
  Expected := Prefix + 'A'#13#13 + Prefix + '  B'#13 + Prefix + 'C';
  for I := 0 to Length(Data) do
  begin
    S := Samples(Data, I); S[0].TimeUS := 98113260; S[1].TimeUS := 98113260;
    Text := BuildSerialView(S, seUTF8, dmText, frStream, nil, 8, 50, False, True, True, False);
    Check(Text = Expected, 'Every logical line aligned, fragmented CRLF and empty lines preserved');
  end;
  SetLength(S, 3);
  S[0].Data := TEncoding.UTF8.GetBytes('fir'); S[0].Direction := ddReceive; S[0].TimeUS := 98113260;
  S[1].Data := TEncoding.UTF8.GetBytes('st'#13); S[1].Direction := ddReceive; S[1].TimeUS := 99000000;
  S[2].Data := TEncoding.UTF8.GetBytes(#10'second'); S[2].Direction := ddReceive; S[2].TimeUS := 100200000;
  Text := BuildSerialView(S, seUTF8, dmText, frStream, nil, 8, 50, False, False, True, False);
  Check(Text = '[00:01:38.113] first'#13'[00:01:40.200] second', 'Continuation keeps original row timestamp');
  S[1].Data := TEncoding.UTF8.GetBytes('AT'#13#10'NEXT'); S[1].Direction := ddSend;
  S[2].Data := TEncoding.UTF8.GetBytes('OK');
  Text := BuildSerialView(S, seUTF8, dmText, frStream, nil, 8, 50, False, True, True, False);
  Check(Text = Prefix + 'fir'#13'[00:01:39.000] [TX] AT'#13'[00:01:39.000] [TX] NEXT'#13 +
    '[00:01:40.200]      OK', 'TX and RX share aligned message column');
  S := Samples(TEncoding.UTF8.GetBytes('A'#13#10'B'), 3);
  S[0].TimeUS := 99 * Int64(3600000000); S[1].TimeUS := 100 * Int64(3600000000);
  Text := BuildSerialView(S, seUTF8, dmText, frStream, nil, 8, 50, False, False, True, False);
  Check(Text = '[099:00:00.000] A'#13'[100:00:00.000] B', 'Long sessions keep column widths without time wrapping');
end;

procedure TestCommands;
var C: TSerialCommand; Loaded: TArray<TSerialCommand>; Scheduler: TCommandScheduler;
  Rejected: Boolean;
begin
  C := Default(TSerialCommand); C.Name := 'test'; C.Payload := 'A';
  C.Encoding := seUTF16LE; C.Ending := leCRLF; C.IntervalMS := 100; C.RepeatCount := 2;
  Check(TSerialDebuggerCore.BytesToHex(C.Bytes) = '41 00 0D 00 0A 00', 'Ending uses command encoding');
  Loaded := CommandsFromJSON(CommandsToJSON([C]));
  Check((Length(Loaded) = 1) and (Loaded[0].Name = C.Name) and (Loaded[0].Ending = leCRLF), 'Command roundtrip');
  Scheduler := TCommandScheduler.Create;
  try
    Scheduler.Start(C, 0);
    Check(Scheduler.Due(0), 'First scheduled send');
    Check(not Scheduler.Due(1), 'No early send');
    Check(Scheduler.Due(100000), 'Second scheduled send');
    Check(not Scheduler.Active and not Scheduler.Due(1000000), 'Finite count stops');
    C.RepeatCount := 0; Scheduler.Start(C, 0);
    Check(Scheduler.Due(5000000), 'Late tick sends once');
    Check(not Scheduler.Due(5000000), 'No catch-up burst');
    Scheduler.Stop; Check(not Scheduler.Due(9000000), 'Stopped scheduler never resends');
  finally Scheduler.Free; end;
  Rejected := False;
  try TSerialDebuggerCore.HexToBytes('12 ZZ'); except on E: EConvertError do Rejected := True; end;
  Check(Rejected, 'Invalid HEX rejects whole command');
  Rejected := False;
  try TSerialDebuggerCore.HexToBytes('ABC'); except on E: EConvertError do Rejected := True; end;
  Check(Rejected, 'Odd HEX rejects whole command');
  Check(FilterSerialText('error'#13'ok'#13'ERROR', 'error', False, False) = 'error'#13'ERROR', 'View filter case insensitive');
  Check(FilterSerialText('a1'#13'b2', '^a[0-9]$', True, True) = 'a1', 'Regex line filter');
end;

function StyleAt(const Doc: TStyledLog; Index: Integer): TAnsiStyle;
var Span: TAnsiSpan;
begin
  for Span in Doc.Spans do
    if (Index >= Span.Start) and (Index < Span.Start + Span.Length) then Exit(Span.Style);
  raise Exception.CreateFmt('Missing styled span at %d in %s', [Index, Doc.Text]);
end;

procedure CheckSpans(const Doc: TStyledLog);
var Span: TAnsiSpan; Offset: Integer;
begin
  Offset := 0;
  for Span in Doc.Spans do
  begin
    Check((Span.Start = Offset) and (Span.Length > 0), 'Contiguous nonempty UTF-16 style ranges');
    Inc(Offset, Span.Length);
  end;
  Check(Offset = Length(Doc.Text), 'Styles cover exactly the displayed text');
end;

function StyledView(const S: TSerialSamples; Enabled: Boolean = True;
  Stamps: Boolean = False; Mode: TDisplayMode = dmText): TStyledLog;
begin
  Result := BuildStyledSerialView(S, seUTF8, Mode, frStream, nil, 8, 50,
    False, True, Stamps, False, Enabled);
end;

procedure TestAnsi;
var Text, Expected, Path, Meta: string; Data: TBytes; S, Loaded: TSerialSamples;
  I, J: Integer; P: TAnsiLogParser; Doc, Filtered: TStyledLog; Style: TAnsiStyle;
  B: TStyledLogBuilder; Enc: TSerialEncoding; Stream: TFileStream;
begin
  Text := #27'[35mFunction'#27'[m normal'#13#10#13#10 + #$4E2D#$6587 + #$D83D#$DE00;
  Expected := 'Function normal'#13#13 + #$4E2D#$6587 + #$D83D#$DE00;
  for Enc in [seUTF8, seUTF16LE, seUTF16BE] do
  begin
    Data := EncodeSerialText(Text, Enc);
    for I := 0 to Length(Data) do
    begin
      Doc := BuildStyledSerialView(Samples(Data, I), Enc, dmText, frStream,
        nil, 8, 50, False, True, False, False, True);
      Check(Doc.Text = Expected, 'ANSI and Unicode split at every byte boundary');
      Check(StyleAt(Doc, 0).Foreground = $800080, 'SGR 35 is magenta');
      Check(StyleAt(Doc, 8).SameAs(TAnsiStyle.DefaultStyle), 'Empty SGR resets style');
      CheckSpans(Doc);
    end;
  end;
  Data := TEncoding.UTF8.GetBytes(Text);
  SetLength(S, Length(Data));
  for I := 0 to High(Data) do
  begin S[I].Data := [Data[I]]; S[I].Direction := ddReceive; S[I].TimeUS := 1000; end;
  Doc := StyledView(S);
  Check(Doc.Text = Expected, 'Bytewise ANSI stream');
  Check(StyleAt(Doc, 7).Foreground = $800080, 'Color spans multiple bytewise chunks');
  Doc := StyledView(S, False);
  Check(Doc.Text = NormalizeSerialText(Text, False), 'ANSI disabled exposes every escape');
  Doc := StyledView(Samples(TEncoding.UTF8.GetBytes('\x1B[35m literal'), 2));
  Check(Doc.Text = '\x1B[35m literal', 'Literal backslash text is never reinterpreted');

  P := TAnsiLogParser.Create;
  try
    Check(P.Push(#27).Text = '', 'Lone escape held across packets');
    Check(P.Push('[35').Text = '', 'Incomplete CSI held without phantom text');
    Doc := P.Push('mA'); Check(Doc.Text = 'A', 'Split CSI completion');
    Check(StyleAt(Doc, 0).Foreground = $800080, 'Split CSI applies style');
    Doc := P.Push(#27'[1;2;3;4;7;9mB'); Style := StyleAt(Doc, 0);
    Check(Style.Bold and Style.Dim and Style.Italic and Style.Underline and Style.Inverse and Style.Strike,
      'Combined emphasis and inverse');
    Doc := P.Push(#27'[22;23;24;27;29;39;49mC');
    Check(StyleAt(Doc, 0).SameAs(TAnsiStyle.DefaultStyle), 'Selective resets');
    Doc := P.Push(#27'[91;104mD'); Style := StyleAt(Doc, 0);
    Check((Style.Foreground = $FF0000) and (Style.Background = $0000FF), 'Bright foreground and background');
    Doc := P.Push(#27'[38;5;196;48;5;232mE'); Style := StyleAt(Doc, 0);
    Check((Style.Foreground = $FF0000) and (Style.Background = $080808), '256-color foreground and background');
    Doc := P.Push(#27'[38;2;12;34;56;48;2;250;240;230mF'); Style := StyleAt(Doc, 0);
    Check((Style.Foreground = $0C2238) and (Style.Background = $FAF0E6), 'True-color foreground and background');
    Doc := P.Push(#27'[0mG'); Check(StyleAt(Doc, 0).SameAs(TAnsiStyle.DefaultStyle), 'SGR 0 resets all');
    Doc := NormalizeStyledLog(P.Push(#27'[38;5;300mH'), False);
    Check(Doc.Text = '\x1B[38;5;300mH', 'Malformed color remains visible');
    Check(StyleAt(Doc, Length(Doc.Text)-1).SameAs(TAnsiStyle.DefaultStyle), 'Malformed SGR changes no style');
    Doc := NormalizeStyledLog(P.Push(#27'[2J'#27']52;c;TEST'#7'TAIL'), False);
    Check(Doc.Text = '\x1B[2J\x1B]52;c;TEST\x07TAIL', 'No clearing or clipboard control execution');
    Doc := NormalizeStyledLog(P.Push(#27'[' + StringOfChar('1',300) + 'mTAIL'), False);
    Check(Pos('TAIL', Doc.Text) > 0, 'Malformed CSI buffer is bounded');
    Doc := P.Push(#27'[8mvisible'#27'[0m');
    Check(Doc.Text = 'visible', 'Conceal never hides serial diagnostics');
  finally P.Free; end;

  P := TAnsiLogParser.Create; B := TStyledLogBuilder.Create;
  try
    Text := #27'[31mA'#13#27'[32m'#10 + #$4E2D#$6587 + #$D83D#$DE00 + #0#9'B';
    for I := 1 to Length(Text) do
    begin Doc := P.Push(Text[I]); B.AppendRange(Doc, 0, Length(Doc.Text)); end;
    Doc := NormalizeStyledLog(B.Document, True); CheckSpans(Doc);
    Check(Doc.Text = 'A[CRLF]'#13 + #$4E2D#$6587 + #$D83D#$DE00 + '\x00[TAB]B', 'Normalization keeps ANSI offsets and real breaks');
    J := Pos(#$4E2D, Doc.Text) - 1;
    Check(StyleAt(Doc, J).Foreground = $008000, 'Color after collapsed CRLF');
    Filtered := FilterStyledSerialView(Doc, #$4E2D, False, True); CheckSpans(Filtered);
    Check((Pos('A', Filtered.Text) <> 1) and (StyleAt(Filtered, 0).Foreground = $008000), 'Filtered ranges retain their colors');
    Filtered := SliceStyledLog(Doc, J, 4); CheckSpans(Filtered);
    Check((Filtered.Text = #$4E2D#$6587#$D83D#$DE00) and
      (StyleAt(Filtered, 3).Foreground = $008000), 'Clipped UTF-16 styled ranges rebased');
    Filtered := FilterStyledSerialView(Doc, '^A', True, True);
    Check((Filtered.Text = 'A[CRLF]') and (StyleAt(Filtered, 0).Foreground = $800000), 'Regex filter retains color');
  finally B.Free; P.Free; end;

  SetLength(S, 4);
  S[0].Data := TEncoding.UTF8.GetBytes(#27'[35m'); S[0].Direction := ddReceive; S[0].TimeUS := 1000;
  S[1].Data := TEncoding.UTF8.GetBytes('RX'); S[1].Direction := ddReceive; S[1].TimeUS := 2000;
  S[2].Data := TEncoding.UTF8.GetBytes('TX'); S[2].Direction := ddSend; S[2].TimeUS := 3000;
  S[3].Data := TEncoding.UTF8.GetBytes('AGAIN'#27'[m'); S[3].Direction := ddReceive; S[3].TimeUS := 4000;
  Doc := StyledView(S, True, True); CheckSpans(Doc);
  Check(Doc.Text = '[00:00:00.002]      RX'#13'[00:00:00.003] [TX] TX'#13'[00:00:00.004]      AGAIN',
    'ANSI-only packet produces no line or timestamp');
  Check(StyleAt(Doc, 0).SameAs(TAnsiStyle.DefaultStyle), 'Host timestamp stays neutral');
  Check(StyleAt(Doc, Pos('RX',Doc.Text)-1).Foreground = $800080, 'RX style follows timestamp');
  Check(StyleAt(Doc, Pos('TX',Doc.Text)-1).SameAs(TAnsiStyle.DefaultStyle), 'TX does not inherit RX style');
  Check(StyleAt(Doc, Pos('AGAIN',Doc.Text)-1).Foreground = $800080, 'RX style survives intervening TX');
  Doc := StyledView(Samples(TEncoding.UTF8.GetBytes(#27'[35mA'#27'[m'), 3), True, False, dmMixed);
  Check(Pos('HEX: 1B 5B 33 35 6D 41 1B 5B 6D', Doc.Text) > 0, 'Mixed HEX preserves ANSI bytes');
  Check(StyleAt(Doc, Pos('HEX:', Doc.Text)-1).SameAs(TAnsiStyle.DefaultStyle), 'Mixed HEX has neutral style');
  Doc := StyledView(S, True, False, dmHex);
  Check(Pos('1B 5B 33 35 6D', Doc.Text) > 0, 'HEX ignores ANSI interpretation');
  for I := 0 to 255 do Check(AnsiPalette(I) >= 0, 'Complete ANSI palette');

  Path := TPath.Combine(ExtractFilePath(ParamStr(0)), 'ansi_roundtrip.jsonl');
  Stream := TFileStream.Create(Path, fmCreate);
  try WriteCaptureHeader(Stream, 'ansi-test');
    for I := 0 to High(S) do WriteCaptureSample(Stream, S[I]);
  finally Stream.Free; end;
  try
    Loaded := LoadSerialCapture(Path, Meta);
    Check(StyledView(Loaded).Text = StyledView(S).Text, 'Capture replay reproduces styled text');
    for I := 0 to High(S) do
      Check(TSerialDebuggerCore.BytesToHex(Loaded[I].Data) = TSerialDebuggerCore.BytesToHex(S[I].Data),
        'Recording retains original ANSI bytes');
  finally TFile.Delete(Path); end;
end;

procedure TestCapturedView(const Data: TSerialSamples);
var D: TSerialDecoder; Sample: TSerialSample; Doc: TStyledLog; Combined: string;
  Mode: TDisplayMode; Bytes: Int64;
begin
  D := TSerialDecoder.Create(seUTF8); Combined := ''; Bytes := 0;
  try
    for Sample in Data do
      if Sample.Direction = ddReceive then
      begin
        Combined := Combined + D.Push(Sample.Data);
        Inc(Bytes, Length(Sample.Data));
      end;
    Combined := Combined + D.Push(nil, True);
    Check(D.Push(TEncoding.UTF8.GetBytes('CAPTURE_DECODE_END')) = 'CAPTURE_DECODE_END',
      'Decoder continues after every byte of the saved capture');
    for Mode := Low(TDisplayMode) to High(TDisplayMode) do
    begin
      Doc := BuildStyledSerialView(Data, seUTF8, Mode, frStream, nil, 8, 50,
        False, True, False, False, True);
      Check(Doc.Text <> '', 'Saved capture renders in each mode');
      CheckSpans(Doc);
    end;
    Writeln('Captured RX bytes checked: ', Bytes);
  finally D.Free; end;
end;

begin
  try
    TestInvalidUTF8; TestText; TestFrames; TestCapture; TestTimestampLayout; TestCommands; TestAnsi;
    if ParamCount > 0 then
    begin
      CapturePath := ExpandFileName(ParamStr(1));
      Captured := LoadSerialCapture(CapturePath, Metadata);
      Check(Length(Captured) > 0, 'Existing capture imports');
      TestCapturedView(Captured);
      ReportPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'serial_capture_analysis.txt');
      TFile.WriteAllText(ReportPath, AnalyzeSerialSamples(Captured, Metadata), TEncoding.UTF8);
    end;
    Writeln('Serial workbench checks: ', Checks);
  except on E: Exception do begin Writeln(E.ClassName, ': ', E.Message); ExitCode := 1; end; end;
end.
