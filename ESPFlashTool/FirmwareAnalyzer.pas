unit FirmwareAnalyzer;

interface

uses
  System.Classes, System.SysUtils, ESPFlasher;

type
  TFirmwareKind = (fkUnknown, fkESP8266, fkESP32Image, fkApplication,
    fkBootloader, fkPartitionTable, fkMerged);

  TFirmwareAnalysis = record
    Kind: TFirmwareKind;
    Chip: TESPChipType;
    FileSize: Int64;
    SuggestedAddress: string;
    AddressIsDefault: Boolean;
    NameHintUsed: Boolean;
    FlashMode: TFlashMode;
    ErrorText: string;
  end;

  TFlashValidation = (fvOK, fvUnreadable, fvChipMismatch, fvUnknownAddress,
    fvInvalidAddress, fvOutOfRange);

function AnalyzeFirmware(const FileName: string): TFirmwareAnalysis;
function AnalyzeFirmwareStream(Stream: TStream; const FileName: string): TFirmwareAnalysis;
function TryParseFlashAddress(const Text: string; out Value: UInt64): Boolean;
function ValidateFirmwareSelection(const Info: TFirmwareAnalysis;
  SelectedChip: TESPChipType; AutoAddress: Boolean; const ManualAddress: string;
  out Address: string): TFlashValidation;
function BootloaderAddress(Chip: TESPChipType): UInt32;

implementation

type
  TImageInfo = record
    Chip: TESPChipType;
    Mode: TFlashMode;
    IsApp: Boolean;
    EndOffset: Int64;
  end;

function ReadAt(Stream: TStream; Offset: Int64; var Buffer; Count: Integer): Boolean;
begin
  Result := (Offset >= 0) and (Offset <= Stream.Size - Count);
  if not Result then
    Exit;
  Stream.Position := Offset;
  Result := Stream.Read(Buffer, Count) = Count;
end;

function LE32(const Data: array of Byte; Offset: Integer): UInt32;
begin
  Result := UInt32(Data[Offset]) or (UInt32(Data[Offset + 1]) shl 8) or
    (UInt32(Data[Offset + 2]) shl 16) or (UInt32(Data[Offset + 3]) shl 24);
end;

function ChipFromID(ID: Word): TESPChipType;
begin
  case ID of
    0: Result := ctESP32;
    2: Result := ctESP32S2;
    5: Result := ctESP32C3;
    9: Result := ctESP32S3;
    12: Result := ctESP32C2;
    13: Result := ctESP32C6;
    16: Result := ctESP32H2;
    18: Result := ctESP32P4;
    23: Result := ctESP32C5;
  else
    Result := ctAuto;
  end;
end;

function BootloaderAddress(Chip: TESPChipType): UInt32;
begin
  case Chip of
    ctESP32, ctESP32S2: Result := $1000;
    ctESP32C5, ctESP32P4: Result := $2000;
  else
    Result := 0;
  end;
end;

function Is8266LoadAddress(Address: UInt32): Boolean;
begin
  Result := ((Address >= $3FFE8000) and (Address < $40000000)) or
    ((Address >= $40100000) and (Address < $40110000)) or
    ((Address >= $40200000) and (Address < $40300000));
end;

function TryImage(Stream: TStream; Offset: Int64; out Info: TImageInfo): Boolean;
var
  Header: array[0..23] of Byte;
  Segment: array[0..7] of Byte;
  Data: array[0..4095] of Byte;
  Descriptor: array[0..3] of Byte;
  Position, Remaining: Int64;
  Count, I, J, HeaderSize: Integer;
  LoadAddress, SegmentSize: UInt32;
  Checksum, StoredChecksum: Byte;
