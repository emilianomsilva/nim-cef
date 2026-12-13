## nim-cef: modern Nim bindings for the Chromium Embedded Framework (CEF).
##
## `import cef` gives you the generated raw C API bindings
## (cef/raw/cef_all.nim, re-exported here) plus the safe core wrappers in
## cef/core/. All real work (settings, handlers, message loop) is done
## through the raw layer; cef/core grows the safe surface over time.

import cef/raw/cef_all
export cef_all

import cef/core/strings
export strings

import cef/core/refs
export refs

import cef/core/bridge
export bridge

import cef/core/resource_manager
export resource_manager
