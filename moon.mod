name = "unmbt/http-server-upload"

version = "0.1.0"

readme = "README.md"

repository = "https://github.com/unmbt/http-server-upload"

license = "MIT"

keywords = [
  "http",
  "upload",
  "fileupload",
  "server",
  "cli",
  "native",
  "wasm",
  "moonx",
]

description = "Zero-configuration command-line HTTP file upload server written in MoonBit (Native & Wasm)"

preferred_target = "native"

supported_targets = "native+wasm"

import {
  "moonbitlang/regexp@0.3.7",
  "unmbt/cac@0.1.2",
}
