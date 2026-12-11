# logi-light

macOS 上让罗技 LIGHTSYNC 鼠标的灯光跟随屏幕：**屏幕熄灭时自动关灯，屏幕点亮后恢复原来的灯效**。

不需要安装 G HUB 或任何罗技软件，直接通过 HID++ 2.0 协议和鼠标通信。

已测试设备：G102 LIGHTSYNC（有线，PID `0xC09D`）。其他支持 HID++ `0x8071`（RGB Effects）功能的有线罗技设备理论上也可以用。

## 原理

后台程序监听 macOS 的屏幕熄灭/点亮通知（`NSWorkspace.screensDidSleepNotification` / `screensDidWakeNotification`）：

- **熄屏**：通过 `0x8071` 的 ManageSWControl 接管灯光控制，再把灯效设为 0（关闭）
- **亮屏**：把控制权交还给鼠标，鼠标会重新加载板载配置里保存的灯效

所以不需要记录原来是什么灯效，以后换灯效也不受影响。

### 锁屏时怎么办

鼠标的 HID++ 接口在系统里被识别为键盘类设备。**锁屏时 macOS 会拒绝程序访问键盘类设备**（`SetReport failed: 0xe00002e2`），所以「锁屏后按 Esc 黑屏」这种情况下走 HID 发不出命令。

这时程序会自动改走 USB 层：把同样的 HID++ 报文作为 USB 控制传输（HID `SET_REPORT`）直接发到鼠标，不经过 HID 层，因此不受锁屏限制。USB 路径只管发、不读回复，需要的设备型号、USB 接口号和 `0x8071` 的功能编号都是在解锁状态下通过 HID 自动探测并保存的（`defaults read local.logi-light usbTarget`）。

日志里会标明每次用的是哪条路径：`ok (hid)` 或 `ok (usb, hid refused: ...)`。

## 安装

需要 Xcode Command Line Tools（提供 `swiftc`）。

```bash
./install.sh
```

安装脚本会：

1. 编译并打包成 `~/Applications/LogiLight.app`（无界面）
2. 注册 LaunchAgent `local.logi-light`，登录后自动启动、崩溃自动重启

安装后系统会弹出 **「输入监控」** 授权请求，需要在「系统设置 → 隐私与安全性 → 输入监控」里打开 LogiLight。这是因为鼠标的 HID++ 接口在系统里被识别为键盘类设备，不授权就无法打开。授权后重启一下服务：

```bash
launchctl kickstart -k "gui/$(id -u)/local.logi-light"
```

> 程序是 ad-hoc 签名的，每次重新编译签名都会变，旧授权会失效。`install.sh` 会自动清除旧授权记录，重装后按弹窗重新授权即可。

## 使用

日常不需要做任何事。测试：

```bash
pmset displaysleepnow   # 让屏幕熄灭，灯应该随之关闭；动一下鼠标唤醒，灯恢复
```

日志：`~/Library/Logs/logi-light.log`

手动开关灯：

```bash
~/Applications/LogiLight.app/Contents/MacOS/logi-light off
~/Applications/LogiLight.app/Contents/MacOS/logi-light on
```

## 卸载

```bash
./uninstall.sh
```

## 文件

| 文件 | 说明 |
|---|---|
| `HIDPP.swift` | 精简的 HID++ 2.0 客户端（IOKit HID） |
| `app/main.swift` | 主程序：后台监听 + `on` / `off` 命令 |
| `usb/usb_control.c` | 锁屏时用的 USB 控制传输（IOKit USB） |
| `install.sh` / `uninstall.sh` | 安装 / 卸载 |
| `probe/main.swift` | 调试工具：列出设备支持的 HID++ 功能和灯效 |
| `raw/main.swift` | 调试工具：发送任意 HID++ 命令，如 `raw 8071 0 ff ff 00` |

调试工具编译方式：`swiftc -O HIDPP.swift probe/main.swift -o build/probe`

## 注意

- 如果同时运行 G HUB，两者可能会抢灯光控制权。
- 只会控制找到的第一个支持 HID++ 长报文的罗技有线设备。
