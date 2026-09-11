object frmMain: TfrmMain
  Left = 0
  Top = 0
  BorderStyle = bsSingle
  Caption = 'ESP Flash Tool'
  ClientHeight = 805
  ClientWidth = 950
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  Menu = MainMenu
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 950
    Height = 60
    Align = alTop
    BevelOuter = bvNone
    Color = 3355443
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 20
      Top = 12
      Width = 161
      Height = 32
      Caption = 'ESP Flash Tool'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWhite
      Font.Height = -24
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
  end
  object pgcMain: TPageControl
    Left = 0
    Top = 60
    Width = 950
    Height = 695
    ActivePage = tsFlash
    Align = alClient
    TabOrder = 1
    object tsFlash: TTabSheet
      Caption = 'Flash'
      object pnlMain: TPanel
        Left = 0
        Top = 0
        Width = 942
        Height = 663
        Align = alClient
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        TabOrder = 0
        object gbDevice: TGroupBox
          Left = 16
          Top = 16
          Width = 450
          Height = 130
          Caption = ' Device '
          TabOrder = 0
          object lblChip: TLabel
            Left = 16
            Top = 28
            Width = 29
            Height = 17
            Caption = 'Chip:'
          end
          object lblPort: TLabel
            Left = 16
            Top = 60
            Width = 27
            Height = 17
            Caption = 'Port:'
          end
          object lblBaud: TLabel
            Left = 16
            Top = 92
            Width = 33
            Height = 17
            Caption = 'Baud:'
          end
          object btnRefreshPorts: TSpeedButton
            Left = 380
            Top = 57
            Width = 60
            Height = 25
            Caption = 'Refresh'
            OnClick = btnRefreshPortsClick
          end
          object cboChip: TComboBox
            Left = 90
            Top = 25
            Width = 180
            Height = 25
            Style = csDropDownList
            TabOrder = 0
            OnChange = cboChipChange
          end
          object cboPort: TComboBox
            Left = 90
            Top = 57
            Width = 280
            Height = 25
            Style = csDropDownList
            TabOrder = 1
          end
          object cboBaud: TComboBox
            Left = 90
            Top = 89
            Width = 180
            Height = 25
            TabOrder = 2
          end
        end
        object gbFirmware: TGroupBox
          Left = 480
          Top = 16
          Width = 454
          Height = 130
          Caption = ' Firmware '
          TabOrder = 1
          object lblFirmware: TLabel
            Left = 16
            Top = 28
            Width = 22
            Height = 17
            Caption = 'File:'
          end
          object lblAddress: TLabel
            Left = 16
            Top = 60
            Width = 51
            Height = 17
            Caption = 'Address:'
          end
          object btnBrowse: TSpeedButton
            Left = 400
            Top = 25
            Width = 40
            Height = 25
            Caption = '...'
            OnClick = btnBrowseClick
          end
          object edtFirmware: TEdit
            Left = 90
            Top = 25
            Width = 300
            Height = 25
            TabOrder = 0
            OnChange = edtFirmwareChange
            OnExit = edtFirmwareExit
          end
          object edtAddress: TEdit
            Left = 90
            Top = 57
            Width = 143
            Height = 25
            TabOrder = 1
            Text = '0x0'
          end
          object chkAutoAddress: TCheckBox
            Left = 250
            Top = 60
            Width = 190
            Height = 20
            Caption = 'Auto address'
            Checked = True
            State = cbChecked
            TabOrder = 2
            OnClick = chkAutoAddressClick
          end
          object lblFirmwareInfo: TLabel
            Left = 16
            Top = 94
            Width = 424
            Height = 24
            AutoSize = False
            Caption = 'No firmware selected'
            EllipsisPosition = epEndEllipsis
            ShowHint = True
          end
        end
        object gbFlashSettings: TGroupBox
          Left = 16
          Top = 160
          Width = 450
          Height = 157
          Caption = ' Flash Settings '
          TabOrder = 2
          object lblFlashMode: TLabel
            Left = 16
            Top = 28
            Width = 38
            Height = 17
            Caption = 'Mode:'
          end
          object lblFlashSize: TLabel
            Left = 16
            Top = 60
            Width = 26
            Height = 17
            Caption = 'Size:'
          end
          object lblFlashFreq: TLabel
            Left = 16
            Top = 92
            Width = 29
            Height = 17
            Caption = 'Freq:'
          end
          object cboFlashMode: TComboBox
            Left = 90
            Top = 25
            Width = 120
            Height = 25
            Style = csDropDownList
            TabOrder = 0
          end
          object cboFlashSize: TComboBox
            Left = 90
            Top = 57
            Width = 120
            Height = 25
            Style = csDropDownList
            TabOrder = 1
          end
          object cboFlashFreq: TComboBox
            Left = 90
            Top = 89
            Width = 120
            Height = 25
            Style = csDropDownList
            TabOrder = 2
          end
          object chkErase: TCheckBox
            Left = 250
            Top = 28
            Width = 120
            Height = 17
            Caption = 'Erase Flash'
            TabOrder = 3
            OnClick = chkEraseClick
          end
          object chkVerify: TCheckBox
            Left = 250
            Top = 52
            Width = 120
            Height = 17
            Caption = 'Verify'
            Checked = True
            State = cbChecked
            TabOrder = 4
          end
          object chkCompress: TCheckBox
            Left = 250
            Top = 76
            Width = 120
            Height = 17
            Caption = 'Compress'
            Checked = True
            State = cbChecked
            TabOrder = 5
          end
        end
        object gbTools: TGroupBox
          Left = 480
          Top = 160
          Width = 454
          Height = 157
          Caption = ' esptool '
          TabOrder = 3
          object lblEsptool: TLabel
            Left = 16
            Top = 28
            Width = 28
            Height = 17
            Caption = 'Path:'
          end
          object lblEsptoolStatus: TLabel
            Left = 16
            Top = 60
            Width = 62
            Height = 17
            Caption = 'Checking...'
            Font.Charset = DEFAULT_CHARSET
            Font.Color = clGray
            Font.Height = -12
            Font.Name = 'Microsoft YaHei UI'
            Font.Style = []
            ParentFont = False
          end
          object btnBrowseEsptool: TSpeedButton
            Left = 370
            Top = 25
            Width = 30
            Height = 25
            Caption = '...'
            OnClick = btnBrowseEsptoolClick
          end
          object edtEsptool: TEdit
            Left = 90
            Top = 25
            Width = 270
            Height = 25
            TabOrder = 0
          end
          object btnDownloadEsptool: TButton
            Left = 410
            Top = 25
            Width = 30
            Height = 25
            Caption = 'U'
            TabOrder = 1
            OnClick = btnDownloadEsptoolClick
          end
        end
        object gbLog: TGroupBox
          Left = 16
          Top = 317
          Width = 918
          Height = 270
          Caption = ' Log '
          TabOrder = 4
          object mmoLog: TRichEdit
            Left = 9
            Top = 15
            Width = 898
            Height = 250
            Font.Charset = GB2312_CHARSET
            Font.Color = clWindowText
            Font.Height = -12
            Font.Name = 'Consolas'
            Font.Style = []
            ParentFont = False
            ReadOnly = True
            ScrollBars = ssVertical
            TabOrder = 0
          end
        end
        object pnlProgress: TPanel
          Left = 12
          Top = 622
          Width = 922
          Height = 40
          BevelOuter = bvNone
          TabOrder = 5
          object lblStatus: TLabel
            Left = 0
            Top = 0
            Width = 36
            Height = 17
            Caption = 'Ready'
          end
          object pbProgress: TProgressBar
            Left = 0
            Top = 22
            Width = 918
            Height = 18
            TabOrder = 0
          end
        end
        object btnClearLog: TButton
          Left = 758
          Top = 590
          Width = 85
          Height = 28
          Caption = 'Clear'
          TabOrder = 6
          OnClick = btnClearLogClick
        end
        object btnSaveLog: TButton
          Left = 849
          Top = 590
          Width = 85
          Height = 28
          Caption = 'Save'
          TabOrder = 7
          OnClick = btnSaveLogClick
        end
      end
    end
    object tsSerialDebug: TTabSheet
      Caption = 'Serial Debug'
      ImageIndex = 1
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 755
    Width = 950
    Height = 50
    Align = alBottom
    BevelOuter = bvNone
    Color = 15790320
    ParentBackground = False
    TabOrder = 2
    object btnFlash: TButton
      Left = 670
      Top = 10
      Width = 130
      Height = 32
      Caption = 'Start Flash'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 0
      OnClick = btnFlashClick
    end
    object btnCancel: TButton
      Left = 810
      Top = 10
      Width = 120
      Height = 32
      Caption = 'Cancel'
      Enabled = False
      TabOrder = 1
      OnClick = btnCancelClick
    end
  end
  object dlgOpenFirmware: TOpenDialog
    Filter = 'Firmware|*.bin;*.hex|All Files|*.*'
    Title = 'Select Firmware'
    Left = 200
    Top = 400
  end
  object dlgOpenEsptool: TOpenDialog
    Filter = 'esptool|esptool.exe|All Files|*.*'
    Title = 'Select esptool'
    Left = 280
    Top = 400
  end
  object dlgSaveLog: TSaveDialog
    DefaultExt = 'txt'
    Filter = 'Text File|*.txt|All Files|*.*'
    Title = 'Save Log'
    Left = 360
    Top = 400
  end
  object tmrRefresh: TTimer
    Enabled = False
    Interval = 5000
    OnTimer = tmrRefreshTick
    Left = 440
    Top = 400
  end
  object MainMenu: TMainMenu
    Left = 520
    Top = 400
    object mnuFile: TMenuItem
      Caption = 'File'
      object mnuExit: TMenuItem
        Caption = 'Exit'
        OnClick = mnuExitClick
      end
    end
    object mnuLanguage: TMenuItem
      Caption = 'Language'
      object mnuLangEnglish: TMenuItem
        Caption = 'English'
        RadioItem = True
        OnClick = mnuLangEnglishClick
      end
      object mnuLangChinese: TMenuItem
        Caption = #20013#25991
        RadioItem = True
        OnClick = mnuLangChineseClick
      end
    end
    object mnuHelp: TMenuItem
      Caption = 'Help'
      object mnuAbout: TMenuItem
        Caption = 'About'
        OnClick = mnuAboutClick
      end
    end
  end
end
