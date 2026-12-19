#define MyAppName "B.S.I.D.E."
#define MyAppVersion "1.0.0"
#define MyAppPublisher "B.S.I.D.E."
#define MyAppExeName "mi_musica_app.exe"

[Setup]
; Identificador fijo para que futuras actualizaciones sobrescriban la misma entrada en Windows
AppId={{8F4C2A1E-9B3D-4E7A-A1C5-6D2E8F904B12}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
; Instala en %LOCALAPPDATA%\Programs\B.S.I.D.E. sin pedir permisos de administrador
PrivilegesRequired=lowest
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
; Icono en el instalador y en "Aplicaciones instaladas" de Windows
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
; Cierra la app automáticamente si está abierta al actualizar o desinstalar
CloseApplications=yes
CloseApplicationsFilter=*.exe
; Salida del instalador
OutputDir=Output
OutputBaseFilename=BSIDE_Setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
; Empaqueta el ejecutable y todas las DLL/carpetas de la build Release de Flutter
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent