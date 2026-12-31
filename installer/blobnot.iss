; Inno Setup script for BloBnot.
;
; Packages the program, which is one exe, and optionally the MCP server for AI
; assistants. AppId is the one of 2.x, so this goes on in its place.
;
; Build with:
;   iscc /DAppVersion=3.0.0 installer\blobnot.iss
;
; Expects, relative to the repo root:
;   target\release\blobnot.exe               from `npx tauri build --no-bundle` in app
;   installer\MicrosoftEdgeWebview2Setup.exe  optional, https://go.microsoft.com/fwlink/p/?LinkId=2124703
;   mcp\build\blobnot-mcp.exe                optional, from `npm run build:exe`

#ifndef AppVersion
  #define AppVersion "3.0.0"
#endif

#define AppName "BloBnot"
#define AppPublisher "Andrii Nazarenko"
#define AppUrl "https://github.com/nazarenko87-cloud/BloBnot"
#define AppExe "blobnot.exe"
#define AppOut "..\target\release"
#define WebViewSetup "MicrosoftEdgeWebview2Setup.exe"
#define McpExe "..\mcp\build\blobnot-mcp.exe"

; Whether the MCP server was built is decided here, at compile time — an
; app-only build must not offer a component that would install nothing.
#if FileExists(AddBackslash(SourcePath) + McpExe)
  #define HasMcp
#endif
#if FileExists(AddBackslash(SourcePath) + WebViewSetup)
  #define HasWebViewSetup
#endif

[Setup]
AppId={{8F3C1A72-6D4B-4E19-9C2A-5B7E0D1F4A83}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}/issues
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir=..\dist
OutputBaseFilename=BloBnot-{#AppVersion}-setup
SetupIconFile=..\app\src-tauri\icons\icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Per-user install by default, so no admin prompt is needed.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "ukrainian"; MessagesFile: "compiler:Languages\Ukrainian.isl"

[Types]
Name: "full"; Description: "Full installation"
Name: "compact"; Description: "Notes app only"
Name: "custom"; Description: "Custom installation"; Flags: iscustom

[Components]
Name: "app"; Description: "BloBnot notes app"; Types: full compact custom; Flags: fixed
#ifdef HasMcp
Name: "mcp"; Description: "MCP server — lets Claude read and write your notes"; Types: full
#endif

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
#ifdef HasMcp
Name: "registermcp"; Description: "Connect the MCP server to Claude Desktop"; Components: mcp
#endif

[InstallDelete]
; What 2.x needed beside its exe. Named one by one: the folder is the user's choice.
Type: filesandordirs; Name: "{app}\data\flutter_assets"
Type: files; Name: "{app}\data\app.so"
Type: files; Name: "{app}\data\icudtl.dat"
Type: dirifempty; Name: "{app}\data"
Type: files; Name: "{app}\dartjni.dll"
Type: files; Name: "{app}\desktop_drop_plugin.dll"
Type: files; Name: "{app}\file_selector_windows_plugin.dll"
Type: files; Name: "{app}\flutter_windows.dll"
Type: files; Name: "{app}\pasteboard_plugin.dll"
Type: files; Name: "{app}\screen_retriever_windows_plugin.dll"
Type: files; Name: "{app}\window_manager_plugin.dll"

[Files]
Source: "{#AppOut}\{#AppExe}"; DestDir: "{app}"; Components: app; Flags: ignoreversion
#ifdef HasWebViewSetup
Source: "{#WebViewSetup}"; DestDir: "{tmp}"; Flags: deleteafterinstall; Check: LacksWebView
#endif
#ifdef HasMcp
Source: "{#McpExe}"; DestDir: "{app}"; Components: mcp; Flags: ignoreversion
#endif

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
#ifdef HasWebViewSetup
; Windows 11 has it. On an older Windows the program does not start without it.
Filename: "{tmp}\{#WebViewSetup}"; Parameters: "/silent /install"; \
  StatusMsg: "Installing Microsoft Edge WebView2..."; Check: LacksWebView
#endif
#ifdef HasMcp
; Writes the server into claude_desktop_config.json, merging with whatever is
; already there. runascurrentuser: the config lives in the user's profile.
Filename: "{app}\blobnot-mcp.exe"; Parameters: "--register"; \
  Components: mcp; Tasks: registermcp; \
  StatusMsg: "Connecting the MCP server to Claude Desktop..."; \
  Flags: runhidden runascurrentuser
#endif
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; \
  Flags: nowait postinstall skipifsilent

#ifdef HasMcp
[UninstallRun]
; Leave no dangling entry in someone's Claude config after uninstalling.
Filename: "{app}\blobnot-mcp.exe"; Parameters: "--unregister"; \
  RunOnceId: "UnregisterMcp"; Flags: runhidden runascurrentuser skipifdoesntexist
#endif

#ifdef HasWebViewSetup
[Code]
const
  WebViewKey = 'Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';

function HasVersion(Root: Integer; Key: String): Boolean;
var
  Version: String;
begin
  Result := RegQueryStringValue(Root, Key, 'pv', Version) and (Version <> '') and (Version <> '0.0.0.0');
end;

function LacksWebView: Boolean;
begin
  Result := not HasVersion(HKLM, 'SOFTWARE\WOW6432Node\' + WebViewKey)
    and not HasVersion(HKCU, 'Software\' + WebViewKey);
end;
#endif
