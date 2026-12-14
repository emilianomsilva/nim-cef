# Package
# NOTE: this successor took over the published `nimCEF` name in the
# official Nimble list from the original jangko/nimCEF package (with
# its maintainer's consent). The repository/folder is "nim-cef".

version       = "0.1.1"
author        = "Emiliano M. Silva"
description   = "Modern Nim bindings for the Chromium Embedded Framework (CEF), generated from CEF's C API"
license       = "MIT"
installExt    = @["nim"]
installDirs   = @["cef"]

# Dependencies
requires "nim >= 2.0.0"

task download_cef, "Download the pinned CEF binary distribution":
  exec "nim c -r tools/download_cef.nim"

task generate, "Regenerate cef/raw/cef_all.nim from the CEF C API headers":
  exec "nim c -r tools/generate_bindings.nim"

task test, "Build and run tests":
  exec "nim c -r tests/t_layout.nim"
  exec "nim c -r tests/t_enums.nim"
  exec "nim c -r tests/t_strings.nim"

task check_coverage, "Check libcef symbol coverage (needs nm + downloaded CEF)":
  exec "nim c -r tools/check_coverage.nim"

task smoke_bridge, "Run the bridge smoke test (needs a display)":
  exec "sh tests/smoke_bridge.sh"
