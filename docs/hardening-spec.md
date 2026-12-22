# Hardening and extension pass: spec and plan

## Behaviour and acceptance

Numbers match the review list of 2026-12-22.

| # | Behaviour | Accepted when |
|---|---|---|
| 1 | Extension sends `auto`; a host with no prompt treats `ask` as `auto` | host test saves an `ask` request |
| 2 | Save panel's full path wins | unit test on the routing function |
| 3 | Removing or re-indexing leaves no full-text rows; old indexes rebuilt | stale-term test |
| 4 | Indexing one folder never removes another's entries | two-folder test |
| 5 | Search result lands on the general clipboard; service offered everywhere | plist test |
| 6 | Host answers `--version` and exits | build script runs with a terminal |
| 7 | Quick Action uses the clicked paths, Finder only as fallback | script test |
| 8 | Typed names lose path separators and leading dots, gain `.md` | script test |
| 9 | Empty notes accept a save | unit test |
| 10 | Settings window edits save folders and search folders | settings model tests |
| 11 | App and host read one shared defaults suite | settings model tests |
| 12 | Same URL, unedited file, regenerated reply: rewrite, keeping the old text in `.history/` | saver test |
| 13 | Search covers destinations too, and `.txt` | indexer tests |
| 14 | `data:` images become files in `<name>.assets/` | saver and exporter tests |
| 15 | A sanitiser turns a saved chat page into a committable fixture | node test |
| 16 | One install script, one version number, CI on push | version test, CI run |
| 17 | Image-only clipboard saves an image file | exporter test |
| 18 | Menu bar icon, global hotkey, recent saves, undo to Trash | model tests, manual check |
| 19 | Search window with platform and tag filters and a turn preview | store query tests, manual check |
| 20 | Import ChatGPT and Claude exports (`.json` or `.zip`) | importer tests |

## Non-goals

Network access, sync, notarisation, store submission, Safari.

## Invariants

- Never destroy text. A rewrite keeps the previous version; undo uses the Trash.
- A hand-edited file is never rewritten.
- An incomplete or shorter capture never replaces a longer file.

## Plan

Each tranche: tests, code, `scripts/test.sh`, commit, push.

1. Items 1 to 6 and 9.
2. Items 7 and 8.
3. Items 10, 11, 13: `AppSettings` over a shared suite, migration from `.standard`.
4. Items 12, 14, 17.
5. Items 18, 19: new files under `Clipboard_saver/UI/`, which the host build does not glob. The app stops terminating after each service.
6. Item 20.
7. Items 15, 16, docs.

Rollback: each tranche is one commit. The installer backs up the old app.

## Review record

Round 1: added the invariants; item 12 first overwrote on divergence, which loses
text, so it now archives to `.history/`. Item 14 must rewrite turns before the
merge decision, or a re-save would never match its own file.

Round 2: item 3 needs a schema bump so existing indexes are rebuilt. Item 11
cannot use the app's bundle id as a suite name. Item 18 conflicts with
terminate-after-service, so that goes. Item 15 live verification needs the
owner's signed-in pages and stays manual.

## Changes made while building

- Images go to a shared `assets/` folder, named by content hash.
- Search filters by platform, tag and modification date.
- A URL match also requires the same opening message.
- Fixed, though not among the 20 items: `append` destinations never worked, two
  conversations with the same title overwrote each other, and saving an HTML
  capture again made a duplicate.
- The installer re-signs the app after adding the browser host, which had been
  breaking the signature.
- Tests use their own settings suite and search index. They had been reading the
  user's.
- Not verified: the site adapters against live pages, the importer against a real
  export, the global shortcut, and the search preview pane.
