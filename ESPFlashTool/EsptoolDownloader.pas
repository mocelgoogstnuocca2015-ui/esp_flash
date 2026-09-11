unit EsptoolDownloader;

interface

uses
  System.Classes, System.Generics.Collections, System.IOUtils, System.JSON,
  System.Net.HttpClient, System.Net.URLClient, System.SysUtils, System.Types,
  System.Zip, Winapi.Windows;

type
  TDownloadProgressEvent = procedure(Sender: TObject; AWorkCount, AWorkCountMax: Int64) of object;
  TDownloadLogEvent = procedure(Sender: TObject; const Msg: string) of object;
  TDownloadCompleteEvent = procedure(Sender: TObject; Success: Boolean; const EsptoolPath, ErrorMsg: string) of object;

  TEsptoolReleaseAsset = record
    TagName: string;
    AssetName: string;
    DownloadUrl: string;
    Size: Int64;
  end;

  TEsptoolDownloader = class(TThread)
  private
    FAppPath: string;
    FUseMirror: Boolean;
    FOnProgress: TDownloadProgressEvent;
    FOnLog: TDownloadLogEvent;
    FOnComplete: TDownloadCompleteEvent;
    FWorkCount: Int64;
    FWorkCountMax: Int64;
    FLogMsg: string;
    FSuccess: Boolean;
    FEsptoolPath: string;
    FErrorMsg: string;
    procedure SyncProgress;
    procedure SyncLog;
    procedure SyncComplete;
    procedure DoLog(const Msg: string);
    procedure DoProgress(AWorkCount, AWorkCountMax: Int64);
    procedure HttpReceiveData(const Sender: TObject; AContentLength, AReadCount: Int64; var Abort: Boolean);
    function GetLatestReleaseAsset(out Asset: TEsptoolReleaseAsset): Boolean;
    function BuildDownloadCandidates(const DownloadUrl: string): TArray<string>;
    function DownloadFile(const Url, DestPath: string; ExpectedSize: Int64): Boolean;
    function ExtractZip(const ZipPath, DestPath: string): Boolean;
    function FindEsptoolExe(const SearchPath: string): string;
    function IsValidZipFile(const ZipPath: string): Boolean;
    function GetCacheDir: string;
    function GetCachedZipPath(const AssetName: string): string;
    function PrepareZipForUse(const Asset: TEsptoolReleaseAsset; out ZipPath: string): Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const AppPath: string; UseMirror: Boolean = False);
    property OnProgress: TDownloadProgressEvent read FOnProgress write FOnProgress;
    property OnLog: TDownloadLogEvent read FOnLog write FOnLog;
    property OnComplete: TDownloadCompleteEvent read FOnComplete write FOnComplete;
  end;

function CheckEsptoolExists(const AppPath: string): string;
function GetEsptoolVersion(const EsptoolPath: string): string;

const
  ESPTOOL_FOLDER = 'esptool';

implementation

const
  ESPTOOL_GITHUB_API = 'https://api.github.com/repos/espressif/esptool/releases/latest';
  GITHUB_FAST_MIRROR = 'https://ghfast.top/';

function CheckEsptoolExists(const AppPath: string): string;
var
  SearchPath, FoundPath, SubDir, TestPath: string;
  Dirs: TStringDynArray;
  I: Integer;
  PathParts: TArray<string>;
begin
  Result := '';
  TestPath := IncludeTrailingPathDelimiter(AppPath) + 'esptool.exe';
  if FileExists(TestPath) then
    Exit(TestPath);

  SearchPath := IncludeTrailingPathDelimiter(AppPath) + ESPTOOL_FOLDER;
  if DirectoryExists(SearchPath) then
  begin
    TestPath := IncludeTrailingPathDelimiter(SearchPath) + 'esptool.exe';
    if FileExists(TestPath) then
      Exit(TestPath);

    try
      Dirs := TDirectory.GetDirectories(SearchPath);
      for I := 0 to High(Dirs) do
      begin
        FoundPath := IncludeTrailingPathDelimiter(Dirs[I]) + 'esptool.exe';
        if FileExists(FoundPath) then
          Exit(FoundPath);
      end;
    except
    end;
  end;

  FoundPath := GetEnvironmentVariable('PATH');
  PathParts := FoundPath.Split([';']);
  for I := 0 to High(PathParts) do
  begin
    SubDir := PathParts[I];
    if SubDir <> '' then
    begin
      TestPath := IncludeTrailingPathDelimiter(SubDir) + 'esptool.exe';
      if FileExists(TestPath) then
        Exit(TestPath);
    end;
  end;
