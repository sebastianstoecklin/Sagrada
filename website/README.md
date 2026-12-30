# Sagrada website

A standalone static site. No build tool, package installation, external fonts or analytics. Open `index.html` directly or run `ruby -run -e httpd website -p 8080 -b 127.0.0.1` from the repository root, then visit <http://127.0.0.1:8080/>.

## GitHub Pages

1. On GitHub, open **Settings → Pages → Build and deployment**. Set **Source** to **GitHub Actions**. The branch option publishes only the root or `docs/`, not `website/`.
2. Go to **Actions → Deploy website**. If the workflow is disabled, choose **Enable workflow** only when ready to publish. Choose **Run workflow**, select `main` and run it. The [workflow](https://github.com/sebastianstoecklin/Sagrada/blob/main/.github/workflows/pages.yml) publishes only `website/`.
3. Open the URL in the deployment summary. With the default project URL this is <https://sebastianstoecklin.github.io/Sagrada/>. Allow a few minutes for the first deployment.

After Pages is enabled, pushes to `main` that change `website/` or the workflow deploy automatically. You can also rerun the workflow manually. If it is unavailable, check repository Actions permissions and the `github-pages` environment’s branch rules. No custom domain or personal access token is required.

## Updating the site

The screenshot gallery uses WebP copies in `assets/screenshots/` (up to 2560 px wide). Keep the matching PNGs in `docs/assets/screenshots/` for the repository and release archive. Check all five views, keyboard navigation and the full-size image links when updating the gallery.

Keep asset URLs relative so the site works under `/Sagrada/`. For a release, update the version label and both release URLs in `index.html`. Test Dwindle, Floating and Scrolling using a keyboard and a pointer. Verify that Swap is disabled in Floating and works again after switching back. Check narrow layouts and Reduce Motion. The Preview window reuses `resources/appicon.icon/Assets/stained-glass.png` as `assets/glass.png`; `assets/icon.png` is the 256 px AppIcon from the asset catalog.
