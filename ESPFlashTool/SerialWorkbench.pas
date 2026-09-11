unit SerialWorkbench;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.JSON,
  SerialDebugger, ModbusCRC, AnsiLog;

type
  TSerialSample = record
    Data: TBytes;
    Direction: TDataDirection;
    TimeUS: Int64;
  end;
  TSerialSamples = TArray<TSerialSample>;
  TFrameRule = (frStream, frLine, frDelimiter, frFixed, frIdle, frModbus);

  TSerialDecoder = class
  private
    FPending: TBytes;
    FEncoding: TSerialEncoding;
    function DecodeUTF8(Final: Boolean): string;
  public
    constructor Create(Encoding: TSerialEncoding);
    function Push(const Data: TBytes; Final: Boolean = False): string;
  end;

  TSerialFramer = class
  private
    FBuffer, FDelimiter: TBytes;
    FRule: TFrameRule;
    FLength: Integer;
    FGapUS, FLastUS: Int64;
    procedure Take(Count: Integer; Output: TList<TBytes>);
  public
    constructor Create(Rule: TFrameRule; const Delimiter: TBytes;
      FixedLength: Integer; GapUS: Int64);
    procedure Push(const Data: TBytes; TimeUS: Int64; Output: TList<TBytes>);
    procedure Flush(Output: TList<TBytes>);
    function Pending: TBytes;
  end;

  TSerialCommand = record
    Name, Payload: string;
    Hex: Boolean;
    Encoding: TSerialEncoding;
    Ending: TLineEnding;
    IntervalMS, RepeatCount: Integer;
    function Bytes: TBytes;
  end;

  TCommandScheduler = class
  private
    FActive: Boolean;
    FNextUS: Int64;
    FRemaining, FSent, FIntervalMS: Integer;
  public
    procedure Start(const Command: TSerialCommand; NowUS: Int64);
    procedure Stop;
    function Due(NowUS: Int64): Boolean;
    property Active: Boolean read FActive;
    property Sent: Integer read FSent;
  end;

function EncodeSerialText(const Text: string; Encoding: TSerialEncoding): TBytes;
function NormalizeSerialText(const Text: string; ShowControls: Boolean): string;
function ModbusSummary(const Data: TBytes): string;
function ModbusFrameLength(const Data: TBytes; Offset: Integer): Integer;
function BuildSerialView(const Samples: TSerialSamples; Encoding: TSerialEncoding;
  Mode: TDisplayMode; Rule: TFrameRule; const Delimiter: TBytes;
  FixedLength, GapMS: Integer; ShowControls, ShowTX, Timestamps, Protocol: Boolean): string;
function FilterSerialText(const Text, Pattern: string; Regex, MatchCase: Boolean): string;
function BuildStyledSerialView(const Samples: TSerialSamples; Encoding: TSerialEncoding;
  Mode: TDisplayMode; Rule: TFrameRule; const Delimiter: TBytes;
  FixedLength, GapMS: Integer; ShowControls, ShowTX, Timestamps, Protocol, AnsiEnabled: Boolean): TStyledLog;
function FilterStyledSerialView(const Source: TStyledLog; const Pattern: string;
  Regex, MatchCase: Boolean): TStyledLog;
procedure WriteCaptureHeader(Stream: TStream; const Metadata: string);
procedure WriteCaptureSample(Stream: TStream; const Sample: TSerialSample);
function LoadSerialCapture(const FileName: string; out Metadata: string): TSerialSamples;
function AnalyzeSerialSamples(const Samples: TSerialSamples; const Metadata: string): string;
function CommandsToJSON(const Commands: TArray<TSerialCommand>): string;
function CommandsFromJSON(const Text: string): TArray<TSerialCommand>;

implementation

uses System.RegularExpressions, System.StrUtils, System.DateUtils, System.Math, Winapi.Windows;

function EncodingObject(Encoding: TSerialEncoding; out Owned: Boolean): TEncoding;
begin
  Owned := False;
  case Encoding of
    seGBK: begin Result := TEncoding.GetEncoding(936); Owned := True; end;
    seASCII: Result := TEncoding.ASCII;
    seUTF16LE: Result := TEncoding.Unicode;
    seUTF16BE: Result := TEncoding.BigEndianUnicode;
  else Result := TEncoding.UTF8;
  end;
end;

function EncodeSerialText(const Text: string; Encoding: TSerialEncoding): TBytes;
var Enc: TEncoding; Owned: Boolean;
begin
  Enc := EncodingObject(Encoding, Owned);
  try Result := Enc.GetBytes(Text); finally if Owned then Enc.Free; end;
end;

