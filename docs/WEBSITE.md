# Pokelet website

The public site uses plain HTML, CSS and JavaScript in [docs/site](site). The [GitHub Pages workflow](../.github/workflows/pages.yml) uploads that directory directly under `/pokelet/` from `main`. Cursor artwork, Studio screenshots, fonts and sounds are local. Directory badges load from their respective providers. The landing page uses public release metadata from GitHub to resolve download links. There is no bundler, backend or production JavaScript dependency.

## Design and interaction

| Element | Direction |
| --- | --- |
| Type and colour | Geist, warm paper, plum ink and violet accents. The darker palette follows the system appearance. |
| Hero | A composition of the four native characters on a dotted lilac backdrop. Each character can be selected directly. |
| Cursor | A compact header selector sets the character, colour, click response and sound. **Use normal cursor** switches the site effects off. |
| Motion | Short reactions across the page. Editable fields and native controls retain their usual cursors. Touch and keyboard activations use local feedback. Reduced Motion uses opacity feedback. |
| Product details | Native Studio screenshot, automatic downloads, installation guidance and a native FAQ disclosure. |

The browser preview offers Original, White and Black, five response levels and the built-in Soft Tap sound. Its pointer uses a 52 px transparent PNG with a hotspot at (16, 8), derived from the app’s 104-point canvas. The larger artwork uses WebP. The page remembers the cursor selection in local storage when available. Sound starts muted on every load. The native input acceptance page is at [Tests/Interactive/InputTargets.html](../Tests/Interactive/InputTargets.html).

## Preview locally

From the repository root:

```sh
preview_dir=$(mktemp -d)
ditto docs/site "$preview_dir/pokelet"
python3 -m http.server 4173 --bind 127.0.0.1 --directory "$preview_dir"
```

