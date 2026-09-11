program SerialUITests;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows, Winapi.Messages, Winapi.RichEdit,
  System.SysUtils, System.Classes, System.IOUtils, System.IniFiles, System.Types,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ComCtrls, Vcl.Graphics,
  SerialDebugFrame in '..\ESPFlashTool\SerialDebugFrame.pas',
  SerialDebugger in '..\ESPFlashTool\SerialDebugger.pas',
  SerialWorkbench in '..\ESPFlashTool\SerialWorkbench.pas',
  AnsiLog in '..\ESPFlashTool\AnsiLog.pas',
  ModbusCRC in '..\ESPFlashTool\ModbusCRC.pas',
  SerialPortUtils in '..\ESPFlashTool\SerialPortUtils.pas';

var Checks: Integer;

procedure Check(Value: Boolean; const Name: string);
begin Inc(Checks); if not Value then raise Exception.Create(Name); end;

function Edit(Frame: TframeSerialDebug; const Name: string): TEdit;
begin Result := Frame.FindComponent(Name) as TEdit; end;

function Combo(Frame: TframeSerialDebug; const Name: string): TComboBox;
begin Result := Frame.FindComponent(Name) as TComboBox; end;

procedure Click(Frame: TframeSerialDebug; Tag: Integer);
var I: Integer;
begin
  for I := 0 to Frame.ComponentCount - 1 do
    if (Frame.Components[I] is TButton) and (TButton(Frame.Components[I]).Tag = Tag) then
    begin TButton(Frame.Components[I]).Click; Exit; end;
  raise Exception.Create('Button not found');
end;

function Canonical(const Text: string): string;
begin Result := NormalizeSerialText(Text, False); end;

procedure Run;
var Form: TForm; Frame, Reloaded: TframeSerialDebug; Log: TRichEdit;
  Ini: TIniFile; Text, Path: string; I, FirstY, SecondY, ThirdY, BodyX, Index: Integer;
  PF: TParaFormat2; Pt: TPoint; CapturePath, Meta: string; Loaded: TSerialSamples;
  CF: TCharFormat2;

  procedure SelectWord(const WordText: string);
  var Offset: Integer;
  begin
    Offset := Pos(WordText, Canonical(Log.Text)) - 1;
    Check(Offset >= 0, 'Styled word exists: ' + WordText);
    Log.SelStart := Offset; Log.SelLength := Length(WordText);
    FillChar(CF, SizeOf(CF), 0); CF.cbSize := SizeOf(CF);
    SendMessage(Log.Handle, EM_GETCHARFORMAT, SCF_SELECTION, LPARAM(@CF));
  end;

