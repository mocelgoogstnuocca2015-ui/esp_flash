program FirmwareAnalyzerTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes,
  FirmwareAnalyzer in '..\ESPFlashTool\FirmwareAnalyzer.pas',
  ESPFlasher in '..\ESPFlashTool\ESPFlasher.pas';

var
  Checks: Integer;

procedure Check(Condition: Boolean; const Name: string);
begin
  Inc(Checks);
  if not Condition then
    raise Exception.Create(Name);
end;

procedure Put32(var Data: TBytes; Offset: Integer; Value: UInt32);
var
  I: Integer;
begin
  for I := 0 to 3 do
    Data[Offset + I] := Byte(Value shr (I * 8));
end;

function ImageBytes(ChipID: Integer; IsApp: Boolean;
  FirstLoad: UInt32 = $3FFE8000): TBytes;
var
  HeaderSize, I, ChecksumPos: Integer;
  Checksum: Byte;
begin
  HeaderSize := 24;
  if ChipID = -1 then
    HeaderSize := 8;
  ChecksumPos := ((HeaderSize + 8 + 256) div 16) * 16 + 15;
  SetLength(Result, ChecksumPos + 1);
  FillChar(Result[0], Length(Result), 0);
  Result[0] := $E9;
  Result[1] := 1;
  Result[2] := 3;
  Put32(Result, 4, $40100000);
  if ChipID >= 0 then
  begin
    Put32(Result, 4, $40080000);
    Result[8] := $EE;
    Result[12] := Byte(ChipID);
  end;
  Put32(Result, HeaderSize, FirstLoad);
  Put32(Result, HeaderSize + 4, 256);
  if IsApp then
    Put32(Result, HeaderSize + 8, $ABCD5432);
  Checksum := $EF;
  for I := HeaderSize + 8 to HeaderSize + 8 + 255 do
    Checksum := Checksum xor Result[I];
  Result[ChecksumPos] := Checksum;
end;

function PartitionBytes(AppOffset: UInt32 = $10000): TBytes;
begin
  SetLength(Result, $1000);
  FillChar(Result[0], Length(Result), $FF);
  FillChar(Result[0], 32, 0);
  Result[0] := $AA;
  Result[1] := $50;
  Put32(Result, 4, AppOffset);
  Put32(Result, 8, $100000);
end;

function Analyze(const Data: TBytes; const Name: string = 'firmware.bin'): TFirmwareAnalysis;
var
  Stream: TBytesStream;
begin
  Stream := TBytesStream.Create(Data);
  try
    Result := AnalyzeFirmwareStream(Stream, Name);
  finally
    Stream.Free;
  end;
end;

function MergedBytes(ChipID: Integer; BootOffset, Base: Integer): TBytes;
var
  Boot, App, Table: TBytes;
begin
  Boot := ImageBytes(ChipID, False);
  App := ImageBytes(ChipID, True);
  Table := PartitionBytes;
  SetLength(Result, $10000 - Base + Length(App));
  FillChar(Result[0], Length(Result), $FF);
  Move(Boot[0], Result[BootOffset - Base], Length(Boot));
  Move(Table[0], Result[$8000 - Base], Length(Table));
  Move(App[0], Result[$10000 - Base], Length(App));
end;

procedure RunTests;
const
  ChipIDs: array[0..8] of Integer = (0, 2, 9, 12, 5, 23, 13, 16, 18);
  Chips: array[0..8] of TESPChipType = (ctESP32, ctESP32S2, ctESP32S3,
    ctESP32C2, ctESP32C3, ctESP32C5, ctESP32C6, ctESP32H2, ctESP32P4);
var
  Info: TFirmwareAnalysis;
  Data: TBytes;
  Address: string;
  I, J, Base: Integer;
  Value: UInt64;
