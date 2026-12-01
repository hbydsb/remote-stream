@{
    # 盒子（Android TV box）的局域网地址
    BoxIp       = '192.168.1.11'
    BoxPort     = 5555

    # 工具路径（按你的实际安装位置修改）
    AdbPath     = 'C:\Tools\remote-stream\platform-tools\adb.exe'
    SunshineExe = 'C:\Tools\remote-stream\sunshine\Sunshine\sunshine.exe'
    SunshineDir = 'C:\Tools\remote-stream\sunshine\Sunshine'
    VddInstaller = 'C:\Tools\remote-stream\usbmmidd\usbmmidd_v2\deviceinstaller64.exe'

    # 日志与临时目录
    LogDir      = 'C:\Tools\remote-stream\logs'
    TempDir     = 'C:\Tools\remote-stream\tmp'

    # 盒子离线多久后停止 Sunshine（分钟）
    IdleTimeoutMin = 10
}
