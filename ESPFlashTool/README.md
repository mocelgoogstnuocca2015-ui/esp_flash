# ESP Flash Tool - 乐鑫芯片刷机工具

一个漂亮、易用、人性化的乐鑫ESP系列芯片刷机工具，使用Delphi开发。

## 功能特点

### 支持的芯片
- ESP8266
- ESP32
- ESP32-S2
- ESP32-S3
- ESP32-C2
- ESP32-C3
- ESP32-C5
- ESP32-C6
- ESP32-H2
- ESP32-P4
- 自动检测

### 主要功能
- 自动检测串口设备
- 支持多种波特率（115200 ~ 1500000）
- 支持多种Flash模式（QIO/QOUT/DIO/DOUT）
- 支持多种Flash大小（1MB ~ 16MB，或自动检测）
- 支持多种Flash频率（20MHz ~ 80MHz）
- 固件烧录
- Flash擦除
- 写入验证
- 压缩传输
- 详细日志输出（带颜色区分）
- 日志保存功能
- 进度显示
- 配置自动保存

### 界面特点
- 现代化UI设计
- 中文界面
- 实时进度显示
- 彩色日志输出
- 无DOS窗口弹出

## 使用方法

### 首次使用（傻瓜式）
1. 运行 ESP Flash Tool
2. 程序会自动检测 esptool，如果未安装会提示自动下载
3. 点击"是"自动从GitHub下载最新版esptool
4. 下载完成后即可使用

### 刷机步骤
1. 选择芯片类型（或使用自动检测）
2. 选择串口
3. 选择波特率（推荐460800）
4. 选择固件文件
5. 设置烧录地址（默认0x0）
6. 点击"开始刷机"

### esptool 管理
- 程序启动时自动检测本地esptool
- 检测顺序：程序目录 → esptool子目录 → 系统PATH
- 点击"↓"按钮可随时下载/更新esptool
- 也可手动指定esptool路径

### 常用烧录地址
| 芯片类型 | Bootloader | Partition Table | App |
|---------|------------|-----------------|-----|
| ESP32   | 0x1000     | 0x8000          | 0x10000 |
| ESP32-S2| 0x1000     | 0x8000          | 0x10000 |
| ESP32-S3| 0x0        | 0x8000          | 0x10000 |
| ESP32-C3| 0x0        | 0x8000          | 0x10000 |
| ESP8266 | 0x0        | -               | 0x0 |

## 编译说明

### 环境要求
- Delphi 10.x 或更高版本
- VCL框架

### 编译步骤
1. 打开 ESPFlashTool.dpr
2. 编译运行

## 文件结构
```
ESPFlashTool/
├── ESPFlashTool.dpr      # 项目文件
├── MainForm.pas          # 主窗体单元
├── MainForm.dfm          # 主窗体设计文件
├── ESPFlasher.pas        # 刷机核心逻辑
├── SerialPortUtils.pas   # 串口工具
├── EsptoolDownloader.pas # esptool自动下载模块
├── esptool/              # esptool安装目录（自动创建）
└── README.md             # 说明文档
```

## 日志级别
- 黑色：普通信息
- 蓝色：提示信息
- 黄色：警告信息
- 红色：错误信息
- 绿色：成功信息
- 灰色：调试信息

## 注意事项
1. 刷机前请确保设备已正确连接
2. 某些设备需要手动进入下载模式（按住BOOT键再按RST键）
3. 擦除Flash操作不可恢复，请谨慎使用
4. 建议使用USB 2.0端口以获得更好的兼容性

## License
MIT License
