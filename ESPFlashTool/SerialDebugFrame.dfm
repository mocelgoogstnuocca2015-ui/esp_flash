object frameSerialDebug: TframeSerialDebug
  Left = 0
  Top = 0
  Width = 934
  Height = 680
  Color = clWhite
  ParentBackground = False
  ParentColor = False
  TabOrder = 0
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 934
    Height = 145
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object gbConnection: TGroupBox
      Left = 8
      Top = 4
      Width = 450
      Height = 137
      Caption = ' Connection '
      TabOrder = 0
      object lblPort: TLabel
        Left = 12
        Top = 24
        Width = 25
        Height = 15
        Caption = 'Port:'
      end
      object lblBaud: TLabel
        Left = 12
        Top = 56
        Width = 30
        Height = 15
        Caption = 'Baud:'
      end
      object lblDataBits: TLabel
        Left = 12
        Top = 88
        Width = 49
        Height = 15
        Caption = 'Data Bits:'
      end
      object lblStopBits: TLabel
        Left = 160
        Top = 88
        Width = 49
        Height = 15
        Caption = 'Stop Bits:'
      end
      object lblParity: TLabel
        Left = 300
        Top = 88
        Width = 33
        Height = 15
        Caption = 'Parity:'
      end
      object btnRefresh: TSpeedButton
        Left = 330
        Top = 21
        Width = 50
        Height = 25
        Caption = #21047#26032
        OnClick = btnRefreshClick
      end
      object cboPort: TComboBox
        Left = 75
        Top = 21
        Width = 250
        Height = 23
        Style = csDropDownList
        TabOrder = 0
      end
      object cboBaud: TComboBox
        Left = 75
        Top = 53
        Width = 120
        Height = 23
        TabOrder = 1
        Text = '115200'
      end
      object cboDataBits: TComboBox
        Left = 75
        Top = 85
        Width = 70
        Height = 23
        Style = csDropDownList
        TabOrder = 2
      end
      object cboStopBits: TComboBox
        Left = 220
        Top = 85
        Width = 70
        Height = 23
        Style = csDropDownList
        TabOrder = 3
      end
      object cboParity: TComboBox
        Left = 345
        Top = 85
        Width = 95
        Height = 23
        Style = csDropDownList
        TabOrder = 4
      end
      object btnConnect: TButton
        Left = 385
        Top = 21
        Width = 55
        Height = 57
        Caption = #25171#24320
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
        TabOrder = 5
        OnClick = btnConnectClick
      end
    end
    object gbDisplay: TGroupBox
      Left = 466
      Top = 4
      Width = 230
      Height = 137
      Caption = ' Display '
      TabOrder = 1
      object lblEncoding: TLabel
        Left = 12
        Top = 24
        Width = 53
        Height = 15
        Caption = 'Encoding:'
      end
      object lblDisplayMode: TLabel
        Left = 12
        Top = 56
        Width = 34
        Height = 15
        Caption = 'Mode:'
      end
      object cboEncoding: TComboBox
        Left = 80
        Top = 21
        Width = 140
        Height = 23
        Style = csDropDownList
        TabOrder = 0
        OnChange = cboEncodingChange
      end
      object cboDisplayMode: TComboBox
        Left = 80
        Top = 53
        Width = 140
        Height = 23
        Style = csDropDownList
        TabOrder = 1
      end
      object chkTimestamp: TCheckBox
        Left = 12
        Top = 85
        Width = 100
        Height = 17
        Caption = 'Timestamp'
        Checked = True
        State = cbChecked
        TabOrder = 2
      end
      object chkAutoScroll: TCheckBox
        Left = 12
        Top = 108
        Width = 100
        Height = 17
        Caption = 'Auto Scroll'
        Checked = True
        State = cbChecked
        TabOrder = 3
      end
      object chkShowSend: TCheckBox
        Left = 120
        Top = 85
        Width = 100
        Height = 17
        Caption = 'Show Send'
        Checked = True
        State = cbChecked
        TabOrder = 4
      end
    end
    object gbSendOptions: TGroupBox
      Left = 704
      Top = 4
      Width = 222
      Height = 137
      Caption = ' Send Options '
      TabOrder = 2
      object lblLineEnding: TLabel
        Left = 12
        Top = 24
        Width = 48
        Height = 15
        Caption = 'Line End:'
      end
      object lblRxCount: TLabel
        Left = 12
        Top = 85
        Width = 57
        Height = 15
        Caption = 'RX: 0 bytes'
      end
      object lblTxCount: TLabel
        Left = 12
        Top = 108
        Width = 56
        Height = 15
        Caption = 'TX: 0 bytes'
      end
      object btnResetCount: TSpeedButton
        Left = 180
        Top = 85
        Width = 30
        Height = 40
        Caption = 'C'
        OnClick = btnResetCountClick
      end
      object cboLineEnding: TComboBox
        Left = 80
        Top = 21
        Width = 130
        Height = 23
        Style = csDropDownList
        TabOrder = 0
        OnChange = cboLineEndingChange
      end
      object chkHexSend: TCheckBox
        Left = 12
        Top = 56
        Width = 100
        Height = 17
        Caption = 'HEX Send'
        TabOrder = 1
      end
    end
  end
  object pnlLeft: TPanel
    Left = 0
    Top = 145
    Width = 934
    Height = 380
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 1
    object gbReceive: TGroupBox
      Left = 8
      Top = 4
      Width = 918
      Height = 372
      Caption = ' Receive '
      TabOrder = 0
      object reLog: TRichEdit
        Left = 8
        Top = 20
        Width = 820
        Height = 344
        Font.Charset = GB2312_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Consolas'
        Font.Style = []
        ParentFont = False
        PopupMenu = popLog
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 0
        WordWrap = False
      end
      object pnlLogButtons: TPanel
        Left = 832
        Top = 20
        Width = 78
        Height = 344
        BevelOuter = bvNone
        TabOrder = 1
        object btnClear: TButton
          Left = 4
          Top = 4
          Width = 70
          Height = 28
          Caption = 'Clear'
          TabOrder = 0
          OnClick = btnClearClick
        end
        object btnPause: TButton
          Left = 4
          Top = 38
          Width = 70
          Height = 28
          Caption = 'Pause'
          TabOrder = 1
          OnClick = btnPauseClick
        end
        object btnSaveLog: TButton
          Left = 4
          Top = 72
          Width = 70
          Height = 28
          Caption = 'Save'
          TabOrder = 2
          OnClick = btnSaveLogClick
        end
        object btnCopyLog: TButton
          Left = 4
          Top = 106
          Width = 70
          Height = 28
          Caption = 'Copy'
          TabOrder = 3
          OnClick = btnCopyLogClick
        end
      end
    end
  end
  object pnlSend: TPanel
    Left = 0
    Top = 525
    Width = 934
    Height = 155
    Align = alBottom
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 2
    object gbSend: TGroupBox
      Left = 8
      Top = 4
      Width = 560
      Height = 147
      Caption = ' Send '
      TabOrder = 0
      object mmoSend: TMemo
        Left = 8
        Top = 20
        Width = 460
        Height = 119
        Font.Charset = ANSI_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Consolas'
        Font.Style = []
        ParentFont = False
        ScrollBars = ssVertical
        TabOrder = 0
        OnKeyPress = mmoSendKeyPress
      end
      object pnlSendButtons: TPanel
        Left = 472
        Top = 20
        Width = 80
        Height = 119
        BevelOuter = bvNone
        TabOrder = 1
        object btnSend: TButton
          Left = 4
          Top = 4
          Width = 72
          Height = 36
          Caption = 'Send'
          Enabled = False
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
          TabOrder = 0
          OnClick = btnSendClick
        end
        object btnSendFile: TButton
          Left = 4
          Top = 46
          Width = 72
          Height = 28
          Caption = 'Send File'
          Enabled = False
          TabOrder = 1
          OnClick = btnSendFileClick
        end
      end
    end
    object gbQuickSend: TGroupBox
      Left = 576
      Top = 4
      Width = 350
      Height = 147
      Caption = ' Quick Send '
      TabOrder = 1
      object btnQuick1: TButton
        Tag = 1
        Left = 8
        Top = 24
        Width = 40
        Height = 25
        Caption = '1'
        Enabled = False
        TabOrder = 0
        OnClick = btnQuickClick
      end
      object btnQuick2: TButton
        Tag = 2
        Left = 8
        Top = 54
        Width = 40
        Height = 25
        Caption = '2'
        Enabled = False
        TabOrder = 1
        OnClick = btnQuickClick
      end
      object btnQuick3: TButton
        Tag = 3
        Left = 8
        Top = 84
        Width = 40
        Height = 25
        Caption = '3'
        Enabled = False
        TabOrder = 2
        OnClick = btnQuickClick
      end
      object btnQuick4: TButton
        Tag = 4
        Left = 8
        Top = 114
        Width = 40
        Height = 25
        Caption = '4'
        Enabled = False
        TabOrder = 3
        OnClick = btnQuickClick
      end
      object edtQuick1: TEdit
        Left = 54
        Top = 24
        Width = 288
        Height = 23
        TabOrder = 4
        Text = 'AT'
      end
      object edtQuick2: TEdit
        Left = 54
        Top = 54
        Width = 288
        Height = 23
        TabOrder = 5
        Text = 'AT+GMR'
      end
      object edtQuick3: TEdit
        Left = 54
        Top = 84
        Width = 288
        Height = 23
        TabOrder = 6
        Text = 'AT+RST'
      end
      object edtQuick4: TEdit
        Left = 54
        Top = 114
        Width = 288
        Height = 23
        TabOrder = 7
      end
    end
  end
  object dlgSaveLog: TSaveDialog
    DefaultExt = 'txt'
    Filter = 'Text File|*.txt|All Files|*.*'
    Title = 'Save Log'
    Left = 400
    Top = 300
  end
  object dlgOpenFile: TOpenDialog
    Filter = 'All Files|*.*'
    Title = 'Select File'
    Left = 480
    Top = 300
  end
  object popLog: TPopupMenu
    Left = 560
    Top = 300
    object mnuCopy: TMenuItem
      Caption = 'Copy'
      ShortCut = 16451
      OnClick = mnuCopyClick
    end
    object mnuSelectAll: TMenuItem
      Caption = 'Select All'
      ShortCut = 16449
      OnClick = mnuSelectAllClick
    end
    object mnuSep1: TMenuItem
      Caption = '-'
    end
    object mnuClear: TMenuItem
      Caption = 'Clear'
      OnClick = mnuClearClick
    end
  end
  object tmrUpdate: TTimer
    Interval = 50
    OnTimer = tmrUpdateTimer
    Left = 640
    Top = 300
  end
end
