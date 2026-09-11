unit AnsiLog;

{ SGR dispatch adapted from Rich's AnsiDecoder and SGR_STYLE_MAP:
  https://github.com/Textualize/rich/blob/master/rich/ansi.py
  Local additions: bounded incremental CSI parsing and immutable styled spans.

  Copyright (c) 2020 Will McGugan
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

uses System.SysUtils, System.Classes, System.Generics.Collections;

type
  TAnsiStyle = record
    Foreground, Background: Integer; // -1: default; otherwise RGB $RRGGBB
    Bold, Dim, Italic, Underline, Strike, Inverse: Boolean;
    class function DefaultStyle: TAnsiStyle; static;
    function SameAs(const Other: TAnsiStyle): Boolean;
  end;
  TAnsiSpan = record
    Start, Length: Integer; // zero-based UTF-16 offsets
    Style: TAnsiStyle;
  end;
  TStyledLog = record
    Text: string;
    Spans: TArray<TAnsiSpan>;
  end;
  TStyledLogBuilder = class
  private
    FText: TStringBuilder;
    FSpans: TList<TAnsiSpan>;
    function GetLength: Integer;
    function GetLastChar: Char;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Append(const Text: string); overload;
    procedure Append(const Text: string; const Style: TAnsiStyle); overload;
    procedure AppendRange(const Source: TStyledLog; Start, Count: Integer);
    function Document: TStyledLog;
    property Length: Integer read GetLength;
    property LastChar: Char read GetLastChar;
  end;
  TAnsiLogParser = class
  private
    FPending: string;
    FStyle: TAnsiStyle;
    function ApplySGR(const Params: string): Boolean;
  public
    constructor Create;
    function Push(const Text: string): TStyledLog;
  end;

function AnsiPalette(Index: Integer): Integer;
function NormalizeStyledLog(const Source: TStyledLog; ShowControls: Boolean): TStyledLog;
function SliceStyledLog(const Source: TStyledLog; Start, Count: Integer): TStyledLog;

implementation

uses System.Math;

class function TAnsiStyle.DefaultStyle: TAnsiStyle;
begin
  Result := Default(TAnsiStyle); Result.Foreground := -1; Result.Background := -1;
end;

function TAnsiStyle.SameAs(const Other: TAnsiStyle): Boolean;
begin
  Result := (Foreground = Other.Foreground) and (Background = Other.Background) and
    (Bold = Other.Bold) and (Dim = Other.Dim) and (Italic = Other.Italic) and
    (Underline = Other.Underline) and (Strike = Other.Strike) and (Inverse = Other.Inverse);
end;

constructor TStyledLogBuilder.Create;
begin inherited; FText := TStringBuilder.Create; FSpans := TList<TAnsiSpan>.Create; end;

destructor TStyledLogBuilder.Destroy;
begin FSpans.Free; FText.Free; inherited; end;

function TStyledLogBuilder.GetLength: Integer;
begin Result := FText.Length; end;

function TStyledLogBuilder.GetLastChar: Char;
begin
  Result := #0;
  if FText.Length > 0 then Result := FText.Chars[FText.Length - 1];
end;

procedure TStyledLogBuilder.Append(const Text: string);
begin Append(Text, TAnsiStyle.DefaultStyle); end;

procedure TStyledLogBuilder.Append(const Text: string; const Style: TAnsiStyle);
var Span: TAnsiSpan;
begin
  if Text = '' then Exit;
  Span.Start := FText.Length; Span.Length := System.Length(Text); Span.Style := Style;
  FText.Append(Text);
  if (FSpans.Count > 0) and FSpans.Last.Style.SameAs(Style) then
  begin
    Span := FSpans.Last; Inc(Span.Length, System.Length(Text)); FSpans[FSpans.Count - 1] := Span;
  end
  else FSpans.Add(Span);
end;

procedure TStyledLogBuilder.AppendRange(const Source: TStyledLog; Start, Count: Integer);
var L, R, M, I, A, Z, Stop: Integer; Span: TAnsiSpan;
begin
  Start := EnsureRange(Start, 0, System.Length(Source.Text));
  Stop := Start + EnsureRange(Count, 0, System.Length(Source.Text) - Start);
  L := 0; R := System.Length(Source.Spans);
  while L < R do
  begin
    M := (L + R) div 2;
    if Source.Spans[M].Start + Source.Spans[M].Length <= Start then L := M + 1 else R := M;
  end;
  I := L;
  while (I < System.Length(Source.Spans)) and (Source.Spans[I].Start < Stop) do
  begin
    Span := Source.Spans[I]; A := Max(Start, Span.Start); Z := Min(Stop, Span.Start + Span.Length);
    Append(Copy(Source.Text, A + 1, Z - A), Span.Style); Inc(I);
  end;
end;

function TStyledLogBuilder.Document: TStyledLog;
begin Result.Text := FText.ToString; Result.Spans := FSpans.ToArray; end;

function AnsiPalette(Index: Integer): Integer;
const Basic: array[0..15] of Integer = ($000000,$800000,$008000,$808000,$000080,$800080,$008080,$C0C0C0,
  $808080,$FF0000,$00FF00,$FFFF00,$0000FF,$FF00FF,$00FFFF,$FFFFFF);
  Cube: array[0..5] of Integer = (0,95,135,175,215,255);
var N: Integer;
begin
  if (Index < 0) or (Index > 255) then raise ERangeError.Create('ANSI color: 0..255');
  if Index < 16 then Exit(Basic[Index]);
  if Index >= 232 then
  begin N := 8 + (Index - 232) * 10; Exit((N shl 16) or (N shl 8) or N); end;
  N := Index - 16;
  Result := (Cube[N div 36] shl 16) or (Cube[(N div 6) mod 6] shl 8) or Cube[N mod 6];
end;

constructor TAnsiLogParser.Create;
begin inherited; FStyle := TAnsiStyle.DefaultStyle; end;

function TAnsiLogParser.ApplySGR(const Params: string): Boolean;
var Parts: TArray<string>; Codes: TArray<Integer>; I, C, Color: Integer; Style: TAnsiStyle;
begin
  Result := False; Style := FStyle;
  Parts := Params.Split([';']);
  if Params = '' then Parts := [''];
  SetLength(Codes, Length(Parts));
  for I := 0 to High(Parts) do
    if Parts[I] = '' then Codes[I] := 0
    else if not TryStrToInt(Parts[I], Codes[I]) or (Codes[I] < 0) or (Codes[I] > 65535) then Exit;
  I := 0;
  while I < Length(Codes) do
  begin
    C := Codes[I];
    case C of
      0: Style := TAnsiStyle.DefaultStyle;
      1: Style.Bold := True;
      2: Style.Dim := True;
      3: Style.Italic := True;
      4,21: Style.Underline := True;
      7: Style.Inverse := True;
      9: Style.Strike := True;
      22: begin Style.Bold := False; Style.Dim := False; end;
      23: Style.Italic := False;
      24: Style.Underline := False;
      27: Style.Inverse := False;
      29: Style.Strike := False;
      30..37: Style.Foreground := AnsiPalette(C - 30);
      40..47: Style.Background := AnsiPalette(C - 40);
      90..97: Style.Foreground := AnsiPalette(C - 90 + 8);
      100..107: Style.Background := AnsiPalette(C - 100 + 8);
      39: Style.Foreground := -1;
      49: Style.Background := -1;
      38,48:
        begin
          Inc(I); if I >= Length(Codes) then Exit;
          case Codes[I] of
            5:
              begin
                Inc(I); if (I >= Length(Codes)) or (Codes[I] > 255) then Exit;
                Color := AnsiPalette(Codes[I]);
              end;
            2:
              begin
                if I + 3 >= Length(Codes) then Exit;
                if (Codes[I+1] > 255) or (Codes[I+2] > 255) or (Codes[I+3] > 255) then Exit;
                Color := (Codes[I+1] shl 16) or (Codes[I+2] shl 8) or Codes[I+3]; Inc(I, 3);
              end;
          else Exit;
          end;
          if C = 38 then Style.Foreground := Color else Style.Background := Color;
        end;
    end;
    Inc(I);
  end;
  FStyle := Style; Result := True;
end;

function TAnsiLogParser.Push(const Text: string): TStyledLog;
var S: string; I, J, N: Integer; B: TStyledLogBuilder;
begin
  S := FPending + Text; FPending := ''; I := 1; N := Length(S);
  B := TStyledLogBuilder.Create;
  try
    while I <= N do
    begin
      if S[I] <> #27 then
      begin
        J := I; while (J <= N) and (S[J] <> #27) do Inc(J);
        B.Append(Copy(S, I, J - I), FStyle); I := J; Continue;
      end;
      if I = N then begin FPending := Copy(S, I, MaxInt); Break; end;
      if S[I+1] <> '[' then
      begin B.Append(S[I], FStyle); Inc(I); Continue; end;
      J := I + 2;
      while (J <= N) and (J - I < 256) and CharInSet(S[J], ['0'..'9',';']) do Inc(J);
      if (J > N) and (J - I < 256) then
      begin FPending := Copy(S, I, MaxInt); Break; end;
      if (J <= N) and (S[J] = 'm') and (J - I < 256) and ApplySGR(Copy(S, I + 2, J - I - 2)) then
      begin I := J + 1; Continue; end;
      // Unsupported terminal controls remain visible; never execute them or hide log text.
      B.Append(S[I], FStyle); Inc(I);
    end;
    Result := B.Document;
  finally B.Free; end;
end;

function NormalizeStyledLog(const Source: TStyledLog; ShowControls: Boolean): TStyledLog;
var I, SpanIndex: Integer; Ch: Char; Text: string; B: TStyledLogBuilder; Style: TAnsiStyle;
begin
  B := TStyledLogBuilder.Create;
  try
    I := 1; SpanIndex := 0;
    while I <= Length(Source.Text) do
    begin
      while (SpanIndex + 1 < Length(Source.Spans)) and
        (I - 1 >= Source.Spans[SpanIndex].Start + Source.Spans[SpanIndex].Length) do Inc(SpanIndex);
      Style := Source.Spans[SpanIndex].Style; Ch := Source.Text[I]; Text := Ch;
      case Ch of
        #13:
          begin
            Text := '';
            if (I < Length(Source.Text)) and (Source.Text[I+1] = #10) then
            begin if ShowControls then Text := '[CRLF]'; Inc(I); end
            else if ShowControls then Text := '[CR]';
            Text := Text + #13;
          end;
        #10: if ShowControls then Text := '[LF]'#13 else Text := #13;
        #9: if ShowControls then Text := '[TAB]';
        #0..#8,#11,#12,#14..#31,#127: Text := '\x' + IntToHex(Ord(Ch),2);
      end;
      B.Append(Text, Style); Inc(I);
    end;
    Result := B.Document;
  finally B.Free; end;
end;

function SliceStyledLog(const Source: TStyledLog; Start, Count: Integer): TStyledLog;
var B: TStyledLogBuilder;
begin
  B := TStyledLogBuilder.Create;
  try B.AppendRange(Source, Start, Count); Result := B.Document; finally B.Free; end;
end;

end.
