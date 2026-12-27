# Sagrada artwork

The stained-glass panes echo Sagrada’s recursive tile splits. `sagrada.png` is the master artwork; the full-bleed version is in `resources/AppIcon.icon/Assets/stained-glass.png`.

To regenerate the app icon sizes, run `python script/build-branding.py` from the repository root with Pillow installed. Build the app with Xcode 26 or later for Icon Composer support. The website uses the existing artwork; see [website assets](../../../website/README.md).

The app, CLI and bundle identifier are `Sagrada.app`, `sagrada` and `com.sebastianstoecklin.sagrada`. Keep the [AeroSpace attribution and third-party notices](../../../legal/README.md) with redistributed builds.
