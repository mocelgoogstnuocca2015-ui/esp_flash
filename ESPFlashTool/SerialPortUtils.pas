unit SerialPortUtils;

interface

uses
  System.Classes, System.SysUtils, System.Win.Registry, Winapi.Windows;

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

function SetupDiGetClassDevsW(ClassGuid: PGUID; Enumerator: PWideChar; hwndParent: HWND; Flags: DWORD): THandle; stdcall; external 'setupapi.dll';
function SetupDiEnumDeviceInfo(DeviceInfoSet: THandle; MemberIndex: DWORD; DeviceInfoData: PDevInfoData): BOOL; stdcall; external 'setupapi.dll';
function SetupDiGetDeviceRegistryPropertyW(DeviceInfoSet: THandle; DeviceInfoData: PDevInfoData; Prop: DWORD; PropertyRegDataType: PDWORD; PropertyBuffer: PByte; PropertyBufferSize: DWORD; RequiredSize: PDWORD): BOOL; stdcall; external 'setupapi.dll';
function SetupDiDestroyDeviceInfoList(DeviceInfoSet: THandle): BOOL; stdcall; external 'setupapi.dll';
function SetupDiOpenDevRegKey(DeviceInfoSet: THandle; DeviceInfoData: PDevInfoData; Scope: DWORD; HwProfile: DWORD; KeyType: DWORD; samDesired: REGSAM): THandle; stdcall; external 'setupapi.dll';

procedure AddPortInfo(const PortName, Description: string; PortList, DescList: TStringList);
var
  CleanPortName: string;
  CleanDescription: string;
  BracketPos: Integer;
begin
  CleanPortName := Trim(PortName);
  if (CleanPortName = '') or (Pos('COM', UpperCase(CleanPortName)) <> 1) then
    Exit;

  if PortList.IndexOf(CleanPortName) >= 0 then
    Exit;

  CleanDescription := Trim(Description);
  BracketPos := Pos('(COM', UpperCase(CleanDescription));
  if BracketPos > 0 then
    CleanDescription := Trim(Copy(CleanDescription, 1, BracketPos - 1));

  PortList.Add(CleanPortName);
  DescList.Add(CleanDescription);
end;

function LoadPortsFromRegistry(PortList, DescList: TStringList): Boolean;
var
  Reg: TRegistry;
  Names: TStringList;
  Index: Integer;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_LOCAL_MACHINE;
    if not Reg.OpenKeyReadOnly('HARDWARE\DEVICEMAP\SERIALCOMM') then
      Exit;

    Names := TStringList.Create;
    try
      Reg.GetValueNames(Names);
      for Index := 0 to Names.Count - 1 do
        AddPortInfo(Reg.ReadString(Names[Index]), '', PortList, DescList);
    finally
      Names.Free;
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;

  Result := PortList.Count > 0;
end;

function GetSerialPorts: TSerialPortList;
var
  PortsGuid: TGUID;
  DeviceInfoSet: THandle;
  DeviceInfoData: TDevInfoData;
  PortList: TStringList;
  DescList: TStringList;
  Buffer: array[0..511] of WideChar;
  Index: Integer;
  PortName: string;
  Description: string;
  RegKey: THandle;
  DataSize: DWORD;
begin
  SetLength(Result, 0);

  PortsGuid.D1 := $4D36E978;
  PortsGuid.D2 := $E325;
  PortsGuid.D3 := $11CE;
  PortsGuid.D4[0] := $BF;
  PortsGuid.D4[1] := $C1;
  PortsGuid.D4[2] := $08;
  PortsGuid.D4[3] := $00;
  PortsGuid.D4[4] := $2B;
  PortsGuid.D4[5] := $E1;
  PortsGuid.D4[6] := $03;
  PortsGuid.D4[7] := $18;

  PortList := TStringList.Create;
  DescList := TStringList.Create;
  try
    DeviceInfoSet := SetupDiGetClassDevsW(@PortsGuid, nil, 0, DIGCF_PRESENT);
    if DeviceInfoSet = THandle(INVALID_HANDLE_VALUE) then
      LoadPortsFromRegistry(PortList, DescList)
    else
    begin
      try
        Index := 0;
        DeviceInfoData.cbSize := SizeOf(TDevInfoData);

        while SetupDiEnumDeviceInfo(DeviceInfoSet, DWORD(Index), @DeviceInfoData) do
        begin
          PortName := '';
          Description := '';

          ZeroMemory(@Buffer, SizeOf(Buffer));
          if SetupDiGetDeviceRegistryPropertyW(DeviceInfoSet, @DeviceInfoData, SPDRP_FRIENDLYNAME,
            nil, @Buffer[0], SizeOf(Buffer), nil) then
            Description := string(Buffer);

          RegKey := SetupDiOpenDevRegKey(DeviceInfoSet, @DeviceInfoData, DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_READ);
          if RegKey <> THandle(INVALID_HANDLE_VALUE) then
          begin
            try
              DataSize := SizeOf(Buffer);
              ZeroMemory(@Buffer, SizeOf(Buffer));
              if RegQueryValueExW(RegKey, PWideChar('PortName'), nil, nil, PByte(@Buffer[0]), @DataSize) = ERROR_SUCCESS then
                PortName := string(Buffer);
            finally
              RegCloseKey(RegKey);
            end;
          end;

          AddPortInfo(PortName, Description, PortList, DescList);
          Inc(Index);
          DeviceInfoData.cbSize := SizeOf(TDevInfoData);
        end;
      finally
        SetupDiDestroyDeviceInfoList(DeviceInfoSet);
      end;

      if PortList.Count = 0 then
        LoadPortsFromRegistry(PortList, DescList);
    end;

    SetLength(Result, PortList.Count);
    for Index := 0 to PortList.Count - 1 do
    begin
      Result[Index].PortName := PortList[Index];
      Result[Index].Description := DescList[Index];
      if Result[Index].Description <> '' then
        Result[Index].DisplayName := Result[Index].PortName + ' - ' + Result[Index].Description
      else
        Result[Index].DisplayName := Result[Index].PortName;
    end;
  finally
    PortList.Free;
    DescList.Free;
  end;
end;

end.
