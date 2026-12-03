# 💀🔥 FOOM 🔥💀
## Run Doom in Dynamics 365 finance and operations apps

FOOM runs a WebAssembly build of Doom inside an extensible control in Dynamics 365 finance and operations apps.

In this article, you learn how to:

- [Run FOOM in finance and operations apps](#run-foom-in-finance-and-operations-apps)
- [Build and deploy from the command line](#build-and-deploy-from-the-command-line)
- [Build the WebAssembly engine](#build-the-webassembly-engine)

> [!IMPORTANT]
> FOOM is an unofficial, just-for-fun experiment. It isn't a Microsoft product or a supported business application. Use a development or disposable sandbox environment, and never deploy it to production.

## How it works

The FOOM model contains a form with an extensible control. The control runs the game in your browser, and the model's resources already include the compiled engine.

The game also needs a *WAD file*, which contains the levels, graphics, and sounds. You load it in the form when you play, so the model doesn't contain game data. This repository includes [Freedoom](https://freedoom.github.io/), a free WAD file, in `wad\freedoom1.wad`. You can also use a Doom WAD file that you legally own.

## Run FOOM in finance and operations apps

Use Visual Studio to build the FOOM model and deploy it to your development environment.

### Prerequisites

- A licensed development environment for finance and operations apps.
- Visual Studio with the finance and operations development tools and metadata. For a unified developer environment (UDE), see [Install and configure development tools](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-install-config-tools).
- Permission to deploy models and assign security roles in the environment.
- A base game WAD file, such as `wad\freedoom1.wad` from this repository.
- A current desktop browser that supports WebAssembly.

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
1. Select **Load WAD file...**, and then select `wad\freedoom1.wad` or your own WAD file. The game starts automatically.

> [!NOTE]
> FOOM doesn't appear in the navigation pane, because the model doesn't add it to a menu.

The browser reads the WAD file locally and caches it in IndexedDB. The player doesn't upload it. The next time you open the form, select the **Play** button that shows your file's name.

To switch to a different WAD file after the game starts, reload the page and select **Load WAD file...**.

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

Select **Fullscreen** to expand the player. The game resizes with the form and keeps its 4:3 proportions.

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

### Build the engine

1. Build the engine. The script creates a single JavaScript file with embedded WebAssembly, and copies it over the model's `FOOM_DoomEngine.js` resource.

   ```powershell
   .\engine\build.ps1
   ```

   To build without optimization and with assertions, add `-Debug`. Before you commit, run the script again without it.

1. Build and deploy the model again.
1. In your browser, press <kbd>Ctrl</kbd>+<kbd>F5</kbd> on the form to load the new files.

## Change the player or the control

The control's client-side code is in the model's resources, in `FOOM\FOOM\AxResource\ResourceContent`. Edit the files in Visual Studio or another editor, and then build and deploy the model.

| File | Purpose |
| --- | --- |
| `Html\FOOM_DoomControl.htm` | HTML template of the control |
| `Scripts\FOOM_DoomControl.js` | Connects the control to the finance and operations client, and loads the player and the engine |
| `Scripts\FOOM_DoomPlayer.js` | Start screen, keyboard and mouse input, and WAD file handling |
| `Scripts\FOOM_DoomEngine.js` | Compiled engine. Don't edit this file. [Build the engine](#build-the-webassembly-engine) instead. |

Don't commit other WAD files, logs, SDK files, Microsoft application source code, credentials, or local build output.

## Repository structure

| Path | Contents |
| --- | --- |
| `engine\doomgeneric` | Unmodified copy of doomgeneric, with its notices and license |
| `engine\platform` | FOOM's platform layer, which connects the engine to the browser without SDL |
| `engine\build.ps1` | Script that builds the engine and updates it in the model |
| `FOOM` | Package descriptor and model source, including the control's client-side code and the compiled engine |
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