Visit [the local landing page](http://127.0.0.1:4173/pokelet/). Serving it under `/pokelet/` reproduces the Pages asset paths.

## Run the browser checks

The test tooling lives outside the production site. Use Node.js 22 or later.

The release-selection unit tests use only Node's built-in test runner and run in the required macOS CI job. They need no browser installation, npm packages, network or credentials. The full browser suite below remains a separate local check.

```sh
qa_dir=$(mktemp -d)
npm install --prefix "$qa_dir" playwright @axe-core/playwright
"$qa_dir/node_modules/.bin/playwright" install chromium firefox webkit
node --test Tests/Browser/releases.test.mjs
NODE_PATH="$qa_dir/node_modules" node Tests/Browser/landing.mjs
```

Set `POKELET_SITE_URL` for a different local server, or `POKELET_CHROME_CHANNEL=chrome` to use installed Google Chrome. The suite covers cursor variants across the page, alignment, mouse and keyboard reactions, restoration, touch, dragging, text editing, responsive navigation and automated accessibility. It also checks mobile navigation and download links when JavaScript is disabled or the site script fails to load. Release fixtures cover beta and stable downloads, asset validation, pagination, cache expiry, API failures and recovery.

## How downloads are selected

The site checks the [public GitHub Releases API](https://docs.github.com/en/rest/releases/releases#list-releases). It skips drafts and entries without an explicit stable or prerelease flag. It selects the newest stable release by publication time, using the higher numeric GitHub release ID to break ties. While only betas are published, it selects the newest beta. The release must have exactly one uploaded, non-empty DMG with a GitHub download URL matching the repository, release tag and asset name. A missing or ambiguous DMG, blocked request or unavailable JavaScript sends visitors to the [releases listing](https://github.com/smcnab1/pokelet/releases).

The current result is cached for five minutes in the browser tab. An open page refreshes at expiry when visible and checks freshness when it returns to view. Publishing a new release needs no website change.

## Google Search Console

Complete these steps after the website changes have been approved and published. The [XML sitemap](site/sitemap.xml) and [UTF-8 text sitemap](site/sitemap.txt) list the same canonical URLs. Keep both files, canonical tags and internal links in sync when changing a page path. The documentation tests check sitemap parity.

### Verify the URL-prefix property

1. Sign in to [Google Search Console](https://search.google.com/search-console/) with the Google account that will own the property.
2. Open the property selector, choose **Add property**, then choose **URL prefix**. Enter `https://smcnab1.github.io/pokelet/` including the trailing slash, and click **Continue**. Select that exact property if it already exists.
3. Choose **HTML tag** under the verification methods. Compare the tag Google provides with the `google-site-verification` tag in the `<head>` of the live [Pokelet homepage](https://smcnab1.github.io/pokelet/). Use **View Page Source** in a private browser window to check the public HTML. If your account’s tag is missing, add the exact tag provided by Google to `docs/site/index.html` through the usual site PR and approved publication process. Keep tags still used by other owners.
4. Once the tag is in the live HTML, click **Verify** in Search Console. Check **Settings → Ownership verification** and keep the tag in the published homepage so Google can recheck ownership.

[Google’s ownership verification guide](https://support.google.com/webmasters/answer/9008080)

### Verify publication and compare sitemap processing

1. After the approved Pages deploy succeeds, check out the deployed commit. GET both HTTPS sitemap URLs without following redirects and compare the response bodies with that commit:

   ```sh
   (
     set -o pipefail
     for ext in xml txt; do
       printf '%s\n' "sitemap.$ext"
       curl --fail --silent --show-error --max-time 30 \
         --write-out '%{stderr}HTTP %{http_code}; type=%{content_type}; redirect=%{redirect_url}\n' \
         "https://smcnab1.github.io/pokelet/sitemap.$ext" \
         | cmp - "docs/site/sitemap.$ext" || exit 1
     done
   )
   ```

   Require a byte match, direct HTTP 200 and no redirect for both. Expect `application/xml` (or `text/xml`) for XML and `text/plain` for text, with an optional charset. Do not submit if delivery checks fail.
2. In the verified property, open **Sitemaps**. Leave the existing XML entry in place. Under **Add a new sitemap**, enter `sitemap.txt` after the property prefix (or the [full text sitemap URL](https://smcnab1.github.io/pokelet/sitemap.txt) if there is no prefix) and submit once. If it is already listed, do not resubmit. After processing, compare the two entries' type, status, last read and discovered page count. The text sitemap passes when it reports **Success** and **4 discovered pages**.
3. Separately, use **URL Inspection** to check the indexed status of each page below. Record the indexing verdict, any reported reason and the Google-selected canonical. A live URL test checks fetchability, not whether a page is indexed.

   - `https://smcnab1.github.io/pokelet/`
   - `https://smcnab1.github.io/pokelet/animated-cursors-for-mac/`
   - `https://smcnab1.github.io/pokelet/presentation-pointer-for-mac/`
   - `https://smcnab1.github.io/pokelet/privacy/`

[Sitemaps report guide](https://support.google.com/webmasters/answer/7451001) · [URL Inspection guide](https://support.google.com/webmasters/answer/9012289)

Google reads robots rules from `https://smcnab1.github.io/robots.txt`. This project site publishes under `/pokelet/`, so use the Search Console sitemap submission above for discovery. [Google’s robots.txt specification](https://developers.google.com/crawling/docs/robots-txt/robots-txt-spec)

## Update artwork

Run the [native artwork exporter](../script/make_site_art.swift) on macOS. The example uses Pillow to encode the large previews as WebP and copies the cursor PNGs directly.

```sh
art_dir=$(mktemp -d)
swiftc Pokelet/Models/{Preferences,KeyCodeNames,CursorGeometry,ClickCadence}.swift \
  Pokelet/Cursor/{PointerArt,PointerLayer,PresenterArm}.swift script/make_site_art.swift -o "$art_dir/render"
"$art_dir/render" "$art_dir/png"
python3 - "$art_dir/png" <<'PY'
from pathlib import Path
from shutil import copyfile
from PIL import Image
import sys

destination = Path("docs/site/assets/characters")
for source in Path(sys.argv[1]).glob("*.png"):
    if source.stem.endswith("-cursor"):
        copyfile(source, destination / source.name)
    else:
        with Image.open(source) as artwork:
            artwork.save(destination / f"{source.stem}.webp", quality=88, method=6)
PY
```

The app icon and Soft Tap sound also come from the repository. The Studio image uses the [compact light](screenshots/pokelet-studio-presenter-compact-light.png) and [wide dark](screenshots/pokelet-studio-presenter-preview-dark.png) captures of Presenter Arm. The site serves WebP copies at their original aspect ratios. Phones use the compact capture for larger controls and text. The social preview is a 1,200 × 630 composition of the hero and original character art.
