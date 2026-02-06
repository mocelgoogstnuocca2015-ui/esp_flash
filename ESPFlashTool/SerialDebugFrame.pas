unit SerialDebugFrame;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  System.SyncObjs,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  Vcl.ComCtrls, Vcl.ExtCtrls, Vcl.Buttons, Vcl.Menus,
  SerialDebugger, SerialPortUtils;

type
  TSerialDebugLanguage = (sdlEnglish, sdlChinese);

  TframeSerialDebug = class(TFrame)
    pnlTop: TPanel;
    pnlLeft: TPanel;
    pnlSend: TPanel;
    gbConnection: TGroupBox;
    lblPort: TLabel;
    lblBaud: TLabel;
    lblDataBits: TLabel;
    lblStopBits: TLabel;
    lblParity: TLabel;
    cboPort: TComboBox;
    cboBaud: TComboBox;
    cboDataBits: TComboBox;
    cboStopBits: TComboBox;
    cboParity: TComboBox;
    btnRefresh: TSpeedButton;
    btnConnect: TButton;
    gbDisplay: TGroupBox;
    lblEncoding: TLabel;
    lblDisplayMode: TLabel;
    cboEncoding: TComboBox;
    cboDisplayMode: TComboBox;
    chkTimestamp: TCheckBox;
    chkAutoScroll: TCheckBox;
    chkShowSend: TCheckBox;
    gbSendOptions: TGroupBox;
    lblLineEnding: TLabel;
    cboLineEnding: TComboBox;
    chkHexSend: TCheckBox;
    gbReceive: TGroupBox;
    reLog: TRichEdit;
    pnlLogButtons: TPanel;
    btnClear: TButton;
    btnPause: TButton;
    btnSaveLog: TButton;
    btnCopyLog: TButton;
    gbSend: TGroupBox;
    mmoSend: TMemo;
    pnlSendButtons: TPanel;
    btnSend: TButton;
    btnSendFile: TButton;
    lblRxCount: TLabel;
    lblTxCount: TLabel;
    btnResetCount: TSpeedButton;
    dlgSaveLog: TSaveDialog;
    dlgOpenFile: TOpenDialog;
    popLog: TPopupMenu;
    mnuCopy: TMenuItem;
    mnuSelectAll: TMenuItem;
    mnuSep1: TMenuItem;
    mnuClear: TMenuItem;
    gbQuickSend: TGroupBox;
    btnQuick1: TButton;
    btnQuick2: TButton;
    btnQuick3: TButton;
    btnQuick4: TButton;
    edtQuick1: TEdit;
    edtQuick2: TEdit;
    edtQuick3: TEdit;
    edtQuick4: TEdit;
    tmrUpdate: TTimer;
    procedure btnRefreshClick(Sender: TObject);
    procedure btnConnectClick(Sender: TObject);
    procedure btnClearClick(Sender: TObject);
    procedure btnPauseClick(Sender: TObject);
    procedure btnSaveLogClick(Sender: TObject);
    procedure btnCopyLogClick(Sender: TObject);
    procedure btnSendClick(Sender: TObject);
    procedure btnSendFileClick(Sender: TObject);
    procedure btnResetCountClick(Sender: TObject);
    procedure btnQuickClick(Sender: TObject);
    procedure cboEncodingChange(Sender: TObject);
    procedure cboLineEndingChange(Sender: TObject);
    procedure mnuCopyClick(Sender: TObject);
    procedure mnuSelectAllClick(Sender: TObject);
    procedure mnuClearClick(Sender: TObject);
    procedure tmrUpdateTimer(Sender: TObject);
    procedure mmoSendKeyPress(Sender: TObject; var Key: Char);
  private
    FSerial: TSerialDebuggerCore;
    FPaused: Boolean;
    FRxCount: Int64;
    FTxCount: Int64;
    FLanguage: TSerialDebugLanguage;
    FPendingLogs: TStringList;
    FLogCS: TCriticalSection;
    procedure RefreshPorts;
    procedure OnSerialData(const Data: TBytes; Direction: TDataDirection);
    procedure OnSerialError(const ErrorMsg: string);
    procedure OnSerialConnected(Sender: TObject);
    procedure OnSerialDisconnected(Sender: TObject);
    procedure AddLog(const Text: string; Color: TColor; Direction: TDataDirection);
    procedure AddLogDirect(const Text: string; Color: TColor);
    procedure UpdateConnectionUI(Connected: Boolean);
    procedure UpdateCounters;
    function FormatHexDump(const Data: TBytes): string;
    function FormatMixedDisplay(const Data: TBytes; const Text: string): string;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetLanguage(Lang: TSerialDebugLanguage);
    procedure LoadSettings(const IniFile: string);
    procedure SaveSettings(const IniFile: string);
    property Language: TSerialDebugLanguage read FLanguage write SetLanguage;
  end;

