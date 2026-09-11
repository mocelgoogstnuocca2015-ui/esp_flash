
Unit MainForm;

Interface

Uses 
Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes,
System.UITypes,
Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ComCtrls,
Vcl.ExtCtrls, Vcl.Buttons, Vcl.Menus, System.IniFiles, System.IOUtils,
ESPFlasher, SerialPortUtils, EsptoolDownloader, SerialDebugFrame, FirmwareAnalyzer;

Type 
  TLanguage = (langEnglish, langChinese);

  TfrmMain = Class(TForm)
    pnlTop: TPanel;
    pnlBottom: TPanel;
    pgcMain: TPageControl;
    tsFlash: TTabSheet;
    tsSerialDebug: TTabSheet;
    pnlMain: TPanel;
    gbDevice: TGroupBox;
    lblChip: TLabel;
    lblPort: TLabel;
    lblBaud: TLabel;
    cboChip: TComboBox;
    cboPort: TComboBox;
    cboBaud: TComboBox;
    btnRefreshPorts: TSpeedButton;
    gbFirmware: TGroupBox;
    lblFirmware: TLabel;
    lblAddress: TLabel;
    edtFirmware: TEdit;
    edtAddress: TEdit;
    chkAutoAddress: TCheckBox;
    lblFirmwareInfo: TLabel;
    btnBrowse: TSpeedButton;
    gbFlashSettings: TGroupBox;
    lblFlashMode: TLabel;
    lblFlashSize: TLabel;
    lblFlashFreq: TLabel;
    cboFlashMode: TComboBox;
    cboFlashSize: TComboBox;
    cboFlashFreq: TComboBox;
    chkErase: TCheckBox;
    chkVerify: TCheckBox;
    chkCompress: TCheckBox;
    gbLog: TGroupBox;
    mmoLog: TRichEdit;
    pnlProgress: TPanel;
    pbProgress: TProgressBar;
    lblStatus: TLabel;
    btnFlash: TButton;
    btnCancel: TButton;
    btnClearLog: TButton;
    btnSaveLog: TButton;
    gbTools: TGroupBox;
    lblEsptool: TLabel;
    edtEsptool: TEdit;
    btnBrowseEsptool: TSpeedButton;
    btnDownloadEsptool: TButton;
    lblEsptoolStatus: TLabel;
    dlgOpenFirmware: TOpenDialog;
    dlgOpenEsptool: TOpenDialog;
    dlgSaveLog: TSaveDialog;
    tmrRefresh: TTimer;
    lblTitle: TLabel;
    MainMenu: TMainMenu;
    mnuFile: TMenuItem;
    mnuExit: TMenuItem;
    mnuLanguage: TMenuItem;
    mnuLangEnglish: TMenuItem;
    mnuLangChinese: TMenuItem;
    mnuHelp: TMenuItem;
    mnuAbout: TMenuItem;
    Procedure FormCreate(Sender: TObject);
    Procedure FormDestroy(Sender: TObject);
    Procedure FormClose(Sender: TObject; Var Action: TCloseAction);
    Procedure btnRefreshPortsClick(Sender: TObject);
    Procedure btnBrowseClick(Sender: TObject);
    Procedure btnBrowseEsptoolClick(Sender: TObject);
    Procedure btnDownloadEsptoolClick(Sender: TObject);
    Procedure btnFlashClick(Sender: TObject);
    Procedure btnCancelClick(Sender: TObject);
    Procedure btnClearLogClick(Sender: TObject);
    Procedure btnSaveLogClick(Sender: TObject);
    Procedure chkEraseClick(Sender: TObject);
    Procedure tmrRefreshTick(Sender: TObject);
    Procedure cboChipChange(Sender: TObject);
    Procedure chkAutoAddressClick(Sender: TObject);
    Procedure edtFirmwareChange(Sender: TObject);
    Procedure edtFirmwareExit(Sender: TObject);
    Procedure mnuExitClick(Sender: TObject);
    Procedure mnuLangEnglishClick(Sender: TObject);
    Procedure mnuLangChineseClick(Sender: TObject);
    Procedure mnuAboutClick(Sender: TObject);
    Private 
      FFlasher: TESPFlasher;
      FLoadingConfig: Boolean;
      FFirmwareInfo: TFirmwareAnalysis;
      FDownloading: Boolean;
      FConfigFile: string;
      FAppPath: string;
      FLanguage: TLanguage;
      FLastLogIsProgress: Boolean;
      FLastLogIsConnecting: Boolean;
      FSerialDebugFrame: TframeSerialDebug;
      Procedure LoadConfig;
      Procedure SaveConfig;
      Procedure RefreshPorts;
      Procedure UpdateUI(Flashing: Boolean);
      Procedure CheckAndSetupEsptool;
      Procedure OnFlashLog(Const Msg: String; Level: TLogLevel);
      Procedure OnFlashProgress(Progress: Integer; Const Status: String);
      Procedure OnFlashComplete(Success: Boolean; Const Message: String);
      Procedure OnDownloadProgress(Sender: TObject; AWorkCount, AWorkCountMax: Int64);
      Procedure OnDownloadLogEvent(Sender: TObject; Const Msg: String);
      Procedure OnDownloadCompleteEvent(Sender: TObject; Success: Boolean; Const EsptoolPath, ErrorMsg: String);
      Procedure AddLog(Const Msg: String; Color: TColor);
      Procedure UpdateLastLog(Const Msg: String; Color: TColor);
      Procedure AppendToLastLog(Const Text: String);
      Procedure UpdateEsptoolStatus;
      Procedure UpdateEraseModeUI;
      Procedure RefreshFlashOptionLabels;
      Procedure SetLanguage(Lang: TLanguage);
      Procedure SetChineseUI;
      Procedure SetEnglishUI;
      Function GetSettings: TFlashSettings;
      Procedure ApplyAutoFirmwareSettings(LogChanges: Boolean);
      Procedure UpdateFirmwareInfoLabel;
      Function FirmwareDescription: String;
      Function ValidateFirmware(Out ErrorMsg: String): Boolean;
    Public 
  End;

Var 
  frmMain: TfrmMain;

Implementation

{$R *.dfm}


Procedure TfrmMain.RefreshFlashOptionLabels;
Var
  ModeIndex, SizeIndex, FreqIndex: Integer;
  Mode: TFlashMode;
  Size: TFlashSize;
  Freq: TFlashFreq;