begin
  Form := TForm.CreateNew(nil); Form.Caption := 'ESP Flash Tool - Serial UI Test';
  Form.ClientWidth := 934; Form.ClientHeight := 660;
  Frame := TframeSerialDebug.Create(Form); Frame.Parent := Form; Frame.Align := alClient;
  Path := TPath.Combine(ExtractFilePath(ParamStr(0)), 'serial_ui_test.ini');
  try
    Frame.HandleNeeded; Form.HandleNeeded;
    Check(Combo(Frame, 'Baud').Items.IndexOf('74880') >= 0, 'ESP8266 ROM baud remains available');
    Check(not (Frame.FindComponent('AutoReconnect') as TCheckBox).Checked, 'No automatic reconnect by default');
    Check((Frame.FindComponent('AnsiStyles') as TCheckBox).Checked, 'ANSI styles enabled by default');
    Frame.AcceptSample(TEncoding.UTF8.GetBytes('  first'#13), ddReceive, SerialTimestampUS);
    Frame.AcceptSample(TEncoding.UTF8.GetBytes(#10'second'#13#10#13#10'fourth'), ddReceive, SerialTimestampUS);
    Text := Frame.VisibleText;
    Check(Canonical(Text) = '  first'#13'second'#13#13'fourth', 'RichEdit has exactly source line breaks');
    Check(Pos('[RX]', Text) = 0, 'No RX prefix');
    Log := Frame.FindComponent('ReceiveLog') as TRichEdit;
    Check(SameText(Log.SelAttributes.Name, 'Consolas'), 'Rendered log uses the configured monospace face');
    Check(Log.SelAttributes.Size = 11, 'Readable 11 point log');
    Check((Log.Left >= 8) and (Log.Top >= 6), 'Log has stable inner margins');
    FillChar(PF, SizeOf(PF), 0); PF.cbSize := SizeOf(PF);
    SendMessage(Log.Handle, EM_GETPARAFORMAT, 0, LPARAM(@PF));
    Check((PF.dySpaceBefore = 0) and (PF.dySpaceAfter = 0) and (PF.bLineSpacingRule = 0), 'Single spaced paragraphs');
    Frame.StartRecording;
    CapturePath := Frame.CaptureFileName;
    Frame.SetDisplayPaused(True);
    I := Frame.RXBytes;
    Frame.AcceptSample(TEncoding.UTF8.GetBytes(' paused'), ddReceive, SerialTimestampUS);
    Check(Frame.RXBytes = I + 7, 'Pause continues RX counting');
    Frame.StopRecording;
    Loaded := LoadSerialCapture(CapturePath, Meta);
    Check((Length(Loaded) = 1) and (Length(Loaded[0].Data) = 7), 'Pause continues recording');
    Check(Frame.VisibleText = Text, 'Pause freezes only display');
    Frame.SetDisplayPaused(False);
    Check(Pos('paused', Frame.VisibleText) > 0, 'Resume includes paused data');
    Edit(Frame, 'Search').Text := 'second';
    (Frame.FindComponent('Filter') as TCheckBox).Checked := True;
    Check(Canonical(Frame.VisibleText) = 'second', 'UI filter');
    (Frame.FindComponent('Filter') as TCheckBox).Checked := False;
    Check(Pos('fourth', Frame.VisibleText) > 0, 'Filter removal restores bytes');
    Edit(Frame, 'Search').Text := '';
    Frame.SetLanguage(sdlEnglish);
    Check(Combo(Frame, 'FrameRule').Text = 'Continuous', 'English framing');
    Frame.SetLanguage(sdlChinese);
    Check(Combo(Frame, 'FrameRule').ItemIndex = 0, 'Language preserves selection');

    Frame.LoadSettings(Path);
    Edit(Frame, 'CommandName').Text := #$4E2D#$6587 + ' command';
    (Frame.FindComponent('CommandPayload') as TMemo).Text := 'AT'#13#10'GMR';
    Click(Frame, 21);
    (Frame.FindComponent('AnsiStyles') as TCheckBox).Checked := False;
    Frame.SaveSettings(Path);
    Ini := TIniFile.Create(Path);
    try
      Check(Ini.ReadString('SerialDebug', 'BaudRate', '') = '115200', 'Windows INI reads new settings');
      Check(CommandsFromJSON(Ini.ReadString('SerialWorkbench', 'Commands', ''))[0].Name =
        Edit(Frame, 'CommandName').Text, 'Windows INI reads Unicode command');
      Ini.WriteString('Settings', 'Firmware', #$56FA#$4EF6 + '.bin');
    finally Ini.Free; end;
    Frame.Name := 'PrimarySerialFrame';
    Reloaded := TframeSerialDebug.Create(Form);
    try
      Reloaded.LoadSettings(Path);
      Check((Reloaded.FindComponent('CommandList') as TListBox).Items.Count = 1, 'Command library persists');
      Check(Edit(Reloaded, 'CommandName').Text = Edit(Frame, 'CommandName').Text, 'Unicode command name persists');
      Check(not (Reloaded.FindComponent('AnsiStyles') as TCheckBox).Checked, 'ANSI preference persists');
      Reloaded.SaveSettings(Path);
    finally Reloaded.Free; end;
    (Frame.FindComponent('AnsiStyles') as TCheckBox).Checked := True;
    Ini := TIniFile.Create(Path);
    try Check(Ini.ReadString('Settings', 'Firmware', '') = #$56FA#$4EF6 + '.bin', 'Serial save preserves main settings');
    finally Ini.Free; end;

    Frame.LoadReplay(CapturePath);
    Check(Frame.ReplayMode, 'Local replay mode');
    (Frame.FindComponent('ReplayPosition') as TTrackBar).Position := 1000;
    Check(Pos('paused', Frame.VisibleText) > 0, 'Seek replays recorded data');
    I := Frame.TXBytes;
    (Frame.FindComponent('SendText') as TMemo).Text := 'NEVER SEND';
    Click(Frame, 10);
    Check(Frame.TXBytes = I, 'Replay cannot transmit');
    Check(Pos(#$56DE#$653E, (Frame.FindComponent('Notice') as TLabel).Caption) > 0, 'Replay guard is explicit');
    Click(Frame, 33);
    Check(not Frame.ReplayMode, 'Return to live mode');
    TFile.Delete(CapturePath);
    Click(Frame, 4);
    Frame.AcceptSample(TEncoding.UTF8.GetBytes('line1'#13#10'line2'#13#10'line3'), ddReceive, SerialTimestampUS);
    Frame.VisibleText;
    Pt := Point(0,0); SendMessage(Log.Handle, EM_POSFROMCHAR, WPARAM(@Pt), 0); FirstY := Pt.Y;
    Pt := Point(0,0); SendMessage(Log.Handle, EM_POSFROMCHAR, WPARAM(@Pt), 6); SecondY := Pt.Y;
    Pt := Point(0,0); SendMessage(Log.Handle, EM_POSFROMCHAR, WPARAM(@Pt), 12); ThirdY := Pt.Y;
    Check((SecondY - FirstY = ThirdY - SecondY) and (SecondY > FirstY), 'Equal rendered line spacing');
    Check(SecondY - FirstY <= 24, 'No visual blank paragraph between consecutive lines');
    (Frame.FindComponent('Timestamp') as TCheckBox).Checked := True;
    Frame.VisibleText;
    Check(Pos('] ', Log.Lines[0]) > 0, 'First row has timestamp');
    Check(Pos('] ', Log.Lines[1]) = Pos('] ', Log.Lines[0]), 'Second row has equal timestamp width');
    Check(Pos('line1', Log.Lines[0]) = Pos('line2', Log.Lines[1]), 'Body starts at same column');
    Check(Pos('line2', Log.Lines[1]) = Pos('line3', Log.Lines[2]), 'Third body starts at same column');
    Index := Pos('line1', Log.Lines[0]) - 1;
    Pt := Point(0, 0); SendMessage(Log.Handle, EM_POSFROMCHAR, WPARAM(@Pt), Index); BodyX := Pt.X;
    Index := SendMessage(Log.Handle, EM_LINEINDEX, 1, 0) + Pos('line2', Log.Lines[1]) - 1;
    Pt := Point(0, 0); SendMessage(Log.Handle, EM_POSFROMCHAR, WPARAM(@Pt), Index);
    Check(Pt.X = BodyX, 'Native pixel positions of message columns align');
    Check(SameText(Log.SelAttributes.Name, 'Consolas') and (Log.SelAttributes.Size = 11),
      'Font remains stable after refresh and timestamp change');
    (Frame.FindComponent('Timestamp') as TCheckBox).Checked := False;
    Check(Canonical(Frame.VisibleText) = 'line1'#13'line2'#13'line3', 'Disabling timestamps restores plain data');
    Click(Frame, 4);
    Frame.StartRecording; CapturePath := Frame.CaptureFileName;
    Frame.AcceptSample(TEncoding.UTF8.GetBytes(#27'[35'), ddReceive, SerialTimestampUS);
    Check(Frame.VisibleText = '', 'Incomplete ANSI has no visible fragment');
    Frame.AcceptSample(TEncoding.UTF8.GetBytes('mFunction'#27'[0m normal'#13#10 +
      #27'[1;3;4;38;2;12;34;56;48;2;250;240;230mStyled'#27'[m reset'), ddReceive, SerialTimestampUS);
    Frame.StopRecording;
    Text := Frame.VisibleText;
    Check(Canonical(Text) = 'Function normal'#13'Styled reset', 'RichEdit contains no ANSI artifacts');
    SelectWord('Function');
    Check(COLORREF(ColorToRGB(Log.SelAttributes.Color)) = RGB(128,0,128), 'Native text is magenta for SGR 35');
    SelectWord('normal');
    Check(ColorToRGB(Log.SelAttributes.Color) = ColorToRGB(Log.Font.Color), 'Native reset restores foreground');
    SelectWord('Styled');
    Check((CF.crTextColor = RGB(12,34,56)) and (CF.crBackColor = RGB(250,240,230)), 'Native true-color foreground and background');
    Check(Log.SelAttributes.Style = [fsBold, fsItalic, fsUnderline], 'Native bold italic and underline');
    SelectWord('reset');
    Check((Log.SelAttributes.Style = []) and (CF.crBackColor = COLORREF(ColorToRGB(Log.Color))), 'Native reset clears emphasis and background');
    Edit(Frame, 'Search').Text := 'Styled';
    (Frame.FindComponent('Filter') as TCheckBox).Checked := True;
    Check(Canonical(Frame.VisibleText) = 'Styled reset', 'ANSI-aware search matches only rendered text');
    SelectWord('Styled');
    Check(CF.crTextColor = RGB(12,34,56), 'Native colors survive line filtering');
    (Frame.FindComponent('Filter') as TCheckBox).Checked := False;
    (Frame.FindComponent('AnsiStyles') as TCheckBox).Checked := False;
    Check(Pos('\x1B[35m', Frame.VisibleText) > 0, 'ANSI off exposes raw escape bytes');
    SelectWord('Styled');
    Check((Log.SelAttributes.Style = []) and (CF.crTextColor = COLORREF(ColorToRGB(Log.Font.Color))) and
      (CF.crBackColor = COLORREF(ColorToRGB(Log.Color))), 'Disabling ANSI clears all native styles');
    (Frame.FindComponent('AnsiStyles') as TCheckBox).Checked := True;
    (Frame.FindComponent('Timestamp') as TCheckBox).Checked := True;
    Frame.VisibleText;
    SelectWord('[00:');
    Check((Log.SelAttributes.Style = []) and (CF.crTextColor = COLORREF(ColorToRGB(Log.Font.Color))), 'Host timestamp is not colored by ANSI');
    SelectWord('Styled'); Check(CF.crTextColor = RGB(12,34,56), 'Color offsets account for host timestamp');
    Loaded := LoadSerialCapture(CapturePath, Meta);
    Check((Length(Loaded) = 2) and (Loaded[0].Data[0] = 27), 'Native capture preserves ANSI escape byte');
    Frame.LoadReplay(CapturePath);
    (Frame.FindComponent('ReplayPosition') as TTrackBar).Position := 1000;
    Frame.VisibleText;
    SelectWord('Function'); Check(CF.crTextColor = RGB(128,0,128), 'Local replay restores native ANSI styling');
    Click(Frame, 33); TFile.Delete(CapturePath);
    Combo(Frame, 'DisplayMode').ItemIndex := Ord(dmHex);
    Combo(Frame, 'DisplayMode').OnChange(Combo(Frame, 'DisplayMode'));
    Check(not (Frame.FindComponent('AnsiStyles') as TCheckBox).Enabled, 'HEX view disables ANSI control');
    Combo(Frame, 'DisplayMode').ItemIndex := Ord(dmText);
    Combo(Frame, 'DisplayMode').OnChange(Combo(Frame, 'DisplayMode'));
    Check((Frame.FindComponent('AnsiStyles') as TCheckBox).Enabled, 'Text view restores ANSI control');
    (Frame.FindComponent('Timestamp') as TCheckBox).Checked := False;
    Click(Frame, 4);
    Frame.StartRecording; CapturePath := Frame.CaptureFileName;
    I := Frame.RXBytes;
    Frame.AcceptSample(TEncoding.UTF8.GetBytes('jump to UBOOT'), ddReceive, SerialTimestampUS);
    Check(Frame.VisibleText = 'jump to UBOOT', 'Live log before malformed UTF-8');
    Frame.AcceptSample([$FD], ddReceive, SerialTimestampUS);
    Check(Frame.VisibleText = 'jump to UBOOT\xFD', 'Bad receive byte is visible without rendering exception');
    Frame.AcceptSample(TEncoding.UTF8.GetBytes(#13#10#27'[35mREADY'#27'[m'), ddReceive, SerialTimestampUS);
    Check(Canonical(Frame.VisibleText) = 'jump to UBOOT\xFD'#13'READY', 'Log continues updating after invalid UTF-8');
    SelectWord('READY'); Check(CF.crTextColor = RGB(128,0,128), 'ANSI still applies after malformed byte');
    Check(Frame.RXBytes = I + 29, 'RX count is original bytes, not escape-marker length');
    Frame.StopRecording;
    Loaded := LoadSerialCapture(CapturePath, Meta);
    Check((Length(Loaded) = 3) and (Length(Loaded[1].Data) = 1) and (Loaded[1].Data[0] = $FD),
      'Recording keeps the original malformed byte unchanged');
    Frame.LoadReplay(CapturePath);
    (Frame.FindComponent('ReplayPosition') as TTrackBar).Position := 1000;
    Check(Canonical(Frame.VisibleText) = 'jump to UBOOT\xFD'#13'READY', 'Malformed UTF-8 capture replays without freezing');
    Click(Frame, 33); TFile.Delete(CapturePath);
    if ParamCount > 0 then
    begin
      CapturePath := ExpandFileName(ParamStr(1));
      Loaded := LoadSerialCapture(CapturePath, Meta);
      Frame.LoadReplay(CapturePath);
      (Frame.FindComponent('ReplayPosition') as TTrackBar).Position := 1000;
      Text := BuildStyledSerialView(Loaded, seUTF8, dmText, frStream, nil, 8, 50,
        False, True, False, False, True).Text;
      Check(Canonical(Frame.VisibleText) = Text, 'Original saved capture renders fully in native RichEdit');
      Frame.AcceptSample(TEncoding.UTF8.GetBytes(#13#10'CAPTURE_RENDER_END'), ddReceive, SerialTimestampUS);
      Check(Canonical(Frame.VisibleText).EndsWith('CAPTURE_RENDER_END'), 'Rendering still advances after the complete original capture');
      Click(Frame, 33);
    end;
    for I := 0 to Frame.ComponentCount - 1 do
      if Frame.Components[I] is TPageControl then
        Check(TPageControl(Frame.Components[I]).PageCount = 4, 'Four workbench tabs');

  finally Form.Free; if FileExists(Path) then TFile.Delete(Path); end;
end;

begin
  try Application.Initialize; Run; Writeln('Serial UI checks: ', Checks);
  except on E: Exception do begin Writeln(E.ClassName, ': ', E.Message); ExitCode := 1; end; end;
end.