begin
  Info := Analyze(ImageBytes(-1, False));
  Check(Info.Kind = fkESP8266, 'ESP8266 DRAM-first image');
  Check(Info.SuggestedAddress = '0x0', 'ESP8266 boot offset');
  Check(Info.FlashMode = fmDOUT, 'DOUT header preservation');
  Info := Analyze(ImageBytes(-1, False, $40100000));
  Check(Info.Kind = fkESP8266, 'ESP8266 IRAM-first image');

  for I := 0 to High(Chips) do
  begin
    Info := Analyze(ImageBytes(ChipIDs[I], True), 'bootloader.bin');
    Check(Info.Kind = fkApplication, 'App descriptor outranks filename');
    Check(Info.Chip = Chips[I], 'ESP32 target ID');
    Check(Info.SuggestedAddress = '0x10000', 'Standard app address');
    Check(Info.AddressIsDefault, 'App offset is only a layout default');
    Info := Analyze(ImageBytes(ChipIDs[I], False), 'bootloader.bin');
    Check(Info.Kind = fkBootloader, 'Validated bootloader filename hint');
    Check(TryParseFlashAddress(Info.SuggestedAddress, Value) and
      (Value = BootloaderAddress(Chips[I])), 'Chip-specific boot offset');
    for J := 0 to 1 do
    begin
      Base := 0;
      if J = 1 then
        Base := BootloaderAddress(Chips[I]);
      Info := Analyze(MergedBytes(ChipIDs[I], BootloaderAddress(Chips[I]), Base), 'renamed.bin');
      Check(Info.Kind = fkMerged, 'Merged content without filename hint');
      Check(TryParseFlashAddress(Info.SuggestedAddress, Value) and
        (Value = UInt64(Base)), 'Padded and unpadded merged base');
    end;
  end;
  Check(BootloaderAddress(ctESP32C5) = $2000, 'C5 boot offset');
  Check(BootloaderAddress(ctESP32P4) = $2000, 'P4 boot offset');

  Info := Analyze(ImageBytes(0, False), 'renamed.bin');
  Check(Info.Kind = fkESP32Image, 'Unknown ESP32 role stays ambiguous');
  Check(Info.SuggestedAddress = '', 'No guessed app address');
  Info := Analyze(PartitionBytes, 'renamed.bin');
  Check(Info.Kind = fkPartitionTable, 'Partition table content');
  Check(Info.SuggestedAddress = '0x8000', 'Standard partition table address');

  Data := ImageBytes(0, True);
  Data[40] := Data[40] xor 1;
  Info := Analyze(Data, 'esp32-merged.bin');
  Check(Info.Kind = fkUnknown, 'Reject checksum corruption despite filename');
  Check(Info.SuggestedAddress = '', 'No address for corrupted image');
  Data := ImageBytes(0, True);
  SetLength(Data, 40);
  Check(Analyze(Data).Kind = fkUnknown, 'Reject truncated segment');
  Data := ImageBytes(0, True);
  Put32(Data, 28, $FFFFFFFC);
  Check(Analyze(Data).Kind = fkUnknown, 'Reject excessive segment size');
  Check(Analyze(ImageBytes(99, True)).Kind = fkUnknown, 'Unknown chip ID');
  Check(Analyze(nil).ErrorText <> '', 'Empty file');

  Info := Analyze(ImageBytes(5, True));
  Check(ValidateFirmwareSelection(Info, ctESP8266, True, '0', Address) = fvChipMismatch,
    'Reject selected chip mismatch');
  Check(ValidateFirmwareSelection(Info, ctAuto, True, '0', Address) = fvOK,
    'Automatic chip detection remains available');
  Check(Address = '0x10000', 'Automatic address');
  Check(ValidateFirmwareSelection(Info, ctESP32C3, False, '0x8000', Address) = fvOK,
    'Manual standard-looking address is respected');
  Check(Address = '0x8000', 'No silent rewrite of manual address');
  Check(ValidateFirmwareSelection(Info, ctAuto, False, '$210000', Address) = fvOK,
    'Manual custom OTA slot');
  Check(Address = '0x210000', 'Normalize Delphi hex to esptool syntax');
  Check(ValidateFirmwareSelection(Info, ctAuto, False, '65536', Address) = fvOK,
    'Decimal address');
  Check(Address = '0x10000', 'Canonical decimal conversion');
  Check(ValidateFirmwareSelection(Info, ctAuto, False, '0x100000000', Address) = fvOutOfRange,
    'Address exceeds uint32');
  Check(ValidateFirmwareSelection(Info, ctAuto, False, '0xFFFFFFF0', Address) = fvOutOfRange,
    'File end exceeds uint32');
  Check(ValidateFirmwareSelection(Info, ctAuto, False, '-1', Address) = fvInvalidAddress,
    'Negative address');
  Check(not TryParseFlashAddress('0x10 --force', Value), 'Reject argument injection');
  Check(not TryParseFlashAddress('+10', Value), 'Reject signed address');
  Check(not TryParseFlashAddress('0x', Value), 'Reject empty hex');
  Check(not TryParseFlashAddress('18446744073709551616', Value), 'Reject uint64 overflow');

  SetLength(Data, 64);
  FillChar(Data[0], Length(Data), $11);
  Info := Analyze(Data, 'esp8266-merged.bin');
  Check(ValidateFirmwareSelection(Info, ctAuto, True, '0', Address) = fvUnknownAddress,
    'Do not infer raw-data address from filename');
  Check(ValidateFirmwareSelection(Info, ctAuto, False, '0x300000', Address) = fvOK,
    'Generic raw data still supports manual flashing');

  Data := MergedBytes(0, $1000, 0);
  Data[$10000 + 12] := 5;
  Info := Analyze(Data);
  Check(Info.Kind <> fkMerged, 'Reject mixed-chip merged image');
end;

var
  Info: TFirmwareAnalysis;
begin
  try
    RunTests;
    WriteLn('PASS: ', Checks);
    if ParamCount > 0 then
    begin
      Info := AnalyzeFirmware(ParamStr(1));
      WriteLn('Kind=', Ord(Info.Kind), '; Chip=', ChipTypeNames[Info.Chip],
        '; Address=', Info.SuggestedAddress, '; Size=', Info.FileSize,
        '; Error=', Info.ErrorText);
      if Info.ErrorText <> '' then
        Halt(1);
    end;
  except
    on E: Exception do
    begin
      WriteLn('FAIL: ', E.Message);
      Halt(1);
    end;
  end;
end.
