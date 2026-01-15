
unit SerialPortUtils;

interface

uses 
System.SysUtils, System.Classes, Winapi.Windows, System.Win.Registry;

type 
  TSerialPortInfo = record
    PortName: string;
    Description: string;
    DisplayName: string;
  end;

  TSerialPortList = array of TSerialPortInfo;

function GetSerialPorts: TSerialPortList;

implementation

const 
  DIGCF_PRESENT = $00000002;
  SPDRP_FRIENDLYNAME = $0000000C;
  DICS_FLAG_GLOBAL = $00000001;
  DIREG_DEV = $00000001;

type 
  TDevInfoData = packed record
    cbSize: DWORD;
    ClassGuid: TGUID;
    DevInst: DWORD;
    Reserved: ULONG_PTR;
  end;
  PDevInfoData = ^TDevInfoData;

function SetupDiGetClassDevsW(ClassGuid: PGUID; Enumerator: PWideChar; hwndParent: HWND; Flags: DWORD): THandle;
stdcall;
external 'setupapi.dll';

function SetupDiEnumDeviceInfo(DeviceInfoSet: THandle; MemberIndex: DWORD; DeviceInfoData: PDevInfoData): BOOL;
stdcall;
external 'setupapi.dll';

function SetupDiGetDeviceRegistryPropertyW(DeviceInfoSet: THandle; DeviceInfoData: PDevInfoData; Prop: DWORD; PropertyRegDataType: PDWORD; PropertyBuffer: PByte; PropertyBufferSize: DWORD; RequiredSize: PDWORD): BOOL;
stdcall;
external 'setupapi.dll';

function SetupDiDestroyDeviceInfoList(DeviceInfoSet: THandle): BOOL;
stdcall;
external 'setupapi.dll';

function SetupDiOpenDevRegKey(DeviceInfoSet: THandle; DeviceInfoData: PDevInfoData; Scope: DWORD; HwProfile: DWORD; KeyType: DWORD; samDesired: REGSAM): THandle;
stdcall;
external 'setupapi.dll';

function GetSerialPorts: TSerialPortList;
var 
  hDevInfo: THandle;
  DevInfoData: TDevInfoData;
  Idx: Integer;
  BracketPos: Integer;
  Buffer: array[0..511] of WideChar;
  PortName: string;
  Description: string;
  Desc: string;
  RegKey: THandle;
  DataSize: DWORD;
  PortList: TStringList;
  DescList: TStringList;
  Names: TStringList;
  Reg: TRegistry;
  PortsGUID: TGUID;
begin
  SetLength(Result, 0);

  PortsGUID.D1 := $4D36E978;
  PortsGUID.D2 := $E325;
  PortsGUID.D3 := $11CE;
  PortsGUID.D4[0] := $BF;
  PortsGUID.D4[1] := $C1;
  PortsGUID.D4[2] := $08;
  PortsGUID.D4[3] := $00;
  PortsGUID.D4[4] := $2B;
  PortsGUID.D4[5] := $E1;
  PortsGUID.D4[6] := $03;
  PortsGUID.D4[7] := $18;

  PortList := TStringList.Create;
  DescList := TStringList.Create;
  try
    hDevInfo := SetupDiGetClassDevsW(@PortsGUID, nil, 0, DIGCF_PRESENT);
    if hDevInfo = THandle(INVALID_HANDLE_VALUE) Then
      begin
        Reg := TRegistry.Create(KEY_READ);
        try
          Reg.RootKey := HKEY_LOCAL_MACHINE;
          if Reg.OpenKeyReadOnly('HARDWARE\DEVICEMAP\SERIALCOMM') Then
            begin
              Names := TStringList.Create;
              try
                Reg.GetValueNames(Names);
                SetLength(Result, Names.Count);
                for Idx := 0 to Names.Count - 1 do
                  begin
                    Result[Idx].PortName := Reg.ReadString(Names[Idx]);
                    Result[Idx].Description := '';
                    Result[Idx].DisplayName := Result[Idx].PortName;
                  end;
              finally
                Names.Free;
            end;
          Reg.CloseKey;
      end;
  finally
    Reg.Free;
end;
Exit;
end;

try
  Idx := 0;
  DevInfoData.cbSize := SizeOf(TDevInfoData);

  while SetupDiEnumDeviceInfo(hDevInfo, DWORD(Idx), @DevInfoData) do
    begin
      PortName := '';
      Description := '';

      ZeroMemory(@Buffer, SizeOf(Buffer));
      if SetupDiGetDeviceRegistryPropertyW(hDevInfo, @DevInfoData, SPDRP_FRIENDLYNAME, nil, @Buffer[0], SizeOf(Buffer), nil) Then
        begin
          Description := string(Buffer)
        end;

      RegKey := SetupDiOpenDevRegKey(hDevInfo, @DevInfoData, DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_READ);
      if RegKey <> THandle(INVALID_HANDLE_VALUE) Then
        begin
          DataSize := SizeOf(Buffer);
          ZeroMemory(@Buffer, SizeOf(Buffer));
          if RegQueryValueExW(RegKey, 'PortName', nil, nil, @Buffer[0], @DataSize) = ERROR_SUCCESS Then
            begin
              PortName := string(Buffer)
            end;
          RegCloseKey(RegKey);
        end;

      if (PortName <> '') and (Pos('COM', UpperCase(PortName)) = 1) Then
        begin
          PortList.Add(PortName);
          Desc := Description;
          BracketPos := Pos('(COM', Desc);
          if BracketPos > 0 Then
            begin
              Desc := Trim(Copy(Desc, 1, BracketPos - 1))
            end;
          if Desc = '' Then
            begin
              Desc := Description
            end;
          DescList.Add(Desc);
        end;

      Inc(Idx);
    end;
finally
  SetupDiDestroyDeviceInfoList(hDevInfo);
end;

SetLength(Result, PortList.Count);
for Idx := 0 to PortList.Count - 1 do
  begin
    Result[Idx].PortName := PortList[Idx];
    Result[Idx].Description := DescList[Idx];
    if Result[Idx].Description <> '' Then
      begin
        Result[Idx].DisplayName := Result[Idx].PortName + ' - ' + Result[Idx].Description
      end
    else
      begin
        Result[Idx].DisplayName := Result[Idx].PortName
      end;
  end;

finally
  PortList.Free;
  DescList.Free;
end;
end;

end.
