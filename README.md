# Proofline

On-device grammar checker for macOS, using Apple's Foundation Models.

## Requirements
- Apple Silicon Mac, macOS 26 or newer, Apple Intelligence turned on
- Xcode 26 or newer

## Run
    ./build.sh
    open Proofline.dmg

Then drag Proofline onto the Applications folder.

Or open `Package.swift` in Xcode and press Run (the app icon only appears with `build.sh`).

## Release
Change the number in `VERSION`, then run `./release.sh`.

## Use
- Pick the text language in the sidebar, then paste your text.
- **Check grammar** (Cmd-Return) highlights mistakes. Click one for a comment, then Apply or Ignore.
- **Fix everything** (Cmd-Shift-Return) opens Before and After side by side.
  Click a green highlight to see why, or choose Keep original.

## Limits
The model is small: it can miss mistakes or suggest a wrong change, especially
outside English. Read the fixes before you use them.
