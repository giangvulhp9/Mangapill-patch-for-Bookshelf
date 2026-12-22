# MangaPill shelf for Bookshelf · 0.1.0 preview

A KOReader user patch. It registers an independent Bookshelf source named **MangaPill**. It does not install another plugin, require Rakuyomi, replace MangaDex, or use a MangaDex or MangaPill account.

## Install on Kindle

1. Use a KOReader build with user patches enabled and Bookshelf with Shelf Source API v1. This preview targets Bookshelf 6.9.0. Back up your settings before testing.
2. Exit KOReader. Open the patch ZIP. Merge the included **patches** folder into **koreader/**. Keep all existing unrelated patches. The two relevant paths are `koreader/patches/2-bookshelf-mangapill.lua` and `koreader/patches/mangapill/` containing four Lua files. Avoid a second nested patches folder.
3. Restart KOReader, connect Wi-Fi and open Bookshelf. Add a shelf, choose **Source / grouping → MangaPill → Recent chapters**. Use the shelf’s search icon to search MangaPill. Try **One Piece** or another title you know. The shelf uses the existing Bookshelf layout. Series boxes can show members after loading a series.
4. Tap a series to see its chapter list, newest first. Use Bookshelf's normal open gesture for a chapter. Use **Read now** for a temporary CBZ or **Download and keep** for a permanent one. Check that the correct file opens, pages are in order and reopening resumes properly. Only access and save content you are authorized to use.
5. Long-press a series and choose **Follow**. Add separate **Following**, **New chapters**, or **Downloads** shelves with the same source picker. Pull down on Following or New chapters to check for updates. Choose **Mark updates seen** in the series menu when caught up. The baseline is the newest chapter at follow time or the last manual acknowledgement. This is independent of KOReader's book progress.

## Storage and operation

- Read now prepares one complete chapter before opening. It does not stream individual pages. If the shelf closes during the request, reopen the chapter when ready. Tap a pending chapter to cancel. Keep KOReader open while jobs finish.
- Temporary CBZs are under `koreader/cache/bookshelf-mangapill/`. Local cleanup targets 100 MiB of tracked temporary CBZs after a successful download. A new chapter needs free space before cleanup. The current file and changed files are protected. Covers, chapter lists, sidecars and incomplete jobs are separate from this limit.
- Permanent downloads go to **MangaPill/** inside your configured KOReader home. They include ComicInfo.xml. Choosing to keep an existing temporary chapter moves it and asks KOReader to relocate its metadata. Moving between filesystems may fail. An existing destination is never intentionally replaced.
- Followed titles, update markers and file locations are saved in `koreader/settings/bookshelf-mangapill.json`. Downloads shows permanent files tracked by this patch. Use that shelf offline. Search and recent results are kept in memory for the session. Pull down to refresh cached lists.
- No account sync, always-on update checks, or volume merging. MangaPill has its own catalog and does not inherit MangaDex account settings, content filters or parental controls. Keep this in mind on a shared device.
- Site HTML, CDN availability, Kindle TLS support, Wi-Fi or changes in Bookshelf can affect functionality. This patch reads public pages without a browser. It rejects unrecognized image hosts, redirects, invalid image signatures, page gaps, and unexpectedly large responses. It does not attempt to bypass access restrictions. A repeated HTTP failure means stop and check service availability.

## Troubleshooting and removal

- No source in the picker? Verify the two install paths, enable user patches and Bookshelf, restart, then look for MangaPill in KOReader's crash.log. Do not enable or disable Rakuyomi for this patch.
- Missing results? Verify Wi-Fi, pull down to refresh and try another title. A request interrupted during suspend may need retrying. If there is an unfinished .part file, close KOReader and inspect the specific temporary file before moving it aside.
- To disable, exit KOReader and rename `2-bookshelf-mangapill.lua` to `2-bookshelf-mangapill.lua.disabled`. Restart KOReader. Existing MangaPill shelves can be hidden or removed. To uninstall, remove just the loader and the accompanying mangapill folder. Saved manga remain on the device. Keep the JSON file for restores. Back up any progress you want before cleaning temporary data.

## Validation

Run `python tests/mangapill.py` from the repository root with Python and `lupa==2.9`. This uses LuaJIT and simulated KOReader widgets, networking, process scheduling and archive APIs. It checks registration, search, local follows, update counts, image failures, CBZ metadata, offline reopening and cache protection. It does not contact MangaPill.

Desktop checks also exercised the parser against public HTML and checked the response headers for sample images. No physical Kindle or full live chapter download was tested. This is an initial device-test build.