Begin
  ModeIndex := cboFlashMode.ItemIndex;
  SizeIndex := cboFlashSize.ItemIndex;
  FreqIndex := cboFlashFreq.ItemIndex;

  cboFlashMode.Items.BeginUpdate;
  Try
    cboFlashMode.Items.Clear;
    For Mode := Low(TFlashMode) To High(TFlashMode) Do
      If (FLanguage = langChinese) And (Mode = fmKeep) Then
        cboFlashMode.Items.Add('保留固件设置')
      Else
        cboFlashMode.Items.Add(FlashModeNames[Mode]);
  Finally
    cboFlashMode.Items.EndUpdate;
  End;

  cboFlashSize.Items.BeginUpdate;
  Try
    cboFlashSize.Items.Clear;
    For Size := Low(TFlashSize) To High(TFlashSize) Do
      If (FLanguage = langChinese) And (Size = fsKeep) Then
        cboFlashSize.Items.Add('保留固件设置')
      Else
        cboFlashSize.Items.Add(FlashSizeNames[Size]);
  Finally
    cboFlashSize.Items.EndUpdate;
  End;

  cboFlashFreq.Items.BeginUpdate;
  Try
    cboFlashFreq.Items.Clear;
    For Freq := Low(TFlashFreq) To High(TFlashFreq) Do
      If (FLanguage = langChinese) And (Freq = ffKeep) Then
        cboFlashFreq.Items.Add('保留固件设置')
      Else
        cboFlashFreq.Items.Add(FlashFreqNames[Freq]);
  Finally
    cboFlashFreq.Items.EndUpdate;
  End;

  If (ModeIndex >= 0) And (ModeIndex < cboFlashMode.Items.Count) Then
    cboFlashMode.ItemIndex := ModeIndex;
  If (SizeIndex >= 0) And (SizeIndex < cboFlashSize.Items.Count) Then
    cboFlashSize.ItemIndex := SizeIndex;
  If (FreqIndex >= 0) And (FreqIndex < cboFlashFreq.Items.Count) Then
    cboFlashFreq.ItemIndex := FreqIndex;
End;

Procedure TfrmMain.FormCreate(Sender: TObject);
Var 
  i: TESPChipType;
  j: TFlashMode;
  k: TFlashSize;
  l: TFlashFreq;
Begin
  FAppPath := ExtractFilePath(Application.ExeName);
  FLoadingConfig := True;
  FConfigFile := ChangeFileExt(Application.ExeName, '.ini');

  // 创建串口调试器Frame
  FSerialDebugFrame := TframeSerialDebug.Create(Self);
  FSerialDebugFrame.Parent := tsSerialDebug;
  FSerialDebugFrame.Align := alClient;

  // 初始化芯片类型
  cboChip.Items.Clear;
  For i := Low(TESPChipType) To High(TESPChipType) Do
    cboChip.Items.Add(ChipTypeNames[i]);
  cboChip.ItemIndex := Ord(ctAuto);

  // 初始化Flash模式
  cboFlashMode.Items.Clear;
  For j := Low(TFlashMode) To High(TFlashMode) Do
    cboFlashMode.Items.Add(FlashModeNames[j]);
  cboFlashMode.ItemIndex := Ord(fmKeep);

  // 初始化Flash大小
  cboFlashSize.Items.Clear;
  For k := Low(TFlashSize) To High(TFlashSize) Do
    cboFlashSize.Items.Add(FlashSizeNames[k]);
  cboFlashSize.ItemIndex := Ord(fsKeep);

  // 初始化Flash频率
  cboFlashFreq.Items.Clear;
  For l := Low(TFlashFreq) To High(TFlashFreq) Do
    cboFlashFreq.Items.Add(FlashFreqNames[l]);
  cboFlashFreq.ItemIndex := Ord(ffKeep);

  // 初始化波特率
  cboBaud.Items.Clear;
  cboBaud.Items.Add('115200');
  cboBaud.Items.Add('230400');
  cboBaud.Items.Add('460800');
  cboBaud.Items.Add('921600');
  cboBaud.Items.Add('1500000');
  cboBaud.ItemIndex := 2;

  // 默认地址
  edtAddress.Text := '0x0';

  // 刷新串口
  RefreshPorts;

  // 根据系统语言设置默认语言
  FDownloading := False;
  If GetUserDefaultLangID And $FF = $04 Then  // 中文
    FLanguage := langChinese
  Else
    FLanguage := langEnglish;
  FLastLogIsProgress := False;
  FLastLogIsConnecting := False;

  // 加载配置（会覆盖默认语言设置）
  LoadConfig;
  FLoadingConfig := False;
  ApplyAutoFirmwareSettings(False);

  // 初始化UI状态
  UpdateUI(False);
  UpdateEraseModeUI;

  // 根据语言设置界面
  If FLanguage = langChinese Then
    SetChineseUI
  Else
    SetEnglishUI;

  AddLog('ESP Flash Tool started', clGreen);
  AddLog('Checking esptool...', clBlue);

  // 自动检测esptool
  CheckAndSetupEsptool;
End;

Procedure TfrmMain.FormDestroy(Sender: TObject);
Begin
  If Assigned(FFlasher) Then
    Begin
      FFlasher.Cancel;
      FFlasher.WaitFor;
      FFlasher.Free;
    End;
End;

Procedure TfrmMain.FormClose(Sender: TObject; Var Action: TCloseAction);
Var 
  MsgText: string;
Begin
  SaveConfig;
  If Assigned(FFlasher) And Not FFlasher.Finished Then
    Begin
      If FLanguage = langChinese Then
        MsgText := '正在刷机中，确定要退出吗？'
      Else
        MsgText := 'Flashing in progress. Exit anyway?';

      If MessageDlg(MsgText, mtConfirmation, [mbYes, mbNo], 0) = mrNo Then
        Begin
          Action := caNone;
          Exit;
        End;
      FFlasher.Cancel;
    End;

  If FDownloading Then
    Begin
      If FLanguage = langChinese Then
        MsgText := '正在下载中，确定要退出吗？'
      Else
        MsgText := 'Download in progress. Exit anyway?';

      If MessageDlg(MsgText, mtConfirmation, [mbYes, mbNo], 0) = mrNo Then
        Begin
          Action := caNone;
          Exit;
        End;
    End;
End;

Procedure TfrmMain.CheckAndSetupEsptool;
Var 
  EsptoolPath: string;
  MsgText: string;
Begin
  // Check configured path first
  If (edtEsptool.Text <> '') And FileExists(edtEsptool.Text) Then
    Begin
      AddLog('esptool configured: ' + edtEsptool.Text, clGreen);
      UpdateEsptoolStatus;
      Exit;
    End;

  // Auto detect
  EsptoolPath := CheckEsptoolExists(FAppPath);
  If EsptoolPath <> '' Then
    Begin
      edtEsptool.Text := EsptoolPath;
      AddLog('esptool detected: ' + EsptoolPath, clGreen);
      UpdateEsptoolStatus;
    End
  Else
    Begin
      AddLog('esptool not found', clOlive);
      UpdateEsptoolStatus;

      // Ask user to download
      If FLanguage = langChinese Then
        MsgText := '未找到 esptool，是否从 GitHub 下载？' + #13#10 + '(将安装到程序目录)'
      Else
        MsgText := 'esptool not found. Download from GitHub?' + #13#10 + '(Will be installed to program folder)';

      If MessageDlg(MsgText, mtConfirmation, [mbYes, mbNo], 0) = mrYes Then
        btnDownloadEsptoolClick(Nil);
    End;
