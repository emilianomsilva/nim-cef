## Downloads the pinned CEF binary distribution for the host platform,
## verifies its SHA-1 against tools/cef_versions.json, and extracts it
## into vendor/. Idempotent: a previous verified download is kept.
##
## Usage:
##   nim c -r tools/download_cef.nim [--platform=windows64] [--force]

import std/[httpclient, json, os, osproc, strutils]

proc hostPlatform(): string =
  when defined(linux) and defined(arm64): "linuxarm64"
  elif defined(linux): "linux64"
  elif defined(windows) and defined(arm64): "windowsarm64"
  elif defined(windows): "windows64"
  elif defined(macosx) and defined(arm64): "macosarm64"
  elif defined(macosx): "macosx64"
  else: static: raise newException(ValueError, "unsupported platform")

proc sha1OfFile(path: string): string =
  # std/sha1 is deprecated in Nim 2.x; shell out to the platform tool.
  for cmd in ["sha1sum", "shasum -a 1"]:
    if findExe(cmd.split()[0]).len > 0:
      let (outp, rc) = execCmdEx(cmd & " " & path.quoteShell)
      if rc == 0:
        return outp.strip().split()[0]
  raise newException(ValueError, "no sha1sum/shasum found on PATH")

when isMainModule:
  let rootDir = parentDir(parentDir(paramStr(0).absolutePath))
  let manifest = parseJson(readFile(rootDir / "tools" / "cef_versions.json"))
  let cefVersion = manifest["cefVersion"].getStr()

  var platform = hostPlatform()
  var force = false
  for i in 1 ..< paramCount():
    let arg = paramStr(i)
    if arg.startsWith("--platform="):
      platform = arg.split("=", 2)[1]
    elif arg == "--force":
      force = true

  let dist = manifest["distributions"][platform]
  let fileName = dist["file"].getStr()
  let expectedSha1 = dist["sha1"].getStr()

  let vendorDir = rootDir / "vendor"
  let archive = vendorDir / fileName
  let extractDir = vendorDir / fileName.replace(".tar.bz2", "").replace(".tar.xz", "").replace(".zip", "")
  let marker = extractDir / ".nim-cef-download-ok"

  if fileExists(marker) and not force:
    echo "nim-cef: CEF ", cefVersion, " (", platform, ") already present at ", extractDir
    quit(0)

  createDir(vendorDir)

  if not fileExists(archive) or force:
    let url = "https://cef-builds.spotifycdn.com/" & fileName
    echo "nim-cef: downloading ", url
    let client = newHttpClient()
    client.downloadFile(url, archive)
    echo "nim-cef: download complete"

  echo "nim-cef: verifying SHA-1..."
  let actual = sha1OfFile(archive)
  if actual != expectedSha1:
    echo "nim-cef: SHA-1 mismatch!\n  expected: ", expectedSha1, "\n  actual:   ", actual
    quit(1)

  echo "nim-cef: extracting..."
  let rc = execCmd("tar -xjf " & archive.quoteShell & " -C " & vendorDir.quoteShell)
  if rc != 0:
    echo "nim-cef: extraction failed (tar exited with ", rc, ")"
    quit(1)

  when defined(linux):
    # CEF's Linux ICU loader looks for icudtl.dat next to libcef.so, but
    # the minimal distribution ships it under Resources/. Stage symlinks
    # in Release/ so dev builds run without copying files around.
    let releaseDir = extractDir / "Release"
    let resourcesDir = extractDir / "Resources"
    if dirExists(releaseDir) and dirExists(resourcesDir):
      for f in ["icudtl.dat", "chrome_100_percent.pak",
          "chrome_200_percent.pak", "resources.pak"]:
        let linkPath = releaseDir / f
        if not fileExists(linkPath) and not symlinkExists(linkPath):
          createSymlink(resourcesDir / f, linkPath)
      let localesLink = releaseDir / "locales"
      if not dirExists(localesLink) and not symlinkExists(localesLink):
        createSymlink(resourcesDir / "locales", localesLink)

  writeFile(marker, cefVersion & "\n" & expectedSha1 & "\n")
  echo "nim-cef: CEF ", cefVersion, " ready at ", extractDir
