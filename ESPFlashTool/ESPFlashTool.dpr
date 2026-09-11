
program ESPFlashTool;

uses 
Vcl.Forms,
MainForm in 'MainForm.pas' {frmMain},
ESPFlasher in 'ESPFlasher.pas',
FirmwareAnalyzer in 'FirmwareAnalyzer.pas',
SerialPortUtils in 'SerialPortUtils.pas',
EsptoolDownloader in 'EsptoolDownloader.pas',
SerialDebugger in 'SerialDebugger.pas',
SerialWorkbench in 'SerialWorkbench.pas',
AnsiLog in 'AnsiLog.pas',
ModbusCRC in 'ModbusCRC.pas',
SerialDebugFrame in 'SerialDebugFrame.pas' {frameSerialDebug: TFrame};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'ESP Flash Tool';
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
