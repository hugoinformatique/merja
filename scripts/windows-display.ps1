# Change la définition et l'échelle de l'écran d'une machine jetable, comme les Paramètres de Windows.
#
#   scripts/windows-display.ps1 -Width 1920 -Height 1080 -Scale 150
param([int]$Width = 1920, [int]$Height = 1080, [int]$Scale = 100)
$ErrorActionPreference = "Stop"
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class Display {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Mode {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Device;
    public short Spec, Driver, Size, Extra; public int Fields, X, Y, Orientation, FixedOutput;
    public short Color, Duplex, YResolution, TrueType, Collate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Form;
    public short LogPixels; public int Bits, Width, Height, Flags, Frequency, IcmMethod, IcmIntent, Media, Dither, R1, R2, PanW, PanH;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string device, int index, ref Mode mode);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettings(ref Mode mode, int flags);
  [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
  [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint paths, byte[] path, ref uint modes, byte[] mode, IntPtr topology);
  [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(int[] request);
  [DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(int[] request);
  public static int Resize(int width, int height) {
    var mode = new Mode(); mode.Size = (short)Marshal.SizeOf(typeof(Mode));
    if (!EnumDisplaySettings(null, -1, ref mode)) return -100;
    mode.Width = width; mode.Height = height; mode.Fields = 0x180000;
    return ChangeDisplaySettings(ref mode, 0);
  }
  // Demande non documentée, celle des Paramètres : l'échelle se compte en crans depuis l'échelle conseillée.
  public static string Rescale(int percent) {
    int[] steps = { 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };
    uint paths, modes; GetDisplayConfigBufferSizes(2, out paths, out modes);
    var path = new byte[72 * paths]; var mode = new byte[64 * modes];
    int error = QueryDisplayConfig(2, ref paths, path, ref modes, mode, IntPtr.Zero);
    if (error != 0) return "écran illisible, erreur " + error;
    int low = BitConverter.ToInt32(path, 0), high = BitConverter.ToInt32(path, 4), id = BitConverter.ToInt32(path, 8);
    int[] read = { -3, 32, low, high, id, 0, 0, 0 };
    error = DisplayConfigGetDeviceInfo(read);
    if (error != 0) return "échelle illisible, erreur " + error;
    int advised = -read[5], wanted = Array.IndexOf(steps, percent) - advised;
    if (wanted < read[5] || wanted > read[7]) return "échelle refusée : de " + steps[0] + " à " + steps[advised + read[7]] + " %";
    int[] write = { -4, 24, low, high, id, wanted };
    error = DisplayConfigSetDeviceInfo(write);
    return error == 0 ? "" : "échelle non changée, erreur " + error;
  }
}
"@
$code = [Display]::Resize($Width, $Height)
if ($code -ne 0) { throw "définition $Width x $Height refusée, code $code" }
Start-Sleep 1
$problem = [Display]::Rescale($Scale)
if ($problem) { throw $problem }
Start-Sleep 2
Write-Host "écran : $Width x $Height à $Scale %"