begin
  Result := False;
  Info := Default(TImageInfo);
  Info.Chip := ctAuto;
  if not ReadAt(Stream, Offset, Header, SizeOf(Header)) or
    (Header[0] <> $E9) or (Header[1] = 0) or (Header[1] > 16) then
    Exit;

  HeaderSize := 24;
  // ESP8266 uses an 8-byte header; its first segment may be DRAM or IRAM.
  if (LE32(Header, 4) >= $40100000) and (LE32(Header, 4) < $40300000) and
    Is8266LoadAddress(LE32(Header, 8)) then
  begin
    Info.Chip := ctESP8266;
    HeaderSize := 8;
  end
  else
  begin
    Info.Chip := ChipFromID(Word(Header[12]) or (Word(Header[13]) shl 8));
    if (Info.Chip = ctAuto) or (Header[23] > 1) then
      Exit;
    for I := 19 to 22 do
      if Header[I] <> 0 then
        Exit;
  end;

  if Header[2] <= 3 then
    Info.Mode := TFlashMode(Header[2])
  else
    Info.Mode := fmKeep;

  Position := Offset + HeaderSize;
  Checksum := $EF;
  for I := 0 to Header[1] - 1 do
  begin
    if not ReadAt(Stream, Position, Segment, SizeOf(Segment)) then
      Exit;
    LoadAddress := LE32(Segment, 0);
    SegmentSize := LE32(Segment, 4);
    Inc(Position, SizeOf(Segment));
    if (SegmentSize > $2000000) or (SegmentSize mod 4 <> 0) or
      (Int64(SegmentSize) > Stream.Size - Position) then
      Exit;
    if (Info.Chip = ctESP8266) and not Is8266LoadAddress(LoadAddress) then
      Exit;
    if (I = 0) and (HeaderSize = 24) and (SegmentSize >= 256) and
      ReadAt(Stream, Position, Descriptor, SizeOf(Descriptor)) then
      Info.IsApp := LE32(Descriptor, 0) = $ABCD5432;

    Remaining := SegmentSize;
    while Remaining > 0 do
    begin
      Count := SizeOf(Data);
      if Remaining < Count then
        Count := Integer(Remaining);
      if not ReadAt(Stream, Position, Data, Count) then
        Exit;
      for J := 0 to Count - 1 do
        Checksum := Checksum xor Data[J];
      Inc(Position, Count);
      Dec(Remaining, Count);
    end;
  end;
  Position := Offset + ((Position - Offset) div 16) * 16 + 15;
  if not ReadAt(Stream, Position, StoredChecksum, 1) or
    (StoredChecksum <> Checksum) then
    Exit;
  Info.EndOffset := Position + 1;
  if (HeaderSize = 24) and (Header[23] = 1) then
    Inc(Info.EndOffset, 32);
  Result := Info.EndOffset <= Stream.Size;
end;

function TryPartitionTable(Stream: TStream; Offset: Int64;
  out AppOffsets, AppSizes: TArray<UInt32>): Boolean;
var
  Entry: array[0..31] of Byte;
  I, Count: Integer;
  PartOffset, PartSize: UInt32;
begin
  Result := False;
  AppOffsets := nil;
  AppSizes := nil;
  Count := 0;
  for I := 0 to 94 do
  begin
    if not ReadAt(Stream, Offset + I * 32, Entry, SizeOf(Entry)) then
      Exit;
    if ((Entry[0] = $FF) and (Entry[1] = $FF)) or
      ((Entry[0] = $EB) and (Entry[1] = $EB)) then
      Exit(Count > 0);
    if (Entry[0] <> $AA) or (Entry[1] <> $50) then
      Exit;
    PartOffset := LE32(Entry, 4);
    PartSize := LE32(Entry, 8);
    if (PartSize = 0) or (PartOffset mod $1000 <> 0) or
      (UInt64(PartOffset) + PartSize > UInt64($100000000)) then
      Exit;
    if Entry[2] = 0 then
    begin
      if PartOffset mod $10000 <> 0 then
        Exit;
      SetLength(AppOffsets, Length(AppOffsets) + 1);
      SetLength(AppSizes, Length(AppSizes) + 1);
      AppOffsets[High(AppOffsets)] := PartOffset;
      AppSizes[High(AppSizes)] := PartSize;
    end;
    Inc(Count);
  end;
end;

function IsPadding(Stream: TStream; Count: Integer): Boolean;
var
  Data: array[0..8191] of Byte;
  I: Integer;
begin
  Result := (Count <= SizeOf(Data)) and ReadAt(Stream, 0, Data, Count);
  if Result then
    for I := 0 to Count - 1 do
      if Data[I] <> $FF then
        Exit(False);
end;

function AnalyzeFirmwareStream(Stream: TStream; const FileName: string): TFirmwareAnalysis;
const
  HeaderOffsets: array[0..2] of Integer = (0, $1000, $2000);
var
  Image, App: TImageInfo;
  Apps, Sizes: TArray<UInt32>;
  Candidate, I, Base, TableOffset: Integer;
  Stem: string;