End;

Procedure TfrmMain.UpdateEsptoolStatus;
Begin
  If (edtEsptool.Text <> '') And FileExists(edtEsptool.Text) Then
    Begin
      lblEsptoolStatus.Caption := 'OK';
      lblEsptoolStatus.Font.Color := clGreen;
      btnDownloadEsptool.Caption := 'U';

      // Get version in background to avoid freeze
      TThread.CreateAnonymousThread(
                                    Procedure
                                    Var
                                    Ver, Path: String;
                                    Begin
                                    Path := frmMain.edtEsptool.Text;
                                    Ver := GetEsptoolVersion(Path);
      TThread.Queue(Nil,
                    Procedure
                    Begin
                    If Assigned(frmMain) And (frmMain.edtEsptool.Text = Path) And (Ver <> '') Then
                    frmMain.lblEsptoolStatus.Caption := 'OK v' + Ver;
                    End);
    End
    ).Start;
End
Else
  Begin
    lblEsptoolStatus.Caption := 'Not Found';
    lblEsptoolStatus.Font.Color := clRed;
    btnDownloadEsptool.Caption := 'DL';
  End;
End;

Procedure TfrmMain.btnDownloadEsptoolClick(Sender: TObject);
Var 
  Downloader: TEsptoolDownloader;
  UseMirror: Boolean;
Begin
  If FDownloading Then
    Begin
      If FLanguage = langChinese Then
        MessageDlg('正在下载中...', mtInformation, [mbOK], 0)
      Else
        MessageDlg('Download in progress...', mtInformation, [mbOK], 0);
      Exit;
    End;

  AddLog('Starting esptool download...', clBlue);
  If FLanguage = langChinese Then
    lblStatus.Caption := '正在下载 esptool...'
  Else
    lblStatus.Caption := 'Downloading esptool...';
  pbProgress.Position := 0;
  btnDownloadEsptool.Enabled := False;
  btnFlash.Enabled := False;
  FDownloading := True;

  // 中文环境使用镜像加速
  UseMirror := (FLanguage = langChinese);
  Downloader := TEsptoolDownloader.Create(FAppPath, UseMirror);
  Downloader.OnProgress := OnDownloadProgress;
  Downloader.OnLog := OnDownloadLogEvent;
  Downloader.OnComplete := OnDownloadCompleteEvent;
  Downloader.Start;
End;

Procedure TfrmMain.OnDownloadProgress(Sender: TObject; AWorkCount, AWorkCountMax: Int64);
Begin
  If AWorkCountMax > 0 Then
    pbProgress.Position := Round(AWorkCount * 100 / AWorkCountMax)
  Else
    pbProgress.Position := 0;
  If FLanguage = langChinese Then
    lblStatus.Caption := Format('下载中... %s / %s', [FormatFloat('#,##0', AWorkCount), FormatFloat('#,##0', AWorkCountMax)])
  Else
    lblStatus.Caption := Format('Downloading... %s / %s', [FormatFloat('#,##0', AWorkCount), FormatFloat('#,##0', AWorkCountMax)]);
End;

Procedure TfrmMain.OnDownloadLogEvent(Sender: TObject; Const Msg: String);
Begin
  AddLog(Msg, clBlue);
End;

Procedure TfrmMain.OnDownloadCompleteEvent(Sender: TObject; Success: Boolean; Const EsptoolPath, ErrorMsg: String);
Var 
  MsgText: string;
  MsgType: TMsgDlgType;
Begin
  btnDownloadEsptool.Enabled := True;
  btnFlash.Enabled := True;
  pbProgress.Position := 0;
  If FLanguage = langChinese Then
    lblStatus.Caption := '就绪'
  Else
    lblStatus.Caption := 'Ready';
  FDownloading := False;

  If Success Then
    Begin
      edtEsptool.Text := EsptoolPath;
      If FLanguage = langChinese Then
        AddLog('esptool 安装完成！', clGreen)
      Else
        AddLog('esptool installed!', clGreen);

      lblEsptoolStatus.Caption := 'OK';
      lblEsptoolStatus.Font.Color := clGreen;
      btnDownloadEsptool.Caption := 'U';

      If FLanguage = langChinese Then
        MsgText := 'esptool 安装完成！' + #13#10 + '路径: ' + EsptoolPath
      Else
        MsgText := 'esptool installed!' + #13#10 + 'Path: ' + EsptoolPath;
      MsgType := mtInformation;
    End
  Else
    Begin
      If FLanguage = langChinese Then
        AddLog('下载失败: ' + ErrorMsg, clRed)
      Else
        AddLog('Download failed: ' + ErrorMsg, clRed);

      If FLanguage = langChinese Then
        MsgText := '下载失败: ' + ErrorMsg
      Else
        MsgText := 'Download failed: ' + ErrorMsg;
      MsgType := mtError;
    End;

  // 使用PostMessage延迟显示对话框，避免在Synchronize回调中直接显示模态对话框
  TThread.ForceQueue(Nil,
                     Procedure
                     Begin
                     MessageDlg(MsgText, MsgType, [mbOK], 0);
  // 对话框关闭后再获取版本信息
  If Success Then
    UpdateEsptoolStatus;
End
);
End;

Procedure TfrmMain.SetChineseUI;
Begin
  Caption := 'ESP Flash Tool - 乐鑫芯片刷机工具';

  // 菜单
  mnuFile.Caption := '文件';
  mnuExit.Caption := '退出';
  mnuLanguage.Caption := '语言';
  mnuHelp.Caption := '帮助';
  mnuAbout.Caption := '关于';

  // 页面标签
  tsFlash.Caption := '固件烧录';
  tsSerialDebug.Caption := '串口调试';

  // 设备设置
  gbDevice.Caption := ' 设备设置 ';
  lblChip.Caption := '芯片类型:';
  lblPort.Caption := '串口:';
  lblBaud.Caption := '波特率:';
  btnRefreshPorts.Caption := '刷新';

  // 固件设置
  gbFirmware.Caption := ' 固件设置 ';
  lblFirmware.Caption := '固件文件:';
  lblAddress.Caption := '烧录地址:';
  chkAutoAddress.Caption := '自动地址';

  // Flash设置
  gbFlashSettings.Caption := ' Flash设置 ';
  lblFlashMode.Caption := 'Flash模式:';
  lblFlashSize.Caption := 'Flash大小:';
  lblFlashFreq.Caption := 'Flash频率:';
  chkErase.Caption := '擦除Flash';
  chkVerify.Caption := '验证写入';
  chkCompress.Caption := '压缩传输';

  // 工具路径
  gbTools.Caption := ' 工具路径 ';
  lblEsptool.Caption := 'esptool:';

  // 日志
  gbLog.Caption := ' 日志输出 ';
  btnClearLog.Caption := '清空日志';
  btnSaveLog.Caption := '保存日志';

  // 状态
  lblStatus.Caption := '就绪';

  // 按钮
  btnFlash.Caption := '开始刷机';
  btnCancel.Caption := '取消';

  // 对话框
  dlgOpenFirmware.Title := '选择固件文件';
  dlgOpenFirmware.Filter := '固件文件|*.bin;*.hex|所有文件|*.*';
  dlgOpenEsptool.Title := '选择esptool路径';
  dlgSaveLog.Title := '保存日志';
  dlgSaveLog.Filter := '文本文件|*.txt|所有文件|*.*';

  mnuLangChinese.Checked := True;
  mnuLangEnglish.Checked := False;
  RefreshFlashOptionLabels;
  UpdateFirmwareInfoLabel;

  // 更新串口调试器语言
  if Assigned(FSerialDebugFrame) Then
    FSerialDebugFrame.SetLanguage(sdlChinese);
