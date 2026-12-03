# FOOM: Run Doom in Dynamics 365 finance and operations apps

FOOM runs a WebAssembly build of Doom inside an extensible control in Dynamics 365 finance and operations apps. You can also play it in a standalone browser page, without a Dynamics 365 environment.

In this article, you learn how to:

- [Play FOOM in your browser](#play-foom-in-your-browser)
- [Run FOOM in finance and operations apps](#run-foom-in-finance-and-operations-apps)
- [Build and deploy from the command line](#build-and-deploy-from-the-command-line)
- [Build the WebAssembly engine](#build-the-webassembly-engine)

> [!IMPORTANT]
> FOOM is an unofficial, just-for-fun experiment. It isn't a Microsoft product or a supported business application. Use a development or disposable sandbox environment, and never deploy it to production.

## Choose how to play

Choose the option that fits what you want to do.

| Option | Best for | What you need |
| --- | --- | --- |
| Browser | Trying the game | Git and Python 3 |
| Finance and operations apps | X++ developers who want to see the control in a form | A development environment and the X++ development tools |

Both options use the same compiled engine, which is included in this repository. The game also needs a *WAD file*, which contains the levels, graphics, and sounds. The repository includes [Freedoom](https://freedoom.github.io/), a free WAD file that the browser page can start directly. The model for finance and operations apps doesn't contain a WAD file, so you load one there yourself.

## Play FOOM in your browser

### Prerequisites

- [Git](https://git-scm.com/downloads).
- [Python 3](https://www.python.org/downloads/), to run a local web server.
- A current desktop browser that supports WebAssembly.

### Start the game

1. Clone this repository, and open a terminal in its root folder.
1. Start a local web server from the root folder of the repository:

   ```powershell
   python -m http.server 8000 --bind 127.0.0.1
   ```

1. In your browser, go to `http://127.0.0.1:8000/web/index.html`.
1. Select **Play Freedoom**. The game starts when the WAD file finishes loading.
1. When you finish playing, press <kbd>Ctrl</kbd>+<kbd>C</kbd> in the terminal to stop the server.

> [!NOTE]
> Open the page through the web server. Don't open `index.html` directly from the file system.

### Use your own WAD file

To play a different game, such as a Doom WAD file that you legally own, select **Load WAD file...** and then select the file. The game starts automatically.

The browser reads your WAD file locally and caches it in IndexedDB. The player doesn't upload it. The next time you open the page, select the **Play** button that shows your file's name.

To switch to a different WAD file after the game starts, reload the page.

## Game controls

Select the game to give it keyboard focus. The player handles keys only while it has focus, so it doesn't register global shortcuts in finance and operations apps.

| Key | Action |
| --- | --- |
| Arrow keys | Move and turn |
| <kbd>Ctrl</kbd> or left mouse button | Fire |
| <kbd>Space</kbd> | Use, or open doors |
| <kbd>Shift</kbd> | Run |
| <kbd>,</kbd> and <kbd>.</kbd> | Strafe left and right |
| <kbd>1</kbd> to <kbd>7</kbd> | Select a weapon |
| <kbd>Tab</kbd> | Show the map |
| <kbd>Esc</kbd> | Open the menu |

Select **Fullscreen** to expand the player. In finance and operations apps, the game resizes with the form and keeps its 4:3 proportions.

## Run FOOM in finance and operations apps

Use Visual Studio to build the FOOM model and deploy it to your development environment.

### Prerequisites

- A licensed development environment for finance and operations apps.
- Visual Studio with the finance and operations development tools and metadata. For a unified developer environment (UDE), see [Install and configure development tools](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-install-config-tools).
- Permission to deploy models and assign security roles in the environment.
- A base game WAD file. You can use `wad\freedoom1.wad` from this repository.

### Build and deploy the model

1. Make the repository's `FOOM` package folder available in your metadata store, by using your environment's normal source mapping procedure. The folder contains `Descriptor\FOOM.xml` and the `FOOM` model folder.

   > [!CAUTION]
   > Don't overwrite another package that has the same name.

1. In Visual Studio, open `projects\FOOM\FOOM.slnx`. If your version doesn't support `.slnx` files, open `projects\FOOM\FOOM\FOOM.rnrproj` instead.
1. Build the model. It references `ApplicationFoundation` and `ApplicationPlatform`.
1. Deploy the model to your development environment. For a UDE, see [Deploy the class](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-debug#deploy-the-class).

You don't need to build the engine. The model's resources already include it.

### Open the game

1. Assign the **FOOM player** security role (`FOOM_DoomPlayer`) to your test user.
1. Add the `FOOM_Doom` menu item to your environment's URL. For example, add `&mi=FOOM_Doom` to a URL that already contains `?cmp=...`.
1. Select **Load WAD file...**, and then select your WAD file.

> [!NOTE]
> FOOM doesn't appear in the navigation pane. The model includes an extension of the **System administration** menu, but the extension is empty.

## Build and deploy from the command line

If you use a UDE, you can build and deploy FOOM with PowerShell instead of Visual Studio. The scripts use the Microsoft development tools that are installed on your computer. They don't download or redistribute the finance and operations SDK.

> [!NOTE]
> These scripts work only with UDEs. For other environment types, use that environment's deployment tools.

### Prerequisites

- [Power Platform CLI](https://learn.microsoft.com/power-platform/developer/cli/introduction) (`pac`), signed in to your development UDE.
- The finance and operations SDK that matches your environment, in `%LOCALAPPDATA%\Microsoft\Dynamics365\<appVersion>\PackagesLocalDirectory`.
- The .NET Framework compiler (`csc.exe`) and the Windows SDK NETFX 4.8 tools (`al.exe` and `resgen.exe`).
- `nuget.exe`, either on your PATH or in `C:\DynamicsTools`.
- Permission to deploy to the UDE and to read its Dataverse module registry.

### Build the package

Run the build script with the version of an installed SDK. Replace `<appVersion>` with the four-part version number:

```powershell
.\scripts\Build-UnifiedPackage.ps1 -AppVersion <appVersion>
```

The script writes its output to `%TEMP%\FOOM-UnifiedBuild`, not to the source tree.

The following table describes the most common parameters.

| Parameter | Description |
| --- | --- |
| `-AppVersion` | The version of the installed SDK to use. |
| `-EnvironmentUrlPattern` | An alternative to `-AppVersion`. Selects the newest SDK that the Power Platform CLI registered for a matching environment, such as `'*your-dev-environment*'`. |
| `-PackageType` | `Dev` (default) or `Release`. A `Release` package requires `-DbSync Full`. |
| `-DbSync` | `None` (default) or `Full`. FOOM has no tables, so it doesn't need a database sync. If you add schema objects, use `Full`. |
| `-OutputRoot` | The folder for build output. If you change it, pass the same value to the deployment script. |

For all parameters, run `Get-Help .\scripts\Build-UnifiedPackage.ps1 -Detailed`.

### Deploy the package

1. Confirm that the active Power Platform CLI profile points to your development environment:

   ```powershell
   pac org who
   ```

1. Preview the deployment. Replace the example URL with your Dataverse organization URL, not your finance and operations URL:

   ```powershell
   .\scripts\Deploy-UnifiedPackage.ps1 -ExpectedEnvironmentUrl https://your-dev-org.crm.dynamics.com/
   ```

   The preview is read-only. The script stops if the active environment doesn't match the URL.

1. Review the package and the target environment in the output.
1. Run the same command with `-Execute` to deploy:

   ```powershell
   .\scripts\Deploy-UnifiedPackage.ps1 -ExpectedEnvironmentUrl https://your-dev-org.crm.dynamics.com/ -Execute
   ```

> [!WARNING]
> Deployment replaces the FOOM model and can make the environment busy until it finishes. The script checks that the target matches the URL you enter. It can't check whether that environment is production.

The script's output and logs can contain your sign-in email and environment URLs. Remove them before you share the output, for example in a GitHub issue.

## Build the WebAssembly engine

Build the engine only if you change its source code or want to reproduce the bundled binary.

### Prerequisites

- Windows PowerShell.
- Git.
- Emscripten 6.0.13, the version used for the bundled engine.

To install Emscripten in the repository's ignored `.tools` folder, run these commands from the root folder:

```powershell
New-Item -ItemType Directory -Force .tools | Out-Null
git clone https://github.com/emscripten-core/emsdk.git .tools\emsdk
.\.tools\emsdk\emsdk.bat install 6.0.13
.\.tools\emsdk\emsdk.bat activate 6.0.13
```

### Build the engine and update the model

1. Build the engine. The script writes a single JavaScript file with embedded WebAssembly to `dist\doom.js`.

   ```powershell
   .\engine\build.ps1
   ```

   To build without optimization and with assertions, add `-Debug`.

1. Copy the engine and the web files into the model:

   ```powershell
   .\engine\Sync-FOOMResources.ps1
   ```

1. Refresh the browser page to load the new engine. The page uses the model's copy, so it doesn't change until you run the sync script.
1. For finance and operations apps, build and deploy the model again.

## Change the player or the control

Edit the files in the `web` folder, not their copies in the model. Then run `engine\Sync-FOOMResources.ps1` to update the copies. The sync script needs `dist\doom.js`, so [build the engine](#build-the-webassembly-engine) first if that file doesn't exist.

Don't commit other WAD files, logs, SDK files, Microsoft application source code, credentials, or local build output.

## Repository structure

| Path | Contents |
| --- | --- |
| `web` | Browser player and client-side code for the extensible control |
| `engine\doomgeneric` | Unmodified copy of doomgeneric, with its notices and license |
| `engine\platform` | FOOM's platform layer, which connects the engine to the browser without SDL |
| `engine\*.ps1` | Scripts that build the engine and update the model's resources |
| `FOOM` | Package descriptor, model source, and bundled web resources |
| `wad` | Freedoom WAD file, with its license and credits |
| `projects` | Visual Studio solution and project |
| `scripts` | Command-line build and deployment scripts for UDEs |
| `dist`, `.tools` | Local build output and toolchain, which Git ignores |

## Known limitations

- The game has no sound or music.
- Network multiplayer isn't available.
- The player loads one base game WAD file (*IWAD*). It doesn't support add-on WAD files (*PWADs*), custom sprite packs, or DeHackEd patches.
- Saved games and settings are lost when you reload the page. The cached WAD file is kept.
- Browser storage restrictions can prevent the player from caching the WAD file.

## License and credits

FOOM's original code is licensed under GPL-2.0-or-later. For the license text, see [LICENSE](LICENSE).

The engine is an unmodified copy of [doomgeneric](https://github.com/ozkl/doomgeneric) at commit [`e257a09`](https://github.com/ozkl/doomgeneric/commit/e257a09527062bfb986b6e5e0780839b6cbd5b71). It incorporates id Software's Doom source code and contributions from Chocolate Doom. Keep the upstream copyright and license notices in `engine\doomgeneric`.

If you distribute a compiled engine, provide the matching source code and build instructions under the applicable GPL terms. This repository includes the platform layer and build scripts that you need.

Game data is separate from the engine. The `wad` folder contains an unmodified copy of `freedoom1.wad` from [Freedoom 0.13.0](https://github.com/freedoom/freedoom/releases/tag/v0.13.0), which has its own BSD-style license. For details, see the [Freedoom license](wad/COPYING.txt), [credits](wad/CREDITS.txt), and [music credits](wad/CREDITS-MUSIC.txt). Keep these files with the WAD file if you redistribute it. Commercial Doom WAD files aren't included or licensed by this repository.

DOOM and Microsoft Dynamics are trademarks of their respective owners. This project isn't affiliated with or endorsed by Microsoft, id Software, or the Freedoom project. The code license doesn't grant rights to their logos.

## Related content

- [Unified developer experience for finance and operations apps](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-dev-overview)
- [Tutorial: Write, deploy, and debug X++ code](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-debug)
- [doomgeneric on GitHub](https://github.com/ozkl/doomgeneric)
- [Freedoom](https://freedoom.github.io/)