implementation

{$R *.dfm}

uses
  System.IniFiles, Vcl.Clipbrd;

constructor TframeSerialDebug.Create(AOwner: TComponent);
begin
  inherited;
  FSerial := TSerialDebuggerCore.Create;
  FSerial.OnData := OnSerialData;
  FSerial.OnError := OnSerialError;
  FSerial.OnConnected := OnSerialConnected;
  FSerial.OnDisconnected := OnSerialDisconnected;

  FPaused := False;
  FRxCount := 0;
  FTxCount := 0;
  FLanguage := sdlChinese;

  FPendingLogs := TStringList.Create;
  FLogCS := TCriticalSection.Create;

  cboBaud.Items.Clear;
  cboBaud.Items.Add('9600');
  cboBaud.Items.Add('19200');
  cboBaud.Items.Add('38400');
  cboBaud.Items.Add('57600');
  cboBaud.Items.Add('115200');
  cboBaud.Items.Add('230400');
  cboBaud.Items.Add('460800');
  cboBaud.Items.Add('921600');
  cboBaud.Items.Add('1500000');
  cboBaud.ItemIndex := 4;

  cboDataBits.Items.Clear;
  cboDataBits.Items.Add('5');
  cboDataBits.Items.Add('6');
  cboDataBits.Items.Add('7');
  cboDataBits.Items.Add('8');
  cboDataBits.ItemIndex := 3;

  cboStopBits.Items.Clear;
  cboStopBits.Items.Add('1');
  cboStopBits.Items.Add('1.5');
  cboStopBits.Items.Add('2');
  cboStopBits.ItemIndex := 0;

  cboParity.Items.Clear;
  cboParity.Items.Add('None');
  cboParity.Items.Add('Odd');
  cboParity.Items.Add('Even');
  cboParity.Items.Add('Mark');
  cboParity.Items.Add('Space');
  cboParity.ItemIndex := 0;

  cboEncoding.Items.Clear;
  cboEncoding.Items.Add('UTF-8');
  cboEncoding.Items.Add('GBK');
  cboEncoding.Items.Add('ASCII');
  cboEncoding.Items.Add('UTF-16 LE');
  cboEncoding.Items.Add('UTF-16 BE');
  cboEncoding.ItemIndex := 0;

  cboDisplayMode.Items.Clear;
  cboDisplayMode.Items.Add('Text');
  cboDisplayMode.Items.Add('Hex');
  cboDisplayMode.Items.Add('Mixed');
  cboDisplayMode.ItemIndex := 0;

  cboLineEnding.Items.Clear;
  cboLineEnding.Items.Add('None');
  cboLineEnding.Items.Add('CR (\r)');
  cboLineEnding.Items.Add('LF (\n)');
  cboLineEnding.Items.Add('CRLF (\r\n)');
  cboLineEnding.ItemIndex := 3;

  RefreshPorts;
  UpdateConnectionUI(False);
end;

destructor TframeSerialDebug.Destroy;
begin
  if Assigned(FSerial) then
  begin
    FSerial.Disconnect;
    FSerial.Free;
  end;
  FPendingLogs.Free;
  FLogCS.Free;
  inherited;
end;

procedure TframeSerialDebug.RefreshPorts;
var
  Ports: TSerialPortList;
  I, Idx: Integer;
  CurrentPort: string;