End;

Procedure TfrmMain.SetEnglishUI;
Begin
  Caption := 'ESP Flash Tool';

  // Menu
  mnuFile.Caption := 'File';
  mnuExit.Caption := 'Exit';
  mnuLanguage.Caption := 'Language';
  mnuHelp.Caption := 'Help';
  mnuAbout.Caption := 'About';

  // Tab captions
  tsFlash.Caption := 'Flash';
  tsSerialDebug.Caption := 'Serial Debug';

  // Device
  gbDevice.Caption := ' Device Settings ';
  lblChip.Caption := 'Chip:';
  lblPort.Caption := 'Port:';
  lblBaud.Caption := 'Baud:';
  btnRefreshPorts.Caption := 'Refresh';

  // Firmware
  gbFirmware.Caption := ' Firmware ';
  lblFirmware.Caption := 'File:';
  lblAddress.Caption := 'Address:';
  chkAutoAddress.Caption := 'Auto address';

  // Flash Settings
  gbFlashSettings.Caption := ' Flash Settings ';
  lblFlashMode.Caption := 'Mode:';
  lblFlashSize.Caption := 'Size:';
  lblFlashFreq.Caption := 'Freq:';
  chkErase.Caption := 'Erase Flash';
  chkVerify.Caption := 'Verify';
  chkCompress.Caption := 'Compress';

  // Tools
  gbTools.Caption := ' esptool Path ';
  lblEsptool.Caption := 'Path:';

  // Log
  gbLog.Caption := ' Log Output ';
  btnClearLog.Caption := 'Clear Log';
  btnSaveLog.Caption := 'Save Log';

  // Status
  lblStatus.Caption := 'Ready';

  // Buttons
  btnFlash.Caption := 'Start Flash';
  btnCancel.Caption := 'Cancel';

  // Dialogs
  dlgOpenFirmware.Title := 'Select Firmware';
  dlgOpenFirmware.Filter := 'Firmware|*.bin;*.hex|All Files|*.*';
  dlgOpenEsptool.Title := 'Select esptool';
  dlgSaveLog.Title := 'Save Log';
  dlgSaveLog.Filter := 'Text Files|*.txt|All Files|*.*';

  mnuLangEnglish.Checked := True;
  mnuLangChinese.Checked := False;
  RefreshFlashOptionLabels;
  UpdateFirmwareInfoLabel;

  // 更新串口调试器语言
  if Assigned(FSerialDebugFrame) Then
    FSerialDebugFrame.SetLanguage(sdlEnglish);
End;

Procedure TfrmMain.SetLanguage(Lang: TLanguage);
Begin
  FLanguage := Lang;
  Case Lang Of 
    langEnglish: SetEnglishUI;
    langChinese: SetChineseUI;
  End;
End;

Procedure TfrmMain.mnuExitClick(Sender: TObject);
Begin
  Close;
End;

Procedure TfrmMain.mnuLangEnglishClick(Sender: TObject);
Begin
  SetLanguage(langEnglish);
End;

Procedure TfrmMain.mnuLangChineseClick(Sender: TObject);
Begin
  SetLanguage(langChinese);
End;

Procedure TfrmMain.mnuAboutClick(Sender: TObject);
Begin
  If FLanguage = langChinese Then
    MessageDlg('ESP Flash Tool v1.0' + #13#10 + #13#10 +
               '乐鑫ESP系列芯片刷机工具' + #13#10 +
               '支持 ESP8266/ESP32 全系列',
               mtInformation, [mbOK], 0)
  Else
    MessageDlg('ESP Flash Tool v1.0' + #13#10 + #13#10 +
               'Flash tool for Espressif ESP chips' + #13#10 +
               'Supports ESP8266/ESP32 series',
               mtInformation, [mbOK], 0);
End;

Procedure TfrmMain.LoadConfig;
Var 
  Ini: TIniFile;
  LastPort, ItemText, ItemPort: string;
  k, LangIdx: Integer;
Begin
  If Not FileExists(FConfigFile) Then
    Exit;

  Ini := TIniFile.Create(FConfigFile);
  Try
    cboChip.ItemIndex := Ini.ReadInteger('Settings', 'ChipType', Ord(ctAuto));
    If (cboChip.ItemIndex < Ord(Low(TESPChipType))) Or (cboChip.ItemIndex > Ord(High(TESPChipType))) Then
      cboChip.ItemIndex := Ord(ctAuto);
    cboBaud.Text := Ini.ReadString('Settings', 'BaudRate', '460800');
    edtFirmware.Text := Ini.ReadString('Settings', 'Firmware', '');
    edtAddress.Text := Ini.ReadString('Settings', 'Address', '0x0');
    // Legacy configurations do not record whether the address was edited.
    chkAutoAddress.Checked := Ini.ReadBool('Settings', 'AutoAddress', False);
    cboFlashMode.ItemIndex := Ini.ReadInteger('Settings', 'FlashMode', Ord(fmKeep));
    If (cboFlashMode.ItemIndex < Ord(Low(TFlashMode))) Or (cboFlashMode.ItemIndex > Ord(High(TFlashMode))) Then
      cboFlashMode.ItemIndex := Ord(fmKeep);
    cboFlashSize.ItemIndex := Ini.ReadInteger('Settings', 'FlashSize', Ord(fsKeep));
    If (cboFlashSize.ItemIndex < Ord(Low(TFlashSize))) Or (cboFlashSize.ItemIndex > Ord(High(TFlashSize))) Then
      cboFlashSize.ItemIndex := Ord(fsKeep);
    cboFlashFreq.ItemIndex := Ini.ReadInteger('Settings', 'FlashFreq', Ord(ffKeep));
    If (cboFlashFreq.ItemIndex < Ord(Low(TFlashFreq))) Or (cboFlashFreq.ItemIndex > Ord(High(TFlashFreq))) Then
      cboFlashFreq.ItemIndex := Ord(ffKeep);
    chkVerify.Checked := Ini.ReadBool('Settings', 'Verify', True);
    If Ini.ReadInteger('Settings', 'FirmwarePolicyVersion', 0) < 1 Then
      Begin
        cboFlashMode.ItemIndex := Ord(fmKeep);
        cboFlashSize.ItemIndex := Ord(fsKeep);
        cboFlashFreq.ItemIndex := Ord(ffKeep);
      End;
    chkCompress.Checked := Ini.ReadBool('Settings', 'Compress', True);
    edtEsptool.Text := Ini.ReadString('Settings', 'EsptoolPath', '');

    // 读取语言设置
    LangIdx := Ini.ReadInteger('Settings', 'Language', Ord(langChinese));
    If LangIdx = Ord(langEnglish) Then
      FLanguage := langEnglish
    Else
      FLanguage := langChinese;

    // 尝试恢复上次选择的串口
    LastPort := Ini.ReadString('Settings', 'Port', '');
    If LastPort <> '' Then
      Begin
        For k := 0 To cboPort.Items.Count - 1 Do
          Begin
            ItemText := cboPort.Items[k];
            ItemPort := ItemText;
            If Pos(' - ', ItemText) > 0 Then
              ItemPort := Copy(ItemText, 1, Pos(' - ', ItemText) - 1);
            If ItemPort = LastPort Then
              Begin
                cboPort.ItemIndex := k;
                Break;
              End;
          End;
      End;

    // 加载串口调试器设置
    if Assigned(FSerialDebugFrame) Then
      FSerialDebugFrame.LoadSettings(FConfigFile);
  Finally
    Ini.Free;
