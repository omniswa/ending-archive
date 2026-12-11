# Ending Archive

An Android-only Flutter e-book reader for the catalog at
`https://ending-archive.github.io/books.json`.

## Architecture

Feature-first, with `domain` (entities and repository contracts), `data`
(implementations) and `presentation` (Riverpod controllers and widgets).

* **State:** Riverpod 3 `Notifier` / `AsyncNotifier` with immutable models,
  `AsyncValue` for loading and errors, and a sealed `DownloadState`.
* **Dependency injection:** the database, preferences and documents directory are
  created in `main()` and injected through `ProviderScope` overrides.
  Repositories are exposed by their interfaces.
* **Lints:** `flutter_lints` plus strict casts, inference and raw types.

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
* **Text books** are split into viewport-fitted sections. They can be read with
  continuous vertical scrolling or horizontal page swipes.
* The scrolling choice applies to both readers; page spacing applies to PDFs
  and continuous text scrolling.
* **Percent** is current page / total pages; the last page counts as finished.
* **Reset to default** restores all display settings and the app theme.