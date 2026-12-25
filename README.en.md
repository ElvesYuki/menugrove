# MenuGrove

[简体中文](README.md) · English

**Launch Codex with your proxy from the macOS menu bar.** If Codex keeps reconnecting when opened from the Dock but works when launched with proxy variables in Terminal, MenuGrove can repeat that setup in one click.

MenuGrove runs in the background. It opens your installed app with its usual Dock icon and leaves its files, macOS proxy settings, DNS and TUN configuration untouched. Once Codex is running, use the Dock or ⌘Tab as usual. Quitting MenuGrove leaves Codex running.

[Download the latest Universal DMG](https://github.com/ElvesYuki/menugrove/releases/latest/download/MenuGrove.dmg) · [Release notes](https://github.com/ElvesYuki/menugrove/releases/latest) · [Watch the nine-second demo](docs/media/demo.mp4)

[![MenuGrove panel with system metrics, the proxy address and an example app](docs/media/panel.png)](docs/media/demo.mp4)

## Install

Requires macOS 15 or later. The same Universal download runs natively on Apple Silicon and Intel.

1. Download `MenuGrove.dmg` and its matching [SHA-256 file](https://github.com/ElvesYuki/menugrove/releases/latest/download/MenuGrove.dmg.sha256). Save both in Downloads and verify the files together.

   ```sh
   cd ~/Downloads
   shasum -a 256 -c MenuGrove.dmg.sha256
   ```

2. Look for `MenuGrove.dmg: OK`. Stop if the checksum fails. Quit any previous copy of MenuGrove, open the disk image, drag MenuGrove to Applications and eject the image.
3. Open MenuGrove from Applications. Click the CPU, memory or speed figures in the menu bar.

**The current build is ad hoc signed and has no Apple Developer ID signature or notarization.** The checksum only confirms a match with the published file. If macOS blocks an unidentified developer and you trust the source, review the warning under System Settings → Privacy & Security after attempting to open the app. Use Open Anyway only if appropriate. Leave system protections enabled. If macOS reports malware, stop.

## Open Codex through a proxy

1. Start your proxy client. Click the sliders in the MenuGrove panel, then select **Proxy**. Try **Auto** first. For a known endpoint choose **Manual**, match the protocol and address shown by your client, then save. A common HTTP example is `127.0.0.1:7890`.
2. Click **+** and select the original Codex app. Choose **Require proxy** if Codex should stay closed when the proxy is unavailable.
3. Save your work and quit Codex with ⌘Q. Click **Open** next to Codex in MenuGrove. If Codex is already running, Open brings it forward and preserves its existing environment.
4. To change settings for a running app, quit it and open it again through MenuGrove. The optional restart action asks for confirmation and will stop if the app cannot quit normally.

| Launch policy | Reachable port | Unavailable port |
| --- | --- | --- |
| Require proxy | Launch with proxy variables | Keep the app closed |
| Auto | Launch with proxy variables | Launch normally |
| Default | Launch normally | Launch normally |

Choose a shared preset or a dedicated endpoint for individual apps. These keep their selected address if it fails. HTTP sets `HTTPS_PROXY`. SOCKS5 sets `HTTPS_PROXY` and `ALL_PROXY` with a `socks5h://` address. Bypass rules populate `NO_PROXY`. Apps can ignore these variables and child processes may inherit them. Default launches can still follow macOS network settings.

## Check a connection

- **Port status** shows whether the endpoint responded. Automatic discovery checks system settings, supported running clients, a custom fallback and a short list of loopback ports. Choose Manual to use a specific port.
- **Connection details** compare observed TCP connections with the configured first hop. A node marked as last seen may have changed. An unknown route does not establish a direct connection.
- **Latency** measures an HTTPS HEAD request to `chatgpt.com` through the selected proxy. Optional scheduled checks start disabled. Full diagnostics can also test HTTP and a WebSocket connection to Postman Echo. These probes cannot establish which protocol a live Codex session uses.
- **Exit IP** contacts `ipwho.is` through the selected proxy on request. That service sees the exit IP. Routing rules may send Codex elsewhere. The result is cleared when you leave the page.
- **Still reconnecting?** Verify the client protocol and port, check bypass rules, then quit and reopen Codex through MenuGrove. A successful probe cannot establish that an account or remote service is available.

## Customize the panel

In the **v0.9.0 development build**, choose **Appearance → Language** to follow macOS or select English, Simplified Chinese, Traditional Chinese or Japanese. Quit and reopen MenuGrove to apply the choice. System dialogs and the updater may use the system language. The latest published download may predate these controls.

Use Appearance to select menu bar metrics, choose a compact or detailed panel and enable the optional ⌥⌘G shortcut. Type to filter apps, use ↑ and ↓ to select, Return to open and Esc to close. Right-click an app for more actions.

Open Monitor to see recent trends and daily totals. The development build samples system activity roughly every second while a panel or management window is visible and every two seconds in the background. App traffic comes from macOS `nettop` and can include local proxy traffic. Totals cover observed activity while MenuGrove runs and reset at local midnight. They can miss short connections and differ from interface counters.

## Backups and updates

Settings live in `~/Library/Application Support/MenuGrove/`. Under Proxy, preview imports and restore from up to five recent configuration snapshots. Treat exported JSON as private. It contains app identifiers, endpoints and bypass rules. It excludes app paths, credentials, activity logs and appearance settings. Install the original apps on a new Mac before importing.

From v0.2.0 onward, Sparkle checks GitHub Releases roughly once a day by default. Use the management window to disable automatic checks or check manually. Installation requires confirmation. Stop on a signature error. To update manually, quit MenuGrove and replace the copy in Applications using a verified download.

## Build from source

Use Xcode 16 or later. Swift Package Manager fetches the pinned Sparkle dependency on the first build.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test -j 3
MENUGROVE_VERSION=0.9.0 ./scripts/build.sh
open .build/MenuGrove.app
```

The script compiles the String Catalog and signs the local app. Add `--universal` to the build command to compile both architectures. The script prints the resulting app path. It does not install or publish the app.