End;
End;

Procedure TfrmMain.SaveConfig;
Var 
  Ini: TIniFile;
  PortText, PortName: string;
Begin
  Ini := TIniFile.Create(FConfigFile);
  Try
    Ini.WriteInteger('Settings', 'ChipType', cboChip.ItemIndex);
    // 只保存端口名
    PortText := cboPort.Text;
    If Pos(' - ', PortText) > 0 Then
      PortName := Copy(PortText, 1, Pos(' - ', PortText) - 1)
    Else
      PortName := PortText;
    Ini.WriteString('Settings', 'Port', PortName);
    Ini.WriteString('Settings', 'BaudRate', cboBaud.Text);
    Ini.WriteString('Settings', 'Firmware', edtFirmware.Text);
    Ini.WriteString('Settings', 'Address', edtAddress.Text);
    Ini.WriteBool('Settings', 'AutoAddress', chkAutoAddress.Checked);
    Ini.WriteInteger('Settings', 'FirmwarePolicyVersion', 1);
    Ini.WriteInteger('Settings', 'FlashMode', cboFlashMode.ItemIndex);
    Ini.WriteInteger('Settings', 'FlashSize', cboFlashSize.ItemIndex);
    Ini.WriteInteger('Settings', 'FlashFreq', cboFlashFreq.ItemIndex);
    Ini.WriteBool('Settings', 'Verify', chkVerify.Checked);
    Ini.WriteBool('Settings', 'Compress', chkCompress.Checked);
    Ini.WriteString('Settings', 'EsptoolPath', edtEsptool.Text);
    Ini.WriteInteger('Settings', 'Language', Ord(FLanguage));

    // 保存串口调试器设置
    if Assigned(FSerialDebugFrame) Then
      FSerialDebugFrame.SaveSettings(FConfigFile);
  Finally
    Ini.Free;
End;
End;

Procedure TfrmMain.RefreshPorts;
Var 
  Ports: TSerialPortList;
  i, idx: Integer;
  CurrentPort: string;
Begin
  // 提取当前选择的端口名（可能是 "COM4" 或 "COM4 - xxx"）
  CurrentPort := cboPort.Text;
  If Pos(' - ', CurrentPort) > 0 Then
    CurrentPort := Copy(CurrentPort, 1, Pos(' - ', CurrentPort) - 1);

  cboPort.Items.Clear;

  Ports := GetSerialPorts;
  For i := 0 To High(Ports) Do
    cboPort.Items.AddObject(Ports[i].DisplayName, TObject(i));

  If cboPort.Items.Count > 0 Then
    Begin
      idx := -1;
      // 查找匹配的端口
      For i := 0 To High(Ports) Do
        Begin
          If Ports[i].PortName = CurrentPort Then
            Begin
              idx := i;
              Break;
            End;
        End;
      If idx >= 0 Then
        cboPort.ItemIndex := idx
      Else
        cboPort.ItemIndex := 0;
    End;
End;

Procedure TfrmMain.btnRefreshPortsClick(Sender: TObject);
Begin
  RefreshPorts;
  AddLog('Port list refreshed', clBlue);
End;

Procedure TfrmMain.btnBrowseClick(Sender: TObject);
Begin
  If dlgOpenFirmware.Execute Then
    Begin
      edtFirmware.Text := dlgOpenFirmware.FileName;
      AddLog('Firmware selected: ' + dlgOpenFirmware.FileName, clBlue);
      ApplyAutoFirmwareSettings(True);
    End;
End;

Procedure TfrmMain.btnBrowseEsptoolClick(Sender: TObject);
Begin
  If dlgOpenEsptool.Execute Then
    Begin
      edtEsptool.Text := dlgOpenEsptool.FileName;
      AddLog('esptool path set: ' + dlgOpenEsptool.FileName, clBlue);
      UpdateEsptoolStatus;
    End;
End;

Procedure TfrmMain.cboChipChange(Sender: TObject);
Begin
  ApplyAutoFirmwareSettings(False);
End;

Procedure TfrmMain.chkEraseClick(Sender: TObject);
Begin
  UpdateEraseModeUI;
End;

Procedure TfrmMain.tmrRefreshTick(Sender: TObject);
Begin
  // 定时刷新串口列表（可选功能）
End;

Procedure TfrmMain.UpdateUI(Flashing: Boolean);
Begin
  gbDevice.Enabled := Not Flashing;
  gbFirmware.Enabled := Not Flashing And Not chkErase.Checked;
  gbFlashSettings.Enabled := Not Flashing;
  gbTools.Enabled := Not Flashing;
  btnFlash.Enabled := Not Flashing;
  btnCancel.Enabled := Flashing;

  If Not Flashing Then
    Begin
      pbProgress.Position := 0;
      If FLanguage = langChinese Then
        lblStatus.Caption := '就绪'
      Else
        lblStatus.Caption := 'Ready';
    End;
End;

Function TfrmMain.FirmwareDescription: String;
Var
  KindText: String;
