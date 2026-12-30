; Inno Setup 6 script for CatchMoon_Study (Windows x64)

[Setup]
AppId={{C4F7A2D1-9E8B-4F35-A7C2-6D1E9B0C5A42}
AppName=CatchMoon_Study
AppVersion=1.1.1
AppVerName=CatchMoon_Study 1.1.1
AppPublisher=CatchMoon
AppPublisherURL=https://github.com/jiuxiaoyunwai1/CatchMoon
AppSupportURL=https://github.com/jiuxiaoyunwai1/CatchMoon
AppUpdatesURL=https://github.com/jiuxiaoyunwai1/CatchMoon/releases
DefaultDirName=D:\Program Files\CatchMoon
DefaultGroupName=CatchMoon_Study
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\Resources\AppIcon.ico
UninstallDisplayIcon={app}\CatchMoon_Study.exe
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
OutputDir=..\..\build\windows-x64
OutputBaseFilename=CatchMoon_Study-Windows-x64-Setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务:"

[Files]
Source: "..\..\build\windows-x64\app\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\CatchMoon_Study"; Filename: "{app}\CatchMoon_Study.exe"
Name: "{autodesktop}\CatchMoon_Study"; Filename: "{app}\CatchMoon_Study.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\CatchMoon_Study.exe"; Description: "启动 CatchMoon_Study"; Flags: nowait postinstall skipifsilent
