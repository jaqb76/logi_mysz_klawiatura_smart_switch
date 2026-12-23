p = Replace(WScript.ScriptFullName, ".vbs", ".ps1")
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -File """ & p & """", 0