constructor TSerialDecoder.Create(Encoding: TSerialEncoding);
begin
  inherited Create;
  FEncoding := Encoding;
end;

function TSerialDecoder.DecodeUTF8(Final: Boolean): string;
var I, J, N, Need, RunStart: Integer; Valid: Boolean; B: TStringBuilder;

  procedure FlushRun;
  begin
    if I > RunStart then B.Append(TEncoding.UTF8.GetString(FPending, RunStart, I - RunStart));
  end;

begin
  B := TStringBuilder.Create;
  try
    N := Length(FPending); I := 0; RunStart := 0;
    while I < N do
    begin
      Need := 0;
      case FPending[I] of
        $00..$7F: Need := 1;
        $C2..$DF: Need := 2;
        $E0..$EF: Need := 3;
        $F0..$F4: Need := 4;
      end;
      Valid := Need = 1;
      if Need > 1 then
        if I + Need <= N then
          Valid := MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
            PAnsiChar(@FPending[I]), Need, nil, 0) > 0
        else
        begin
          // Only a potentially valid prefix may wait for the next serial read.
          Valid := True;
          for J := I + 1 to N - 1 do
            if not (FPending[J] in [$80..$BF]) then Valid := False;
          if I + 1 < N then
            case FPending[I] of
              $E0: Valid := Valid and (FPending[I+1] >= $A0);
              $ED: Valid := Valid and (FPending[I+1] <= $9F);
              $F0: Valid := Valid and (FPending[I+1] >= $90);
              $F4: Valid := Valid and (FPending[I+1] <= $8F);
            end;
          if Valid and not Final then Break;
          Valid := False;
        end;
      if Valid then Inc(I, Need)
      else
      begin
        // A bad byte must not poison all subsequent refreshes of the retained log.
        FlushRun;
        B.Append('\x' + IntToHex(FPending[I], 2));
        Inc(I); RunStart := I;
      end;
    end;
    FlushRun;
    Result := B.ToString;
    FPending := Copy(FPending, I, N - I);
  finally B.Free; end;
end;

function TSerialDecoder.Push(const Data: TBytes; Final: Boolean): string;
var
  N, I, Complete: Integer;
  W: Word;
  Enc: TEncoding;
  Owned: Boolean;
begin
  N := Length(FPending);
  SetLength(FPending, N + Length(Data));
  if Length(Data) > 0 then Move(Data[0], FPending[N], Length(Data));
  if FEncoding = seUTF8 then Exit(DecodeUTF8(Final));
  N := Length(FPending);
  Complete := N;
  if not Final then
    case FEncoding of
      seGBK:
        begin
          I := 0;
          while I < N do
            if FPending[I] in [$81..$FE] then
            begin
              if I + 1 = N then begin Complete := I; Break; end;
              if (FPending[I + 1] in [$40..$FE]) and (FPending[I + 1] <> $7F) then Inc(I, 2)
              else Inc(I);
            end
            else Inc(I);
        end;
      seUTF16LE, seUTF16BE:
        begin
          Complete := N - (N mod 2);
          if Complete >= 2 then
          begin
            if FEncoding = seUTF16LE then
              W := FPending[Complete - 2] or (Word(FPending[Complete - 1]) shl 8)
            else W := (Word(FPending[Complete - 2]) shl 8) or FPending[Complete - 1];
            if (W >= $D800) and (W <= $DBFF) then Dec(Complete, 2);
          end;
        end;
    end;
  Enc := EncodingObject(FEncoding, Owned);
  try Result := Enc.GetString(FPending, 0, Complete);
  finally if Owned then Enc.Free; end;
  FPending := Copy(FPending, Complete, N - Complete);
end;

