# 编译与验证

项目使用 Delphi/VCL。编译脚本自动寻找本机最新的 `dcc32`，调用 MSBuild 完整重编译。
编译前会关闭本项目输出目录中正在运行的旧程序，仅按完整可执行文件路径匹配。

## 常用命令

Release 编译：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_delphi.ps1
```

Release 编译并运行回归检查：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_delphi.ps1 -RunTests
```

Debug 编译：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_delphi.ps1 -Config Debug -RunTests
```

也可使用批处理入口 `tools\build_delphi.bat -RunTests`。指定编译器时使用 `-CompilerRoot`。

## 验证范围

- `tests/FirmwareAnalyzerTests.dpr` 检查芯片 ID、ESP8266 DRAM/IRAM 首段、镜像 XOR 校验和、截断及异常长度、分区表、带/不带前导填充的合并固件、手动地址保留和地址溢出。
- `tests/FirmwareUITests.dpr` 加载实际 DFM，检查自动/手动地址联动、失效文件、Flash 参数保留、中英文切换、擦除模式和新增控件边界。测试不执行烧录，不读写用户配置，也不连接串口或下载工具。
- `tests/SerialWorkbenchTests.dpr` 覆盖逐字节及任意两段拆包、多编码字符、连续空行、HEX/混合稳定分行、通用分帧、Modbus CRC、JSONL 与旧 BIN、命令序列化和定时器边界；还检查 ANSI 样式区间、颜色复位、异常 UTF-8、随机二进制噪声以及跨包恢复。
- `tests/SerialUITests.dpr` 实例化原生串口工作台，检查 RichEdit 文本、颜色、背景、文字样式及像素行距、暂停继续计数和录制、过滤恢复、异常字节后的连续刷新、回放禁止发送、命令持久化和 Windows INI 中文兼容性。只写测试目录，不连接真实串口。
- 测试编译时开启范围与整数溢出检查；测试可执行文件和 DCU 输出到 `Win32/Tests`，不覆盖发布版单元。
- 回归检查不替代实际 ESP 设备的烧录和启动验证，也不替代真实串口的热拔插、流控、DTR/RTS 和长时间高速收发测试。窗口导出接口在当前环境返回不完整内容，不能据此声称已完成真实桌面外观验收。

## 环境说明

编译器搜索位置包括 `Y:\Studio\*`、`C:\Program Files (x86)\Embarcadero\Studio\*` 和 `C:\Program Files\Embarcadero\Studio\*`。
如所选 RAD Studio 缺少用户级 `EnvOptions.proj`，脚本会在 `%APPDATA%\Embarcadero\BDS\<版本>\` 创建最小配置。

一次只运行一个编译任务，避免资源文件冲突。脚本含中文，使用 UTF-8 BOM 编码，以兼容 Windows PowerShell 5.1。

## 发布包

编译并通过测试后，可按白名单打包：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\package_release.ps1 -Version 1.0.0
```

输出位于 `dist/`，包括 Windows x86 ZIP 与 `SHA256SUMS-v1.0.0.txt`。脚本只复制程序、文档、许可证及首页图标，不递归复制应用运行目录，也不覆盖已经存在的版本。发布包不包含 esptool，需由使用者另行下载或指定。
