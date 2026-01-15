unit EsptoolDownloader;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Zip, System.JSON,
  System.Types, System.Net.HttpClient, System.Net.URLClient, Winapi.Windows;

type
  TDownloadProgressEvent = procedure(Sender: TObject; AWorkCount, AWorkCountMax: Int64) of object;
  TDownloadLogEvent = procedure(Sender: TObject; const Msg: string) of object;
  TDownloadCompleteEvent = procedure(Sender: TObject; Success: Boolean; const EsptoolPath, ErrorMsg: string) of object;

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
    function GetLatestReleaseUrl: string;
    function DownloadFile(const Url, DestPath: string): Boolean;
    function ExtractZip(const ZipPath, DestPath: string): Boolean;
    function FindEsptoolExe(const SearchPath: string): string;
    function ConvertToMirrorUrl(const Url: string): string;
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

function CheckEsptoolExists(const AppPath: string): string;
var
  SearchPath, FoundPath, SubDir, TestPath: string;
  Dirs: TStringDynArray;
  i: Integer;
  PathParts: TArray<string>;
begin
  Result := '';
  TestPath := IncludeTrailingPathDelimiter(AppPath) + 'esptool.exe';
  if FileExists(TestPath) then Exit(TestPath);
  
  SearchPath := IncludeTrailingPathDelimiter(AppPath) + ESPTOOL_FOLDER;
  if DirectoryExists(SearchPath) then
  begin
    TestPath := IncludeTrailingPathDelimiter(SearchPath) + 'esptool.exe';
    if FileExists(TestPath) then Exit(TestPath);
    try
      Dirs := TDirectory.GetDirectories(SearchPath);
      for i := 0 to High(Dirs) do
      begin
        FoundPath := IncludeTrailingPathDelimiter(Dirs[i]) + 'esptool.exe';
        if FileExists(FoundPath) then Exit(FoundPath);
      end;
    except end;
  end;
  
  FoundPath := GetEnvironmentVariable('PATH');
  PathParts := FoundPath.Split([';']);
  for i := 0 to High(PathParts) do
  begin
    SubDir := PathParts[i];
    if SubDir <> '' then
    begin
      TestPath := IncludeTrailingPathDelimiter(SubDir) + 'esptool.exe';
      if FileExists(TestPath) then Exit(TestPath);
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
  i: Integer;
begin
  Result := '';
  if not FileExists(EsptoolPath) then Exit;
  
  SA.nLength := SizeOf(TSecurityAttributes);
  SA.bInheritHandle := True;
  SA.lpSecurityDescriptor := nil;
  if not CreatePipe(hReadPipe, hWritePipe, @SA, 0) then Exit;
  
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
      for i := 0 to High(Lines) do
      begin
        Line := Lines[i];
        if Pos('esptool', LowerCase(Line)) > 0 then
        begin
          Parts := Line.Split([' ']);
          if Length(Parts) >= 2 then Result := Parts[1];
          Break;
        end;
      end;
      WaitForSingleObject(PI.hProcess, 5000);
      CloseHandle(PI.hProcess);
      CloseHandle(PI.hThread);
    end;
  finally
    CloseHandle(hReadPipe);
    if hWritePipe <> 0 then CloseHandle(hWritePipe);
  end;
end;

{ TEsptoolDownloader }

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

function TEsptoolDownloader.GetLatestReleaseUrl: string;
var
  Http: THTTPClient;
  Response: IHTTPResponse;
  JsonObj, AssetObj: TJSONObject;
  AssetsArr: TJSONArray;
  i: Integer;
  AssetName, DownloadUrl, TagName: string;