function NormalizeSerialText(const Text: string; ShowControls: Boolean): string;
var I: Integer; B: TStringBuilder; Ch: Char;
begin
  B := TStringBuilder.Create;
  try
    I := 1;
    while I <= Length(Text) do
    begin
      Ch := Text[I];
      case Ch of
        #13:
          begin
            if (I < Length(Text)) and (Text[I + 1] = #10) then
            begin
              if ShowControls then B.Append('[CRLF]');
              Inc(I);
            end
            else if ShowControls then B.Append('[CR]');
            B.Append(#13);
          end;
        #10: begin if ShowControls then B.Append('[LF]'); B.Append(#13); end;
        #9: if ShowControls then B.Append('[TAB]') else B.Append(Ch);
        #0..#8, #11, #12, #14..#31, #127: B.Append('\x' + IntToHex(Ord(Ch), 2));
      else B.Append(Ch);
      end;
      Inc(I);
    end;
    Result := B.ToString;
  finally B.Free; end;
end;

function ModbusFrameLength(const Data: TBytes; Offset: Integer): Integer;
var Sizes: TList<Integer>; N, F, L: Integer; Part: TBytes;
begin
  Result := 0;
  N := Length(Data) - Offset;
  if (N < 4) or (Data[Offset] > 247) then Exit;
  F := Data[Offset + 1];
  if not ((F and $7F) in [1, 2, 3, 4, 5, 6, 15, 16, 22, 23]) then Exit;
  Sizes := TList<Integer>.Create;
  try
    if (F and $80) <> 0 then Sizes.Add(5)
    else case F of
      1..4: begin Sizes.Add(8); Sizes.Add(5 + Data[Offset + 2]); end;
      5, 6: Sizes.Add(8);
      15, 16: begin Sizes.Add(8); if N >= 7 then Sizes.Add(9 + Data[Offset + 6]); end;
      22: Sizes.Add(10);
      23: begin Sizes.Add(5 + Data[Offset + 2]); if N >= 11 then Sizes.Add(13 + Data[Offset + 10]); end;
    end;
    for L in Sizes do
      if (L >= 5) and (L <= N) and (L <= 256) then
      begin
        Part := Copy(Data, Offset, L);
        if CRC16Modbus(Part) = 0 then Exit(L);
      end;
  finally Sizes.Free; end;
end;

function ModbusSummary(const Data: TBytes): string;
var N, F, I: Integer; C: Word; B: TStringBuilder;
begin
  N := Length(Data);
  if N < 4 then Exit('RTU: incomplete');
  C := CRC16Modbus(Data, N - 2);
  if C <> (Word(Data[N - 2]) or (Word(Data[N - 1]) shl 8)) then
    Exit('CRC ERROR: expected ' + IntToHex(C and $FF, 2) + ' ' + IntToHex(C shr 8, 2));
  F := Data[1];
  Result := Format('CRC OK | ID=%d FC=0x%s', [Data[0], IntToHex(F, 2)]);
  if (F and $80) <> 0 then
  begin
    if N = 5 then Result := Result + Format(' Exception=0x%s', [IntToHex(Data[2], 2)])
    else Result := Result + ' invalid exception length';
    Exit;
  end;
  if (N = 8) and (F in [1, 2, 3, 4, 5, 6, 15, 16]) then
    Result := Result + Format(' Address=%d Value/Count=%d',
      [(Word(Data[2]) shl 8) or Data[3], (Word(Data[4]) shl 8) or Data[5]])
  else if (F in [3, 4, 23]) and (N = Data[2] + 5) and not Odd(Data[2]) then
  begin
    B := TStringBuilder.Create(Result + ' Registers=');
    try
      I := 3;
      while I < N - 2 do
      begin
        if I > 3 then B.Append(',');
        B.Append((Word(Data[I]) shl 8) or Data[I + 1]);
        Inc(I, 2);
      end;
      Result := B.ToString;
    finally B.Free; end;
  end
  else Result := Result + ' Data=' + TSerialDebuggerCore.BytesToHex(Copy(Data, 2, N - 4));
end;

constructor TSerialFramer.Create(Rule: TFrameRule; const Delimiter: TBytes;
  FixedLength: Integer; GapUS: Int64);
begin
  inherited Create;
  if (FixedLength < 1) or (FixedLength > 65536) then raise ERangeError.Create('Frame length: 1..65536');
  if (Rule = frDelimiter) and (Length(Delimiter) = 0) then raise EArgumentException.Create('Empty delimiter');
  if (GapUS < 1000) or (GapUS > 60000000) then raise ERangeError.Create('Gap: 1..60000 ms');
  FRule := Rule; FDelimiter := Copy(Delimiter); FLength := FixedLength; FGapUS := GapUS;
end;

procedure TSerialFramer.Take(Count: Integer; Output: TList<TBytes>);
begin
  Output.Add(Copy(FBuffer, 0, Count));
  FBuffer := Copy(FBuffer, Count, Length(FBuffer) - Count);
end;

procedure TSerialFramer.Push(const Data: TBytes; TimeUS: Int64; Output: TList<TBytes>);
var N, I, J, Count: Integer; Match: Boolean;
begin
  if (FRule in [frIdle, frModbus]) and (Length(FBuffer) > 0) and
    (TimeUS - FLastUS >= FGapUS) then Flush(Output);
  FLastUS := TimeUS;
  N := Length(FBuffer);
  SetLength(FBuffer, N + Length(Data));
  if Length(Data) > 0 then Move(Data[0], FBuffer[N], Length(Data));
  if FRule = frStream then begin Flush(Output); Exit; end;
  repeat
    Count := 0;
    case FRule of
      frFixed: if Length(FBuffer) >= FLength then Count := FLength;
      frLine:
        for I := 0 to High(FBuffer) do
          if FBuffer[I] in [10, 13] then
          begin
            if (FBuffer[I] = 13) and (I = High(FBuffer)) then Break;
            Count := I + 1;
            if (FBuffer[I] = 13) and (FBuffer[I + 1] = 10) then Inc(Count);
            Break;
          end;
      frDelimiter:
        for I := 0 to Length(FBuffer) - Length(FDelimiter) do
        begin
          Match := True;
          for J := 0 to High(FDelimiter) do
            if FBuffer[I + J] <> FDelimiter[J] then begin Match := False; Break; end;
          if Match then begin Count := I + Length(FDelimiter); Break; end;
        end;
      frModbus:
        for I := 0 to Min(High(FBuffer), 65535) do
        begin
          Count := ModbusFrameLength(FBuffer, I);
          if Count > 0 then
          begin
            if I > 0 then Take(I, Output);
            Break;
          end;
        end;
    end;
    if Count > 0 then Take(Count, Output);
  until Count = 0;
  // RTU frames are at most 256 bytes; retain only the possible unfinished suffix.
  if (FRule = frModbus) and (Length(FBuffer) > 256) then Take(Length(FBuffer) - 256, Output);
  while Length(FBuffer) > 65536 do Take(65536, Output);
end;

procedure TSerialFramer.Flush(Output: TList<TBytes>);
begin if Length(FBuffer) > 0 then Take(Length(FBuffer), Output); end;

function TSerialFramer.Pending: TBytes;
begin Result := Copy(FBuffer); end;

function TSerialCommand.Bytes: TBytes;
var Tail: TBytes; N: Integer; EndingText: string;
begin
  if Hex then Result := TSerialDebuggerCore.HexToBytes(Payload)
  else Result := EncodeSerialText(Payload, Encoding);
  case Ending of
    leCR: EndingText := #13;
    leLF: EndingText := #10;
    leCRLF: EndingText := #13#10;
  else EndingText := '';
  end;
  if Hex then Tail := TEncoding.ASCII.GetBytes(EndingText)
  else Tail := EncodeSerialText(EndingText, Encoding);
  N := Length(Result);
  SetLength(Result, N + Length(Tail));
  if Length(Tail) > 0 then Move(Tail[0], Result[N], Length(Tail));
end;

procedure TCommandScheduler.Start(const Command: TSerialCommand; NowUS: Int64);
begin
  if (Command.IntervalMS < 10) or (Command.IntervalMS > 3600000) then
    raise ERangeError.Create('Interval: 10..3600000 ms');
  if (Command.RepeatCount < 0) or (Command.RepeatCount > 1000000) then
    raise ERangeError.Create('Repeat count: 0..1000000');
  if Length(Command.Bytes) = 0 then raise EArgumentException.Create('Empty command');
  FIntervalMS := Command.IntervalMS; FRemaining := Command.RepeatCount;
  if FRemaining = 0 then FRemaining := -1;
  FSent := 0; FNextUS := NowUS; FActive := True;
end;

procedure TCommandScheduler.Stop;
begin FActive := False; end;

function TCommandScheduler.Due(NowUS: Int64): Boolean;
begin
  Result := FActive and (NowUS >= FNextUS);
  if not Result then Exit;
  Inc(FSent);
  if FRemaining > 0 then Dec(FRemaining);
  if FRemaining = 0 then FActive := False;
  FNextUS := NowUS + Int64(FIntervalMS) * 1000;
end;

function BuildSerialView(const Samples: TSerialSamples; Encoding: TSerialEncoding;
  Mode: TDisplayMode; Rule: TFrameRule; const Delimiter: TBytes;
  FixedLength, GapMS: Integer; ShowControls, ShowTX, Timestamps, Protocol: Boolean): string;
begin
  Result := BuildStyledSerialView(Samples, Encoding, Mode, Rule, Delimiter,
    FixedLength, GapMS, ShowControls, ShowTX, Timestamps, Protocol, False).Text;
end;

function BuildStyledSerialView(const Samples: TSerialSamples; Encoding: TSerialEncoding;
  Mode: TDisplayMode; Rule: TFrameRule; const Delimiter: TBytes;
  FixedLength, GapMS: Integer; ShowControls, ShowTX, Timestamps, Protocol, AnsiEnabled: Boolean): TStyledLog;
var
  Decoders: array[TDataDirection] of TSerialDecoder;
  Framers: array[TDataDirection] of TSerialFramer;
  Parsers: array[TDataDirection] of TAnsiLogParser;
  D, LastDirection: TDataDirection;
  Parts: TList<TBytes>;
  Sample: TSerialSample;
  Part: TBytes;
  B: TStyledLogBuilder;
  Plain: TAnsiStyle;
  LastStamps: array[TDataDirection] of Int64;
  AtStart, AtLineStart: Boolean;
  HourDigits: Integer;
  EffectiveRule: TFrameRule;

  procedure AppendText(const Text: string; Dir: TDataDirection; Stamp: Int64; const Style: TAnsiStyle);
  var Ch: Char; MS: Int64;
  begin
    if not Timestamps then
    begin B.Append(Text, Style); Exit; end;
    MS := Max(Int64(0), Stamp) div 1000;
    for Ch in Text do
    begin
      if CharInSet(Ch, [#13, #10]) then
        AtLineStart := True
      else if AtLineStart then
      begin
        B.Append('[' + IntToStr(MS div 3600000).PadLeft(HourDigits, '0'));
        B.Append(Format(':%2.2d:%2.2d.%3.3d] ',
          [(MS div 60000) mod 60, (MS div 1000) mod 60, MS mod 1000]));
        if ShowTX then
          if Dir = ddSend then B.Append('[TX] ') else B.Append('     ');
        AtLineStart := False;
      end;
      B.Append(Ch, Style);
    end;
  end;

  procedure AppendPart(const Data: TBytes; Dir: TDataDirection; Stamp: Int64; IsTail: Boolean);
  var Txt: string; Body: TStyledLog; Span: TAnsiSpan;
  begin
    if Length(Data) = 0 then Exit;
    if Mode = dmHex then Txt := TSerialDebuggerCore.BytesToHex(Data)
    else Txt := Decoders[Dir].Push(Data);
    Body := Default(TStyledLog);
    if AnsiEnabled and (Mode <> dmHex) then Body := Parsers[Dir].Push(Txt)
    else
    begin
      Body.Text := Txt;
      if Txt <> '' then
      begin
        Span.Start := 0; Span.Length := Length(Txt); Span.Style := Plain;
        Body.Spans := [Span];
      end;
    end;
    if (Body.Text = '') and (Mode <> dmMixed) and not Protocol then Exit;
    if (not AtStart) and ((Dir <> LastDirection) or (Rule <> frStream) or (Mode <> dmText) or Protocol) then
      if (B.Length > 0) and not CharInSet(B.LastChar, [#13, #10]) then AppendText(#13#10, Dir, Stamp, Plain);
    if not Timestamps and (AtStart or (Dir <> LastDirection)) and (Dir = ddSend) then B.Append('[TX] ');
    for Span in Body.Spans do
      AppendText(Copy(Body.Text, Span.Start + 1, Span.Length), Dir, Stamp, Span.Style);
    if Mode = dmMixed then
      AppendText(#13#10 + 'HEX: ' + TSerialDebuggerCore.BytesToHex(Data), Dir, Stamp, Plain);
    if Protocol then
    begin
      AppendText('  {', Dir, Stamp, Plain);
      if IsTail then AppendText('pending | ', Dir, Stamp, Plain);
      AppendText(ModbusSummary(Data) + '}', Dir, Stamp, Plain);
    end;
    AtStart := False; LastDirection := Dir;
  end;

begin
  EffectiveRule := Rule;
  // Text line endings are decoded before display, including UTF-16 and split CRLF.
  if (Rule = frLine) and (Mode = dmText) and not Protocol then EffectiveRule := frStream;
  // HEX and mixed views use stable 16-byte rows, never operating-system read blocks.
  if (Rule = frStream) and (Mode <> dmText) then
  begin EffectiveRule := frFixed; FixedLength := 16; end;
  Rule := EffectiveRule;
  Plain := TAnsiStyle.DefaultStyle;
  B := TStyledLogBuilder.Create;
  Parts := TList<TBytes>.Create;
  for D := Low(TDataDirection) to High(TDataDirection) do
  begin
    Decoders[D] := TSerialDecoder.Create(Encoding);
    Parsers[D] := TAnsiLogParser.Create;
    Framers[D] := nil;
  end;
  try
    for D := Low(TDataDirection) to High(TDataDirection) do
      Framers[D] := TSerialFramer.Create(Rule, Delimiter, FixedLength, Int64(GapMS) * 1000);
    AtStart := True; AtLineStart := True; LastDirection := ddReceive;
    HourDigits := 2;
    for D := Low(TDataDirection) to High(TDataDirection) do LastStamps[D] := 0;
    for Sample in Samples do
      HourDigits := Max(HourDigits, Length(IntToStr(Max(Int64(0), Sample.TimeUS) div 3600000000)));
    for Sample in Samples do
    begin
      if (Sample.Direction = ddSend) and not ShowTX then Continue;
      LastStamps[Sample.Direction] := Sample.TimeUS;
      Parts.Clear;
      Framers[Sample.Direction].Push(Sample.Data, Sample.TimeUS, Parts);
      for Part in Parts do AppendPart(Part, Sample.Direction, Sample.TimeUS, False);
    end;
    for D := Low(TDataDirection) to High(TDataDirection) do
      if (D = ddReceive) or ShowTX then
      begin
        AppendPart(Framers[D].Pending, D, LastStamps[D], True);
      end;
    Result := NormalizeStyledLog(B.Document, ShowControls);
  finally
    for D := Low(TDataDirection) to High(TDataDirection) do
    begin Framers[D].Free; Decoders[D].Free; Parsers[D].Free; end;
    Parts.Free; B.Free;
  end;
end;

function FilterStyledSerialView(const Source: TStyledLog; const Pattern: string;
  Regex, MatchCase: Boolean): TStyledLog;
var Start, Stop: Integer; Line: string; B: TStyledLogBuilder;
  R: TRegEx; Options: TRegExOptions; Keep, First: Boolean;
begin
  if Pattern = '' then Exit(Source);
  Options := [];
  if not MatchCase then Include(Options, roIgnoreCase);
  if Regex then R := TRegEx.Create(Pattern, Options);
  B := TStyledLogBuilder.Create;
  try
    Start := 0; First := True;
    while Start <= Length(Source.Text) do
    begin
      Stop := Start;
      while (Stop < Length(Source.Text)) and (Source.Text[Stop + 1] <> #13) do Inc(Stop);
      Line := Copy(Source.Text, Start + 1, Stop - Start);
      if Regex then Keep := R.IsMatch(Line)
      else if MatchCase then Keep := Pos(Pattern, Line) > 0
      else Keep := ContainsText(Line, Pattern);
      if Keep then
      begin
        if not First then B.Append(#13);
        B.AppendRange(Source, Start, Stop - Start); First := False;
      end;
      Start := Stop + 1;
    end;
    Result := B.Document;
  finally B.Free; end;
end;

function FilterSerialText(const Text, Pattern: string; Regex, MatchCase: Boolean): string;
var Lines: TArray<string>; Line: string; B: TStringBuilder; R: TRegEx; Options: TRegExOptions; Keep: Boolean;
begin
  if Pattern = '' then Exit(Text);
  Options := [];
  if not MatchCase then Include(Options, roIgnoreCase);
  if Regex then R := TRegEx.Create(Pattern, Options);
  Lines := Text.Split([#13]);
  B := TStringBuilder.Create;
  try
    for Line in Lines do
    begin
      if Regex then Keep := R.IsMatch(Line)
      else if MatchCase then Keep := Pos(Pattern, Line) > 0
      else Keep := ContainsText(Line, Pattern);
      if Keep then
      begin if B.Length > 0 then B.Append(#13); B.Append(Line); end;
    end;
    Result := B.ToString;
  finally B.Free; end;
end;

procedure WriteJSONLine(Stream: TStream; Value: TJSONObject);
var Data: TBytes;
begin
  Data := TEncoding.UTF8.GetBytes(Value.ToJSON + #10);
  if Length(Data) > 0 then Stream.WriteBuffer(Data[0], Length(Data));
end;

procedure WriteCaptureHeader(Stream: TStream; const Metadata: string);
var O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.AddPair('format', 'espserial'); O.AddPair('version', TJSONNumber.Create(1));
    O.AddPair('clock', 'host-monotonic-us'); O.AddPair('metadata', Metadata);
    O.AddPair('created_utc', DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True));
    WriteJSONLine(Stream, O);
  finally O.Free; end;
end;

procedure WriteCaptureSample(Stream: TStream; const Sample: TSerialSample);
var O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.AddPair('t_us', TJSONNumber.Create(Sample.TimeUS));
    if Sample.Direction = ddReceive then O.AddPair('dir', 'rx') else O.AddPair('dir', 'tx');
    O.AddPair('hex', TSerialDebuggerCore.BytesToHex(Sample.Data, ''));
    WriteJSONLine(Stream, O);
  finally O.Free; end;
end;

function LoadSerialCapture(const FileName: string; out Metadata: string): TSerialSamples;
var
  Stream: TFileStream; Reader: TStreamReader; V: TJSONValue; O: TJSONObject;
  List: TList<TSerialSample>; Sample: TSerialSample; Line, Dir: string;
  N, LineNo: Integer; PreviousUS: Int64;
begin
  Metadata := '';
  List := TList<TSerialSample>.Create;
  try
    Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
    try
      if Stream.Size > 64 * 1024 * 1024 then raise ERangeError.Create('Capture exceeds 64 MiB; open a rotated segment');
      if SameText(ExtractFileExt(FileName), '.bin') then
      begin
        Metadata := 'legacy-bin; timing=unknown; direction=rx';
        while Stream.Position < Stream.Size do
        begin
          N := Min(Int64(4096), Stream.Size - Stream.Position);
          SetLength(Sample.Data, N); Stream.ReadBuffer(Sample.Data[0], N);
          Sample.Direction := ddReceive; Sample.TimeUS := 0;
          List.Add(Sample);
        end;
      end
      else
      begin
        Reader := TStreamReader.Create(Stream, TEncoding.UTF8, True, 65536);
        try
          LineNo := 0; PreviousUS := -1;
          while not Reader.EndOfStream do
          begin
            Line := Reader.ReadLine; Inc(LineNo);
            if Length(Line) > 262144 then raise ERangeError.Create('Capture record exceeds 256 KiB');
            V := TJSONObject.ParseJSONValue(Line);
            try
              if not (V is TJSONObject) then raise EConvertError.CreateFmt('Invalid capture JSON at line %d', [LineNo]);
              O := TJSONObject(V);
              if LineNo = 1 then
              begin
                if (O.GetValue<string>('format', '') <> 'espserial') or
                  (O.GetValue<Integer>('version', 0) <> 1) then raise EConvertError.Create('Unsupported capture format');
                Metadata := O.GetValue<string>('metadata', '') + '; created_utc=' + O.GetValue<string>('created_utc', '');
                Continue;
              end;
              Sample.TimeUS := O.GetValue<Int64>('t_us', -1);
              if Sample.TimeUS < PreviousUS then raise EConvertError.Create('Invalid capture timestamp order');
              if Sample.TimeUS < 0 then raise EConvertError.Create('Invalid capture timestamp');
              PreviousUS := Sample.TimeUS;
              Dir := O.GetValue<string>('dir', '');
              if Dir = 'rx' then Sample.Direction := ddReceive
              else if Dir = 'tx' then Sample.Direction := ddSend
              else raise EConvertError.Create('Invalid capture direction');
              Sample.Data := TSerialDebuggerCore.HexToBytes(O.GetValue<string>('hex', ''));
              List.Add(Sample);
            finally V.Free; end;
            if List.Count > 250000 then raise ERangeError.Create('Capture exceeds 250000 records');
          end;
          if LineNo = 0 then raise EConvertError.Create('Empty capture file');
        finally Reader.Free; end;
      end;
    finally Stream.Free; end;
    Result := List.ToArray;
  finally List.Free; end;
end;

function AnalyzeSerialSamples(const Samples: TSerialSamples; const Metadata: string): string;
var
  RX, TX, CR, LF, CRLF, Nulls, Controls, ValidRTU: Int64;
  Prev: Integer; I: Integer; Sample: TSerialSample; SB: TStringBuilder;
  Framer: TSerialFramer; Parts: TList<TBytes>; Part: TBytes;
begin
  RX := 0; TX := 0; CR := 0; LF := 0; CRLF := 0; Nulls := 0; Controls := 0; ValidRTU := 0; Prev := -1;
  Framer := TSerialFramer.Create(frModbus, nil, 8, 50000);
  Parts := TList<TBytes>.Create;
  try
    for Sample in Samples do
      if Sample.Direction = ddSend then Inc(TX, Length(Sample.Data))
      else
      begin
        Inc(RX, Length(Sample.Data));
        for I := 0 to High(Sample.Data) do
        begin
          if Sample.Data[I] = 13 then Inc(CR);
          if Sample.Data[I] = 10 then begin Inc(LF); if Prev = 13 then Inc(CRLF); end;
          if Sample.Data[I] = 0 then Inc(Nulls);
          if (Sample.Data[I] < 32) and not (Sample.Data[I] in [9, 10, 13]) then Inc(Controls);
          Prev := Sample.Data[I];
        end;
        Parts.Clear; Framer.Push(Sample.Data, Sample.TimeUS, Parts);
        for Part in Parts do if (Length(Part) >= 4) and (CRC16Modbus(Part) = 0) then Inc(ValidRTU);
      end;
  finally Parts.Free; Framer.Free; end;
  SB := TStringBuilder.Create;
  try
    SB.AppendLine('串口录制分析'); SB.AppendLine(Metadata);
    SB.AppendLine(Format('记录数: %d；RX: %d 字节；TX: %d 字节', [Length(Samples), RX, TX]));
    SB.AppendLine(Format('RX 换行: CRLF=%d，单独 CR=%d，单独 LF=%d', [CRLF, CR - CRLF, LF - CRLF]));
    SB.AppendLine(Format('RX: NUL=%d，其他控制字节=%d，校验通过的 RTU 候选帧=%d', [Nulls, Controls, ValidRTU]));
    if ValidRTU >= 2 then SB.AppendLine('建议: HEX 显示，Modbus RTU 分帧；检查功能码和设备地址是否符合现场协议。')
    else if (RX > 0) and (Controls * 100 < RX) then
      SB.AppendLine('建议: 文本连续显示，按原始 CR/LF 呈现；保留空格、空行。编码需结合实际文字确认。')
    else SB.AppendLine('建议: 先用 HEX/混合显示；现有样本不足以确定编码或协议，不自动丢弃字节。');
    if Pos('timing=unknown', Metadata) > 0 then
      SB.AppendLine('旧 BIN 没有时间和发送方向信息，不能据此推断帧间隔。')
    else SB.AppendLine('时间戳是主机读取/写入块的时间，不是线上逐字节时序。');
    SB.AppendLine('报告只建议显示和分析规则，不自动修改或重发设备数据。');
    Result := SB.ToString;
  finally SB.Free; end;
end;

function CommandsToJSON(const Commands: TArray<TSerialCommand>): string;
var Root, O: TJSONObject; A: TJSONArray; C: TSerialCommand;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('version', TJSONNumber.Create(1)); A := TJSONArray.Create; Root.AddPair('commands', A);
    for C in Commands do
    begin
      O := TJSONObject.Create; A.AddElement(O);
      O.AddPair('name', C.Name); O.AddPair('payload', C.Payload); O.AddPair('hex', TJSONBool.Create(C.Hex));
      O.AddPair('encoding', TJSONNumber.Create(Ord(C.Encoding))); O.AddPair('ending', TJSONNumber.Create(Ord(C.Ending)));
      O.AddPair('interval_ms', TJSONNumber.Create(C.IntervalMS)); O.AddPair('count', TJSONNumber.Create(C.RepeatCount));
    end;
    Result := Root.ToJSON;
  finally Root.Free; end;
end;

function CommandsFromJSON(const Text: string): TArray<TSerialCommand>;
var V: TJSONValue; Root, O: TJSONObject; A: TJSONArray; I, N: Integer; C: TSerialCommand;
begin
  V := TJSONObject.ParseJSONValue(Text);
  try
    if not (V is TJSONObject) then raise EConvertError.Create('Invalid command JSON');
    Root := TJSONObject(V);
    if Root.GetValue<Integer>('version', 0) <> 1 then raise EConvertError.Create('Unsupported command version');
    if not (Root.GetValue('commands') is TJSONArray) then raise EConvertError.Create('Missing commands array');
    A := TJSONArray(Root.GetValue('commands'));
    if A.Count > 500 then raise ERangeError.Create('Command library exceeds 500 items');
    SetLength(Result, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A.Items[I] is TJSONObject) then raise EConvertError.Create('Invalid command');
      O := TJSONObject(A.Items[I]);
      C.Name := O.GetValue<string>('name', ''); C.Payload := O.GetValue<string>('payload', '');
      if (Length(C.Name) > 200) or (Length(C.Payload) > 65536) then raise ERangeError.Create('Command text too long');
      C.Hex := O.GetValue<Boolean>('hex', False);
      N := O.GetValue<Integer>('encoding', 0);
      if (N < 0) or (N > Ord(High(TSerialEncoding))) then raise ERangeError.Create('Invalid encoding');
      C.Encoding := TSerialEncoding(N); N := O.GetValue<Integer>('ending', 0);
      if (N < 0) or (N > Ord(High(TLineEnding))) then raise ERangeError.Create('Invalid ending');
      C.Ending := TLineEnding(N);
      C.IntervalMS := O.GetValue<Integer>('interval_ms', 1000); C.RepeatCount := O.GetValue<Integer>('count', 1);
      if (C.IntervalMS < 10) or (C.IntervalMS > 3600000) or (C.RepeatCount < 0) or (C.RepeatCount > 1000000) then
        raise ERangeError.Create('Invalid schedule');
      if C.Hex then TSerialDebuggerCore.HexToBytes(C.Payload);
      Result[I] := C;
    end;
  finally V.Free; end;
end;

end.
