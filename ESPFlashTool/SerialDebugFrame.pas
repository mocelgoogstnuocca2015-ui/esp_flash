unit SerialDebugFrame;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  System.Generics.Collections, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Vcl.ExtCtrls, Vcl.ComCtrls, SerialDebugger, SerialWorkbench, AnsiLog;

type
  TSerialDebugLanguage = (sdlEnglish, sdlChinese);

  TframeSerialDebug = class(TFrame)
  private
    FLanguage: TSerialDebugLanguage;
    FCaptions: TDictionary<TControl, string>;
    FSerial: TSerialDebuggerCore;
    FTimer: TTimer;
    FSamples: TList<TSerialSample>;
    FCommands: TList<TSerialCommand>;
    FScheduler: TCommandScheduler;
    FTimedBytes: TBytes;
    FReplay: TSerialSamples;
    FReplayIndex: Integer;
    FReplayMode, FPlaying, FPaused, FDirty, FClosing, FUpdating: Boolean;
    FWantConnection, FConnecting: Boolean;
    FCommandsValid: Boolean;
    FStartUS, FReconnectUS, FReplayStartUS, FReplayBaseUS: Int64;
    FReplaySpeed: Double;
    FRX, FTX, FLastRX, FLastTX, FRateUS, FLastPaintUS: Int64;
    FViewBytes, FDropped, FRecordCount: Integer;
    FRecord: TFileStream;
    FSendFile: TFileStream;
    FCapturePath, FMetadata, FReplayMetadata, FSavedPortName, FConfigFile: string;
    FPorts: TStringList;
    FPages: TPageControl;
    FMonitor, FCommandPage, FCapturePage, FLinePage: TTabSheet;
    FPort, FBaud, FBits, FStop, FParity, FEncoding, FMode, FRule: TComboBox;
    FEnding, FFlow, FSpeed, FCmdEncoding, FCmdEnding: TComboBox;
    FDelimiter, FLength, FGap, FSearch, FCmdName, FInterval, FCount: TEdit;
    FReconnectDelay: TEdit;
    FTimestamp, FScroll, FShowTX, FControls, FANSI, FHexSend, FRegex, FCase: TCheckBox;
    FFilter, FProtocol, FRecording, FAutoReconnect, FDTR, FRTS, FCmdHex: TCheckBox;
    FConnectButton, FPauseButton, FPlayButton: TButton;
    FLog: TRichEdit;
    FSend, FCmdPayload, FReport: TMemo;
    FCommandList: TListBox;
    FSeek: TTrackBar;
    FStatus, FNotice, FCaptureStatus, FReplayStatus, FLineStatus, FScheduleStatus: TLabel;
    function Tr(const Chinese, English: string): string;
    procedure CaptionFor(Control: TControl; const Chinese, English: string);
    function Row(Parent: TWinControl; Height: Integer): TScrollBox;
    function LabelAt(Parent: TWinControl; X, Y, W: Integer; const CN, EN: string): TLabel;
    function ComboAt(Parent: TWinControl; const ID, CN, EN, Items: string;
      X, W, Selected: Integer): TComboBox;
    function EditAt(Parent: TWinControl; const ID, CN, EN, Value: string;
      X, W: Integer): TEdit;
    function CheckAt(Parent: TWinControl; const ID, CN, EN: string;
      X, W: Integer; Checked: Boolean): TCheckBox;
    function ButtonAt(Parent: TWinControl; const CN, EN: string; X, W, Action: Integer): TButton;
    procedure BuildUI;
    procedure ActionClick(Sender: TObject);
    procedure Changed(Sender: TObject);
    procedure Tick(Sender: TObject);
    procedure SendKey(Sender: TObject; var Key: Char);
    procedure RefreshPorts;
    procedure ConnectPort;
    procedure DisconnectPort(UserRequested: Boolean);
    procedure Connected(Sender: TObject);
    procedure Disconnected(Sender: TObject);
    procedure SerialError(const Msg: string);
    procedure SerialData(const Data: TBytes; Direction: TDataDirection; TimestampUS: Int64);
    procedure SetNotice(const Msg: string; IsError: Boolean = False);
    procedure ClearView;
    procedure AppendSample(const Sample: TSerialSample);
    procedure UpdateConnectionControls;
    function ConnectionMetadata: string;
    procedure RenderView;
    procedure FindText(Backwards: Boolean);
    function ReadCommand: TSerialCommand;
    procedure SelectCommand(Sender: TObject);
    procedure UpdateCommandList;
    procedure PersistCommands;
    procedure SendBytes(const Data: TBytes);
    procedure StopSending;
    procedure SeekReplay(Sender: TObject);
    procedure UpdateReplayStatus;
    procedure SaveText(const Text, DefaultName: string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetLanguage(Lang: TSerialDebugLanguage);
    procedure LoadSettings(const IniFile: string);
    procedure SaveSettings(const IniFile: string);
    procedure AcceptSample(const Data: TBytes; Direction: TDataDirection; TimestampUS: Int64);
    procedure SetDisplayPaused(Value: Boolean);
    procedure StartRecording;
    procedure StopRecording;
    procedure LoadReplay(const FileName: string);
    function VisibleText: string;
    property RXBytes: Int64 read FRX;
    property TXBytes: Int64 read FTX;
    property CaptureFileName: string read FCapturePath;
    property ReplayMode: Boolean read FReplayMode;
    property Language: TSerialDebugLanguage read FLanguage write SetLanguage;
  end;

implementation

uses
  System.Math, System.IniFiles, System.IOUtils, System.StrUtils, System.Types, System.UITypes,
  System.RegularExpressions, Vcl.Graphics, Vcl.Dialogs, Vcl.Clipbrd,
  Winapi.RichEdit, SerialPortUtils;

{$R *.dfm}

const
  MaxViewBytes = 262144;
  MaxViewSamples = 8000;

constructor TframeSerialDebug.Create(AOwner: TComponent);
begin
  inherited;
  if AOwner is TWinControl then Parent := TWinControl(AOwner);
  FLanguage := sdlChinese;
  FCaptions := TDictionary<TControl, string>.Create;
  FSamples := TList<TSerialSample>.Create;
  FCommands := TList<TSerialCommand>.Create;
  FScheduler := TCommandScheduler.Create;
  FPorts := TStringList.Create;
  FCommandsValid := True;
  FStartUS := SerialTimestampUS;
  FReplaySpeed := 1;
  FRateUS := FStartUS;
  FUpdating := True;
  try BuildUI; finally FUpdating := False; end;
  RefreshPorts;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 25;
  FTimer.OnTimer := Tick;
  UpdateConnectionControls;
  Changed(nil);
end;

destructor TframeSerialDebug.Destroy;
begin
  FClosing := True;
  if FTimer <> nil then FTimer.Enabled := False;
  DisconnectPort(True);
  FScheduler.Free;
  FCommands.Free;
  FSamples.Free;
  FPorts.Free;
  FCaptions.Free;
  inherited;
end;

function TframeSerialDebug.Tr(const Chinese, English: string): string;
begin
  if FLanguage = sdlChinese then Result := Chinese else Result := English;
end;

procedure TframeSerialDebug.CaptionFor(Control: TControl; const Chinese, English: string);
begin
  FCaptions.AddOrSetValue(Control, Chinese + #1 + English);
  if Control is TLabel then TLabel(Control).Caption := Tr(Chinese, English)
  else if Control is TButton then TButton(Control).Caption := Tr(Chinese, English)
  else if Control is TCheckBox then TCheckBox(Control).Caption := Tr(Chinese, English)
  else if Control is TTabSheet then TTabSheet(Control).Caption := Tr(Chinese, English);
end;

function TframeSerialDebug.Row(Parent: TWinControl; Height: Integer): TScrollBox;
begin
  Result := TScrollBox.Create(Self);
  Result.Parent := Parent;
  Result.BorderStyle := bsNone;
  Result.Height := Height;
  Result.Top := 10000;
  Result.Align := alTop;
  Result.VertScrollBar.Visible := False;
  Result.HorzScrollBar.Tracking := True;
end;

function TframeSerialDebug.LabelAt(Parent: TWinControl; X, Y, W: Integer;
  const CN, EN: string): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Parent := Parent;
  Result.AutoSize := False;
  Result.SetBounds(X, Y, W, 18);
  Result.EllipsisPosition := epEndEllipsis;
  CaptionFor(Result, CN, EN);
end;

function TframeSerialDebug.ComboAt(Parent: TWinControl; const ID, CN, EN, Items: string;
  X, W, Selected: Integer): TComboBox;
begin
  LabelAt(Parent, X, 0, W, CN, EN);
  Result := TComboBox.Create(Self);
  Result.Name := ID;
  Result.Parent := Parent;
  Result.SetBounds(X, 19, W, 24);
  Result.Style := csDropDownList;
  Result.Items.Text := StringReplace(Items, '|', sLineBreak, [rfReplaceAll]);
  Result.ItemIndex := Selected;
  Result.OnChange := Changed;
end;

function TframeSerialDebug.EditAt(Parent: TWinControl; const ID, CN, EN, Value: string;
  X, W: Integer): TEdit;
begin
  LabelAt(Parent, X, 0, W, CN, EN);
  Result := TEdit.Create(Self);
  Result.Name := ID;
  Result.Parent := Parent;
  Result.SetBounds(X, 19, W, 24);
  Result.Text := Value;
  Result.OnChange := Changed;
end;

function TframeSerialDebug.CheckAt(Parent: TWinControl; const ID, CN, EN: string;
  X, W: Integer; Checked: Boolean): TCheckBox;
begin
  Result := TCheckBox.Create(Self);
  Result.Name := ID;
  Result.Parent := Parent;
  Result.SetBounds(X, 6, W, 22);
  Result.Checked := Checked;
  CaptionFor(Result, CN, EN);
  Result.OnClick := Changed;
end;

function TframeSerialDebug.ButtonAt(Parent: TWinControl; const CN, EN: string;
  X, W, Action: Integer): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := Parent;
  Result.SetBounds(X, 4, W, 27);
  CaptionFor(Result, CN, EN);
  Result.Tag := Action;
  Result.OnClick := ActionClick;
end;

procedure TframeSerialDebug.BuildUI;
var R: TScrollBox; P: TPanel;
begin
  Font.Name := 'Microsoft YaHei UI';
  Font.Size := 9;
  Color := clBtnFace;
  R := Row(Self, 52);
  FPort := ComboAt(R, 'Port', '端口', 'Port', '', 8, 225, -1);
  FBaud := ComboAt(R, 'Baud', '波特率', 'Baud', '9600|19200|38400|57600|74880|115200|230400|460800|921600|2000000', 242, 105, 5);
  FBaud.Style := csDropDown;
  FBits := ComboAt(R, 'DataBits', '数据位', 'Data bits', '5|6|7|8', 356, 72, 3);
  FStop := ComboAt(R, 'StopBits', '停止位', 'Stop bits', '1|1.5|2', 437, 75, 0);
  FParity := ComboAt(R, 'Parity', '校验', 'Parity', 'None|Odd|Even|Mark|Space', 521, 85, 0);
  FConnectButton := ButtonAt(R, '连接', 'Connect', 618, 95, 1);
  FConnectButton.Top := 17;
  with ButtonAt(R, '刷新端口', 'Refresh ports', 722, 125, 2) do Top := 17;

  P := TPanel.Create(Self); P.Parent := Self; P.Align := alBottom;
  P.Height := 43; P.BevelOuter := bvNone;
  FStatus := LabelAt(P, 8, 1, 900, '', '');
  FStatus.Anchors := [akLeft, akTop, akRight];
  FNotice := LabelAt(P, 8, 22, 900, '', '');
  FNotice.Name := 'Notice';
  FNotice.Anchors := [akLeft, akTop, akRight];
  FNotice.Font.Color := clMaroon;
  FNotice.ShowHint := True;

  FPages := TPageControl.Create(Self); FPages.Parent := Self; FPages.Align := alClient;
  FMonitor := TTabSheet.Create(Self); FMonitor.PageControl := FPages;
  CaptionFor(FMonitor, '监视', 'Monitor');
  FCommandPage := TTabSheet.Create(Self); FCommandPage.PageControl := FPages;
  CaptionFor(FCommandPage, '命令库', 'Commands');
  FCapturePage := TTabSheet.Create(Self); FCapturePage.PageControl := FPages;
  CaptionFor(FCapturePage, '录制与回放', 'Capture / Replay');
  FLinePage := TTabSheet.Create(Self); FLinePage.PageControl := FPages;
  CaptionFor(FLinePage, '线路状态', 'Connection');

  R := Row(FMonitor, 50);
  FMode := ComboAt(R, 'DisplayMode', '显示', 'Display', 'Text|HEX|Mixed', 8, 95, 0);
  FEncoding := ComboAt(R, 'Encoding', '编码', 'Encoding', 'UTF-8|GBK|ASCII|UTF-16 LE|UTF-16 BE', 112, 108, 0);
  FRule := ComboAt(R, 'FrameRule', '分帧', 'Framing', '连续流|原始换行|自定义分隔符|固定长度|空闲间隔|Modbus RTU', 229, 148, 0);
  FDelimiter := EditAt(R, 'Delimiter', '分隔符 (HEX)', 'Delimiter (HEX)', '0D 0A', 386, 125);
  FLength := EditAt(R, 'FrameLength', '帧长 (字节)', 'Length (bytes)', '8', 520, 92);
  FGap := EditAt(R, 'FrameGap', '间隔 (ms)', 'Gap (ms)', '50', 621, 84);
  FProtocol := CheckAt(R, 'Protocol', 'RTU 解析', 'RTU decode', 722, 118, False);
  FProtocol.Top := 19;
  FANSI := CheckAt(R, 'AnsiStyles', 'ANSI', 'ANSI', 848, 70, True);
  FANSI.Top := 19; FANSI.ShowHint := True;
  R := Row(FMonitor, 36);
  FTimestamp := CheckAt(R, 'Timestamp', '时间戳', 'Timestamp', 8, 110, False);
  FTimestamp.ShowHint := True;
  FTimestamp.Hint := '主机相对时间 HH:MM:SS.mmm，不是设备时间';
  FScroll := CheckAt(R, 'AutoScroll', '自动滚动', 'Auto scroll', 122, 110, True);
  FShowTX := CheckAt(R, 'ShowSend', '显示发送', 'Show TX', 238, 106, True);
  FControls := CheckAt(R, 'ShowControls', '换行标记', 'CR/LF marks', 352, 124, False);
  FPauseButton := ButtonAt(R, '暂停显示', 'Pause view', 486, 112, 3);
  ButtonAt(R, '清屏', 'Clear', 606, 73, 4);
  ButtonAt(R, '复制', 'Copy', 687, 73, 5);
  ButtonAt(R, '导出视图', 'Export view', 768, 108, 6);
  R := Row(FMonitor, 36);
  FSearch := TEdit.Create(Self); FSearch.Parent := R; FSearch.Name := 'Search';
  FSearch.SetBounds(8, 6, 245, 24); FSearch.TextHint := '搜索 / Search'; FSearch.MaxLength := 256;
  FSearch.OnChange := Changed;
  FRegex := CheckAt(R, 'Regex', '正则', 'Regex', 262, 72, False);
  FCase := CheckAt(R, 'MatchCase', '区分大小写', 'Match case', 338, 114, False);
  FFilter := CheckAt(R, 'Filter', '仅匹配行', 'Filter lines', 460, 117, False);
  ButtonAt(R, '上一处', 'Previous', 586, 85, 7);
  ButtonAt(R, '下一处', 'Next', 678, 78, 8);
  ButtonAt(R, '清零计数', 'Reset counts', 764, 112, 9);

  P := TPanel.Create(Self); P.Parent := FMonitor; P.Align := alBottom;
  P.Height := 108; P.BevelOuter := bvNone;
  R := Row(P, 49);
  FEnding := ComboAt(R, 'LineEnding', '发送结尾', 'Send ending', 'None|CR|LF|CRLF', 8, 100, 3);
  FHexSend := CheckAt(R, 'HexSend', 'HEX 发送', 'HEX send', 122, 110, False);
  FHexSend.Top := 19;
  with ButtonAt(R, '发送', 'Send', 242, 82, 10) do Top := 16;
  with ButtonAt(R, '发送文件', 'Send file', 334, 112, 11) do Top := 16;
  with ButtonAt(R, '停止发送', 'Stop sending', 456, 125, 12) do Top := 16;
  FSend := TMemo.Create(Self); FSend.Name := 'SendText'; FSend.Parent := P;
  FSend.Align := alClient; FSend.ScrollBars := ssVertical; FSend.MaxLength := 65536;
  FSend.OnKeyPress := SendKey; FSend.Font.Name := 'Consolas';
  P := TPanel.Create(Self); P.Parent := FMonitor; P.Align := alClient;
  P.BevelOuter := bvNone; P.ParentBackground := False; P.Color := clWindow;
  P.Padding.SetBounds(10, 6, 8, 6);
  FLog := TRichEdit.Create(Self); FLog.Name := 'ReceiveLog'; FLog.Parent := P;
  FLog.Align := alClient; FLog.ReadOnly := True; FLog.WordWrap := False;
  FLog.BorderStyle := bsNone;
  FLog.ScrollBars := ssBoth; FLog.Font.Name := 'Consolas'; FLog.Font.Size := 11;
  FLog.Font.Pitch := fpFixed; FLog.Font.Quality := fqClearTypeNatural;
  FLog.Font.Color := clWindowText;
  FLog.Color := clWindow; FLog.MaxLength := 1048576; FLog.HideSelection := False;

  R := Row(FCommandPage, 37);
  ButtonAt(R, '新建', 'New', 8, 78, 20);
  ButtonAt(R, '保存命令', 'Save command', 94, 127, 21);
  ButtonAt(R, '删除', 'Delete', 229, 78, 22);
  ButtonAt(R, '导入', 'Import', 315, 78, 23);
  ButtonAt(R, '导出', 'Export', 401, 78, 24);
  ButtonAt(R, '发送一次', 'Send once', 487, 107, 25);
  ButtonAt(R, '开始定时', 'Start timer', 602, 108, 26);
  ButtonAt(R, '停止', 'Stop', 718, 78, 12);
  R := Row(FCommandPage, 49);
  FCmdName := EditAt(R, 'CommandName', '名称', 'Name', '', 8, 250);
  FInterval := EditAt(R, 'CommandInterval', '间隔 (ms)', 'Interval (ms)', '1000', 269, 126);
  FCount := EditAt(R, 'CommandCount', '次数 (0=持续)', 'Count (0=repeat)', '1', 406, 135);
  FCmdEncoding := ComboAt(R, 'CommandEncoding', '编码', 'Encoding', 'UTF-8|GBK|ASCII|UTF-16 LE|UTF-16 BE', 552, 122, 0);
  FCmdEnding := ComboAt(R, 'CommandEnding', '结尾', 'Ending', 'None|CR|LF|CRLF', 685, 97, 3);
  FCmdHex := CheckAt(R, 'CommandHex', 'HEX', 'HEX', 795, 65, False); FCmdHex.Top := 19;
  R := Row(FCommandPage, 24);
  FScheduleStatus := LabelAt(R, 8, 1, 870, '定时发送已停止', 'Timer stopped');
  FCommandList := TListBox.Create(Self); FCommandList.Parent := FCommandPage;
  FCommandList.Name := 'CommandList'; FCommandList.Align := alLeft; FCommandList.Width := 250;
  FCommandList.OnClick := SelectCommand;
  FCmdPayload := TMemo.Create(Self); FCmdPayload.Parent := FCommandPage;
  FCmdPayload.Name := 'CommandPayload'; FCmdPayload.Align := alClient;
  FCmdPayload.ScrollBars := ssBoth; FCmdPayload.WordWrap := False;
  FCmdPayload.MaxLength := 65536; FCmdPayload.Font.Name := 'Consolas';

  R := Row(FCapturePage, 37);
  FRecording := CheckAt(R, 'Record', '连接时录制', 'Record on connect', 8, 154, True);
  ButtonAt(R, '打开录制', 'Open capture', 171, 122, 30);
  FPlayButton := ButtonAt(R, '播放', 'Play', 301, 78, 31);
  ButtonAt(R, '停止回放', 'Stop replay', 387, 112, 32);
  ButtonAt(R, '返回实时', 'Go live', 507, 96, 33);
  ButtonAt(R, '分析', 'Analyze', 611, 80, 34);
  ButtonAt(R, '保存报告', 'Save report', 699, 112, 35);
  R := Row(FCapturePage, 45);
  FCaptureStatus := LabelAt(R, 8, 0, 870, '尚未录制', 'No capture');
  FCaptureStatus.ShowHint := True;
  FReplayStatus := LabelAt(R, 8, 23, 870, '实时模式', 'Live mode');
  R := Row(FCapturePage, 51);
  FSpeed := ComboAt(R, 'ReplaySpeed', '回放速度', 'Playback speed', '0.25x|0.5x|1x|2x|4x|8x', 8, 98, 2);
  FSeek := TTrackBar.Create(Self); FSeek.Parent := R; FSeek.Name := 'ReplayPosition';
  FSeek.SetBounds(118, 11, 735, 32); FSeek.Max := 1000; FSeek.ShowSelRange := False;
  FSeek.TickStyle := tsNone; FSeek.OnChange := SeekReplay;
  FReport := TMemo.Create(Self); FReport.Parent := FCapturePage; FReport.Align := alClient;
  FReport.Name := 'AnalysisReport'; FReport.ReadOnly := True; FReport.ScrollBars := ssBoth;
  FReport.WordWrap := False; FReport.Font.Name := 'Consolas';

  R := Row(FLinePage, 50);
  FFlow := ComboAt(R, 'FlowControl', '流控', 'Flow control', 'None|RTS/CTS|XON/XOFF', 8, 139, 0);
  FReconnectDelay := EditAt(R, 'ReconnectDelay', '重连间隔 (ms)', 'Reconnect (ms)', '2000', 162, 150);
  FAutoReconnect := CheckAt(R, 'AutoReconnect', '断线自动重连', 'Auto reconnect', 330, 155, False);
  FAutoReconnect.Top := 19;
  FDTR := CheckAt(R, 'DTR', 'DTR', 'DTR', 508, 82, False); FDTR.Top := 19;
  FRTS := CheckAt(R, 'RTS', 'RTS', 'RTS', 605, 82, False); FRTS.Top := 19;
  FDTR.Hint := 'DTR/RTS 可能影响设备复位或启动模式'; FDTR.ShowHint := True;
  FRTS.Hint := FDTR.Hint; FRTS.ShowHint := True;
  R := Row(FLinePage, 37);
  ButtonAt(R, '取消重连', 'Cancel reconnect', 8, 146, 36);
  ButtonAt(R, '停止发送', 'Stop sending', 164, 130, 12);
  R := Row(FLinePage, 60);
  FLineStatus := LabelAt(R, 8, 2, 870, '线路未连接', 'Not connected');
  FLineStatus.Height := 50;
  FLineStatus.WordWrap := True;
  FPages.ActivePage := FMonitor;
end;

procedure TframeSerialDebug.SetLanguage(Lang: TSerialDebugLanguage);
var Pair: TPair<TControl, string>; P, Index: Integer;
begin
  FLanguage := Lang;
  for Pair in FCaptions do
  begin
    P := Pos(#1, Pair.Value);
    if Pair.Key is TLabel then TLabel(Pair.Key).Caption := Tr(Copy(Pair.Value, 1, P - 1), Copy(Pair.Value, P + 1, MaxInt))
    else if Pair.Key is TButton then TButton(Pair.Key).Caption := Tr(Copy(Pair.Value, 1, P - 1), Copy(Pair.Value, P + 1, MaxInt))
    else if Pair.Key is TCheckBox then TCheckBox(Pair.Key).Caption := Tr(Copy(Pair.Value, 1, P - 1), Copy(Pair.Value, P + 1, MaxInt))
    else if Pair.Key is TTabSheet then TTabSheet(Pair.Key).Caption := Tr(Copy(Pair.Value, 1, P - 1), Copy(Pair.Value, P + 1, MaxInt));
  end;
  Index := FRule.ItemIndex;
  FRule.Items.Text := StringReplace(Tr('连续流|原始换行|自定义分隔符|固定长度|空闲间隔|Modbus RTU',
    'Continuous|Original lines|Delimiter|Fixed length|Idle gap|Modbus RTU'), '|', sLineBreak, [rfReplaceAll]);
  FRule.ItemIndex := Index;
  FTimestamp.Hint := Tr('主机相对时间 HH:MM:SS.mmm，不是设备时间',
    'Host elapsed time HH:MM:SS.mmm, not device time');
  FANSI.Hint := Tr('解析 ANSI 颜色与文字样式；关闭后显示原始转义码，不改变录制数据',
    'Render ANSI colors and text styles; disable to inspect escapes. Recorded bytes stay unchanged.');
  UpdateConnectionControls;
  SetDisplayPaused(FPaused);
  UpdateReplayStatus;
end;

procedure TframeSerialDebug.SetNotice(const Msg: string; IsError: Boolean);
begin
  FNotice.Caption := Msg;
  FNotice.Hint := Msg;
  if IsError then FNotice.Font.Color := clMaroon else FNotice.Font.Color := clGrayText;
end;

procedure TframeSerialDebug.RefreshPorts;
var Ports: TSerialPortList; P: TSerialPortInfo; Preferred: string; Index: Integer;
begin
  Preferred := FSavedPortName;
  if (FPort.ItemIndex >= 0) and (FPort.ItemIndex < FPorts.Count) then
    Preferred := FPorts[FPort.ItemIndex];
  Ports := GetSerialPorts;
  FPort.Items.Clear; FPorts.Clear;
  for P in Ports do begin FPort.Items.Add(P.DisplayName); FPorts.Add(P.PortName); end;
  Index := FPorts.IndexOf(Preferred);
  if (Index < 0) and (FPorts.Count > 0) then Index := 0;
  FPort.ItemIndex := Index;
  FPort.ShowHint := True;
  FPort.Hint := FPort.Text;
end;

function TframeSerialDebug.ConnectionMetadata: string;
begin
  Result := Format('port=%s; baud=%s; bits=%s; stop=%s; parity=%s; flow=%s; encoding=%s; DTR=%s; RTS=%s',
    [FSavedPortName, FBaud.Text, FBits.Text, FStop.Text, FParity.Text, FFlow.Text,
     FEncoding.Text, BoolToStr(FDTR.Checked, True), BoolToStr(FRTS.Checked, True)]);
end;

procedure TframeSerialDebug.ConnectPort;
var Baud: Integer;
begin
  if FReplayMode then raise EInvalidOperation.Create(Tr('请先返回实时模式', 'Return to live mode first'));
  if (FPort.ItemIndex < 0) or (FPort.ItemIndex >= FPorts.Count) then
    raise EInvalidOperation.Create(Tr('没有可用串口', 'No serial port available'));
  Baud := StrToInt(FBaud.Text);
  if (Baud < 50) or (Baud > 4000000) then raise ERangeError.Create('Baud: 50..4000000');
  if FSerial <> nil then DisconnectPort(False);
  FSavedPortName := FPorts[FPort.ItemIndex];
  if FConfigFile <> '' then SaveSettings(FConfigFile);
  FMetadata := ConnectionMetadata;
  FSerial := TSerialDebuggerCore.Create;
  FSerial.FlowControl := TSerialFlowControl(FFlow.ItemIndex);
  FSerial.InitialDTR := FDTR.Checked; FSerial.InitialRTS := FRTS.Checked;
  FSerial.OnData := SerialData; FSerial.OnError := SerialError;
  FSerial.OnConnected := Connected; FSerial.OnDisconnected := Disconnected;
  FWantConnection := True; FConnecting := True;
  if not FSerial.Connect(FSavedPortName, Baud, FBits.ItemIndex + 5, FStop.ItemIndex, FParity.ItemIndex) then
    raise EInvalidOperation.Create('Cannot start serial worker');
  UpdateConnectionControls;
end;

procedure TframeSerialDebug.DisconnectPort(UserRequested: Boolean);
begin
  if UserRequested then FWantConnection := False;
  StopSending;
  if FSerial <> nil then
  begin
    FSerial.Disconnect;
    // WaitFor drains worker callbacks on the main thread before the recorder closes.
    CheckSynchronize;
    FreeAndNil(FSerial);
  end;
  StopRecording;
  FConnecting := False;
  if not FClosing then UpdateConnectionControls;
end;

procedure TframeSerialDebug.Connected(Sender: TObject);
begin
  FConnecting := False;
  FMetadata := ConnectionMetadata;
  SetNotice(Tr('已连接: ', 'Connected: ') + FSavedPortName);
  if FRecording.Checked then
    try StartRecording; except on E: Exception do SetNotice(E.Message, True); end;
  UpdateConnectionControls;
end;

procedure TframeSerialDebug.Disconnected(Sender: TObject);
begin
  FConnecting := False;
  StopSending;
  StopRecording;
  FReconnectUS := SerialTimestampUS + Int64(EnsureRange(StrToIntDef(FReconnectDelay.Text, 2000), 500, 60000)) * 1000;
  if not FAutoReconnect.Checked then FWantConnection := False;
  if not FClosing then UpdateConnectionControls;
end;

procedure TframeSerialDebug.SerialError(const Msg: string);
begin
  SetNotice(Msg, True);
end;

procedure TframeSerialDebug.SerialData(const Data: TBytes; Direction: TDataDirection; TimestampUS: Int64);
begin
  AcceptSample(Data, Direction, TimestampUS);
end;

procedure TframeSerialDebug.AcceptSample(const Data: TBytes; Direction: TDataDirection; TimestampUS: Int64);
var Sample: TSerialSample;
begin
  Sample.Data := Copy(Data); Sample.Direction := Direction;
  Sample.TimeUS := Max(Int64(0), TimestampUS - FStartUS);
  if Direction = ddReceive then Inc(FRX, Length(Data)) else Inc(FTX, Length(Data));
  if FRecord <> nil then
    try
      if (FRecord.Size >= 32 * 1024 * 1024) or (FRecordCount >= 200000) then StartRecording;
      WriteCaptureSample(FRecord, Sample);
      Inc(FRecordCount);
    except
      on E: Exception do
      begin
        StopRecording;
        FCaptureStatus.Caption := Tr('录制中断: ', 'Capture interrupted: ') + FCapturePath;
        FCaptureStatus.Hint := FCaptureStatus.Caption;
        SetNotice(Tr('录制失败: ', 'Capture failed: ') + E.Message, True);
      end;
    end;
  AppendSample(Sample);
end;

procedure TframeSerialDebug.AppendSample(const Sample: TSerialSample);
begin
  FSamples.Add(Sample); Inc(FViewBytes, Length(Sample.Data));
  while ((FViewBytes > MaxViewBytes) or (FSamples.Count > MaxViewSamples)) and (FSamples.Count > 1) do
  begin
    Dec(FViewBytes, Length(FSamples[0].Data));
    FSamples.Delete(0); Inc(FDropped);
  end;
  FDirty := True;
end;

procedure TframeSerialDebug.StartRecording;
var Dir: string; ID: TGUID;
begin
  StopRecording;
  Dir := TPath.Combine(ExtractFilePath(Application.ExeName), 'serial_capture');
  ForceDirectories(Dir);
  CreateGUID(ID);
  FCapturePath := TPath.Combine(Dir, 'serial_' + FormatDateTime('yyyymmdd_hhnnss_zzz', Now) +
    '_' + Copy(GUIDToString(ID), 2, 8) + '.jsonl');
  try
    FRecord := TFileStream.Create(FCapturePath, fmCreate or fmShareDenyWrite);
    FRecordCount := 0;
    WriteCaptureHeader(FRecord, FMetadata);
    FCaptureStatus.Caption := Tr('正在录制: ', 'Recording: ') + FCapturePath;
    FCaptureStatus.Hint := FCaptureStatus.Caption;
  except
    FreeAndNil(FRecord);
    FCaptureStatus.Caption := Tr('录制失败: ', 'Capture failed: ') + FCapturePath;
    FCaptureStatus.Hint := FCaptureStatus.Caption;
    raise;
  end;
end;

procedure TframeSerialDebug.StopRecording;
begin
  if FRecord = nil then Exit;
  FlushFileBuffers(FRecord.Handle);
  FreeAndNil(FRecord);
  FCaptureStatus.Caption := Tr('已保存: ', 'Saved: ') + FCapturePath;
  FCaptureStatus.Hint := FCaptureStatus.Caption;
end;

procedure TframeSerialDebug.UpdateConnectionControls;
var Live: Boolean;
begin
  Live := (FSerial <> nil) and FSerial.Connected;
  FPort.Enabled := not (Live or FConnecting or FWantConnection or FReplayMode);
  FBaud.Enabled := FPort.Enabled; FBits.Enabled := FPort.Enabled;
  FStop.Enabled := FPort.Enabled; FParity.Enabled := FPort.Enabled; FFlow.Enabled := FPort.Enabled;
  FConnectButton.Enabled := not FReplayMode;
  if Live or FConnecting or FWantConnection then FConnectButton.Caption := Tr('断开', 'Disconnect')
  else FConnectButton.Caption := Tr('连接', 'Connect');
  FRTS.Enabled := FFlow.ItemIndex <> Ord(sfRTSCTS);
  if FConnecting then FLineStatus.Caption := Tr('正在连接...', 'Connecting...')
  else if not Live then
    if FWantConnection then FLineStatus.Caption := Tr('等待自动重连', 'Waiting to reconnect')
    else FLineStatus.Caption := Tr('线路未连接', 'Not connected');
end;

procedure TframeSerialDebug.SetDisplayPaused(Value: Boolean);
begin
  FPaused := Value;
  if Value then FPauseButton.Caption := Tr('继续显示', 'Resume view')
  else begin FPauseButton.Caption := Tr('暂停显示', 'Pause view'); FDirty := True; end;
end;

procedure TframeSerialDebug.ClearView;
begin
  FSamples.Clear; FViewBytes := 0; FDropped := 0;
  FLog.Clear; FDirty := True;
end;

procedure TframeSerialDebug.RenderView;
var Doc: TStyledLog; Span: TAnsiSpan; Plain: TAnsiStyle;
  Len, Gap, Start, Sel: Integer; Delim: TBytes;
  PF: TParaFormat2; Scroll: TPoint;

  procedure ApplyStyle(const Style: TAnsiStyle);
  var CF: TCharFormat2; FG, BG, Temp: COLORREF;
    function Resolve(Color: Integer; Fallback: TColor): COLORREF;
    begin
      if Color < 0 then Result := ColorToRGB(Fallback)
      else Result := RGB((Color shr 16) and $FF, (Color shr 8) and $FF, Color and $FF);
    end;
  begin
    FG := Resolve(Style.Foreground, FLog.Font.Color);
    BG := Resolve(Style.Background, FLog.Color);
    if Style.Inverse then begin Temp := FG; FG := BG; BG := Temp; end;
    if Style.Dim then FG := RGB((Integer(GetRValue(FG)) + GetRValue(BG)) div 2,
      (Integer(GetGValue(FG)) + GetGValue(BG)) div 2, (Integer(GetBValue(FG)) + GetBValue(BG)) div 2);
    FillChar(CF, SizeOf(CF), 0); CF.cbSize := SizeOf(CF);
    CF.dwMask := CFM_COLOR or CFM_BACKCOLOR or CFM_BOLD or CFM_ITALIC or CFM_UNDERLINE or CFM_STRIKEOUT;
    CF.crTextColor := FG; CF.crBackColor := BG;
    if Style.Bold then CF.dwEffects := CF.dwEffects or CFE_BOLD;
    if Style.Italic then CF.dwEffects := CF.dwEffects or CFE_ITALIC;
    if Style.Underline then CF.dwEffects := CF.dwEffects or CFE_UNDERLINE;
    if Style.Strike then CF.dwEffects := CF.dwEffects or CFE_STRIKEOUT;
    SendMessage(FLog.Handle, EM_SETCHARFORMAT, SCF_SELECTION, LPARAM(@CF));
  end;

begin
  if FPaused or not FDirty then Exit;
  Len := StrToInt(FLength.Text); Gap := StrToInt(FGap.Text);
  Delim := nil;
  if FRule.ItemIndex = Ord(frDelimiter) then Delim := TSerialDebuggerCore.HexToBytes(FDelimiter.Text);
  Doc := BuildStyledSerialView(FSamples.ToArray, TSerialEncoding(FEncoding.ItemIndex),
    TDisplayMode(FMode.ItemIndex), TFrameRule(FRule.ItemIndex), Delim, Len, Gap,
    FControls.Checked, FShowTX.Checked, FTimestamp.Checked, FProtocol.Checked, FANSI.Checked);
  if FFilter.Checked then Doc := FilterStyledSerialView(Doc, FSearch.Text, FRegex.Checked, FCase.Checked);
  if Length(Doc.Text) > MaxViewBytes then
    Doc := SliceStyledLog(Doc, Length(Doc.Text) - MaxViewBytes, MaxViewBytes);
  Start := FLog.SelStart; Sel := FLog.SelLength;
  Scroll := Point(0, 0); SendMessage(FLog.Handle, WM_USER + 221, 0, LPARAM(@Scroll));
  SendMessage(FLog.Handle, WM_SETREDRAW, 0, 0);
  try
    FLog.Text := Doc.Text;
    FLog.SelectAll;
    FLog.SelAttributes.Assign(FLog.Font);
    Plain := TAnsiStyle.DefaultStyle; ApplyStyle(Plain);
    FillChar(PF, SizeOf(PF), 0); PF.cbSize := SizeOf(PF);
    PF.dwMask := PFM_SPACEBEFORE or PFM_SPACEAFTER or PFM_LINESPACING;
    PF.bLineSpacingRule := 0;
    SendMessage(FLog.Handle, EM_SETPARAFORMAT, 0, LPARAM(@PF));
    for Span in Doc.Spans do
      if not Span.Style.SameAs(Plain) then
      begin
        FLog.SelStart := Span.Start; FLog.SelLength := Span.Length;
        ApplyStyle(Span.Style);
      end;
    FLog.SelStart := Min(Start, FLog.GetTextLen); FLog.SelLength := Sel;
    if FScroll.Checked and (Sel = 0) then
    begin FLog.SelStart := FLog.GetTextLen; FLog.Perform(EM_SCROLLCARET, 0, 0); end
    else SendMessage(FLog.Handle, WM_USER + 222, 0, LPARAM(@Scroll));
  finally
    SendMessage(FLog.Handle, WM_SETREDRAW, 1, 0); FLog.Invalidate;
  end;
  FDirty := False;
end;

function TframeSerialDebug.VisibleText: string;
begin
  RenderView;
  Result := FLog.Text;
end;

procedure TframeSerialDebug.FindText(Backwards: Boolean);
var Matches: TMatchCollection; M: TMatch; Pattern, Text: string;
  Options: TRegExOptions; Best, Size, Posn: Integer;
begin
  if FSearch.Text = '' then Exit;
  RenderView;
  Text := FLog.Text;
  Pattern := FSearch.Text;
  if not FRegex.Checked then Pattern := TRegEx.Escape(Pattern);
  Options := [roNotEmpty];
  if not FCase.Checked then Include(Options, roIgnoreCase);
  Matches := TRegEx.Matches(Text, Pattern, Options);
  Best := -1; Size := 0;
  Posn := FLog.SelStart;
  if not Backwards then Inc(Posn, Max(1, FLog.SelLength));
  for M in Matches do
    if (M.Length > 0) and ((Backwards and (M.Index - 1 < Posn)) or
       (not Backwards and (M.Index - 1 >= Posn))) then
    begin
      Best := M.Index - 1; Size := M.Length;
      if not Backwards then Break;
    end;
  if (Best < 0) and (Matches.Count > 0) then
  begin
    if Backwards then M := Matches[Matches.Count - 1] else M := Matches[0];
    Best := M.Index - 1; Size := M.Length;
  end;
  if Best < 0 then SetNotice(Tr('没有匹配项', 'No match'))
  else
  begin
    FLog.SetFocus; FLog.SelStart := Best; FLog.SelLength := Size;
    FLog.Perform(EM_SCROLLCARET, 0, 0);
    SetNotice(Format(Tr('匹配 %d 项', '%d matches'), [Matches.Count]));
  end;
end;

function TframeSerialDebug.ReadCommand: TSerialCommand;
begin
  Result.Name := Trim(FCmdName.Text); Result.Payload := FCmdPayload.Text;
  Result.Hex := FCmdHex.Checked; Result.Encoding := TSerialEncoding(FCmdEncoding.ItemIndex);
  Result.Ending := TLineEnding(FCmdEnding.ItemIndex);
  Result.IntervalMS := StrToInt(FInterval.Text); Result.RepeatCount := StrToInt(FCount.Text);
  // Apply the same validation to edited and imported commands.
  CommandsFromJSON(CommandsToJSON([Result]));
end;

procedure TframeSerialDebug.UpdateCommandList;
var C: TSerialCommand;
begin
  FCommandList.Items.Clear;
  for C in FCommands do FCommandList.Items.Add(C.Name);
end;

procedure TframeSerialDebug.SelectCommand(Sender: TObject);
var C: TSerialCommand;
begin
  if FCommandList.ItemIndex < 0 then Exit;
  C := FCommands[FCommandList.ItemIndex];
  FCmdName.Text := C.Name; FCmdPayload.Text := C.Payload;
  FCmdHex.Checked := C.Hex; FCmdEncoding.ItemIndex := Ord(C.Encoding);
  FCmdEnding.ItemIndex := Ord(C.Ending);
  FInterval.Text := IntToStr(C.IntervalMS); FCount.Text := IntToStr(C.RepeatCount);
end;

procedure TframeSerialDebug.PersistCommands;
var Ini: TMemIniFile;
begin
  if FConfigFile = '' then Exit;
  Ini := TMemIniFile.Create(FConfigFile);
  try
    Ini.Encoding := TEncoding.Unicode;
    Ini.WriteString('SerialWorkbench', 'Commands', CommandsToJSON(FCommands.ToArray));
    Ini.UpdateFile;
    FCommandsValid := True;
  finally Ini.Free; end;
end;

procedure TframeSerialDebug.SendBytes(const Data: TBytes);
begin
  if FReplayMode then raise EInvalidOperation.Create(Tr('回放不会向串口发送数据', 'Replay cannot transmit'));
  if (FSerial = nil) or not FSerial.Connected then
    raise EInvalidOperation.Create(Tr('串口未连接', 'Serial port is not connected'));
  if Length(Data) = 0 then raise EArgumentException.Create(Tr('发送内容为空', 'Empty payload'));
  FSerial.SendData(Data);
end;

procedure TframeSerialDebug.StopSending;
begin
  if FScheduler <> nil then FScheduler.Stop;
  FreeAndNil(FSendFile);
  if FSerial <> nil then FSerial.CancelPendingSends;
  if FScheduleStatus <> nil then FScheduleStatus.Caption := Tr('定时发送已停止', 'Timer stopped');
end;

procedure TframeSerialDebug.SendKey(Sender: TObject; var Key: Char);
var C: TSerialCommand;
begin
  if Key <> #10 then Exit;
  Key := #0;
  try
    C := Default(TSerialCommand); C.Payload := FSend.Text; C.Hex := FHexSend.Checked;
    C.Encoding := TSerialEncoding(FEncoding.ItemIndex); C.Ending := TLineEnding(FEnding.ItemIndex);
    SendBytes(C.Bytes);
  except on E: Exception do SetNotice(E.Message, True); end;
end;

procedure TframeSerialDebug.LoadReplay(const FileName: string);
var Samples: TSerialSamples; Meta: string;
begin
  if (FSerial <> nil) and (FSerial.Connected or FConnecting) then
    raise EInvalidOperation.Create(Tr('请先断开串口再打开回放', 'Disconnect before opening a capture'));
  Samples := LoadSerialCapture(FileName, Meta);
  DisconnectPort(True);
  FReplay := Samples; FReplayMetadata := Meta; FReplayMode := True;
  FPlaying := False; FReplayIndex := 0; FReplayBaseUS := 0;
  if Length(FReplay) > 0 then FReplayBaseUS := FReplay[0].TimeUS;
  ClearView;
  FUpdating := True;
  try FSeek.Position := 0; finally FUpdating := False; end;
  FReport.Text := AnalyzeSerialSamples(FReplay, FReplayMetadata);
  FCaptureStatus.Caption := FileName; FCaptureStatus.Hint := FileName;
  UpdateConnectionControls; UpdateReplayStatus;
end;

procedure TframeSerialDebug.UpdateReplayStatus;
begin
  if FReplayMode then
    FReplayStatus.Caption := Format(Tr('离线回放: %d / %d 条记录', 'Offline: %d / %d records'), [FReplayIndex, Length(FReplay)])
  else FReplayStatus.Caption := Tr('实时模式', 'Live mode');
  if FPlaying then FPlayButton.Caption := Tr('暂停', 'Pause') else FPlayButton.Caption := Tr('播放', 'Play');
end;

procedure TframeSerialDebug.SeekReplay(Sender: TObject);
var Target, I, Bytes: Integer;
begin
  if FUpdating or not FReplayMode then Exit;
  FPlaying := False;
  Target := Integer(Int64(FSeek.Position) * Length(FReplay) div 1000);
  ClearView;
  I := Target; Bytes := 0;
  while (I > 0) and (Bytes < MaxViewBytes) and (Target - I < MaxViewSamples) do
  begin Dec(I); Inc(Bytes, Length(FReplay[I].Data)); end;
  while I < Target do begin AppendSample(FReplay[I]); Inc(I); end;
  FReplayIndex := Target; FReplayBaseUS := 0;
  if Target > 0 then FReplayBaseUS := FReplay[Target - 1].TimeUS;
  UpdateReplayStatus;
end;

procedure TframeSerialDebug.SaveText(const Text, DefaultName: string);
var D: TSaveDialog;
begin
  D := TSaveDialog.Create(Self);
  try
    D.Filter := 'Text (*.txt)|*.txt'; D.DefaultExt := 'txt';
    D.FileName := DefaultName; D.Options := D.Options + [ofOverwritePrompt];
    if D.Execute then TFile.WriteAllText(D.FileName, Text, TEncoding.UTF8);
  finally D.Free; end;
end;

procedure TframeSerialDebug.ActionClick(Sender: TObject);
var Action, Index: Integer; D: TOpenDialog; S: TSaveDialog;
  C: TSerialCommand; Commands: TArray<TSerialCommand>;
begin
  Action := (Sender as TButton).Tag;
  try
    SetNotice('');
    case Action of
      1: if FWantConnection or FConnecting or ((FSerial <> nil) and FSerial.Connected) then DisconnectPort(True) else ConnectPort;
      2: if not FWantConnection then RefreshPorts;
      3: SetDisplayPaused(not FPaused);
      4: ClearView;
      5: if FLog.SelLength > 0 then FLog.CopyToClipboard else Clipboard.AsText := FLog.Text;
      6: SaveText(FLog.Text, 'serial_view.txt');
      7: FindText(True);
      8: FindText(False);
      9: begin FRX := 0; FTX := 0; FLastRX := 0; FLastTX := 0; FRateUS := SerialTimestampUS; end;
      10:
        begin
          C := Default(TSerialCommand); C.Payload := FSend.Text; C.Hex := FHexSend.Checked;
          C.Encoding := TSerialEncoding(FEncoding.ItemIndex); C.Ending := TLineEnding(FEnding.ItemIndex);
          SendBytes(C.Bytes);
        end;
      11:
        begin
          if FReplayMode or (FSerial = nil) or not FSerial.Connected then
            raise EInvalidOperation.Create(Tr('请先连接串口', 'Connect first'));
          D := TOpenDialog.Create(Self);
          try
            D.Filter := 'All files (*.*)|*.*';
            if D.Execute then
            begin
              StopSending;
              FSendFile := TFileStream.Create(D.FileName, fmOpenRead or fmShareDenyWrite);
              SetNotice(Tr('文件发送已开始', 'File transmission started'));
            end;
          finally D.Free; end;
        end;
      12: StopSending;
      20:
        begin
          FCommandList.ItemIndex := -1; FCmdName.Clear; FCmdPayload.Clear;
          FCmdName.SetFocus;
        end;
      21:
        begin
          C := ReadCommand;
          if C.Name = '' then raise EArgumentException.Create(Tr('请输入命令名称', 'Command name required'));
          Index := FCommandList.ItemIndex;
          if Index < 0 then
          begin
            if FCommands.Count >= 500 then raise ERangeError.Create('Maximum 500 commands');
            Index := FCommands.Add(C);
          end
          else FCommands[Index] := C;
          UpdateCommandList; FCommandList.ItemIndex := Index; PersistCommands;
        end;
      22:
        if FCommandList.ItemIndex >= 0 then
        begin FCommands.Delete(FCommandList.ItemIndex); UpdateCommandList; PersistCommands; end;
      23:
        begin
          D := TOpenDialog.Create(Self);
          try
            D.Filter := 'Command library (*.json)|*.json';
            if D.Execute then
            begin
              if TFile.GetSize(D.FileName) > 8 * 1024 * 1024 then raise ERangeError.Create('Library exceeds 8 MiB');
              Commands := CommandsFromJSON(TFile.ReadAllText(D.FileName, TEncoding.UTF8));
              if (FCommands.Count > 0) and (MessageDlg(Tr('替换当前命令库？', 'Replace current library?'),
                mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then Exit;
              FCommands.Clear; FCommands.AddRange(Commands); UpdateCommandList; PersistCommands;
            end;
          finally D.Free; end;
        end;
      24:
        begin
          S := TSaveDialog.Create(Self);
          try
            S.Filter := 'Command library (*.json)|*.json'; S.DefaultExt := 'json';
            S.FileName := 'serial_commands.json'; S.Options := S.Options + [ofOverwritePrompt];
            if S.Execute then TFile.WriteAllText(S.FileName, CommandsToJSON(FCommands.ToArray), TEncoding.UTF8);
          finally S.Free; end;
        end;
      25: begin C := ReadCommand; SendBytes(C.Bytes); end;
      26:
        begin
          if FReplayMode or (FSerial = nil) or not FSerial.Connected then
            raise EInvalidOperation.Create(Tr('请先连接串口', 'Connect first'));
          C := ReadCommand; StopSending;
          FTimedBytes := C.Bytes; FScheduler.Start(C, SerialTimestampUS);
        end;
      30:
        begin
          D := TOpenDialog.Create(Self);
          try
            D.Filter := 'Serial capture (*.jsonl;*.bin)|*.jsonl;*.bin';
            if D.Execute then LoadReplay(D.FileName);
          finally D.Free; end;
        end;
      31:
        begin
          if not FReplayMode then raise EInvalidOperation.Create(Tr('请先打开录制文件', 'Open a capture first'));
          if FReplayIndex >= Length(FReplay) then
          begin FReplayIndex := 0; FReplayBaseUS := 0; ClearView; end;
          if FPlaying then
            FReplayBaseUS := FReplayBaseUS + Round((SerialTimestampUS - FReplayStartUS) * FReplaySpeed)
          else
          begin
            FReplayStartUS := SerialTimestampUS;
            if (FReplayIndex = 0) and (Length(FReplay) > 0) then FReplayBaseUS := FReplay[0].TimeUS;
          end;
          FPlaying := not FPlaying; UpdateReplayStatus;
        end;
      32:
        begin
          FPlaying := False; FReplayIndex := 0; FReplayBaseUS := 0;
          ClearView; FUpdating := True;
          try FSeek.Position := 0; finally FUpdating := False; end;
          UpdateReplayStatus;
        end;
      33:
        begin
          FPlaying := False; FReplayMode := False; FReplay := nil;
          ClearView; UpdateConnectionControls; UpdateReplayStatus;
        end;
      34:
        if FReplayMode then FReport.Text := AnalyzeSerialSamples(FReplay, FReplayMetadata)
        else if (FCapturePath <> '') and FileExists(FCapturePath) and (FRecord = nil) then
        begin FReplay := LoadSerialCapture(FCapturePath, FReplayMetadata);
          FReport.Text := AnalyzeSerialSamples(FReplay, FReplayMetadata); FReplay := nil; end
        else FReport.Text := AnalyzeSerialSamples(FSamples.ToArray, FMetadata + '; 范围=当前内存中的最近记录');
      35: SaveText(FReport.Text, 'serial_analysis.txt');
      36: DisconnectPort(True);
    end;
  except on E: Exception do SetNotice(E.Message, True); end;
end;

procedure TframeSerialDebug.Changed(Sender: TObject);
begin
  if FUpdating then Exit;
  try
    if Sender = FPort then FPort.Hint := FPort.Text;
    if (Sender = FDTR) or (Sender = FRTS) then
    begin
      if (FSerial <> nil) and FSerial.Connected then
        FSerial.SetControlLine(Sender = FDTR, TCheckBox(Sender).Checked);
    end
    else if Sender = FRecording then
    begin
      if not FRecording.Checked then StopRecording
      else if (FSerial <> nil) and FSerial.Connected then StartRecording;
    end
    else if (Sender = FAutoReconnect) and not FAutoReconnect.Checked and
      ((FSerial = nil) or not FSerial.Connected) then DisconnectPort(True)
    else if Sender = FSpeed then
    begin
      if FPlaying then
      begin
        FReplayBaseUS := FReplayBaseUS + Round((SerialTimestampUS - FReplayStartUS) * FReplaySpeed);
        FReplayStartUS := SerialTimestampUS;
      end;
      FReplaySpeed := Power(2, FSpeed.ItemIndex - 2);
    end;
    if (Sender = FProtocol) and FProtocol.Checked then FRule.ItemIndex := Ord(frModbus);
    if (Sender = FRule) and (FRule.ItemIndex = Ord(frModbus)) then FProtocol.Checked := True;
    if (Sender = FRule) and (FRule.ItemIndex <> Ord(frModbus)) then FProtocol.Checked := False;
    FDelimiter.Enabled := FRule.ItemIndex = Ord(frDelimiter);
    FLength.Enabled := FRule.ItemIndex = Ord(frFixed);
    FGap.Enabled := FRule.ItemIndex in [Ord(frIdle), Ord(frModbus)];
    FANSI.Enabled := FMode.ItemIndex <> Ord(dmHex);
    UpdateConnectionControls;
    FDirty := True;
  except on E: Exception do SetNotice(E.Message, True); end;
end;

procedure TframeSerialDebug.Tick(Sender: TObject);
var NowUS, TargetUS: Int64; N, Budget, Status: Integer; Data: TBytes; Rate: Double;
  function Signal(Bit: Integer): string;
  begin
    if Status < 0 then Result := '?'
    else if (Status and Bit) <> 0 then Result := '1' else Result := '0';
  end;
begin
  if FClosing then Exit;
  NowUS := SerialTimestampUS;
  try
    if FWantConnection and FAutoReconnect.Checked and not FConnecting and
      ((FSerial = nil) or not FSerial.Connected) and (NowUS >= FReconnectUS) then
    begin
      FReconnectUS := NowUS + Int64(EnsureRange(StrToIntDef(FReconnectDelay.Text, 2000), 500, 60000)) * 1000;
      ConnectPort;
    end;
    if FScheduler.Active then
    begin
      if FReplayMode or (FSerial = nil) or not FSerial.Connected then StopSending
      else if FScheduler.Due(NowUS) then
      begin
        SendBytes(FTimedBytes);
        FScheduleStatus.Caption := Format(Tr('已排队: %d 次', 'Queued: %d sends'), [FScheduler.Sent]);
      end;
    end;
    if (FSendFile <> nil) and (FSerial <> nil) and (FSerial.PendingSendBytes < 4096) then
    begin
      N := Min(Int64(512), FSendFile.Size - FSendFile.Position);
      if N > 0 then
      begin SetLength(Data, N); FSendFile.ReadBuffer(Data[0], N); SendBytes(Data); end
      else begin FreeAndNil(FSendFile); SetNotice(Tr('文件已排队，TX 计数表示实际写入驱动的字节', 'File queued; TX counts bytes written to driver')); end;
    end;
    if FPlaying then
    begin
      TargetUS := FReplayBaseUS + Round((NowUS - FReplayStartUS) * FReplaySpeed);
      Budget := 500;
      while (FReplayIndex < Length(FReplay)) and (FReplay[FReplayIndex].TimeUS <= TargetUS) and (Budget > 0) do
      begin
        AppendSample(FReplay[FReplayIndex]); Inc(FReplayIndex); Dec(Budget);
      end;
      if FReplayIndex >= Length(FReplay) then FPlaying := False;
      FUpdating := True;
      try if Length(FReplay) > 0 then FSeek.Position := Integer(Int64(FReplayIndex) * 1000 div Length(FReplay));
      finally FUpdating := False; end;
      UpdateReplayStatus;
    end;
    if NowUS - FLastPaintUS >= 200000 then
    begin
      FLastPaintUS := NowUS;
      try RenderView; except on E: Exception do begin FDirty := False; SetNotice(E.Message, True); end; end;
    end;
    if NowUS - FRateUS >= 1000000 then
    begin
      Rate := (NowUS - FRateUS) / 1000000;
      FStatus.Caption := Format('RX: %d B (%.0f B/s)    TX: %d B (%.0f B/s)    ' +
        Tr('视图: %d B，已滚出 %d 块', 'View: %d B, %d blocks aged out'),
        [FRX, (FRX - FLastRX) / Rate, FTX, (FTX - FLastTX) / Rate, FViewBytes, FDropped]);
      FLastRX := FRX; FLastTX := FTX; FRateUS := NowUS;
      if (FSerial <> nil) and FSerial.Connected then
      begin
        Status := FSerial.ModemStatus;
        FLineStatus.Caption := Format('%s    CTS=%s  DSR=%s  RI=%s  DCD=%s    ' + Tr('错误: %d', 'Errors: %d'),
          [FSavedPortName, Signal(MS_CTS_ON), Signal(MS_DSR_ON), Signal(MS_RING_ON),
           Signal(MS_RLSD_ON), FSerial.ErrorCount]);
      end;
    end;
  except
    on E: Exception do begin StopSending; SetNotice(E.Message, True); end;
  end;
end;

procedure TframeSerialDebug.LoadSettings(const IniFile: string);
var Ini: TMemIniFile; I, N: Integer; C: TSerialCommand; Text: string;
  procedure ReadCombo(Combo: TComboBox; const Key: string; Def: Integer);
  begin Combo.ItemIndex := EnsureRange(Ini.ReadInteger('SerialDebug', Key, Def), 0, Combo.Items.Count - 1); end;
begin
  FConfigFile := IniFile;
  if not FileExists(IniFile) then Exit;
  Ini := TMemIniFile.Create(IniFile);
  FUpdating := True;
  try
    FBaud.Text := Ini.ReadString('SerialDebug', 'BaudRate', '115200');
    FSavedPortName := Ini.ReadString('SerialDebug', 'PortName', '');
    FPort.ItemIndex := -1; RefreshPorts;
    ReadCombo(FBits, 'DataBits', 3); ReadCombo(FStop, 'StopBits', 0); ReadCombo(FParity, 'Parity', 0);
    ReadCombo(FEncoding, 'Encoding', 0); ReadCombo(FMode, 'DisplayMode', 0); ReadCombo(FEnding, 'LineEnding', 3);
    ReadCombo(FRule, 'FrameRule', 0); ReadCombo(FFlow, 'FlowControl', 0);
    FTimestamp.Checked := Ini.ReadBool('SerialDebug', 'Timestamp', False);
    FScroll.Checked := Ini.ReadBool('SerialDebug', 'AutoScroll', True);
    FShowTX.Checked := Ini.ReadBool('SerialDebug', 'ShowSend', True);
    FHexSend.Checked := Ini.ReadBool('SerialDebug', 'HexSend', False);
    FRecording.Checked := Ini.ReadBool('SerialDebug', 'Recording', True);
    FAutoReconnect.Checked := Ini.ReadBool('SerialDebug', 'AutoReconnect', False);
    FControls.Checked := Ini.ReadBool('SerialDebug', 'ShowControls', False);
    FANSI.Checked := Ini.ReadBool('SerialDebug', 'AnsiStyles', True);
    FDelimiter.Text := Ini.ReadString('SerialDebug', 'Delimiter', '0D 0A');
    FLength.Text := IntToStr(EnsureRange(Ini.ReadInteger('SerialDebug', 'FrameLength', 8), 1, 65536));
    FGap.Text := IntToStr(EnsureRange(Ini.ReadInteger('SerialDebug', 'FrameGap', 50), 1, 60000));
    FReconnectDelay.Text := IntToStr(EnsureRange(Ini.ReadInteger('SerialDebug', 'ReconnectDelay', 2000), 500, 60000));
    FProtocol.Checked := FRule.ItemIndex = Ord(frModbus);
    Text := Ini.ReadString('SerialWorkbench', 'Commands', '');
    FCommands.Clear;
    if Text <> '' then
      try FCommands.AddRange(CommandsFromJSON(Text));
      except on E: Exception do begin FCommandsValid := False;
        SetNotice(Tr('命令库加载失败，原配置保留: ', 'Command library preserved after load error: ') + E.Message); end; end
    else
      for I := 1 to 4 do
      begin
        C := Default(TSerialCommand);
        C.Payload := Ini.ReadString('SerialDebug', 'Quick' + IntToStr(I), '');
        if C.Payload = '' then Continue;
        C.Name := 'Quick ' + IntToStr(I); C.Hex := FHexSend.Checked;
        C.Encoding := TSerialEncoding(FEncoding.ItemIndex); C.Ending := TLineEnding(FEnding.ItemIndex);
        C.IntervalMS := 1000; C.RepeatCount := 1; FCommands.Add(C);
      end;
    UpdateCommandList;
    N := FCommands.Count;
    if N > 0 then begin FCommandList.ItemIndex := 0; SelectCommand(nil); end;
  finally FUpdating := False; Ini.Free; end;
  Changed(nil);
end;

procedure TframeSerialDebug.SaveSettings(const IniFile: string);
var Ini: TMemIniFile;
begin
  Ini := TMemIniFile.Create(IniFile);
  try
    // Windows profile APIs used by the main form require UTF-16 for Unicode INI files.
    Ini.Encoding := TEncoding.Unicode;
    if (FPort.ItemIndex >= 0) and (FPort.ItemIndex < FPorts.Count) then FSavedPortName := FPorts[FPort.ItemIndex];
    Ini.WriteString('SerialDebug', 'PortName', FSavedPortName);
    Ini.WriteString('SerialDebug', 'BaudRate', FBaud.Text);
    Ini.WriteInteger('SerialDebug', 'DataBits', FBits.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'StopBits', FStop.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'Parity', FParity.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'Encoding', FEncoding.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'DisplayMode', FMode.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'LineEnding', FEnding.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'FrameRule', FRule.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'FlowControl', FFlow.ItemIndex);
    Ini.WriteBool('SerialDebug', 'Timestamp', FTimestamp.Checked);
    Ini.WriteBool('SerialDebug', 'AutoScroll', FScroll.Checked);
    Ini.WriteBool('SerialDebug', 'ShowSend', FShowTX.Checked);
    Ini.WriteBool('SerialDebug', 'HexSend', FHexSend.Checked);
    Ini.WriteBool('SerialDebug', 'Recording', FRecording.Checked);
    Ini.WriteBool('SerialDebug', 'AutoReconnect', FAutoReconnect.Checked);
    Ini.WriteBool('SerialDebug', 'ShowControls', FControls.Checked);
    Ini.WriteBool('SerialDebug', 'AnsiStyles', FANSI.Checked);
    Ini.WriteString('SerialDebug', 'Delimiter', FDelimiter.Text);
    Ini.WriteInteger('SerialDebug', 'FrameLength', EnsureRange(StrToIntDef(FLength.Text, 8), 1, 65536));
    Ini.WriteInteger('SerialDebug', 'FrameGap', EnsureRange(StrToIntDef(FGap.Text, 50), 1, 60000));
    Ini.WriteInteger('SerialDebug', 'ReconnectDelay', EnsureRange(StrToIntDef(FReconnectDelay.Text, 2000), 500, 60000));
    if FCommandsValid then Ini.WriteString('SerialWorkbench', 'Commands', CommandsToJSON(FCommands.ToArray));
    Ini.UpdateFile;
  finally Ini.Free; end;
end;

end.