Begin
  If FLanguage = langChinese Then
    Case FFirmwareInfo.Kind Of
      fkESP8266: KindText := '启动镜像';
      fkESP32Image: KindText := '镜像，用途待确认';
      fkApplication: KindText := '应用固件';
      fkBootloader: KindText := 'Bootloader（含文件名提示）';
      fkPartitionTable: KindText := '分区表';
      fkMerged: KindText := '合并固件';
    Else
      KindText := '未识别的固件或数据';
    End
  Else
    Case FFirmwareInfo.Kind Of
      fkESP8266: KindText := 'Boot image';
      fkESP32Image: KindText := 'Image, role unknown';
      fkApplication: KindText := 'Application';
      fkBootloader: KindText := 'Bootloader (name hint)';
      fkPartitionTable: KindText := 'Partition table';
      fkMerged: KindText := 'Merged image';
    Else
      KindText := 'Unknown firmware or data';
    End;
  Result := KindText;
  If FFirmwareInfo.Chip <> ctAuto Then
    Result := ChipTypeNames[FFirmwareInfo.Chip] + ' | ' + Result;
  If FFirmwareInfo.SuggestedAddress <> '' Then
    Begin
      Result := Result + ' | ' + FFirmwareInfo.SuggestedAddress;
      If FFirmwareInfo.AddressIsDefault Then
        If FLanguage = langChinese Then
          Result := Result + '（常规布局）'
        Else
          Result := Result + ' (standard layout)';
    End;
End;

Procedure TfrmMain.UpdateFirmwareInfoLabel;
Begin
  lblFirmwareInfo.Font.Color := clWindowText;
  If Trim(edtFirmware.Text) = '' Then
    Begin
      If FLanguage = langChinese Then
        lblFirmwareInfo.Caption := '未选择固件'
      Else
        lblFirmwareInfo.Caption := 'No firmware selected';
    End
  Else If FFirmwareInfo.ErrorText <> '' Then
    Begin
      If FLanguage = langChinese Then
        lblFirmwareInfo.Caption := '无法读取固件: ' + FFirmwareInfo.ErrorText
      Else
        lblFirmwareInfo.Caption := 'Cannot read firmware: ' + FFirmwareInfo.ErrorText;
      lblFirmwareInfo.Font.Color := clRed;
    End
  Else
    Begin
      lblFirmwareInfo.Caption := FirmwareDescription;
      If FFirmwareInfo.SuggestedAddress = '' Then
        lblFirmwareInfo.Font.Color := clOlive;
    End;
  lblFirmwareInfo.Hint := lblFirmwareInfo.Caption;
End;

Procedure TfrmMain.ApplyAutoFirmwareSettings(LogChanges: Boolean);
Begin
  If FLoadingConfig Then
    Exit;
  FFirmwareInfo := AnalyzeFirmware(Trim(edtFirmware.Text));
  If chkAutoAddress.Checked Then
    edtAddress.Text := FFirmwareInfo.SuggestedAddress;
  edtAddress.ReadOnly := chkAutoAddress.Checked;
  edtAddress.TabStop := Not chkAutoAddress.Checked;
  UpdateFirmwareInfoLabel;
  If LogChanges Then
    Begin
      AddLog(lblFirmwareInfo.Caption, lblFirmwareInfo.Font.Color);
      If FFirmwareInfo.Kind = fkApplication Then
        If FLanguage = langChinese Then
          AddLog('应用固件不包含 Bootloader 和分区表。自定义分区或 OTA 槽位请使用发布方指定的手动地址。', clOlive)
        Else
          AddLog('Application only: bootloader and partition table must already exist. Custom partitions and OTA slots require the published address.', clOlive);
      If FFirmwareInfo.Kind = fkPartitionTable Then
        If FLanguage = langChinese Then
          AddLog('0x8000 是常用分区表地址，自定义布局请使用发布方指定的手动地址。', clOlive)
        Else
          AddLog('0x8000 is the standard partition-table offset. Custom layouts require the published address.', clOlive);
      If (FFirmwareInfo.FlashMode <> fmKeep) And
        (cboFlashMode.ItemIndex <> Ord(fmKeep)) And
        (cboFlashMode.ItemIndex <> Ord(FFirmwareInfo.FlashMode)) Then
        If FLanguage = langChinese Then
          AddLog('当前 Flash 模式与固件头不同，将按手动选择写入。固件头: ' +
            FlashModeNames[FFirmwareInfo.FlashMode], clOlive)
        Else
          AddLog('Manual flash mode differs from the image header: ' +
            FlashModeNames[FFirmwareInfo.FlashMode], clOlive);
    End;
End;

Procedure TfrmMain.chkAutoAddressClick(Sender: TObject);
Begin
  ApplyAutoFirmwareSettings(False);
End;

Procedure TfrmMain.edtFirmwareChange(Sender: TObject);
Begin
  If FLoadingConfig Then
    Exit;
  FFirmwareInfo := Default(TFirmwareAnalysis);
  FFirmwareInfo.Chip := ctAuto;
  If FLanguage = langChinese Then
    lblFirmwareInfo.Caption := '待分析'
  Else
    lblFirmwareInfo.Caption := 'Analysis pending';
  lblFirmwareInfo.Hint := '';
  If chkAutoAddress.Checked Then
    edtAddress.Clear;
End;

Procedure TfrmMain.edtFirmwareExit(Sender: TObject);
Begin
  ApplyAutoFirmwareSettings(False);
End;

Function TfrmMain.ValidateFirmware(Out ErrorMsg: String): Boolean;
Var
  Status: TFlashValidation;
  Address: String;
  Settings: TFlashSettings;
Begin
  Settings := GetSettings;
  Status := ValidateFirmwareSelection(FFirmwareInfo, Settings.ChipType,
    chkAutoAddress.Checked, edtAddress.Text, Address);
  Result := Status = fvOK;
  ErrorMsg := '';
  If Result Then
    Begin
      edtAddress.Text := Address;
      Exit;
    End;
  If FLanguage = langChinese Then
    Case Status Of
      fvUnreadable: ErrorMsg := '固件为空或无法读取: ' + FFirmwareInfo.ErrorText;
      fvChipMismatch: ErrorMsg := Format('固件面向 %s，与选择的 %s 不符。',
        [ChipTypeNames[FFirmwareInfo.Chip], ChipTypeNames[Settings.ChipType]]);
      fvUnknownAddress: ErrorMsg := '无法可靠确定烧录地址。请取消“自动地址”，填写固件发布方指定的地址。';
      fvInvalidAddress: ErrorMsg := '烧录地址格式无效，请填写十进制或 0x 开头的十六进制地址。';
      fvOutOfRange: ErrorMsg := '烧录地址或文件末尾超出 32 位 Flash 地址范围。';
    End
  Else
    Case Status Of
      fvUnreadable: ErrorMsg := 'Empty or unreadable firmware: ' + FFirmwareInfo.ErrorText;
      fvChipMismatch: ErrorMsg := Format('Firmware target %s does not match selected %s.',
        [ChipTypeNames[FFirmwareInfo.Chip], ChipTypeNames[Settings.ChipType]]);
      fvUnknownAddress: ErrorMsg := 'Cannot determine the flash address. Disable Auto address and use the address specified by the firmware publisher.';
      fvInvalidAddress: ErrorMsg := 'Invalid address. Use decimal or hexadecimal with a 0x prefix.';
      fvOutOfRange: ErrorMsg := 'The address or file end exceeds the 32-bit flash address range.';
    End;
