# Ending Archive

An Android-only Flutter e-book reader for the catalog at
`https://ending-archive.github.io/books.json`.

## Setup

Requirements: Flutter **3.50 or newer** (Dart 3.14+), Android Studio or the
Android SDK and NDK, JDK 17+, and an Android device or emulator (API 24+).

1. Generate the Android host project in a new folder:
   ```sh
   flutter create --platforms=android --org com.endingarchive ending_archive
   ```
2. Copy `lib/` (delete the generated one first), `pubspec.yaml`,
   `analysis_options.yaml` and `README.md` from this package into it.
3. **Add the internet permission** to `android/app/src/main/AndroidManifest.xml`,
   directly inside `<manifest>`. Without it, release builds cannot reach the
   archive (debug builds get it from a separate manifest, which hides this).
   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   ```
   Optionally set `android:label="Ending Archive"` on `<application>`.
4. Fetch, check and run:
   ```sh
   flutter pub get
   flutter analyze
   flutter run
   flutter build apk --release   # signing: see Flutter's Android deployment guide
   ```

## Architecture

Feature-first, with `domain` (entities and repository contracts), `data`
(implementations) and `presentation` (Riverpod controllers and widgets).

```
lib/
  main.dart, app.dart          bootstrap and dependency overrides
  core/                        config, URL resolver, errors, database, DI, theme
  features/
    catalog/                   books.json sync and cache, search/sort/filter, home
    library/                   SQLite records, downloads, versions, progress
    reader/                    PDF and text readers, scrubber, contents, settings sheet
    settings/                  display preferences, About & Storage
```

* **State:** Riverpod 3 `Notifier` / `AsyncNotifier` with immutable models,
  `AsyncValue` for loading and errors, and a sealed `DownloadState`.
* **Dependency injection:** the database, preferences and documents directory are
  created in `main()` and injected through `ProviderScope` overrides.
  Repositories are exposed by their interfaces.
* **Lints:** `flutter_lints` plus strict casts, inference and raw types.

## Packages

| Package | Use |
|---|---|
| `pdfrx` 3.5.0 (pinned) | PDFium-based viewer: lazy page rendering, pinch zoom, paging, outline |
| `material_ui` | Material widgets (`package:flutter/material.dart` is deprecated since 3.50) |
| `flutter_riverpod` | State and dependency injection |
| `dio` | Catalog fetch and cancellable downloads |
| `sqflite`, `path`, `path_provider` | Metadata, progress and files |
| `shared_preferences` | Reader and theme settings |
| `cached_network_image`, `flutter_cache_manager` | Cover disk cache |

Typography uses Android's built-in serif and sans-serif families, so it works
offline without bundled or downloaded fonts.

### Android native requirements (pdfrx)

* PDFium is bundled through Dart **native assets** (`pdfium_flutter`). The binary
  is downloaded **at build time**, so the first build needs network access.
* Install the NDK: Android Studio > SDK Manager > SDK Tools > NDK (Side by side).
  Keep the generated `ndkVersion = flutter.ndkVersion` unless Gradle asks for a
  newer one.
* ABIs: arm64-v8a, armeabi-v7a, x86, x86_64. `flutter build appbundle` or
  `flutter build apk --split-per-abi` keeps downloads smaller.
* `minSdk` is Flutter's default.
* `pdfrx` 3.x is very new and releasing often. Upgrade deliberately and re-test
  the reader.

## URL resolution

`core/utils/url_resolver.dart`:

| Catalog value | Result |
|---|---|
| `https://example.com/book.pdf` | used as is (`http://` too) |
| `covers/a.webp` | `https://ending-archive.github.io/covers/a.webp` |
| `/books/a.pdf` | `https://ending-archive.github.io/books/a.pdf` |

Android blocks cleartext traffic by default, so an absolute `http://` URL will
fail to load unless you add a network security config. HTTPS is recommended.

The file type comes from the URL path: `.pdf` (or no extension) opens in the PDF
reader, `.txt` in the text reader, anything else is reported as unsupported.

## Offline, storage and versions

* **Catalog:** network first. A response is cached only after it parses, and the
  cached copy is used when the network fails. Malformed entries are skipped.
* **Covers:** cached on disk for a year and prefetched after each online sync.
* **Books:** downloaded to `<documents>/books/` through a `.part` file. PDFs are
  checked for a PDF header before replacing anything.
* **SQLite (`books` table):** metadata, local file, download status, downloaded
  version and URL, page count, current page, percent, viewport offset, zoom and
  last-read time. Syncing never overwrites local state.
* **Versions:** if `version` (or the file URL) differs from the downloaded copy,
  the card shows **UPDATE**. Opening it offers to update or keep reading the old
  copy. Updating keeps the page number and resets the viewport offset.
* **Removed books:** downloaded books stay listed even if they leave the catalog.

## Reader behaviour

* Tap toggles the overlay bars; double-tap zooms in and back; pinch zooms.
* Sepia and Night apply a colour matrix to page images only
  (`PdfViewerParams.pageImageColorFilter`), so the surrounding UI is not
  filtered. Night inverts lightness while roughly keeping hue; photos will still
  look inverted in brightness.
* **PDFs** always fit page width. Page spacing sets the gap between pages.
* **Text books** are split into viewport-fitted sections. They can be read with
  continuous vertical scrolling or horizontal page swipes; position is saved by
  section, not by scroll offset within it.
* The scrolling choice applies to both readers; page spacing applies to PDFs
  and continuous text scrolling.
* **Percent** is current page / total pages; the last page counts as finished.
* **Reset to default** restores all display settings and the app theme.

## First-run checklist

Items marked * rely on `pdfrx` behaviour that only a device can confirm.

- [ ] `flutter analyze` is clean
- [ ] Catalog and covers load; airplane mode still shows them
- [ ] A text book opens and resumes on the same section
- [ ] A multi-hundred-page PDF downloads, opens and scrolls smoothly*
- [ ] Close and reopen a PDF: same page, position and zoom*
- [ ] Switch scrolling and spacing mid-book: the page is kept*
- [ ] Page swipe fits width in portrait and landscape*
- [ ] Single tap and double tap behave as described*
- [ ] Sepia and Night update immediately*
- [ ] Contents button appears for a PDF with bookmarks
- [ ] Bump a book's `version`: UPDATE appears
- [ ] Release APK reaches the network (permission in step 4)
