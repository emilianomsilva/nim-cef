## Stages a runnable CEF application directory: the executable plus the
## flat runtime layout CEF expects next to it (libcef, resources,
## locales, GPU/sandbox helpers).
##
## Usage:
##   nim c -r tools/stage_runtime.nim <exePath> <outDir> [cefDir]
##
## cefDir defaults to $CEF_DIR or the downloaded distribution in
## vendor/ for the host platform (tools/cef_versions.json).
##
## Platform notes: Linux staging is verified. Windows copies the known
## runtime DLL set from Release/. macOS copies the CEF framework next
## to the executable (development layout); a signable .app bundle with
## helper apps is out of scope for this tool.

import std/[json, os, strutils]

proc hostPlatform(): string =
  when defined(linux) and defined(arm64): "linuxarm64"
  elif defined(linux): "linux64"
  elif defined(windows) and defined(arm64): "windowsarm64"
  elif defined(windows): "windows64"
  elif defined(macosx) and defined(arm64): "macosarm64"
  elif defined(macosx): "macosx64"
  else: static: raise newException(ValueError, "unsupported platform")

proc copyIfExists(src: string; dstDir: string) =
  if fileExists(src):
    copyFile(src, dstDir / extractFilename(src))
    echo "  staged ", extractFilename(src)
  elif dirExists(src):
    copyDir(src, dstDir / extractFilename(src))
    echo "  staged dir ", extractFilename(src)
  else:
    echo "nim-cef: warning: missing runtime file ", src

when isMainModule:
  if paramCount() < 2:
    echo "usage: stage_runtime <exePath> <outDir> [cefDir]"
    quit(1)
  let rootDir = parentDir(parentDir(paramStr(0).absolutePath))
  let exePath = paramStr(1).absolutePath
  let outDir = paramStr(2).absolutePath

  var cefDir = getEnv("CEF_DIR")
  if paramCount() >= 3:
    cefDir = paramStr(3).absolutePath
  if cefDir.len == 0:
    let manifest = parseJson(readFile(rootDir / "tools" / "cef_versions.json"))
    let platform = hostPlatform()
    let fileName = manifest["distributions"][platform]["file"].getStr()
    let dirName = fileName.replace(".tar.bz2", "").replace(".tar.xz", "")
      .replace(".zip", "")
    cefDir = rootDir / "vendor" / dirName
  if not dirExists(cefDir):
    echo "nim-cef: CEF distribution not found at ", cefDir
    echo "nim-cef: run `nimble download_cef`"
    quit(1)

  if exePath.endsWith(".nim"):
    echo "nim-cef: exePath is a .nim source file; compile it first " &
      "(nim c <file>) and stage the binary"
    quit(1)

  createDir(outDir)
  copyFile(exePath, outDir / extractFilename(exePath))
  let stagedExe = outDir / extractFilename(exePath)
  setFilePermissions(stagedExe, {fpUserRead, fpUserWrite, fpUserExec,
    fpGroupRead, fpGroupExec, fpOthersRead, fpOthersExec})
  echo "staged executable: ", outDir / extractFilename(exePath)

  let releaseDir = cefDir / "Release"
  let resourcesDir = cefDir / "Resources"
  when defined(linux):
    for f in ["libcef.so", "libvk_swiftshader.so", "libvulkan.so.1",
        "v8_context_snapshot.bin", "vk_swiftshader_icd.json",
        "chrome-sandbox"]:
      copyIfExists(releaseDir / f, outDir)
  elif defined(windows):
    for f in ["libcef.dll", "libGLESv2.dll", "libEGL.dll", "d3dcompiler_47.dll",
        "dxcompiler.dll", "dxil.dll", "vulkan-1.dll", "vk_swiftshader.dll",
        "chrome_elf.dll", "libcef.lib"]:
      copyIfExists(releaseDir / f, outDir)
  elif defined(macosx):
    copyIfExists(releaseDir / "Chromium Embedded Framework.framework", outDir)

  for f in ["icudtl.dat", "chrome_100_percent.pak", "chrome_200_percent.pak",
      "resources.pak", "locales"]:
    copyIfExists(resourcesDir / f, outDir)

  echo "nim-cef: staged runtime ready at ", outDir