begin
  CurrentPort := cboPort.Text;
  if Pos(' - ', CurrentPort) > 0 then
    CurrentPort := Copy(CurrentPort, 1, Pos(' - ', CurrentPort) - 1);

  cboPort.Items.Clear;
  Ports := GetSerialPorts;

  for I := 0 to High(Ports) do
    cboPort.Items.Add(Ports[I].DisplayName);

  if cboPort.Items.Count > 0 then
  begin
    Idx := -1;
    for I := 0 to High(Ports) do
    begin
      if Ports[I].PortName = CurrentPort then
      begin
        Idx := I;
        Break;
      end;
    end;
    if Idx >= 0 then
      cboPort.ItemIndex := Idx
    else
      cboPort.ItemIndex := 0;
  end;
end;

procedure TframeSerialDebug.SetLanguage(Lang: TSerialDebugLanguage);
begin
  FLanguage := Lang;
  if Lang = sdlChinese then
  begin
    gbConnection.Caption := ' 连接设置 ';
    lblPort.Caption := '串口:';
    lblBaud.Caption := '波特率:';
    lblDataBits.Caption := '数据位:';
    lblStopBits.Caption := '停止位:';
    lblParity.Caption := '校验:';
    btnRefresh.Hint := '刷新串口列表';
    btnConnect.Caption := '打开串口';
    gbDisplay.Caption := ' 显示设置 ';
    lblEncoding.Caption := '编码:';
    lblDisplayMode.Caption := '显示:';
    chkTimestamp.Caption := '显示时间戳';
    chkAutoScroll.Caption := '自动滚动';
    chkShowSend.Caption := '显示发送';
    gbSendOptions.Caption := ' 发送设置 ';
    lblLineEnding.Caption := '换行:';
    chkHexSend.Caption := 'HEX发送';
    gbReceive.Caption := ' 接收区 ';
    btnClear.Caption := '清空';
    btnPause.Caption := '暂停';
    btnSaveLog.Caption := '保存';
    btnCopyLog.Caption := '复制';
    gbSend.Caption := ' 发送区 ';
    btnSend.Caption := '发送';
    btnSendFile.Caption := '发送文件';
    gbQuickSend.Caption := ' 快捷发送 ';
    mnuCopy.Caption := '复制';
    mnuSelectAll.Caption := '全选';
    mnuClear.Caption := '清空';
    dlgSaveLog.Title := '保存日志';
    dlgOpenFile.Title := '选择文件';
    cboParity.Items[0] := '无';
    cboParity.Items[1] := '奇校验';
    cboParity.Items[2] := '偶校验';
    cboDisplayMode.Items[0] := '文本';
    cboDisplayMode.Items[1] := '十六进制';
    cboDisplayMode.Items[2] := '混合';
    cboLineEnding.Items[0] := '无';
  end
  else
  begin
    gbConnection.Caption := ' Connection ';
    lblPort.Caption := 'Port:';
    lblBaud.Caption := 'Baud:';
    lblDataBits.Caption := 'Data Bits:';
    lblStopBits.Caption := 'Stop Bits:';
    lblParity.Caption := 'Parity:';
    btnRefresh.Hint := 'Refresh port list';
    btnConnect.Caption := 'Open';
    gbDisplay.Caption := ' Display ';
    lblEncoding.Caption := 'Encoding:';
    lblDisplayMode.Caption := 'Mode:';
    chkTimestamp.Caption := 'Timestamp';
    chkAutoScroll.Caption := 'Auto Scroll';
    chkShowSend.Caption := 'Show Send';
    gbSendOptions.Caption := ' Send Options ';
    lblLineEnding.Caption := 'Line End:';
    chkHexSend.Caption := 'HEX Send';
    gbReceive.Caption := ' Receive ';
    btnClear.Caption := 'Clear';
    btnPause.Caption := 'Pause';
    btnSaveLog.Caption := 'Save';
    btnCopyLog.Caption := 'Copy';
    gbSend.Caption := ' Send ';
    btnSend.Caption := 'Send';
    btnSendFile.Caption := 'Send File';
    gbQuickSend.Caption := ' Quick Send ';
    mnuCopy.Caption := 'Copy';
    mnuSelectAll.Caption := 'Select All';
    mnuClear.Caption := 'Clear';
    dlgSaveLog.Title := 'Save Log';
    dlgOpenFile.Title := 'Select File';
    cboParity.Items[0] := 'None';
    cboParity.Items[1] := 'Odd';
    cboParity.Items[2] := 'Even';
    cboDisplayMode.Items[0] := 'Text';
    cboDisplayMode.Items[1] := 'Hex';
    cboDisplayMode.Items[2] := 'Mixed';
    cboLineEnding.Items[0] := 'None';
  end;
  UpdateCounters;
