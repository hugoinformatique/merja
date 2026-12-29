# Ce que partagent les essais sur Windows : fenêtres, icône, souris, clavier et photos de l'écran.
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type @"
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Win {
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
  public class Info { public IntPtr Handle; public string Title; public uint Pid; public bool Visible; public Rect Rect; }
  delegate bool Each(IntPtr window, IntPtr data);
  [DllImport("user32.dll")] static extern bool EnumWindows(Each each, IntPtr data);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr w, StringBuilder text, int size);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w, out uint pid);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr w, out Rect rect);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr w, uint message, IntPtr a, IntPtr b);
  [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr w);
  [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, IntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, int x, int y, uint data, IntPtr extra);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr w, int attribute, out Rect value, int size);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr w, uint message, IntPtr a, string b, uint flags, uint limit, out IntPtr result);
  public static Rect Drawn(IntPtr window) { Rect rect; DwmGetWindowAttribute(window, 9, out rect, Marshal.SizeOf(typeof(Rect))); return rect; }
  public static void ThemeChanged() { IntPtr result; SendMessageTimeout((IntPtr)0xffff, 0x1a, IntPtr.Zero, "ImmersiveColorSet", 2, 2000, out result); }
  public static List<Info> All() {
    var found = new List<Info>();
    EnumWindows((window, _) => {
      var text = new StringBuilder(200); GetWindowText(window, text, 200);
      uint pid; GetWindowThreadProcessId(window, out pid); Rect rect; GetWindowRect(window, out rect);
      found.Add(new Info { Handle = window, Title = text.ToString(), Pid = pid, Visible = IsWindowVisible(window), Rect = rect });
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
"@
# Tout se mesure en points réels : sans cela, Windows ment sur la taille d'un écran agrandi.
[void][Win]::SetThreadDpiAwarenessContext([IntPtr](-4))

function Shot($name) { Save-Screen (Join-Path (Resolve-Path $Out) "$name.png") }
function Save-Screen($path) {
  $area = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $image = New-Object System.Drawing.Bitmap $area.Width, $area.Height
  [System.Drawing.Graphics]::FromImage($image).CopyFromScreen(0, 0, 0, 0, $image.Size)
  $image.Save($path)
}
function Processes { @(Get-Process merja-desktop -ErrorAction SilentlyContinue) }
function Window($title) {
  $ids = (Processes).Id
  [Win]::All() | Where-Object { $_.Title -eq $title -and $ids -contains $_.Pid } | Select-Object -First 1
}
function Wait-For($seconds, $test) {
  $end = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $end) { if (& $test) { return $true }; Start-Sleep -Milliseconds 250 }
  $false
}

# Windows range les nouvelles icônes derrière une flèche. Celle-ci en sort, comme si l'utilisateur l'y avait prise.
function Show-Icon {
  Get-ChildItem "HKCU:\Control Panel\NotifyIconSettings" -ErrorAction SilentlyContinue |
    Where-Object { $_.GetValue("ExecutablePath") -like "*merja-desktop.exe" } |
    ForEach-Object { Set-ItemProperty $_.PSPath IsPromoted 1 -Type DWord }
}
function Icon {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($bar in $all | Where-Object { $_.Current.ClassName -eq "Shell_TrayWnd" }) {
    # Windows 10 range les icônes dans une barre d'outils sans identifiant, à part des boutons des fenêtres.
    $area = New-Object System.Windows.Automation.PropertyCondition ([System.Windows.Automation.AutomationElement]::ClassNameProperty, "TrayNotifyWnd")
    $zone = $bar.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $area)
    $inside = $bar.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    $found = $inside | Where-Object { $_.Current.AutomationId -eq "NotifyItemIcon" -and $_.Current.Name -like "Merja*" } | Select-Object -First 1
    if (-not $found -and $zone) {
      $inside = $zone.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
      $found = $inside | Where-Object { $_.Current.Name -like "Merja*" } | Select-Object -First 1
    }
    if ($found) { return $found.Current.BoundingRectangle }
  }
}
function Press($rect, [switch]$Right) {
  $down, $up = if ($Right) { 8, 16 } else { 2, 4 }
  [void][Win]::SetCursorPos([int]($rect.X + $rect.Width / 2), [int]($rect.Y + $rect.Height / 2))
  Start-Sleep -Milliseconds 200
  [Win]::mouse_event($down, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 90; [Win]::mouse_event($up, 0, 0, 0, [IntPtr]::Zero)
}

# Windows refuse le premier plan à qui n'a pas reçu la dernière frappe : la touche Alt lève ce refus.
function Focus-Merja {
  $window = Window "Merja"
  if ([Win]::GetForegroundWindow() -eq $window.Handle) { return }
  [Win]::keybd_event(0x12, 0, 0, [IntPtr]::Zero); [Win]::keybd_event(0x12, 0, 2, [IntPtr]::Zero)
  [void][Win]::SetForegroundWindow($window.Handle)
  if (-not (Wait-For 5 { [Win]::GetForegroundWindow() -eq $window.Handle })) { throw "Merja n'est pas au premier plan" }
  Start-Sleep -Milliseconds 300
}

# Clic droit sur l'icône, puis un choix du menu.
function Choose($name) {
  Show-Icon
  $script:rect = $null
  if (-not (Wait-For 10 { $script:rect = Icon; $null -ne $script:rect })) { throw "icône introuvable" }
  Press $script:rect -Right
  $script:item = $null
  $named = New-Object System.Windows.Automation.PropertyCondition ([System.Windows.Automation.AutomationElement]::NameProperty, $name)
  $found = Wait-For 10 {
    $script:item = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $named)
    $null -ne $script:item
  }
  if (-not $found) { throw "« $name » introuvable dans le menu" }
  Press $script:item.Current.BoundingRectangle
}