begin
  Result := Default(TFirmwareAnalysis);
  Result.Chip := ctAuto;
  Result.FlashMode := fmKeep;
  Result.FileSize := Stream.Size;
  if Stream.Size = 0 then
  begin
    Result.ErrorText := 'Empty file';
    Exit;
  end;
  if TryPartitionTable(Stream, 0, Apps, Sizes) then
  begin
    Result.Kind := fkPartitionTable;
    Result.SuggestedAddress := '0x8000';
    Result.AddressIsDefault := True;
    Exit;
  end;

  for Candidate in HeaderOffsets do
  begin
    if (Candidate > 0) and not IsPadding(Stream, Candidate) then
      Continue;
    if not TryImage(Stream, Candidate, Image) then
      Continue;
    if (Candidate > 0) and
      ((Image.Chip = ctESP8266) or Image.IsApp or
      (UInt32(Candidate) <> BootloaderAddress(Image.Chip))) then
      Continue;

    Result.Chip := Image.Chip;
    Result.FlashMode := Image.Mode;
    if Image.Chip = ctESP8266 then
    begin
      Result.Kind := fkESP8266;
      Result.SuggestedAddress := '0x0';
      Exit;
    end;

    // A merged binary needs a consistent boot image, partition table and app.
    // Try both zero-padded dumps and files beginning at the bootloader offset.
    if not Image.IsApp then
      for Base in HeaderOffsets do
      begin
        if UInt32(Base + Candidate) <> BootloaderAddress(Image.Chip) then
          Continue;
        TableOffset := $8000 - Base;
        if (Image.EndOffset > TableOffset) or
          not TryPartitionTable(Stream, TableOffset, Apps, Sizes) then
          Continue;
        for I := 0 to High(Apps) do
          if (Int64(Apps[I]) >= Base) and
            TryImage(Stream, Int64(Apps[I]) - Base, App) and
            (App.Chip = Image.Chip) and App.IsApp and
            (App.EndOffset <= Int64(Apps[I]) - Base + Sizes[I]) then
          begin
            Result.Kind := fkMerged;
            Result.SuggestedAddress := '0x' + IntToHex(Base, 1);
            Exit;
          end;
      end;

    if Image.IsApp then
    begin
      Result.Kind := fkApplication;
      Result.SuggestedAddress := '0x10000';
      Result.AddressIsDefault := True;
    end
    else
    begin
      Result.Kind := fkESP32Image;
      Stem := LowerCase(ChangeFileExt(ExtractFileName(FileName), ''));
      if (Stem = 'bootloader') or (Pos('bootloader.', Stem) = 1) or
        (Pos('bootloader-', Stem) = 1) or (Pos('bootloader_', Stem) = 1) then
      begin
        Result.Kind := fkBootloader;
        Result.NameHintUsed := True;
        Result.SuggestedAddress := '0x' +
          IntToHex(BootloaderAddress(Image.Chip) - UInt32(Candidate), 1);
      end;
    end;
    Exit;
  end;
end;

function AnalyzeFirmware(const FileName: string): TFirmwareAnalysis;
var
  Stream: TFileStream;
begin
  Result := Default(TFirmwareAnalysis);
  Result.Chip := ctAuto;
  Result.FlashMode := fmKeep;
  try
    Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
    try
      Result := AnalyzeFirmwareStream(Stream, FileName);
    finally
      Stream.Free;
    end;
  except
    on E: Exception do
      Result.ErrorText := E.Message;
  end;
end;

function TryParseFlashAddress(const Text: string; out Value: UInt64): Boolean;
var
  Digits: string;
  I: Integer;
  IsHex: Boolean;
begin
  Value := 0;
  Digits := Trim(Text);
  IsHex := SameText(Copy(Digits, 1, 2), '0x');
  if IsHex then
    Delete(Digits, 1, 2)
  else if Copy(Digits, 1, 1) = '$' then
  begin
    IsHex := True;
    Delete(Digits, 1, 1);
  end;
  if Digits = '' then
    Exit(False);
  for I := 1 to Length(Digits) do
    if not CharInSet(Digits[I], ['0'..'9']) and
      not (IsHex and CharInSet(Digits[I], ['a'..'f', 'A'..'F'])) then
      Exit(False);
  if IsHex then
    Digits := '$' + Digits;
  Result := TryStrToUInt64(Digits, Value);
end;

function ValidateFirmwareSelection(const Info: TFirmwareAnalysis;
  SelectedChip: TESPChipType; AutoAddress: Boolean; const ManualAddress: string;
  out Address: string): TFlashValidation;
var
  Value: UInt64;
begin
  Address := '';
  if (Info.ErrorText <> '') or (Info.FileSize <= 0) then
    Exit(fvUnreadable);
  if (Info.Chip <> ctAuto) and (SelectedChip <> ctAuto) and
    (Info.Chip <> SelectedChip) then
    Exit(fvChipMismatch);
  if AutoAddress then
  begin
    if Info.SuggestedAddress = '' then
      Exit(fvUnknownAddress);
    Address := Info.SuggestedAddress;
  end
  else
    Address := ManualAddress;
  if not TryParseFlashAddress(Address, Value) then
    Exit(fvInvalidAddress);
  if (Value > High(UInt32)) or
    (UInt64(Info.FileSize) > UInt64($100000000) - Value) then
    Exit(fvOutOfRange);
  Address := '0x' + IntToHex(Value, 1);
  Result := fvOK;
end;

end.
