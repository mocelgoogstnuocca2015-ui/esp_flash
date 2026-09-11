# 第三方来源与许可说明

ESP Flash Tool 自身沿用 MIT 许可证。第三方组件和改编代码保留各自的版权与许可证，不因本项目公开而改变。下列许可正文保留英文原文，以避免翻译改变授权条款。

## esptool

- 作者与来源：[Espressif Systems / esptool](https://github.com/espressif/esptool)。
- 用途：以外部进程方式执行芯片连接、识别、Flash 写入、擦除和校验。
- 许可：[上游 LICENSE](https://github.com/espressif/esptool/blob/master/LICENSE)，包含 GNU GPL v2 许可正文；具体版本与文件的声明以上游为准。
- 本仓库和 Windows 发布包均不包含 esptool 二进制或其源码副本。用户可从官方发布页获取，或在本工具中下载并指定路径；重新分发第三方工具时应遵守其原许可证。

## Rich

- 作者：Will McGugan。
- 来源：[AnsiDecoder 与 SGR_STYLE_MAP](https://github.com/Textualize/rich/blob/main/rich/ansi.py)。
- 改编位置：`ESPFlashTool/AnsiLog.pas`。在 Pascal 中实现 SGR 属性分派，并增加有界跨包缓冲、独立通道样式和文字区间记录；不依赖 Python 运行时，也没有引入 Rich 完整终端功能。
- 许可：MIT。原版权为 `Copyright (c) 2020 Will McGugan`。

## MODBUS-CRC16

- 作者：Tiago Ventura。
- 来源：[MODBUS_CRC16.c](https://github.com/LacobusVentura/MODBUS-CRC16/blob/master/MODBUS_CRC16.c)。
- 改编位置：`ESPFlashTool/ModbusCRC.pas`，用于 RTU 候选帧 CRC16 检查。
- 许可：MIT。原版权为 `Copyright (c) 2019 Tiago Ventura`。

## 改编代码的 MIT 许可原文

以下原文分别适用于上述 Rich 与 MODBUS-CRC16 改编部分，对应作者、年份的版权声明也保留在各源码文件开头。

```text
Copyright (c) 2020 Will McGugan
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
SOFTWARE.
```

## 开发工具与图标

- Delphi / RAD Studio / VCL 属于 Embarcadero 的开发工具与运行库，编译需要相应开发环境及许可；本项目不分发其开发工具安装程序。
- `tools/create_windows_icon.py` 使用 Pillow 处理项目图标，仅重新生成图标时需要。Pillow 的许可见 [官方项目](https://github.com/python-pillow/Pillow)。
- 应用图标为本项目生成并整理的多尺寸图像，提供透明 PNG 源图和 Windows ICO；没有使用 Espressif 官方标志。本说明不代表任何上游对本项目的背书。