end;

procedure TframeSerialDebug.btnRefreshClick(Sender: TObject);
begin
  RefreshPorts;
end;

procedure TframeSerialDebug.btnConnectClick(Sender: TObject);
var
  PortName: string;
  BaudRate, DataBits, StopBits, Parity: Integer;
begin
  if FSerial.Connected then
  begin
    FSerial.Disconnect;
  end
  else
  begin
    if cboPort.ItemIndex < 0 then
    begin
      if FLanguage = sdlChinese then
        ShowMessage('请选择串口')
      else
        ShowMessage('Please select a port');
      Exit;
    end;

    PortName := cboPort.Text;
    if Pos(' - ', PortName) > 0 then
      PortName := Copy(PortName, 1, Pos(' - ', PortName) - 1);

    BaudRate := StrToIntDef(cboBaud.Text, 115200);
    DataBits := StrToIntDef(cboDataBits.Text, 8);

    case cboStopBits.ItemIndex of
      0: StopBits := ONESTOPBIT;
      1: StopBits := ONE5STOPBITS;
      2: StopBits := TWOSTOPBITS;
    else
      StopBits := ONESTOPBIT;
    end;

    Parity := cboParity.ItemIndex;
    if Parity < 0 then Parity := 0; // 默认无校验
    FSerial.Connect(PortName, BaudRate, DataBits, StopBits, Parity);
  end;
end;

procedure TframeSerialDebug.UpdateConnectionUI(Connected: Boolean);
begin
  if Connected then
  begin
    if FLanguage = sdlChinese then
      btnConnect.Caption := '关闭串口'
    else
      btnConnect.Caption := 'Close';
    btnConnect.Font.Color := clRed;
  end
  else
  begin
    if FLanguage = sdlChinese then
      btnConnect.Caption := '打开串口'
    else
      btnConnect.Caption := 'Open';
    btnConnect.Font.Color := clWindowText;
  end;

  cboPort.Enabled := not Connected;
  cboBaud.Enabled := not Connected;
  cboDataBits.Enabled := not Connected;
  cboStopBits.Enabled := not Connected;
  cboParity.Enabled := not Connected;
  btnRefresh.Enabled := not Connected;
  btnSend.Enabled := Connected;
  btnSendFile.Enabled := Connected;
  btnQuick1.Enabled := Connected;
  btnQuick2.Enabled := Connected;
  btnQuick3.Enabled := Connected;
  btnQuick4.Enabled := Connected;
end;

procedure TframeSerialDebug.OnSerialConnected(Sender: TObject);
begin
  UpdateConnectionUI(True);
  if FLanguage = sdlChinese then
    AddLogDirect('[系统] 串口已打开', clGreen)
  else
    AddLogDirect('[System] Port opened', clGreen);
end;

procedure TframeSerialDebug.OnSerialDisconnected(Sender: TObject);
begin
  UpdateConnectionUI(False);
  if FLanguage = sdlChinese then
    AddLogDirect('[系统] 串口已关闭', clGray)
  else
    AddLogDirect('[System] Port closed', clGray);
end;

procedure TframeSerialDebug.OnSerialError(const ErrorMsg: string);
begin
  AddLogDirect('[Error] ' + ErrorMsg, clRed);
end;

procedure TframeSerialDebug.OnSerialData(const Data: TBytes; Direction: TDataDirection);
var
  Text, DisplayText: string;
  Color: TColor;
begin
  if FPaused then
    Exit;

  if Direction = ddReceive then
    Inc(FRxCount, Length(Data))
  else
    Inc(FTxCount, Length(Data));

  if (Direction = ddSend) and not chkShowSend.Checked then
    Exit;

  Text := FSerial.DecodeData(Data);

  case cboDisplayMode.ItemIndex of
    0: DisplayText := Text;
    1: DisplayText := FormatHexDump(Data);
    2: DisplayText := FormatMixedDisplay(Data, Text);
  else
    DisplayText := Text;
  end;

  if Direction = ddReceive then
    Color := clBlack
  else
    Color := clBlue;

  AddLog(DisplayText, Color, Direction);
