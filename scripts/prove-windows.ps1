# Installe Merja sur ce Windows, l'ouvre et relève ce qu'on y voit. Prévu pour une machine jetable de GitHub.
#
#   scripts/prove-windows.ps1 -Bundle <dossier de l'installateur> -Out <dossier des images>
param([Parameter(Mandatory)][string]$Bundle, [string]$Out = "preuve")
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $Out | Out-Null
$script:failed = $false

function Say($text) { $text | Tee-Object -Append "$Out/releve.txt" | Out-Host }
function Check($what, $expected, $found) {
  if ("$expected" -eq "$found") { Say "OK    $what : $found" }
  else { Say "ECHEC $what : attendu $expected, obtenu $found"; $script:failed = $true }
}

. "$PSScriptRoot/windows-screen.ps1"

$setup = Get-ChildItem $Bundle -Filter *.exe | Select-Object -First 1
Say "Installateur : $($setup.Name), $([math]::Round($setup.Length / 1MB, 1)) Mo"
Start-Process $setup.FullName -ArgumentList "/S" -Wait
$app = "$env:LOCALAPPDATA\Merja\merja-desktop.exe"
Check "installée sans droits d'administrateur" $true (Test-Path $app)
Check "agent Linux livré avec l'app" $true (Test-Path "$env:LOCALAPPDATA\Merja\agent\x86_64")
if (-not (Test-Path $app)) { Get-ChildItem "$env:LOCALAPPDATA\Merja" -Recurse -ErrorAction SilentlyContinue | Out-Host; exit 1 }

# Windows 10 n'a pas ce choix icône par icône : toutes sortent de la flèche, une fois la barre relancée.
if ([Environment]::OSVersion.Version.Build -lt 22000) {
  Set-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer" EnableAutoTray 0 -Type DWord
  Get-Process explorer | Stop-Process
  Start-Sleep 5
}
Say "Windows $([Environment]::OSVersion.Version)"

$env:MERJA_LOG = "warn,merja_client=info,merja_desktop=info"
$start = Get-Date
Start-Process $app -RedirectStandardOutput "$Out/merja.log" -RedirectStandardError "$Out/merja-erreurs.log"
# Le tout premier lancement prépare aussi le dossier de WebView2 : long sur ces machines, et dit à part.
Check "fenêtre ouverte" $true (Wait-For 60 { (Window "Merja").Visible })
Say "      premier lancement : montrée après $([math]::Round(((Get-Date) - $start).TotalSeconds, 1)) s"
Start-Sleep -Milliseconds 400
Shot "1-fenetre"
Check "réglages rangés hors du dossier itinérant" $true (Test-Path "$env:LOCALAPPDATA\fr.hugoinformatique.merja")

Start-Process $app
Start-Sleep 4
Check "relancée, elle reste seule" 1 (Processes).Count

# Windows range les nouvelles icônes derrière une flèche. Celle-ci en sort, comme si l'utilisateur l'y avait prise.
Show-Icon
$script:icon = $null
Check "icône dans la zone de notification" $true (Wait-For 10 { $script:icon = Icon; $null -ne $script:icon })
if ($script:icon) {
  Press $script:icon
  Check "un clic ouvre le panneau" $true (Wait-For 5 { (Window "merja-panel").Visible })
  Start-Sleep 2
  Shot "2-panneau"
  $panel = Window "merja-panel"
  Check "il reste ouvert" $true $panel.Visible
  Check "il a le clavier" $panel.Handle ([Win]::GetForegroundWindow())
  $work = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  # Sans la bordure invisible que Windows garde pour redimensionner.
  $rect = [Win]::Drawn($panel.Handle)
  Say "      panneau de ($($rect.Left), $($rect.Top)) à ($($rect.Right), $($rect.Bottom)), écran utile $work"
  $inside = $rect.Left -ge $work.Left -and $rect.Top -ge $work.Top -and $rect.Right -le $work.Right -and $rect.Bottom -le $work.Bottom
  Check "il tient dans l'écran" $true $inside
  Press $script:icon
  Start-Sleep 1
  Check "un second clic le ferme sans le rouvrir" $false (Window "merja-panel").Visible
  Press $script:icon
  Check "un troisième le rouvre" $true (Wait-For 5 { (Window "merja-panel").Visible })
  Start-Sleep 1
  Start-Process notepad
  Check "une autre application le ferme" $true (Wait-For 5 { -not (Window "merja-panel").Visible })
}

$main = Window "Merja"
[void][Win]::PostMessage($main.Handle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) # WM_CLOSE
Check "fermer cache la fenêtre" $true (Wait-For 5 { -not (Window "Merja").Visible })
Check "Merja continue dans la zone de notification" 1 (Processes).Count
Start-Process $app
Check "relancée, la fenêtre revient" $true (Wait-For 8 { (Window "Merja").Visible })
Start-Sleep 1
Shot "3-revenue"

# Thème sombre, pour la page comme pour l'icône.
$themes = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
Set-ItemProperty $themes AppsUseLightTheme 0 -Type DWord
Set-ItemProperty $themes SystemUsesLightTheme 0 -Type DWord
[Win]::ThemeChanged()
Start-Sleep 8
Shot "4-sombre"

Processes | Stop-Process
Check "arrêtée" $true (Wait-For 10 { (Processes).Count -eq 0 })
Start-Sleep 2
$start = Get-Date
Start-Process $app -RedirectStandardOutput "$Out/merja-2.log" -RedirectStandardError "$Out/merja-erreurs-2.log"
$again = Wait-For 60 { (Window "Merja").Visible }
$took = [math]::Round(((Get-Date) - $start).TotalSeconds, 1)
Start-Sleep -Milliseconds 300
Shot "5-second-lancement"
Check "second lancement en moins de 10 s" $true ($again -and $took -lt 10)
Say "      second lancement : montrée après $took s"
Processes | Stop-Process
Get-Content "$Out/merja.log", "$Out/merja-erreurs.log", "$Out/merja-2.log" -ErrorAction SilentlyContinue | Out-Host
if ($script:failed) { exit 1 }
