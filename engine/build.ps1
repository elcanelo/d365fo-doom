<#
.SYNOPSIS
    Builds the doomgeneric engine + D365 platform layer (WebAssembly embedded, no SDL) and updates the model.
.DESCRIPTION
    Compiles the vendored engine sources and engine\platform\doomgeneric_d365.c with Emscripten.
    Uses emcc from PATH if present, otherwise the local toolchain in .tools\emsdk. The bundled engine was built
    with Emscripten 6.0.13; see README.md for the installation steps.
    Writes dist\doom.js and, only when the build succeeds, copies it over the model's FOOM_DoomEngine.js resource.
    Build and deploy the model afterwards.
.PARAMETER Debug
    Unoptimized build with assertions, for diagnosing engine crashes. It also replaces the model's engine:
    run the script again without -Debug before you commit.
.EXAMPLE
    .\engine\build.ps1
.EXAMPLE
    .\engine\build.ps1 -Debug
.NOTES
    SPDX-License-Identifier: GPL-2.0-or-later
#>
param([switch]$Debug)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$engine = Join-Path $PSScriptRoot 'doomgeneric\doomgeneric'
$dist = Join-Path $root 'dist'

$emsdkEnv = Join-Path $root '.tools\emsdk\emsdk_env.ps1'
# Windows PowerShell turns native stderr (emsdk/emcc progress messages) into terminating errors; exit codes decide instead.
$ErrorActionPreference = 'Continue'
$env:EMSDK_QUIET = '1'
if (-not (Get-Command emcc -ErrorAction SilentlyContinue)) {
    if (-not (Test-Path $emsdkEnv)) {
        throw "Emscripten not found. Install version 6.0.13 in .tools\emsdk; see 'Build the WebAssembly engine' in README.md."
    }
    . $emsdkEnv *> $null
    if (-not (Get-Command emcc -ErrorAction SilentlyContinue)) {
        throw "emsdk did not add emcc to PATH. Run this script from a PowerShell window (not Git Bash), and check that Emscripten is installed and activated."
    }
}

# Same engine sources as doomgeneric's Makefile, minus the per-platform file (replaced by doomgeneric_d365.c).
$modules = 'dummy am_map doomdef doomstat dstrings d_event d_items d_iwad d_loop d_main d_mode d_net f_finale f_wipe g_game hu_lib hu_stuff info i_cdmus i_endoom i_joystick i_scale i_sound i_system i_timer memio m_argv m_bbox m_cheat m_config m_controls m_fixed m_menu m_misc m_random p_ceilng p_doors p_enemy p_floor p_inter p_lights p_map p_maputl p_mobj p_plats p_pspr p_saveg p_setup p_sight p_spec p_switch p_telept p_tick p_user r_bsp r_data r_draw r_main r_plane r_segs r_sky r_things sha1 sounds statdump st_lib st_stuff s_sound tables v_video wi_stuff w_checksum w_file w_main w_wad z_zone w_file_stdc i_input i_video doomgeneric' -split ' '
$sources = @($modules | ForEach-Object { Join-Path $engine "$_.c" }) + (Join-Path $PSScriptRoot 'platform\doomgeneric_d365.c')

New-Item -ItemType Directory -Force $dist | Out-Null
$out = Join-Path $dist 'doom.js'

$flags = @(
    "-I$engine",
    '-w',                                   # third-party engine code; warnings are not actionable here
    '-sMODULARIZE=1',
    '-sEXPORT_NAME=createDoomModule',
    '-sENVIRONMENT=web',
    '-sSINGLE_FILE=1',                      # one JS file to ship as a D365 resource
    '-sSINGLE_FILE_BINARY_ENCODE=0',        # base64 (pure ASCII): the default UTF-8 embedding breaks if the AOS/page decodes the script as non-UTF-8
    '-sALLOW_MEMORY_GROWTH=1',
    '-sFORCE_FILESYSTEM=1',
    '-sEXPORTED_FUNCTIONS=_main,_d365_push_key,_d365_pause,_d365_quit',
    '-sEXPORTED_RUNTIME_METHODS=FS',
    '-sDEFAULT_LIBRARY_FUNCS_TO_INCLUDE=$UTF8ToString'
)
$flags += if ($Debug) { @('-O0', '-g', '-sASSERTIONS=2') } else { @('-O2') }

# Remove the previous output, so that a failed build can never be mistaken for a new one.
Remove-Item $out -ErrorAction SilentlyContinue
Write-Host "Compiling $($sources.Count) files -> $out"
& emcc @sources @flags -o $out 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -notmatch '^shared:INFO' }
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $out)) {
    throw "emcc failed with exit code $LASTEXITCODE"
}
Write-Host ("Built {0} ({1:N0} KB)" -f $out, ((Get-Item $out).Length / 1KB))

$resource = Join-Path $root 'FOOM\FOOM\AxResource\ResourceContent\Scripts\FOOM_DoomEngine.js'
Copy-Item $out $resource -Force -ErrorAction Stop
Write-Host "Updated model resource $resource"
if ($Debug) { Write-Warning 'The model now contains a debug engine. Run the script without -Debug before you commit.' }
