program ESPFlashTool;

uses
  Vcl.Forms,
  MainForm in 'MainForm.pas' {frmMain},
  ESPFlasher in 'ESPFlasher.pas',
  SerialPortUtils in 'SerialPortUtils.pas',
  EsptoolDownloader in 'EsptoolDownloader.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'ESP Flash Tool';
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
