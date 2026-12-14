## Asserts that every bound enum constant has the same integer value as
## its C counterpart in the pinned CEF distribution. Expected values are
## emitted by tools/generate_bindings.nim from a generated C probe into
## tests/enum_offsets.nim.

import cef/raw/cef_all

include enum_offsets

echo "t_enums: all enum values match the C headers"