begin
  Result := '';
  DoLog('Getting latest version...');
  
  Http := THTTPClient.Create;
  try
    Http.UserAgent := 'ESP-Flash-Tool/1.0';
    Http.ConnectionTimeout := 30000;
    Http.ResponseTimeout := 60000;
    
    try
      Response := Http.Get(ESPTOOL_GITHUB_API);
      if Response.StatusCode = 200 then
      begin
        JsonObj := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
        if Assigned(JsonObj) then
        try
          TagName := JsonObj.GetValue<string>('tag_name', '');
          DoLog('Latest: ' + TagName);
          
          AssetsArr := JsonObj.GetValue<TJSONArray>('assets');
          if Assigned(AssetsArr) then
          begin
            for i := 0 to AssetsArr.Count - 1 do
            begin
              AssetObj := AssetsArr.Items[i] as TJSONObject;
              AssetName := AssetObj.GetValue<string>('name', '');
              if (Pos('win', LowerCase(AssetName)) > 0) and 
                 (Pos('64', AssetName) > 0) and
                 (Pos('.zip', LowerCase(AssetName)) > 0) then
              begin
                DownloadUrl := AssetObj.GetValue<string>('browser_download_url', '');
                DoLog('Found: ' + AssetName);
                Result := DownloadUrl;
                Break;
              end;
            end;
            
            if Result = '' then
              for i := 0 to AssetsArr.Count - 1 do
              begin
                AssetObj := AssetsArr.Items[i] as TJSONObject;
                AssetName := AssetObj.GetValue<string>('name', '');
                if (Pos('win', LowerCase(AssetName)) > 0) and (Pos('.zip', LowerCase(AssetName)) > 0) then
                begin
                  DownloadUrl := AssetObj.GetValue<string>('browser_download_url', '');
                  DoLog('Found: ' + AssetName);
                  Result := DownloadUrl;
                  Break;
                end;
              end;
          end;
        finally
          JsonObj.Free;
        end;
      end
      else
        DoLog('HTTP Error: ' + IntToStr(Response.StatusCode));
    except
      on E: Exception do
        DoLog('Error: ' + E.Message);
    end;
  finally
    Http.Free;
  end;
end;

function TEsptoolDownloader.ConvertToMirrorUrl(const Url: string): string;
begin
  // 使用 GitHub 镜像加速
  Result := Url;
  if FUseMirror and (Pos('https://github.com/', Url) = 1) then
  begin
    // 使用 kkgithub 镜像 (国内可用)
    Result := StringReplace(Url, 'https://github.com/', 'https://kkgithub.com/', []);
  end;
end;

function TEsptoolDownloader.DownloadFile(const Url, DestPath: string): Boolean;
var
  Http: THTTPClient;
  Response: IHTTPResponse;
  FileStream: TFileStream;
  DestDir: string;
begin
  Result := False;
  DoLog('Downloading...');
  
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
      
      FileStream := TFileStream.Create(DestPath, fmCreate);
      try
        Response := Http.Get(Url, FileStream);
        if Response.StatusCode = 200 then
        begin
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
  i: Integer;
begin
  Result := '';
  TestPath := IncludeTrailingPathDelimiter(SearchPath) + 'esptool.exe';
  if FileExists(TestPath) then Exit(TestPath);
  try
    Dirs := TDirectory.GetDirectories(SearchPath);
    for i := 0 to High(Dirs) do
    begin
      SubPath := Dirs[i];
      TestPath := IncludeTrailingPathDelimiter(SubPath) + 'esptool.exe';
      if FileExists(TestPath) then Exit(TestPath);
      Result := FindEsptoolExe(SubPath);
      if Result <> '' then Exit;
    end;
  except end;
end;

procedure TEsptoolDownloader.Execute;
var
  DownloadUrl, ActualUrl, ZipPath, ExtractPath, Version: string;
begin
  FSuccess := False;
  FEsptoolPath := '';
  FErrorMsg := '';
  
  try
    DoLog('========================================');
    DoLog('Starting esptool download');
    if FUseMirror then
      DoLog('Using mirror for faster download...');
    DoLog('========================================');
    
    DownloadUrl := GetLatestReleaseUrl;
    if DownloadUrl = '' then
    begin
      FErrorMsg := 'Cannot get download URL';
      DoLog(FErrorMsg);
      Synchronize(SyncComplete);
      Exit;
    end;
    
    // 转换为镜像地址（如果启用）
    ActualUrl := ConvertToMirrorUrl(DownloadUrl);
    if ActualUrl <> DownloadUrl then
      DoLog('Mirror: ' + ActualUrl);
    
    ZipPath := IncludeTrailingPathDelimiter(FAppPath) + 'esptool_download.zip';
    if not DownloadFile(ActualUrl, ZipPath) then
    begin
      FErrorMsg := 'Download failed';
      DoLog(FErrorMsg);
      Synchronize(SyncComplete);
      Exit;
    end;
    
    ExtractPath := IncludeTrailingPathDelimiter(FAppPath) + ESPTOOL_FOLDER;
    if DirectoryExists(ExtractPath) then
      TDirectory.Delete(ExtractPath, True);
    
    if not ExtractZip(ZipPath, ExtractPath) then
    begin
      FErrorMsg := 'Extract failed';
      DoLog(FErrorMsg);
      System.SysUtils.DeleteFile(ZipPath);
      Synchronize(SyncComplete);
      Exit;
    end;
    System.SysUtils.DeleteFile(ZipPath);
    
    FEsptoolPath := FindEsptoolExe(ExtractPath);
    if FEsptoolPath = '' then
    begin
      FErrorMsg := 'esptool.exe not found';
      DoLog(FErrorMsg);
      Synchronize(SyncComplete);
      Exit;
    end;
    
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