end;

procedure TframeSerialDebug.AddLog(const Text: string; Color: TColor; Direction: TDataDirection);
var
  TimeStr, DirStr, Line: string;
begin
  if chkTimestamp.Checked then
    TimeStr := FormatDateTime('[hh:nn:ss.zzz] ', Now)
  else
    TimeStr := '';

  if chkShowSend.Checked then
  begin
    if Direction = ddReceive then
    begin
      if FLanguage = sdlChinese then
        DirStr := '[收] '
      else
        DirStr := '[RX] ';
    end
    else
    begin
      if FLanguage = sdlChinese then
        DirStr := '[发] '
      else
        DirStr := '[TX] ';
    end;
  end
  else
    DirStr := '';

  Line := TimeStr + DirStr + Text;

  FLogCS.Enter;
  try
    FPendingLogs.AddObject(Line, TObject(Color));
  finally
    FLogCS.Leave;
  end;
end;

procedure TframeSerialDebug.AddLogDirect(const Text: string; Color: TColor);
var
  TimeStr: string;
begin
  TimeStr := FormatDateTime('[hh:nn:ss] ', Now);
  reLog.SelStart := reLog.GetTextLen;
  reLog.SelLength := 0;
  reLog.SelAttributes.Color := clGray;
  reLog.SelText := TimeStr;
  reLog.SelAttributes.Color := Color;
  reLog.SelText := Text + #13#10;
  if chkAutoScroll.Checked then
    SendMessage(reLog.Handle, WM_VSCROLL, SB_BOTTOM, 0);
end;

procedure TframeSerialDebug.tmrUpdateTimer(Sender: TObject);
var
  I: Integer;
  Line: string;
  Color: TColor;
begin
  FLogCS.Enter;
  try
    if FPendingLogs.Count > 0 then
    begin
      reLog.Lines.BeginUpdate;
      try
        for I := 0 to FPendingLogs.Count - 1 do
        begin
          Line := FPendingLogs[I];
          Color := TColor(FPendingLogs.Objects[I]);
          reLog.SelStart := reLog.GetTextLen;
          reLog.SelLength := 0;
          reLog.SelAttributes.Color := Color;
          reLog.SelText := Line + #13#10;
        end;
      finally
        reLog.Lines.EndUpdate;
      end;
      FPendingLogs.Clear;
      if chkAutoScroll.Checked then
        SendMessage(reLog.Handle, WM_VSCROLL, SB_BOTTOM, 0);
    end;
  finally
    FLogCS.Leave;
  end;
  UpdateCounters;
end;

procedure TframeSerialDebug.UpdateCounters;
begin
  if FLanguage = sdlChinese then
  begin
    lblRxCount.Caption := Format('接收: %d 字节', [FRxCount]);
    lblTxCount.Caption := Format('发送: %d 字节', [FTxCount]);
  end
  else
  begin
    lblRxCount.Caption := Format('RX: %d bytes', [FRxCount]);
    lblTxCount.Caption := Format('TX: %d bytes', [FTxCount]);
  end;
end;

function TframeSerialDebug.FormatHexDump(const Data: TBytes): string;
var
  I, LineStart: Integer;
  HexPart, AsciiPart: string;
  B: Byte;
begin
  Result := '';
  I := 0;
  while I < Length(Data) do
  begin
    LineStart := I;
    HexPart := Format('%04X: ', [LineStart]);
    AsciiPart := '';
    while (I < Length(Data)) and (I - LineStart < 16) do
    begin
      B := Data[I];
      HexPart := HexPart + IntToHex(B, 2) + ' ';
      if (B >= 32) and (B < 127) then
        AsciiPart := AsciiPart + Chr(B)
      else
        AsciiPart := AsciiPart + '.';
      Inc(I);
    end;
    while Length(HexPart) < 54 do
      HexPart := HexPart + '   ';
    Result := Result + HexPart + ' | ' + AsciiPart;
    if I < Length(Data) then
      Result := Result + #13#10;
  end;
