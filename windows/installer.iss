; Inno-Setup-Skript für den Windows-Installer (ohne Adminrechte, Installation pro Benutzer).
; Aufruf: iscc /DAppVersion=1.0.0 windows\installer.iss

#define AppName "Finanztool"
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{8C5B0F3E-6B0A-4C1E-9D8E-3F2A7B9C1D42}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Privat
DefaultDirName={localappdata}\Programs\Finanztool
DefaultGroupName=Finanztool
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build\installer
OutputBaseFilename=Finanztool-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
UninstallDisplayIcon={app}\finanztool.exe
CloseApplications=yes

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Finanztool"; Filename: "{app}\finanztool.exe"
Name: "{autodesktop}\Finanztool"; Filename: "{app}\finanztool.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\finanztool.exe"; Description: "{cm:LaunchProgram,Finanztool}"; Flags: nowait postinstall skipifsilent
