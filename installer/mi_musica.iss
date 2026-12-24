#define MyAppName "B.S.I.D.E."
; Nombre de carpeta sin punto final (Windows recorta los puntos finales en nombres de carpeta)
#define MyAppDirName "B.S.I.D.E"
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#define MyAppPublisher "lavi-devs"
#define MyAppURL "https://github.com/lavi-devs/B.S.I.D.E"
#define MyAppExeName "mi_musica_app.exe"

[Setup]
; Identificador fijo para que futuras actualizaciones sobrescriban la misma entrada en Windows.
; NO cambiar nunca.
AppId={{8F4C2A1E-9B3D-4E7A-A1C5-6D2E8F904B12}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
VersionInfoVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
; Instala en %LOCALAPPDATA%\Programs\B.S.I.D.E sin pedir permisos de administrador
PrivilegesRequired=lowest
DefaultDirName={autopf}\{#MyAppDirName}
DefaultGroupName={#MyAppDirName}
AllowNoIcons=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\LICENSE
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

[CustomMessages]
spanish.FirewallGroup=Sincronización local:
spanish.FirewallTask=Permitir la sincronización con el móvil en el Firewall de Windows (solo redes privadas; pedirá permiso de administrador)
spanish.FirewallFailed=No se crearon las reglas del Firewall de Windows. B.S.I.D.E. funcionará igualmente; si el móvil no encuentra el PC, vuelve a ejecutar el instalador y acepta el permiso de administrador.
spanish.FirewallRemoveFailed=No se pudieron eliminar las reglas del Firewall de B.S.I.D.E. Puedes borrarlas a mano en "Firewall de Windows Defender con seguridad avanzada".
english.FirewallGroup=Local sync:
english.FirewallTask=Allow phone sync through Windows Firewall (private networks only; will ask for administrator permission)
english.FirewallFailed=Windows Firewall rules were not created. B.S.I.D.E. will still work; if your phone cannot find this PC, run the installer again and accept the administrator prompt.
english.FirewallRemoveFailed=B.S.I.D.E. firewall rules could not be removed. You can delete them manually in "Windows Defender Firewall with Advanced Security".
german.FirewallGroup=Lokale Synchronisierung:
german.FirewallTask=Synchronisierung mit dem Handy in der Windows-Firewall erlauben (nur private Netzwerke; fragt nach Administratorrechten)
german.FirewallFailed=Die Windows-Firewall-Regeln wurden nicht erstellt. B.S.I.D.E. funktioniert trotzdem; falls das Handy diesen PC nicht findet, starte das Installationsprogramm erneut und bestätige die Administratorabfrage.
german.FirewallRemoveFailed=Die Firewall-Regeln von B.S.I.D.E. konnten nicht entfernt werden. Du kannst sie unter „Windows Defender Firewall mit erweiterter Sicherheit“ manuell löschen.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
; Marcada por defecto (sin Flags: unchecked). Pide permiso de administrador (UAC) solo para el netsh.
Name: "firewall"; Description: "{cm:FirewallTask}"; GroupDescription: "{cm:FirewallGroup}"

[Files]
; Empaqueta el ejecutable y todas las DLL/carpetas de la build Release de Flutter
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
const
  FwRuleTcp = 'B.S.I.D.E. LAN Sync (TCP 45890)';
  FwRuleUdp = 'B.S.I.D.E. LAN Discovery (UDP 45891)';

function NetshExe: String;
begin
  Result := '"' + ExpandConstant('{sys}\netsh.exe') + '"';
end;

{ netsh devuelve 0 si la regla existe y 1 si no hay coincidencias.
  "show rule" no necesita permisos de administrador. }
function FirewallRuleExists(const RuleName: String): Boolean;
var
  ResultCode: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\netsh.exe'),
    'advfirewall firewall show rule name="' + RuleName + '"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0);
end;

{ Comandos "delete rule" solo para las reglas que existen (si no, netsh
  devolvería 1 y se confundiría con un fallo). Cadena vacía si no hay ninguna. }
function FirewallDeleteCmd: String;
begin
  Result := '';
  if FirewallRuleExists(FwRuleTcp) then
    Result := NetshExe + ' advfirewall firewall delete rule name="' + FwRuleTcp + '"';
  if FirewallRuleExists(FwRuleUdp) then
  begin
    if Result <> '' then
      Result := Result + ' && ';
    Result := Result + NetshExe + ' advfirewall firewall delete rule name="' + FwRuleUdp + '"';
  end;
end;

{ Las dos reglas se enlazan con && para no ocultar el fallo de la primera. }
function FirewallAddCmd(const ExePath: String): String;
begin
  Result :=
    NetshExe + ' advfirewall firewall add rule name="' + FwRuleTcp + '" dir=in action=allow' +
    ' program="' + ExePath + '" protocol=TCP localport=45890' +
    ' remoteip=localsubnet profile=private enable=yes' +
    ' && ' +
    NetshExe + ' advfirewall firewall add rule name="' + FwRuleUdp + '" dir=in action=allow' +
    ' program="' + ExePath + '" protocol=UDP localport=45891' +
    ' remoteip=localsubnet profile=private enable=yes';
end;

{ Ejecuta varios comandos con UNA sola petición UAC.
  cmd /s /c "..." conserva las comillas internas (rutas con espacios o Unicode).
  Devuelve False si el usuario cancela el UAC o algún comando falla. }
function RunElevated(const Commands: String): Boolean;
var
  ResultCode: Integer;
begin
  ResultCode := -1;
  Result := ShellExec('runas', ExpandConstant('{cmd}'), '/s /c "' + Commands + '"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0);
  if not Result then
    Log(Format('Firewall: comando elevado no completado (código %d)', [ResultCode]));
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Cmd, DeleteCmd: String;
begin
  if (CurStep = ssPostInstall) and WizardIsTaskSelected('firewall') then
  begin
    { Borrar antes de crear evita reglas duplicadas al reinstalar o actualizar }
    DeleteCmd := FirewallDeleteCmd;
    Cmd := FirewallAddCmd(ExpandConstant('{app}\{#MyAppExeName}'));
    if DeleteCmd <> '' then
      Cmd := DeleteCmd + ' && ' + Cmd;
    { Si el usuario cancela el UAC o netsh falla, la instalación continúa }
    if not RunElevated(Cmd) then
      SuppressibleMsgBox(CustomMessage('FirewallFailed'), mbInformation, MB_OK, IDOK);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DeleteCmd: String;
begin
  if CurUninstallStep = usUninstall then
  begin
    DeleteCmd := FirewallDeleteCmd;
    { Solo pide UAC si hay reglas que borrar; si se cancela, la desinstalación sigue }
    if (DeleteCmd <> '') and not RunElevated(DeleteCmd) then
      SuppressibleMsgBox(CustomMessage('FirewallRemoveFailed'), mbInformation, MB_OK, IDOK);
  end;
end;
