# Sagrada licenses and credits

Sagrada is an independent fork of [AeroSpace](https://github.com/nikitabobko/AeroSpace). The app and CLI are distributed under the [MIT license](LICENSE.txt). The original notice is **Copyright (c) 2023 Nikita Bobko**. Thank you to Nikita Bobko and the AeroSpace contributors for the window manager, CLI and command reference.

When redistributing copies or substantial portions of the software, retain the copyright and permission notices. Third-party components have their own terms.

## Swift dependencies

| Project | Used for | License text |
| --- | --- | --- |
| [HotKey](https://github.com/soffes/HotKey) | Global keyboard shortcuts | [MIT](third-party-license/LICENSE-HotKey.txt) |
| [ISSoundAdditions](https://github.com/InerziaSoft/ISSoundAdditions) | System volume control | [MIT](third-party-license/LICENSE-ISSoundAdditions.txt) |
| [swift-collections](https://github.com/apple/swift-collections) | Collection types | [Apache 2.0 with Runtime Library Exception](third-party-license/LICENSE-swift-collections.txt) |
| [TOMLDecoder](https://github.com/dduan/TOMLDecoder) | Configuration parsing | [MIT](third-party-license/LICENSE-TOMLDecoder.txt) |

The release ZIP includes these notices in `legal/`. In Finder, choose **Show Package Contents** on Sagrada.app and open `Contents/Resources/legal/` to read the installed copies.

## Historical components

- The [toml++](https://github.com/marzer/tomlplusplus) [MIT notice](third-party-license/LICENSE-tomlplusplus.txt) is retained for earlier versions.
- Older versions used a modified [JankyBorders helper](https://github.com/sebastianstoecklin/Sagrada/tree/main/vendor/jankyborders). Its sources remain under [GPLv3](https://github.com/sebastianstoecklin/Sagrada/blob/main/vendor/jankyborders/LICENSE), not Sagrada’s MIT license. The signed release ZIP includes the sources and modification notes under `source/vendor/jankyborders/`. The current app draws its own focus ring in Swift and does not launch the helper.
