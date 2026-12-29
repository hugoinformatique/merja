# Un geste d'utilisateur sur le Merja ouvert, fait par Windows et non par la page.
#
#   scripts/windows-act.ps1 -Keys "^v{ENTER}"      frappe, au format de SendKeys
#   scripts/windows-act.ps1 -Menu "Quitter Merja"  clic droit sur l'icône, puis ce choix
#   scripts/windows-act.ps1 -Save ecran.png        photo de tout l'écran
param([string]$Keys, [string]$Menu, [string]$Save)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot/windows-screen.ps1"
if ($Keys) { Focus-Merja; [System.Windows.Forms.SendKeys]::SendWait($Keys) }
if ($Menu) { Choose $Menu }
if ($Save) { Save-Screen $Save }
