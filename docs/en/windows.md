# The Windows app

[Français](../fr/windows.md) · [Index](README.md) · [The app](app.md)

It is the same app as on the Mac, with the same core and the same interface. Everything on [the app page](app.md) applies here
too, except for what follows. It is new: [what is not verified yet](#not-verified-yet).

You need 64-bit Windows 10 or 11 and a Linux server reachable over SSH. WebView2, which displays the interface, already comes
with Windows 11; the installer downloads it if it is missing.

## Install

The `Merja_…_x64-setup.exe` installer, from the [Releases](../../../../releases), puts the app in your personal folder, without administrator rights. It has no Microsoft
certificate: Windows may show "Windows protected your PC". Click "More info", then "Run anyway".

## What changes

| Topic | On Windows |
|---|---|
| Shortcuts | Ctrl+Shift instead of ⌘: Ctrl+Shift+K, Ctrl+Shift+N… Ctrl alone is left to the terminal. Queue a message: Ctrl+Enter |
| Search conversations | through the palette, Ctrl+Shift+K: there is no equivalent of ⌘⇧F |
| Copy in the terminal | Ctrl+C if something is selected, otherwise the key interrupts the program; Ctrl+Shift+C only copies |
| Paste in the terminal | Ctrl+V or Ctrl+Shift+V, images included |
| Icon | in the notification area. Windows first puts it behind the ^ arrow: drag it onto the taskbar to keep it in sight |
| Right-click on the icon | open, settings, look for an update, quit |
| Closing the window | Merja goes on near the clock. Starting the app again brings the window back |
| Automatic update | downloaded in the background, then installed when you choose "Relancer maintenant" (restart now) or quit the app: the installer has to close it |
| Dictation | the microphone opens when you choose "Dicter" (dictate). If it stays silent, see Windows Settings, Privacy, Microphone |
| SSH keys tried, "Clé SSH" tab | those of the Windows OpenSSH agent, of Pageant (PuTTY), then of the `.ssh` folder |

## What the app keeps on the PC

| Data | Location |
|---|---|
| Dedicated SSH key, agent token, expected server identities | Windows Credential Manager, on this PC only |
| Address, user, fingerprints, settings | `%LOCALAPPDATA%\fr.hugoinformatique.merja` |
| Server password | nowhere |

## Build

On a PC with Node.js 22, Rust and the Visual Studio C++ build tools, with both Linux agents in `dist/agent/`:

```bash
cd apps/desktop
npm ci
AWS_LC_SYS_PREBUILT_NASM=1 npx tauri build --bundles nsis   # in Git Bash
```

Without a PC, `git push origin HEAD:refs/heads/ci/windows` builds the app and tries it on GitHub Windows machines, with
screenshots (`windows.yml`):

- `scripts/prove-windows.ps1` installs it, opens it and clicks its icon, with the Windows 10 and the Windows 11 interface, at 100,
  125 and 150%;
- `apps/desktop/windows` uses it against a real Ubuntu in WSL: setup, chat, copy and paste, lost connection, dictation, keys held
  by the OpenSSH agent and by Pageant, then moving to the next version. Claude Code is played by `claude.js`.

## Not verified yet

- The app used by hand on a real PC, with a real Claude Code or Codex.
- The opening time on a real PC. On the GitHub machine: 7 to 10 seconds at the very first launch, 1 to 3 seconds afterwards.
- A real microphone and real speakers: these machines have none, and dictation is tried there with a fake microphone.
- Windows 10 itself: Windows Server 2022, which has the same interface, is what is tried.
- Several displays, and a taskbar at the top or on a side.
- Choosing an image from the panel, and Tailscale on Windows.
- PCs with an ARM processor.
