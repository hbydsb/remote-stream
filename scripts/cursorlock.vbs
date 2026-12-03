' CursorLock launcher - starts the tray-less hotkey helper detached (no console window)
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
Set ws = CreateObject("WScript.Shell")
ws.Run """" & dir & "\CursorLock.exe""", 0, False