end;

function GetEsptoolVersion(const EsptoolPath: string): string;
var
  SA: TSecurityAttributes;
  SI: TStartupInfo;
  PI: TProcessInformation;
  hReadPipe, hWritePipe: THandle;
  Buffer: array[0..1023] of AnsiChar;
  BytesRead: DWORD;
  Output, Line, Cmd: string;
  Lines, Parts: TArray<string>;
  I: Integer;
begin
  Result := '';
  if not FileExists(EsptoolPath) then
    Exit;

  SA.nLength := SizeOf(TSecurityAttributes);
  SA.bInheritHandle := True;
  SA.lpSecurityDescriptor := nil;
  if not CreatePipe(hReadPipe, hWritePipe, @SA, 0) then
    Exit;

  try
    SetHandleInformation(hReadPipe, HANDLE_FLAG_INHERIT, 0);
    ZeroMemory(@SI, SizeOf(TStartupInfo));
    SI.cb := SizeOf(TStartupInfo);
    SI.dwFlags := STARTF_USESHOWWINDOW or STARTF_USESTDHANDLES;
    SI.wShowWindow := SW_HIDE;
    SI.hStdOutput := hWritePipe;
    SI.hStdError := hWritePipe;
    ZeroMemory(@PI, SizeOf(TProcessInformation));
    Cmd := '"' + EsptoolPath + '" version';

    if CreateProcess(nil, PChar(Cmd), nil, nil, True, CREATE_NO_WINDOW, nil, nil, SI, PI) then
    begin
      CloseHandle(hWritePipe);
      hWritePipe := 0;
      Output := '';
      while ReadFile(hReadPipe, Buffer, SizeOf(Buffer) - 1, BytesRead, nil) and (BytesRead > 0) do
      begin
        Buffer[BytesRead] := #0;
        Output := Output + string(AnsiString(Buffer));
      end;

      Lines := Output.Split([#13, #10]);
      for I := 0 to High(Lines) do
      begin
        Line := Lines[I];
        if Pos('esptool', LowerCase(Line)) > 0 then
        begin
          Parts := Line.Split([' ']);
          if Length(Parts) >= 2 then
            Result := Parts[1];
          Break;
        end;
      end;

      WaitForSingleObject(PI.hProcess, 5000);
      CloseHandle(PI.hProcess);
      CloseHandle(PI.hThread);
    end;
  finally
    CloseHandle(hReadPipe);
    if hWritePipe <> 0 then
      CloseHandle(hWritePipe);
  end;
end;

constructor TEsptoolDownloader.Create(const AppPath: string; UseMirror: Boolean = False);
begin
  inherited Create(True);
  FreeOnTerminate := True;
  FAppPath := AppPath;
  FUseMirror := UseMirror;
  FWorkCount := 0;
  FWorkCountMax := 0;
end;

procedure TEsptoolDownloader.SyncProgress;
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, FWorkCount, FWorkCountMax);
end;

procedure TEsptoolDownloader.SyncLog;
begin
  if Assigned(FOnLog) then
    FOnLog(Self, FLogMsg);
end;

procedure TEsptoolDownloader.SyncComplete;
begin
  if Assigned(FOnComplete) then
    FOnComplete(Self, FSuccess, FEsptoolPath, FErrorMsg);
end;

procedure TEsptoolDownloader.DoLog(const Msg: string);
begin
  FLogMsg := Msg;
  Synchronize(SyncLog);
end;

procedure TEsptoolDownloader.DoProgress(AWorkCount, AWorkCountMax: Int64);
begin
  FWorkCount := AWorkCount;
  FWorkCountMax := AWorkCountMax;
  Synchronize(SyncProgress);
end;

procedure TEsptoolDownloader.HttpReceiveData(const Sender: TObject; AContentLength, AReadCount: Int64; var Abort: Boolean);
begin
  DoProgress(AReadCount, AContentLength);
end;

function TEsptoolDownloader.GetLatestReleaseAsset(out Asset: TEsptoolReleaseAsset): Boolean;
var
  Http: THTTPClient;
  Response: IHTTPResponse;
  JsonObj, AssetObj: TJSONObject;
  AssetsArr: TJSONArray;
  I: Integer;
  AssetName: string;
begin
  Result := False;
  Asset.TagName := '';
  Asset.AssetName := '';
  Asset.DownloadUrl := '';
  Asset.Size := 0;

  DoLog('Getting latest version...');

  Http := THTTPClient.Create;
  try
    Http.UserAgent := 'ESP-Flash-Tool/1.0';
    Http.ConnectionTimeout := 30000;
    Http.ResponseTimeout := 60000;

    try
      Response := Http.Get(ESPTOOL_GITHUB_API);
      if Response.StatusCode <> 200 then
      begin
        DoLog('HTTP Error: ' + IntToStr(Response.StatusCode));
        Exit;
      end;

      JsonObj := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
      if not Assigned(JsonObj) then
      begin
        DoLog('Invalid release JSON');
        Exit;
      end;

      try
        Asset.TagName := JsonObj.GetValue<string>('tag_name', '');
        DoLog('Latest: ' + Asset.TagName);

        AssetsArr := JsonObj.GetValue<TJSONArray>('assets');
        if not Assigned(AssetsArr) then
          Exit;

        for I := 0 to AssetsArr.Count - 1 do
        begin
          AssetObj := AssetsArr.Items[I] as TJSONObject;
          AssetName := AssetObj.GetValue<string>('name', '');
          if (Pos('windows', LowerCase(AssetName)) > 0) and
             (Pos('amd64', LowerCase(AssetName)) > 0) and
             (Pos('.zip', LowerCase(AssetName)) > 0) then
          begin
            Asset.AssetName := AssetName;
            Asset.DownloadUrl := AssetObj.GetValue<string>('browser_download_url', '');
            Asset.Size := AssetObj.GetValue<Int64>('size', 0);
            DoLog('Found: ' + Asset.AssetName);
            Result := Asset.DownloadUrl <> '';
            Exit;
          end;
        end;

        for I := 0 to AssetsArr.Count - 1 do
        begin
          AssetObj := AssetsArr.Items[I] as TJSONObject;
          AssetName := AssetObj.GetValue<string>('name', '');
          if (Pos('win', LowerCase(AssetName)) > 0) and (Pos('.zip', LowerCase(AssetName)) > 0) then
          begin
            Asset.AssetName := AssetName;
            Asset.DownloadUrl := AssetObj.GetValue<string>('browser_download_url', '');
            Asset.Size := AssetObj.GetValue<Int64>('size', 0);
            DoLog('Found: ' + Asset.AssetName);
            Result := Asset.DownloadUrl <> '';
            Exit;
          end;
        end;
      finally
        JsonObj.Free;
      end;
    except
      on E: Exception do
        DoLog('Error: ' + E.Message);
    end;
  finally
    Http.Free;
  end;
end;

function TEsptoolDownloader.BuildDownloadCandidates(const DownloadUrl: string): TArray<string>;
var
  Candidates: TList<string>;
begin
  Candidates := TList<string>.Create;
  try
    if FUseMirror then
      Candidates.Add(GITHUB_FAST_MIRROR + DownloadUrl);
    Candidates.Add(DownloadUrl);
    Result := Candidates.ToArray;
  finally
    Candidates.Free;
  end;
end;

function TEsptoolDownloader.DownloadFile(const Url, DestPath: string; ExpectedSize: Int64): Boolean;
var
  Http: THTTPClient;
  Response: IHTTPResponse;
  FileStream: TFileStream;
  DestDir: string;
begin
  Result := False;
  DoProgress(0, 0);
  DoLog('Downloading: ' + Url);

  Http := THTTPClient.Create;
  try
    Http.UserAgent := 'ESP-Flash-Tool/1.0';
    Http.HandleRedirects := True;
    Http.MaxRedirects := 10;
    Http.ConnectionTimeout := 30000;
    Http.ResponseTimeout := 300000;
    Http.OnReceiveData := HttpReceiveData;

    try
      DestDir := ExtractFilePath(DestPath);
      if (DestDir <> '') and not DirectoryExists(DestDir) then
        ForceDirectories(DestDir);

      if FileExists(DestPath) then
        System.SysUtils.DeleteFile(DestPath);

      FileStream := TFileStream.Create(DestPath, fmCreate);
      try
        Response := Http.Get(Url, FileStream);
        if Response.StatusCode = 200 then
        begin
          if (ExpectedSize > 0) and (FileStream.Size <> ExpectedSize) then
          begin
            DoLog(Format('Downloaded size mismatch: expected %s bytes, got %s bytes',
              [FormatFloat('#,##0', ExpectedSize), FormatFloat('#,##0', FileStream.Size)]));
            Exit(False);
          end;

          DoLog('Downloaded: ' + FormatFloat('#,##0', FileStream.Size) + ' bytes');
          Result := FileStream.Size > 0;
        end
        else
          DoLog('HTTP Error: ' + IntToStr(Response.StatusCode));
      finally
        FileStream.Free;
      end;
    except
      on E: Exception do
        DoLog('Download error: ' + E.Message);
    end;
  finally
    Http.Free;
  end;
end;

function TEsptoolDownloader.IsValidZipFile(const ZipPath: string): Boolean;
var
  Zip: TZipFile;
begin
  Result := False;
  if not FileExists(ZipPath) then
    Exit;

  Zip := TZipFile.Create;
  try
    Zip.Open(ZipPath, zmRead);
    Result := Zip.FileCount > 0;
    Zip.Close;
  except
    on E: Exception do
    begin
      DoLog('Invalid zip cache: ' + ExtractFileName(ZipPath) + ' (' + E.Message + ')');
      Result := False;
    end;
  end;
  Zip.Free;
end;

function TEsptoolDownloader.GetCacheDir: string;
begin
  Result := IncludeTrailingPathDelimiter(FAppPath) + 'cache';
end;

function TEsptoolDownloader.GetCachedZipPath(const AssetName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(GetCacheDir) + AssetName;
end;

function TEsptoolDownloader.PrepareZipForUse(const Asset: TEsptoolReleaseAsset; out ZipPath: string): Boolean;
var
  CacheDir: string;
  CacheZipPath: string;
  TempZipPath: string;
  Candidates: TArray<string>;
  Candidate: string;
begin
  ZipPath := '';
  CacheDir := GetCacheDir;
  CacheZipPath := GetCachedZipPath(Asset.AssetName);
  TempZipPath := CacheZipPath + '.part';

  if not DirectoryExists(CacheDir) then
    ForceDirectories(CacheDir);

  if FileExists(CacheZipPath) then
  begin
    if ((Asset.Size <= 0) or (TFile.GetSize(CacheZipPath) = Asset.Size)) and IsValidZipFile(CacheZipPath) then
    begin
      DoLog('Using cached package: ' + ExtractFileName(CacheZipPath));
      ZipPath := CacheZipPath;
      Exit(True);
    end;

    DoLog('Deleting stale cache: ' + ExtractFileName(CacheZipPath));
    System.SysUtils.DeleteFile(CacheZipPath);
  end;

  if FileExists(TempZipPath) then
    System.SysUtils.DeleteFile(TempZipPath);

  Candidates := BuildDownloadCandidates(Asset.DownloadUrl);
  for Candidate in Candidates do
  begin
    if DownloadFile(Candidate, TempZipPath, Asset.Size) and IsValidZipFile(TempZipPath) then
    begin
      if FileExists(CacheZipPath) then
        System.SysUtils.DeleteFile(CacheZipPath);
      TFile.Move(TempZipPath, CacheZipPath);
      ZipPath := CacheZipPath;
      Exit(True);
    end;

    if FileExists(TempZipPath) then
      System.SysUtils.DeleteFile(TempZipPath);
  end;

  Result := False;
end;

function TEsptoolDownloader.ExtractZip(const ZipPath, DestPath: string): Boolean;
var
  Zip: TZipFile;
begin
  Result := False;
  DoLog('Extracting...');
  try
    if not DirectoryExists(DestPath) then
      ForceDirectories(DestPath);

    Zip := TZipFile.Create;
    try
      Zip.Open(ZipPath, zmRead);
      Zip.ExtractAll(DestPath);
      Zip.Close;
      DoLog('Extract done');
      Result := True;
    finally
      Zip.Free;
    end;
  except
    on E: Exception do
      DoLog('Extract error: ' + E.Message);
  end;
end;

function TEsptoolDownloader.FindEsptoolExe(const SearchPath: string): string;
var
  Dirs: TStringDynArray;
  SubPath, TestPath: string;
  I: Integer;
begin
  Result := '';
  TestPath := IncludeTrailingPathDelimiter(SearchPath) + 'esptool.exe';
  if FileExists(TestPath) then
    Exit(TestPath);

  try
    Dirs := TDirectory.GetDirectories(SearchPath);
    for I := 0 to High(Dirs) do
    begin
      SubPath := Dirs[I];
      TestPath := IncludeTrailingPathDelimiter(SubPath) + 'esptool.exe';
      if FileExists(TestPath) then
        Exit(TestPath);
      Result := FindEsptoolExe(SubPath);
      if Result <> '' then
        Exit;
    end;
  except
  end;
end;

procedure TEsptoolDownloader.Execute;
var
  Asset: TEsptoolReleaseAsset;
  ZipPath: string;
  ExtractPath: string;
  TempExtractPath: string;
  BackupExtractPath: string;
  Version: string;
begin
  FSuccess := False;
  FEsptoolPath := '';
  FErrorMsg := '';

  try
    DoLog('========================================');
    DoLog('Starting esptool download');
    if FUseMirror then
      DoLog('Mirror acceleration enabled: ghfast.top -> GitHub fallback');
    DoLog('========================================');

    if not GetLatestReleaseAsset(Asset) then
    begin
      FErrorMsg := 'Cannot get download URL';
      DoLog(FErrorMsg);
      Synchronize(SyncComplete);
      Exit;
    end;

    if not PrepareZipForUse(Asset, ZipPath) then
    begin
      FErrorMsg := 'Download failed';
      DoLog(FErrorMsg);
      Synchronize(SyncComplete);
      Exit;
    end;

    ExtractPath := IncludeTrailingPathDelimiter(FAppPath) + ESPTOOL_FOLDER;
    TempExtractPath := ExtractPath + '.new';
    BackupExtractPath := ExtractPath + '.bak';

    if DirectoryExists(TempExtractPath) then
      TDirectory.Delete(TempExtractPath, True);

    if not ExtractZip(ZipPath, TempExtractPath) then
    begin
      FErrorMsg := 'Extract failed';
      DoLog(FErrorMsg);
      if DirectoryExists(TempExtractPath) then
        TDirectory.Delete(TempExtractPath, True);
      Synchronize(SyncComplete);
      Exit;
    end;

    FEsptoolPath := FindEsptoolExe(TempExtractPath);
    if FEsptoolPath = '' then
    begin
      FErrorMsg := 'esptool.exe not found';
      DoLog(FErrorMsg);
      TDirectory.Delete(TempExtractPath, True);
      Synchronize(SyncComplete);
      Exit;
    end;

    if DirectoryExists(BackupExtractPath) then
      TDirectory.Delete(BackupExtractPath, True);
    if DirectoryExists(ExtractPath) then
      TDirectory.Move(ExtractPath, BackupExtractPath);
    TDirectory.Move(TempExtractPath, ExtractPath);
    if DirectoryExists(BackupExtractPath) then
      TDirectory.Delete(BackupExtractPath, True);

    FEsptoolPath := FindEsptoolExe(ExtractPath);
    DoLog('Path: ' + FEsptoolPath);
    Version := GetEsptoolVersion(FEsptoolPath);
    if Version <> '' then
      DoLog('Version: ' + Version);

    FSuccess := True;
    DoLog('========================================');
    DoLog('esptool installed!');
    DoLog('========================================');
    Synchronize(SyncComplete);
  except
    on E: Exception do
    begin
      FErrorMsg := E.Message;
      DoLog('Error: ' + FErrorMsg);
      Synchronize(SyncComplete);
    end;
  end;
end;

end.
