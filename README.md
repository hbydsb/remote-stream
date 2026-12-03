# 远程串流：便携屏看主机

把主机（Windows 11 / RX 9070）的画面，串流到一块 15.6 寸便携屏上。
链路：**主机虚拟屏 → Sunshine（AMF/HEVC）→ Wi-Fi → 安卓盒子 Moonlight → HDMI → 便携屏**。

盒子开机后**自动**恢复串流；主机平时**不准备环境**，只有盒子出现时才按需启动。

---

## 现状（2026-12-01）

| 指标 | 实测值 |
|---|---|
| 分辨率 / 帧率 | 1920×1080 @ 60 |
| 码率 | 22.6 Mbps（客户端请求 29.5） |
| 端到端延迟 | **约 52 ms**（三次 54/50/52） |
| 网络 RTT | 7 ms，抖动 0.9 ms |
| 盒子开机 → 出画面 | 约 65 秒（自动） |
| PC 开机 → 出画面 | 0（什么都不做，等盒子） |
### 鼠标锁定：不会误滑到副屏

串流时主机启动 `CursorLock.exe`，用 `ClipCursor` 把鼠标限制在便携屏那一块；

| 快捷键 | 作用 |
|---|---|
| `Ctrl+Alt+PageDown` | 切到下一块屏（并锁定） |
| `Ctrl+Alt+PageUp` | 切到上一块屏 |
| `Ctrl+Alt+M` | 临时解锁 / 重新锁定 |

按键可在 `cursorlock.cfg` 里改（`Ctrl+Alt+方向键` 常被显卡/多媒体驱动占用，默认改用 PageUp/PageDown）。盒子离线后自动解锁。源码见 `scripts/CursorLock.cs` 与 `scripts/build-cursorlock.ps1`。
### 显示模式：串流时虚拟屏自动成为主屏

盒子连上后，主机把 **虚拟屏切为主显示器**：任务栏、桌面图标、多数新窗口都落到便携屏；
盒子离线 10 分钟后自动回收：切回物理屏、停 Sunshine、移除虚拟屏（下次连接再按需重建）。

实现用 `SetDisplayConfig`（和 Windows 设置页同一个 API）。实测 `ChangeDisplaySettingsEx`
在这块 AMD 驱动上会被忽略：CDS_SET_PRIMARY 返回成功但主屏不变，禁用物理屏也会被拒绝。

---

## 架构

```
┌─────────────── 主机 Windows 11 ───────────────┐
│  usbmmidd 虚拟屏 1920×1080@60                  │
│        │  DXGI 采集                             │
│        ▼                                        │
│  Sunshine ── AMF 硬件编码 / HEVC ──┐            │
│                                    │            │
│  box-autoconnect.ps1（常驻监视）    │            │
│    ├─ 检测盒子上线 → 建虚拟屏       │            │
│    ├─ 启动 Sunshine                 │            │
│    └─ adb 驱动盒子连接              │            │
└────────────────────────────────────┼────────────┘
                                     │ Wi-Fi 5GHz (433 Mbps)
                                      ▼
                            ┌──────────────────┐
                            │ 盒子 X96 Max+U    │
                            │ Moonlight 解码    │
                            │  ── HDMI ──▶ 便携屏│
                            └──────────────────┘
```

---

## 快速开始

### 1. 准备环境

| 组件 | 说明 |
|---|---|
| Sunshine | 便携版，解压到任意目录 |
| usbmmidd | 虚拟显示器驱动（v2） |
| platform-tools | adb |
| Moonlight | 装到安卓盒子（APK） |

### 2. 配置

```powershell
copy scripts\config.example.psd1 scripts\config.psd1
notepad scripts\config.psd1   # 改成你的 IP / 路径
```

### 3. 部署 + 开机自启

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\deploy.ps1 -Dest C:\Tools\remote-stream
```

### 4. 启用虚拟屏（一次性，需管理员）

```
右键 C:\Tools\remote-stream\vdd-on.bat → 以管理员身份运行
```

它会创建虚拟屏并注册 `VDD-OnDemand` 计划任务（之后免 UAC）。

### 日常使用

盒子开机（或打开 Moonlight）→ 等约 1 分钟 → 便携屏出现主机桌面。

---

## 配置项（config.psd1）

| 键 | 说明 |
|---|---|
| `BoxIp` / `BoxPort` | 盒子的局域网地址与 adb 端口 |
| `AdbPath` | adb.exe 路径 |
| `SunshineExe` / `SunshineDir` | Sunshine 可执行文件与工作目录 |
| `VddInstaller` | usbmmidd 的 `deviceinstaller64.exe` |
| `LogDir` / `TempDir` | 日志与 adb 临时目录 |
| `IdleTimeoutMin` | 盒子离线多久后回收 Sunshine + 虚拟屏（默认 10 分钟） |

`config.psd1` 已加入 `.gitignore`，不会提交真实 IP/路径。

---

## 仓库结构

```
remote-stream/
├── README.md
├── docs/
│   ├── 00-方案原文.md       最早的方案文档（历史参考）
│   ├── 01-需求与方案.md     需求怎么长出来、方案怎么淘汰
│   ├── 02-物料选型.md       盒子/线材/充电宝的对比与决策
│   ├── 03-软件实现.md       Sunshine、虚拟屏、ADB 自动化的实现
│   ├── 04-运维手册.md       日常运维、故障处理、卸载
│   └── 05-复盘.md           时间线、ADR、踩坑、指标
└── scripts/
    ├── box-autoconnect.ps1  主逻辑：状态机 + 自动连接
    ├── vdd-startup.ps1      虚拟屏开关 + 分辨率
    ├── check-status.ps1     一键体检
    ├── box-autoconnect.vbs  隐藏启动
    ├── vdd-on.bat           一次性：建屏 + 注册免 UAC 任务
    ├── clock.html           延迟测量用的毫秒时钟
    ├── config.example.psd1  配置模板
    ├── deploy.ps1           部署到运行目录 + 注册自启
    └── push.ps1             用 .env 里的 token 推送到 GitHub
```

---

## 开源与推送

1. 在 GitHub 创建空仓库（不要初始化 README）
2. 复制凭据模板并填写：

```powershell
copy .env.example .env
notepad .env
```

> **注意**：`GITHUB_TOKEN` 必须是 **Personal Access Token**（勾选 `repo` 权限），
> 不是账号登录密码——GitHub 自 2021-08 起已不接受密码做 git 操作。

3. 推送：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\push.ps1
```

脚本会用 token 推送，然后把 `origin` 重写为不含 token 的干净地址。

> 如果 `github.com:443` 直连超时（国内常见），脚本会自动读取 Windows 系统代理并使用。

---

## 关键依赖

| 组件 | 版本 / 说明 |
|---|---|
| Sunshine | 2026.914 便携版 |
| usbmmidd | v2（虚拟显示器） |
| Moonlight | v12.2（盒子 `com.limelight`） |
| ADB | platform-tools 37.0.3 |
| 盒子 | X96 Max+ Ultra（S905X4 / Android 11 / 4G+32G） |

## 已知限制

- 盒子是 32 位 Android（armeabi-v7a），Moonlight 用通用 APK
- 虚拟屏创建需要管理员权限 → 依赖预注册的 `VDD-OnDemand` 任务
- 盒子端没有开机自启 App 的权限，靠主机 adb 驱动
- 外网串流不做（VPS 只有 3 Mbps）

## License

MIT
