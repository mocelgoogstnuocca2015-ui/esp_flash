unit ModbusCRC;

{ Delphi adaptation of MODBUS_CRC16_v1:
  https://github.com/LacobusVentura/MODBUS-CRC16/blob/master/MODBUS_CRC16.c
  MIT License
  Copyright (c) 2019 Tiago Ventura

  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:
  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.
  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE. }

interface
uses System.SysUtils;
function CRC16Modbus(const Data: TBytes; Count: Integer = -1): Word;
implementation
function CRC16Modbus(const Data: TBytes; Count: Integer): Word;
var I, Bit: Integer;
begin
  if Count < 0 then Count := Length(Data);
  if Count > Length(Data) then raise ERangeError.Create('CRC length');
  Result := $FFFF;
  for I := 0 to Count - 1 do
  begin
    Result := Result xor Data[I];
    for Bit := 0 to 7 do
      if Odd(Result) then Result := (Result shr 1) xor $A001
      else Result := Result shr 1;
  end;
end;
end.