end;

function TframeSerialDebug.FormatMixedDisplay(const Data: TBytes; const Text: string): string;
begin
  Result := Text + #13#10 + 'HEX: ' + TSerialDebuggerCore.BytesToHex(Data);
end;

procedure TframeSerialDebug.btnClearClick(Sender: TObject);
begin
  reLog.Clear;
end;

procedure TframeSerialDebug.btnPauseClick(Sender: TObject);
begin
  FPaused := not FPaused;
  if FPaused then
  begin
    if FLanguage = sdlChinese then
      btnPause.Caption := '继续'
    else
      btnPause.Caption := 'Resume';
    btnPause.Font.Color := clRed;
  end
  else
  begin
    if FLanguage = sdlChinese then
      btnPause.Caption := '暂停'
    else
      btnPause.Caption := 'Pause';
    btnPause.Font.Color := clWindowText;
  end;
end;

procedure TframeSerialDebug.btnSaveLogClick(Sender: TObject);
begin
  dlgSaveLog.FileName := 'serial_log_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.txt';
  if dlgSaveLog.Execute then
  begin
    reLog.Lines.SaveToFile(dlgSaveLog.FileName);
    if FLanguage = sdlChinese then
      AddLogDirect('[系统] 日志已保存: ' + dlgSaveLog.FileName, clGreen)
    else
      AddLogDirect('[System] Log saved: ' + dlgSaveLog.FileName, clGreen);
  end;
end;

procedure TframeSerialDebug.btnCopyLogClick(Sender: TObject);
begin
  if reLog.SelLength > 0 then
    Clipboard.AsText := reLog.SelText
  else
    Clipboard.AsText := reLog.Text;
  if FLanguage = sdlChinese then
    AddLogDirect('[系统] 已复制到剪贴板', clGreen)
  else
    AddLogDirect('[System] Copied to clipboard', clGreen);
end;

procedure TframeSerialDebug.btnResetCountClick(Sender: TObject);
begin
  FRxCount := 0;
  FTxCount := 0;
  UpdateCounters;
end;

procedure TframeSerialDebug.btnSendClick(Sender: TObject);
var
  Text: string;
begin
  Text := mmoSend.Text;
  if Text = '' then
    Exit;
  if chkHexSend.Checked then
    FSerial.SendHex(Text)
  else
    FSerial.SendData(Text);
end;

procedure TframeSerialDebug.btnSendFileClick(Sender: TObject);
var
  FileData: TBytes;
  FS: TFileStream;
