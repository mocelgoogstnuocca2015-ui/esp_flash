program FirmwareUITests;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils, System.Classes, System.IOUtils,
  Vcl.Forms, Vcl.Controls,
  MainForm in '..\ESPFlashTool\MainForm.pas',
  FirmwareAnalyzer in '..\ESPFlashTool\FirmwareAnalyzer.pas',
  ESPFlasher in '..\ESPFlashTool\ESPFlasher.pas',
  SerialDebugFrame in '..\ESPFlashTool\SerialDebugFrame.pas',
  SerialDebugger in '..\ESPFlashTool\SerialDebugger.pas',
  SerialWorkbench in '..\ESPFlashTool\SerialWorkbench.pas',
  AnsiLog in '..\ESPFlashTool\AnsiLog.pas',
  ModbusCRC in '..\ESPFlashTool\ModbusCRC.pas',
  SerialPortUtils in '..\ESPFlashTool\SerialPortUtils.pas',
  EsptoolDownloader in '..\ESPFlashTool\EsptoolDownloader.pas';

var
  Checks: Integer;

procedure Check(Condition: Boolean; const Name: string);
begin
  Inc(Checks);
  if not Condition then
    raise Exception.Create(Name);
end;

procedure RunTests;
var
  Form: TfrmMain;
  ComponentStream: TResourceStream;
  Mode: TFlashMode;
  Size: TFlashSize;
  Freq: TFlashFreq;
  Chip: TESPChipType;
  FirmwarePath: string;
begin
  // Load the real DFM without FormCreate: no serial I/O, config writes or downloads.
  Form := TfrmMain.CreateNew(nil);
  try
    ComponentStream := TResourceStream.Create(HInstance, 'TfrmMain', RT_RCDATA);
    try
      ComponentStream.ReadComponent(Form);
    finally
      ComponentStream.Free;
    end;
    Form.OnClose := nil;
    Form.OnCreate := nil;
    Form.tmrRefresh.Enabled := False;
    for Chip := Low(TESPChipType) to High(TESPChipType) do
      Form.cboChip.Items.Add(ChipTypeNames[Chip]);
    Form.cboChip.ItemIndex := Ord(ctAuto);
    for Mode := Low(TFlashMode) to High(TFlashMode) do
      Form.cboFlashMode.Items.Add(FlashModeNames[Mode]);
    for Size := Low(TFlashSize) to High(TFlashSize) do
      Form.cboFlashSize.Items.Add(FlashSizeNames[Size]);
    for Freq := Low(TFlashFreq) to High(TFlashFreq) do
      Form.cboFlashFreq.Items.Add(FlashFreqNames[Freq]);
    Form.cboFlashMode.ItemIndex := Ord(fmDIO);
    Form.cboFlashSize.ItemIndex := Ord(fs4MB);
    Form.cboFlashFreq.ItemIndex := Ord(ff80M);
    Form.mnuLangChineseClick(nil);
    Check(Form.chkAutoAddress.Caption <> 'Auto address', 'Chinese auto-address caption');
    Check(Form.cboFlashMode.ItemIndex = Ord(fmDIO), 'Language switch keeps mode');

    Form.chkAutoAddress.Checked := False;
    Form.edtAddress.Text := '0x8000';
    Form.edtFirmware.Text := 'Z:\missing-firmware.bin';
    Form.edtFirmwareExit(nil);
    Check(Form.edtAddress.Text = '0x8000', 'Missing file does not change manual address');
    Check(not Form.edtAddress.ReadOnly, 'Manual address editable');
    Check(Form.lblFirmwareInfo.Hint <> '', 'Full failure text available');
    Form.cboChip.ItemIndex := Ord(ctESP8266);
    Form.cboChipChange(nil);
    Check(Form.edtAddress.Text = '0x8000', 'Chip switch keeps manual address');
    Check(Form.cboFlashMode.ItemIndex = Ord(fmDIO), 'Analysis keeps manual mode');
    Check(Form.cboFlashSize.ItemIndex = Ord(fs4MB), 'Analysis keeps manual size');
    Check(Form.cboFlashFreq.ItemIndex = Ord(ff80M), 'Analysis keeps manual frequency');

    Form.chkAutoAddress.Checked := True;
    Check(Form.edtAddress.ReadOnly, 'Automatic address read-only');
    Check(Form.edtAddress.Text = '', 'Unknown file clears stale automatic address');
    Form.mnuLangEnglishClick(nil);
    Check(Form.chkAutoAddress.Caption = 'Auto address', 'English auto-address caption');
    Check(Pos('Cannot read', Form.lblFirmwareInfo.Caption) = 1, 'Error language refresh');
    Form.chkErase.Checked := True;
    Check(not Form.chkAutoAddress.Enabled, 'Erase mode disables auto address');
    Form.chkErase.Checked := False;
    Check(Form.chkAutoAddress.Enabled, 'Flash mode restores auto address');
    Check(Form.lblFirmwareInfo.Left + Form.lblFirmwareInfo.Width <= Form.gbFirmware.ClientWidth,
      'Recognition label stays inside firmware group');
    Check(Form.chkAutoAddress.Left >= Form.edtAddress.Left + Form.edtAddress.Width,
      'Auto checkbox does not overlap address field');

    FirmwarePath := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), '..\..\tasmota32-CN.bin'));
    if FileExists(FirmwarePath) then
    begin
      Form.edtFirmware.Text := FirmwarePath;
      Form.edtFirmwareExit(nil);
      Check(Form.edtAddress.Text = '0x10000', 'Real app auto address');
      Form.chkAutoAddress.Checked := False;
      Form.edtAddress.Text := '0x210000';
      Form.edtFirmwareExit(nil);
      Check(Form.edtAddress.Text = '0x210000', 'Reanalysis preserves custom OTA address');
    end;
  finally
    Form.Free;
  end;
end;

begin
  try
    Application.Initialize;
    Application.ShowMainForm := False;
    RunTests;
    WriteLn('PASS: ', Checks);
  except
    on E: Exception do
    begin
      WriteLn('FAIL: ', E.Message);
      Halt(1);
    end;
  end;
end.