End;

Function TfrmMain.GetSettings: TFlashSettings;
Var 
  PortText: string;
Begin
  If (cboChip.ItemIndex < Ord(Low(TESPChipType))) Or (cboChip.ItemIndex > Ord(High(TESPChipType))) Then
    Result.ChipType := ctAuto
  Else
    Result.ChipType := TESPChipType(cboChip.ItemIndex);
  // 从显示名中提取端口名 (如 "COM4 - USB-Enhanced-SERIAL CH343" -> "COM4")
  PortText := cboPort.Text;
  If Pos(' - ', PortText) > 0 Then
    Result.ComPort := Copy(PortText, 1, Pos(' - ', PortText) - 1)
  Else
    Result.ComPort := PortText;
  Result.BaudRate := StrToIntDef(cboBaud.Text, 460800);
  Result.FirmwarePath := edtFirmware.Text;
  Result.FirmwarePath := Trim(Result.FirmwarePath);
  Result.FlashAddress := edtAddress.Text;
  If (cboFlashMode.ItemIndex < Ord(Low(TFlashMode))) Or (cboFlashMode.ItemIndex > Ord(High(TFlashMode))) Then
    Result.FlashMode := fmKeep
  Else
    Result.FlashMode := TFlashMode(cboFlashMode.ItemIndex);
  If (cboFlashSize.ItemIndex < Ord(Low(TFlashSize))) Or (cboFlashSize.ItemIndex > Ord(High(TFlashSize))) Then
    Result.FlashSize := fsKeep
  Else
    Result.FlashSize := TFlashSize(cboFlashSize.ItemIndex);
  If (cboFlashFreq.ItemIndex < Ord(Low(TFlashFreq))) Or (cboFlashFreq.ItemIndex > Ord(High(TFlashFreq))) Then
    Result.FlashFreq := ffKeep
  Else
    Result.FlashFreq := TFlashFreq(cboFlashFreq.ItemIndex);
  Result.EraseFlash := chkErase.Checked;
  Result.Verify := (Not chkErase.Checked) And chkVerify.Checked;
  Result.Compress := (Not chkErase.Checked) And chkCompress.Checked;
End;

Procedure TfrmMain.UpdateEraseModeUI;
Var
  EraseMode: Boolean;
Begin
  EraseMode := chkErase.Checked;

  lblFirmware.Enabled := Not EraseMode;
  lblAddress.Enabled := Not EraseMode;
  edtFirmware.Enabled := Not EraseMode;
  edtAddress.Enabled := Not EraseMode;
  chkAutoAddress.Enabled := Not EraseMode;
  btnBrowse.Enabled := Not EraseMode;
  lblFlashMode.Enabled := Not EraseMode;
  lblFlashSize.Enabled := Not EraseMode;
  lblFlashFreq.Enabled := Not EraseMode;
  cboFlashMode.Enabled := Not EraseMode;
  cboFlashSize.Enabled := Not EraseMode;
  cboFlashFreq.Enabled := Not EraseMode;
  chkVerify.Enabled := Not EraseMode;
  chkCompress.Enabled := Not EraseMode;
End;


Procedure TfrmMain.AddLog(Const Msg: String; Color: TColor);
Var 
  TimeStr: string;
Begin
  TimeStr := FormatDateTime('[hh:nn:ss] ', Now);
  mmoLog.SelStart := Length(mmoLog.Text);
  mmoLog.SelLength := 0;
  mmoLog.SelAttributes.Color := clGray;
  mmoLog.SelText := TimeStr;
  mmoLog.SelAttributes.Color := Color;
  mmoLog.SelText := Msg + #13#10;
  SendMessage(mmoLog.Handle, WM_VSCROLL, SB_BOTTOM, 0);
End;

Procedure TfrmMain.UpdateLastLog(Const Msg: String; Color: TColor);

Var 
  TimeStr: string;
  LineCount, LastLineIdx, LineStart: Integer;
Begin
  LineCount := mmoLog.Lines.Count;
  If LineCount = 0 Then
    Begin
      AddLog(Msg, Color);
      Exit;
    End;

  LastLineIdx := LineCount - 1;
  LineStart := mmoLog.Perform(EM_LINEINDEX, LastLineIdx, 0);

  // 选中最后一行（包括换行符）
  mmoLog.SelStart := LineStart;
  mmoLog.SelLength := mmoLog.GetTextLen - LineStart;
  mmoLog.SelText := '';
  // 删除最后一行

  // 添加新内容
  TimeStr := FormatDateTime('[hh:nn:ss] ', Now);
  mmoLog.SelStart := mmoLog.GetTextLen;
  mmoLog.SelLength := 0;
  mmoLog.SelAttributes.Color := clGray;
  mmoLog.SelText := TimeStr;
  mmoLog.SelAttributes.Color := Color;
  mmoLog.SelText := Msg + #13#10;
  SendMessage(mmoLog.Handle, WM_VSCROLL, SB_BOTTOM, 0);
End;

Procedure TfrmMain.AppendToLastLog(Const Text: String);
Var 
  LineCount, LastLineIdx, LineStart, LineLen: Integer;
Begin
  LineCount := mmoLog.Lines.Count;
  If LineCount = 0 Then Exit;

  LastLineIdx := LineCount - 1;
  // 获取最后一行的起始位置和长度
  LineStart := mmoLog.Perform(EM_LINEINDEX, LastLineIdx, 0);
  LineLen := mmoLog.Perform(EM_LINELENGTH, LineStart, 0);

  // 定位到最后一行末尾
  mmoLog.SelStart := LineStart + LineLen;
  mmoLog.SelLength := 0;
  // 设置和前面文字一样的颜色
  mmoLog.SelAttributes.Color := clBlack;
  mmoLog.SelText := Text;
  SendMessage(mmoLog.Handle, WM_VSCROLL, SB_BOTTOM, 0);
End;

Procedure TfrmMain.OnFlashLog(Const Msg: String; Level: TLogLevel);
Var 
  Color: TColor;
  IsProgress: Boolean;
  TrimmedMsg: string;
  IsDotOnly: Boolean;
  i: Integer;
