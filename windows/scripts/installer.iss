; Inno Setup 6 script for CatchMoon的自习室 (Windows x64)

[Setup]
AppId={{B8C2E6F4-4A71-4D89-9E55-C1A7C47C4D01}
AppName=CatchMoon的自习室
AppVersion=1.1.0
AppVerName=CatchMoon的自习室 1.1.0
AppPublisher=CatchMoon
AppPublisherURL=https://github.com/jiuxiaoyunwai1/CatchMoon
AppSupportURL=https://github.com/jiuxiaoyunwai1/CatchMoon
AppUpdatesURL=https://github.com/jiuxiaoyunwai1/CatchMoon/releases
DefaultDirName={autopf}\CatchMoon的自习室
DefaultGroupName=CatchMoon的自习室
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\Resources\AppIcon.ico
UninstallDisplayIcon={app}\CatchMoon的自习室.exe
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
OutputDir=..\..\build\windows-x64
OutputBaseFilename=CatchMoon-Windows-x64-Setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务:"

[Files]
Source: "..\..\build\windows-x64\app\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\CatchMoon的自习室"; Filename: "{app}\CatchMoon的自习室.exe"
Name: "{autodesktop}\CatchMoon的自习室"; Filename: "{app}\CatchMoon的自习室.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\CatchMoon的自习室.exe"; Description: "启动 CatchMoon的自习室"; Flags: nowait postinstall skipifsilent
