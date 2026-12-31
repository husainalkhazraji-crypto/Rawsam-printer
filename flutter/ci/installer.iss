; مثبّت ويندوز لتطبيق Rawsam Printer
#define AppVersion GetEnv("APP_VERSION")

[Setup]
AppId={{6E2B6E8A-3F7B-4C3E-9C61-7A0B3B2D9F11}
AppName=Rawsam Printer
AppVersion={#AppVersion}
AppPublisher=Rawsam Tattoo
DefaultDirName={autopf}\Rawsam Printer
DefaultGroupName=Rawsam Printer
UninstallDisplayIcon={app}\rawsam_printer.exe
OutputDir=..\dist
OutputBaseFilename=RawsamPrinter-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Rawsam Printer"; Filename: "{app}\rawsam_printer.exe"
Name: "{autodesktop}\Rawsam Printer"; Filename: "{app}\rawsam_printer.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\rawsam_printer.exe"; Description: "{cm:LaunchProgram,Rawsam Printer}"; Flags: nowait postinstall skipifsilent