Begin
  Case Level Of 
    llInfo:
            Color := clBlack;
    llWarning:
               Color := clOlive;
    llError:
             Color := clRed;
    llSuccess:
               Color := clGreen;
    llDebug:
             Color := clGray;
    Else
      Color := clBlack;
  End;

  TrimmedMsg := Trim(Msg);

  // 空消息跳过
  If TrimmedMsg = '' Then
    Exit;

  // 检查是否只包含点或下划线
  IsDotOnly := True;
  For i := 1 To Length(TrimmedMsg) Do
    Begin
      If Not CharInSet(TrimmedMsg[i], ['.', '_']) Then
        Begin
          IsDotOnly := False;
          Break;
        End;
    End;

  // DEBUG: 显示状态 (已关闭)
  // AddLog(Format('DEBUG: Msg=[%s] Len=%d IsDotOnly=%s FLastLogIsConnecting=%s', 
  //   [TrimmedMsg, Length(TrimmedMsg), BoolToStr(IsDotOnly, True), BoolToStr(FLastLogIsConnecting, True)]), clFuchsia);

  // 检查是否是进度信息
  IsProgress := (Pos('Writing at', Msg) > 0) Or (Pos('Erasing', Msg) > 0);

  // 如果只包含点或下划线
  If IsDotOnly Then
    Begin
      If FLastLogIsConnecting Then
        AppendToLastLog('.');
      // 统一使用英文句点
      // 无论如何都不单独显示点，也不改变状态
      Exit;
    End;

  // 检查是否是Connecting信息
  If Pos('Connecting', Msg) > 0 Then
    Begin
      AddLog(Msg, Color);
      FLastLogIsConnecting := True;
      FLastLogIsProgress := False;
      Exit;
    End;

  // 进度信息
  If IsProgress Then
    Begin
      If FLastLogIsProgress Then
        UpdateLastLog(Msg, Color)
      Else
        AddLog(Msg, Color);
      FLastLogIsProgress := True;
      FLastLogIsConnecting := False;
      Exit;
    End;

  // 其他普通日志
  AddLog(Msg, Color);
  FLastLogIsProgress := False;
  FLastLogIsConnecting := False;
End;

Procedure TfrmMain.OnFlashProgress(Progress: Integer; Const Status: String);
Begin
  pbProgress.Position := Progress;
  lblStatus.Caption := Status;
End;

Procedure TfrmMain.OnFlashComplete(Success: Boolean; Const Message: String);
Begin
  UpdateUI(False);

  If Success Then
    Begin
      MessageDlg(Message, mtInformation, [mbOK], 0);
    End
  Else
    Begin
      MessageDlg(Message, mtError, [mbOK], 0);
    End;
End;

Procedure TfrmMain.btnFlashClick(Sender: TObject);
Var 
  Settings: TFlashSettings;
  MsgText: string;
Begin
  // Validate input
  If cboPort.Text = '' Then
    Begin
      If FLanguage = langChinese Then
        MsgText := '请选择串口'
      Else
        MsgText := 'Please select a port';
      MessageDlg(MsgText, mtWarning, [mbOK], 0);
      cboPort.SetFocus;
      Exit;
    End;

  If edtEsptool.Text = '' Then
    Begin
      If FLanguage = langChinese Then
        MsgText := '请设置 esptool.exe 路径'
      Else
        MsgText := 'Please set esptool.exe path';
      MessageDlg(MsgText, mtWarning, [mbOK], 0);
      edtEsptool.SetFocus;
      Exit;
    End;

  If Not FileExists(edtEsptool.Text) Then
    Begin
      If FLanguage = langChinese Then
        MsgText := '未找到 esptool.exe'
      Else
        MsgText := 'esptool.exe not found';
      MessageDlg(MsgText, mtError, [mbOK], 0);
      edtEsptool.SetFocus;
      Exit;
    End;

  If Not chkErase.Checked Then
    Begin
      If edtFirmware.Text = '' Then
        Begin
          If FLanguage = langChinese Then
            MsgText := '请选择固件文件'
          Else
            MsgText := 'Please select firmware file';
          MessageDlg(MsgText, mtWarning, [mbOK], 0);
          edtFirmware.SetFocus;
          Exit;
        End;

      If Not FileExists(edtFirmware.Text) Then
        Begin
          If FLanguage = langChinese Then
            MsgText := '未找到固件文件'
          Else
            MsgText := 'Firmware file not found';
          MessageDlg(MsgText, mtError, [mbOK], 0);
          edtFirmware.SetFocus;
          Exit;
        End;

      ApplyAutoFirmwareSettings(True);

      If Not ValidateFirmware(MsgText) Then
        Begin
          MessageDlg(MsgText, mtError, [mbOK], 0);
          If Not chkAutoAddress.Checked Then
            edtAddress.SetFocus;
          Exit;
        End;
    End;

  // Confirm
  If chkErase.Checked Then
    Begin
      If FLanguage = langChinese Then
        MsgText := '确定要擦除 Flash 吗？此操作不可撤销！'
      Else
        MsgText := 'Erase flash? This cannot be undone!';
      If MessageDlg(MsgText, mtWarning, [mbYes, mbNo], 0) <> mrYes Then
        Exit;
    End
  Else
    Begin
      If FLanguage = langChinese Then
        MsgText := '开始刷机？' + #13#10 + FirmwareDescription + #13#10 +
          '实际写入地址: ' + edtAddress.Text + #13#10 +
          'Flash: ' + cboFlashMode.Text + ' / ' + cboFlashSize.Text + ' / ' + cboFlashFreq.Text
      Else
        MsgText := 'Start flashing?' + #13#10 + FirmwareDescription + #13#10 +
          'Write address: ' + edtAddress.Text + #13#10 +
          'Flash: ' + cboFlashMode.Text + ' / ' + cboFlashSize.Text + ' / ' + cboFlashFreq.Text;
      If MessageDlg(MsgText, mtConfirmation, [mbYes, mbNo], 0) <> mrYes Then
        Exit;
    End;

  // Start flash
  If Assigned(FFlasher) Then
    FreeAndNil(FFlasher);
  Settings := GetSettings;
  SaveConfig;
  UpdateUI(True);

  FFlasher := TESPFlasher.Create(Settings, edtEsptool.Text);
  FFlasher.OnLog := OnFlashLog;
  FFlasher.OnProgress := OnFlashProgress;
  FFlasher.OnComplete := OnFlashComplete;
  FFlasher.Start;
End;

Procedure TfrmMain.btnCancelClick(Sender: TObject);
Var 
  MsgText: string;
Begin
  If Assigned(FFlasher) And Not FFlasher.Finished Then
    Begin
      If FLanguage = langChinese Then
        MsgText := '取消刷机？'
      Else
        MsgText := 'Cancel flashing?';

      If MessageDlg(MsgText, mtConfirmation, [mbYes, mbNo], 0) = mrYes Then
        Begin
          FFlasher.Cancel;
          If FLanguage = langChinese Then
            AddLog('正在取消...', clOlive)
          Else
            AddLog('Cancelling...', clOlive);
        End;
    End;
End;

Procedure TfrmMain.btnClearLogClick(Sender: TObject);
Begin
  mmoLog.Clear;
  AddLog('Log cleared', clBlue);
End;

Procedure TfrmMain.btnSaveLogClick(Sender: TObject);
Begin
  dlgSaveLog.FileName := 'flash_log_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.txt';
  If dlgSaveLog.Execute Then
    Begin
      mmoLog.Lines.SaveToFile(dlgSaveLog.FileName);
      AddLog('Log saved: ' + dlgSaveLog.FileName, clGreen);
    End;
End;

End.
