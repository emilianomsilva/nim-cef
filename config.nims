# nim-cef build configuration.
#
# Locates the pinned CEF binary distribution (see tools/cef_versions.json):
#   $CEF_DIR                                     if set (extracted CEF dist dir)
#   <repo>/vendor/cef_binary_<ver>_<plat>_minimal   otherwise
#
# Run `nimble download_cef` once to fetch it. The variables below are only
# used while compiling in this repo; consumers of the installed package pass
# their own --passC/--passL flags (see README.md).

import std/[os, strutils]

const CefVersion = "158.0.7+g8900448+chromium-158.0.8127.108"

proc platformTag(): string =
  when defined(linux) and defined(arm64):
    "linuxarm64"
  elif defined(linux):
    "linux64"
  elif defined(windows) and defined(arm64):
    "windowsarm64"
  elif defined(windows):
    "windows64"
  elif defined(macosx) and defined(arm64):
    "macosarm64"
  elif defined(macosx):
    "macosx64"
  else:
    static: raise newException(ValueError, "nim-cef: unsupported platform")

let repoDir = parentDir(currentSourcePath())
let cefDir = block:
  let envDir = getEnv("CEF_DIR")
  if envDir.len > 0:
    envDir
  else:
    repoDir / "vendor" / ("cef_binary_" & CefVersion & "_" & platformTag() & "_minimal")

if not dirExists(cefDir):
  echo "nim-cef: CEF distribution not found at ", cefDir
  echo "nim-cef: run `nimble download_cef` (or set CEF_DIR to an extracted distribution)"

# Make `import cef/...` work when compiling files in examples/ or tests/.
switch("path", repoDir)

# ---- Strict mode: every warning (and every meaningful hint) is an error ----
# Lists generated from `nim --warnings:list --hints:list` (Nim 2.4.2).
# Purely informational hints (Conf, Processing, SuccessX, CC, ...) are
# excluded — they fire on every compile regardless of code quality.
switch("warnings", "on")
switch("styleCheck", "usages")
switch("styleCheck", "error")

const AllWarnings = [
  "CannotOpenFile", "OctalEscape", "XIsNeverRead", "XmightNotBeenInit",
  "Deprecated", "ConfigDeprecated", "DotLikeOps", "SmallLshouldNotBeUsed",
  "UnknownMagic", "RedefinitionOfLabel", "UnknownSubstitutionX",
  "AmbiguousLink", "BrokenLink", "LanguageXNotSupported",
  "FieldXNotSupported", "UnusedImportdoc", "warnRstStyle",
  "CommentXIgnored", "TypelessParam", "UseBase", "WriteToForeignHeap",
  "UnsafeCode", "UnusedImport", "InheritFromException", "EachIdentIsTuple",
  "UnsafeSetLen", "UnsafeDefault", "ProveInit", "ProveField", "ProveIndex",
  "UnreachableElse", "UnreachableCode", "IndexCheck", "GcUnsafe",
  "GcUnsafe2", "Uninit", "GcMem", "Destructor", "LockLevel",
  "ResultShadowed", "Spacing", "CaseTransition", "CycleCreated",
  "ObservableStores", "StrictNotNil", "ResultUsed", "CannotOpen",
  "FileChanged", "EnumConv", "AnyEnumConv", "HoleEnumConv", "CStringConv",
  "PtrToCstringConv", "Effect", "CastSizes", "AboveMaxSizeSet",
  "ImplicitTemplateRedefinition", "UnnamedBreak", "StmtListLambda",
  "BareExcept", "ImplicitDefaultValue", "IgnoredSymbolInjection",
  "StdPrefix", "UnknownNotes", "LongLiterals", "User",
  "GlobalVarConstructorTemporary", "ImplicitRangeConversion",
  "SystemRangeConversion", "InvalidCmpOp", "ImplicitCyclicImport",
]
for w in AllWarnings:
  switch("warningAsError", w & ":on")

const StrictHints = [
  "XDeclaredButNotUsed", "DuplicateModuleImport", "XCannotRaiseY",
  "ConvToBaseNotNeeded", "ConvFromXtoItselfNotNeeded", "ExprAlwaysX",
  "QuitCalled", "CondTrue", "CondFalse", "ExpandMacro", "UnknownRaises",
  "User", "UserRaw",
]
for h in StrictHints:
  switch("hintAsError", h & ":on")

# CEF headers include each other as "include/..." from the dist root, and
# the generated bindings reference headers by that same dist-relative path.
switch("passC", "-I" & cefDir)

when defined(linux):
  switch("passL", "-L" & cefDir & "/Release")
  switch("passL", "-lcef")
  switch("passL", "-Wl,-rpath," & cefDir & "/Release")
elif defined(windows):
  switch("passL", "-L" & cefDir & "/Release")
  switch("passL", "-lcef")
elif defined(macosx):
  switch("passL", "-F" & cefDir & "/Release")
  switch("passL", "-framework")
  switch("passL", "Chromium Embedded Framework")
  switch("passL", "-Wl,-rpath,@loader_path/../Frameworks")