begin
  if dlgOpenFile.Execute then
  begin
    FS := TFileStream.Create(dlgOpenFile.FileName, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(FileData, FS.Size);
      if FS.Size > 0 then
        FS.ReadBuffer(FileData[0], FS.Size);
      FSerial.SendData(FileData);
      if FLanguage = sdlChinese then
        AddLogDirect(Format('[系统] 已发送文件: %s (%d 字节)', [ExtractFileName(dlgOpenFile.FileName), Length(FileData)]), clBlue)
      else
        AddLogDirect(Format('[System] File sent: %s (%d bytes)', [ExtractFileName(dlgOpenFile.FileName), Length(FileData)]), clBlue);
    finally
      FS.Free;
    end;
  end;
end;

procedure TframeSerialDebug.btnQuickClick(Sender: TObject);
var
  Btn: TButton;
  Text: string;
begin
  Btn := Sender as TButton;
  case Btn.Tag of
    1: Text := edtQuick1.Text;
    2: Text := edtQuick2.Text;
    3: Text := edtQuick3.Text;
    4: Text := edtQuick4.Text;
  else
    Exit;
  end;
  if Text = '' then
    Exit;
  if chkHexSend.Checked then
    FSerial.SendHex(Text)
  else
    FSerial.SendData(Text);
end;

procedure TframeSerialDebug.mmoSendKeyPress(Sender: TObject; var Key: Char);
begin
  if (Key = #10) and (GetKeyState(VK_CONTROL) < 0) then
  begin
    btnSendClick(nil);
    Key := #0;
  end;
end;

procedure TframeSerialDebug.cboEncodingChange(Sender: TObject);
begin
  FSerial.Encoding := TSerialEncoding(cboEncoding.ItemIndex);
end;

procedure TframeSerialDebug.cboLineEndingChange(Sender: TObject);
begin
  FSerial.LineEnding := TLineEnding(cboLineEnding.ItemIndex);
end;

procedure TframeSerialDebug.mnuCopyClick(Sender: TObject);
begin
  if reLog.SelLength > 0 then
    reLog.CopyToClipboard
  else
  begin
    reLog.SelectAll;
    reLog.CopyToClipboard;
    reLog.SelLength := 0;
  end;
end;

procedure TframeSerialDebug.mnuSelectAllClick(Sender: TObject);
begin
  reLog.SelectAll;
end;

procedure TframeSerialDebug.mnuClearClick(Sender: TObject);
begin
  reLog.Clear;
end;

procedure TframeSerialDebug.LoadSettings(const IniFile: string);
var
  Ini: TIniFile;
begin
  if not FileExists(IniFile) then
    Exit;
  Ini := TIniFile.Create(IniFile);
  try
    cboBaud.Text := Ini.ReadString('SerialDebug', 'BaudRate', '115200');
    cboDataBits.ItemIndex := Ini.ReadInteger('SerialDebug', 'DataBits', 3);
    cboStopBits.ItemIndex := Ini.ReadInteger('SerialDebug', 'StopBits', 0);
    cboParity.ItemIndex := Ini.ReadInteger('SerialDebug', 'Parity', 0);
    cboEncoding.ItemIndex := Ini.ReadInteger('SerialDebug', 'Encoding', 0);
    cboDisplayMode.ItemIndex := Ini.ReadInteger('SerialDebug', 'DisplayMode', 0);
    cboLineEnding.ItemIndex := Ini.ReadInteger('SerialDebug', 'LineEnding', 3);
    chkTimestamp.Checked := Ini.ReadBool('SerialDebug', 'Timestamp', True);
    chkAutoScroll.Checked := Ini.ReadBool('SerialDebug', 'AutoScroll', True);
    chkShowSend.Checked := Ini.ReadBool('SerialDebug', 'ShowSend', True);
    chkHexSend.Checked := Ini.ReadBool('SerialDebug', 'HexSend', False);
    edtQuick1.Text := Ini.ReadString('SerialDebug', 'Quick1', 'AT');
    edtQuick2.Text := Ini.ReadString('SerialDebug', 'Quick2', 'AT+GMR');
    edtQuick3.Text := Ini.ReadString('SerialDebug', 'Quick3', 'AT+RST');
    edtQuick4.Text := Ini.ReadString('SerialDebug', 'Quick4', '');
    FSerial.Encoding := TSerialEncoding(cboEncoding.ItemIndex);
    FSerial.LineEnding := TLineEnding(cboLineEnding.ItemIndex);
  finally
    Ini.Free;
  end;
end;

procedure TframeSerialDebug.SaveSettings(const IniFile: string);
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(IniFile);
  try
    Ini.WriteString('SerialDebug', 'BaudRate', cboBaud.Text);
    Ini.WriteInteger('SerialDebug', 'DataBits', cboDataBits.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'StopBits', cboStopBits.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'Parity', cboParity.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'Encoding', cboEncoding.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'DisplayMode', cboDisplayMode.ItemIndex);
    Ini.WriteInteger('SerialDebug', 'LineEnding', cboLineEnding.ItemIndex);
    Ini.WriteBool('SerialDebug', 'Timestamp', chkTimestamp.Checked);
    Ini.WriteBool('SerialDebug', 'AutoScroll', chkAutoScroll.Checked);
    Ini.WriteBool('SerialDebug', 'ShowSend', chkShowSend.Checked);
    Ini.WriteBool('SerialDebug', 'HexSend', chkHexSend.Checked);
    Ini.WriteString('SerialDebug', 'Quick1', edtQuick1.Text);
    Ini.WriteString('SerialDebug', 'Quick2', edtQuick2.Text);
    Ini.WriteString('SerialDebug', 'Quick3', edtQuick3.Text);
    Ini.WriteString('SerialDebug', 'Quick4', edtQuick4.Text);
  finally
    Ini.Free;
  end;
end;

end.
