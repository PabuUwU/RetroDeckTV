$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA/Android/Sdk" }
$ndk = "$sdk/ndk/28.2.13676358"
$inc = "$root/build/headers"
New-Item -ItemType Directory -Force $inc | Out-Null
if (!(Test-Path "$inc/libretro.h")) {
  Invoke-WebRequest 'https://raw.githubusercontent.com/libretro/snes9x/af870e0e46e02c64818d02db221040cc06d4aafc/libretro/libretro.h' -OutFile "$inc/libretro.h"
}
if ((Get-FileHash "$inc/libretro.h").Hash -ne 'B3E542DD2F2D68827657205D97AFD2D1EDDDD6F2DEA23F1B0307434179DBCE00') { throw "Revisa la cabecera libretro.h" }
$targets = @{x86_64='x86_64-linux-android24'; 'arm64-v8a'='aarch64-linux-android24'; 'armeabi-v7a'='armv7a-linux-androideabi24'}
foreach ($abi in $targets.Keys) {
  $dest = "$root/android/app/src/main/bridgeLibs/$abi"
  New-Item -ItemType Directory -Force $dest | Out-Null
  & "$ndk/toolchains/llvm/prebuilt/windows-x86_64/bin/clang++.exe" "--target=$($targets[$abi])" -std=c++17 -shared -fPIC -O2 -static-libstdc++ '-Wl,-z,max-page-size=16384' '-Wl,--no-undefined' "-I$inc" "$root/android/app/src/main/cpp/bridge.cpp" -ldl -lEGL -lGLESv3 -llog -landroid -o "$dest/libdeck.so"
  if ($LASTEXITCODE) { throw "Falló el enlace para $abi" }
}
