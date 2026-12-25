# Contributing to KeyThock

KeyThock is an independently maintained macOS menu bar app (`lei1024/keythock`), originally based on [halitsever/keycream](https://github.com/halitsever/keycream) (MIT) with sound sets and design ideas from Kliq and Tics (see `THIRD_PARTY_NOTICES.md`).

## Report bugs & feature requests

Open an [issue](https://github.com/lei1024/keythock/issues/new) on `lei1024/keythock`. For a bug, include:
- macOS version and Mac chip (`Apple Silicon` / `Intel`)
- KeyThock version
- Steps to reproduce and expected behavior

## Build & test locally

Requires macOS 14+ and Command Line Tools (`xcode-select --install`). Full Xcode is not required.

```sh
swift test
./build.sh
./build/KeyThock.app/Contents/MacOS/KeyCream --self-test
```

See `AGENTS.md` for the architecture map and important signing/permission gotchas.

## Licensing of sound packs

Bundled sound sets have their own licenses — record any newly added recording in `THIRD_PARTY_NOTICES.md`. Only add packs that allow redistribution (e.g., MIT or explicit CC0/CC-BY).

[![Powered by Alma](https://alma.now/badge.svg)](https://alma.now)
