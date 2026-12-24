# MangaPill shelf for Bookshelf · 0.5.0 preview

A KOReader user patch. It registers an independent Bookshelf source named **MangaPill**. It does not install another plugin, require Rakuyomi, replace MangaDex, or use a MangaDex or MangaPill account.

## Install on Kindle

1. Use a KOReader build with user patches enabled and Bookshelf with Shelf Source API v1. This preview targets Bookshelf 6.9.0. Back up your settings before testing.
2. Exit KOReader. Open the patch ZIP. Merge the included **patches** folder into **koreader/**. Keep all existing unrelated patches. The two relevant paths are `koreader/patches/2-bookshelf-mangapill.lua` and `koreader/patches/mangapill/` containing ten Lua files including the new `reader.lua`. Avoid a second nested patches folder.
3. Restart KOReader, connect Wi-Fi and open Bookshelf. Add a shelf, choose **Source / grouping → MangaPill → Recent chapters**. Use the shelf’s search icon to search MangaPill. Try **One Piece** or another title you know. The shelf uses the existing Bookshelf layout. Series boxes can show members after loading a series.
4. Tap a series to see its chapter list, newest first. Use Bookshelf's normal open gesture for a chapter. Use **Read now** for a temporary CBZ or **Download this chapter** for a permanent one. Check that the correct file opens, pages are in order and reopening resumes properly. Only access and save content you are authorized to use.
5. Long-press a series and choose **Follow**. Add separate **Following**, **New chapters**, or **Downloads** shelves with the same source picker. Pull down on Following or New chapters to check for updates. The update count uses the newest chapter at follow time or the last acknowledgement saved in an earlier version. This is independent of KOReader's book progress.

**Upgrading from an earlier preview** — Exit KOReader and merge the new **patches** folder as in step 2. Update the MangaPill loader and its ten modules together. Keep your existing settings, cache and downloads. Your shelves carry over.

## Chapter navigation and read-ahead in 0.5.0

Turn forward **past the final page** of a MangaPill chapter. Instead of **Book status** or **Open next file**, choose **Next chapter**, **Previous chapter** or **Close chapter**. Tap outside to stay on the last page. The patch follows the series listing, not alphabetical filenames. Alternate uploads of a chapter number count once. At the start or end of the list, only available directions appear. Use **Refresh chapter list** to check for new releases.

**Read now** prepares the first chapter, then tries to cache just the next one while you read. It does not turn Wi-Fi on, start a new batch, or keep fetching chapters until you open another one. It reuses saved and temporary copies. Opening a permanent download directly does not start read-ahead. Choosing a missing chapter requires Wi-Fi.

If you finish early, **Next chapter** waits for the same transfer instead of downloading twice. Choose **Stay here** to prevent the automatic switch. If read-ahead failed, selecting **Next chapter** tries again. The current chapter stays open until the other file is ready. Read-ahead uses the same storage checks and 100 MiB cache target. If the open chapter and its successor together exceed the target, cleanup runs again after closing or switching.

**All CBZ files**, including those outside MangaPill, get **Fit: Full** and **View mode: Page** once on first open after updating. This replaces previous view settings once, not reading progress. Later manual view changes stick for that file. Other formats and non-MangaPill end menus are unchanged.

## Network performance

- **Read now** and saved downloads reuse one HTTPS connection for pages in the same chapter when the server allows it. The patch downloads one image at a time, verifies the complete CBZ and then opens it without changing image quality.
- If the server closes an idle connection, the patch can reconnect once before receiving a response. It does not retry HTTP errors or interrupted image bodies. Proxies and builds without the required LuaSocket/LuaSec APIs use the previous download path.
- Opening a series moves its pending chapter-list lookup ahead of queued covers. Search results and requested chapter lists display without waiting for the background cover refresh timer. Individual chapters also avoid repeated folder scans and, on supported builds, a separate network check on the UI thread.

## Cover numbers

The upper-right box on a series shows the total from its MangaPill chapter list. Alternate uploads of the same number count once. Tap the cover to see numbered chapter covers. Fractional numbers are preserved. Unnumbered specials show **Sp.**

The patch reuses cached chapter lists. For visible online series without a cached list, it looks up totals in the background, one series at a time. **…** means loading and **?** means the total is unavailable. Downloads and local stacks use cached lists only. Pull down inside an online series to refresh its list.

## Download chapters from a series

1. Search for a series. If you have opened it before, pull down in the chapter list to refresh it. The batch uses the chapter list available when you start.
2. Long-press the series and choose **Download**. On an individual chapter, use **More Download options** to reach the same menu.
3. Choose **Next 5 unread**, **Next 10 unread**, **Next 20 unread**, **Custom unread amount**, **Chapter range**, **All unread** or **Entire series**. Counts start with the earliest unread chapter missing from permanent storage. Ranges include both endpoints, for example `10-25.5`. Range and entire-series selections include previously read chapters.
4. Check how many chapters need fetching, how many can move from cache and how many are already saved. Tap **Start batch**. For a Kindle with limited space, try **Next 5 unread** first.
5. Reopen **Download** for progress, **Pause** or **Cancel remaining**. One batch runs at a time, one chapter at a time. Completed chapters stay in **Downloads**. After a pause, connection failure or restart, choose **Resume missing chapters** to recheck the original selection. An interrupted chapter may need to start over.

A progress bar follows completed pages within each chapter and shows overall batch progress. The short time estimate appears once the first pages arrive and adjusts to transfer speed. It can change when chapters vary in length. Choose **Continue in background** to hide the panel. For an active batch, reopen **Download** to bring it back.

### What counts as saved or read?

- A batch keeps one upload per chapter number in each series. Fractional chapters stay separate. Specials without a number use their MangaPill ID. If you select a different upload individually and the patch already tracks a local copy, it asks before fetching another edition.
- The patch checks its download index and the ID suffix in the current MangaPill download folder. It waits for matching transfers and moves an unchanged temporary copy instead of downloading it again. It cannot reliably identify unrelated files from other apps or files moved outside the folder.
- Unread selections use local KOReader chapter progress. A completed status or at least 99% progress counts as read. An explicit new status counts as unread. The patch records progress on close so it can remember finished chapters after cache cleanup.

## Manage storage from Bookshelf Home

- Long-press a MangaPill series and choose **Delete options**. For a local series on Home, choose the source you want to manage. **Bookshelf options…** opens the original series menu. For a single chapter, long-press the chapter, open its source tab and choose **Delete options → Delete this file…**.
- **Delete read chapters…** uses KOReader completion or at least 99% progress. For MangaDex, a locally stored finished flag can also count when the file has no progress.
- **Select files…** lets you mark files across multiple pages. Use **Review selection** to check the counts. **Delete chapter range…** includes both endpoints and excludes whole volumes. **Keep latest 10 chapters…** keeps the ten highest distinct saved chapter numbers, including alternate uploads of those numbers. It leaves temporary files and unnumbered specials alone. It can delete older unread chapters.
- **Clear temporary copies…** only targets temporary reading copies. **Delete all downloads…** includes temporary copies and unread files. It applies to the full series in the selected source, even if Home is filtered.
- Review the source, title, estimated file size and unread count. **Delete** permanently removes the confirmed CBZs. Tap **Cancel** to leave everything in place. The patch keeps KOReader sidecars and follows. Exact page recovery depends on reopening the same edition and path. KOReader history follows your normal deletion preferences.
- Close any open chapter first. The manager skips open files and rechecks ownership, file size and modification time after confirmation. For MangaPill, finish or cancel a pending batch for that series before cleanup. A paused batch still counts. No automatic deletion of permanent downloads is enabled.

## Moving on from other sources

Long-press an older recognized series on Home and choose **Find on MangaPill**. Select the correct result and follow it. Check chapter numbers and save a range starting where you left off. No accounts, files or progress are transferred between sources. The patch cannot detect duplicate chapters across sources.

- **Rakuyomi** and **Bookshelf–Rakuyomi Link** can be disabled. Keep the old downloads, generated sidecars, the Link record in `koreader/settings/rakuyomi-link.json` and any custom storage path in Rakuyomi settings. The manager uses the exact series name in verified Link metadata. If two old series share a name, review individual files carefully. Files without a matching Link record and unchanged generated metadata stay outside this manager.
- **MangaDex** files must be indexed by Bookshelf and inside the current MangaDex download folder. A volume is one file. Deleting it removes every chapter in the volume. The confirmation flags whole volumes. **Keep latest 10 chapters…** is unavailable for lists containing volumes. **MangaDex options…** opens the original menu.
- The Home menu integration targets Bookshelf 6.9.0. On incompatible builds, use the MangaPill series menu to manage MangaPill files. After a change, refresh Home if a stale cover remains.

## Storage and operation

- Downloads check free space before fetching a chapter and before adding each file to the CBZ. They aim to leave 100 MiB free plus room for ZIP headers. The preview counts chapters, not bytes. A large batch can pause before completion.
- The pending selection lives in `koreader/settings/bookshelf-mangapill.json.queue`. Resume or cancel from the patch menu. Cancelling clears the plan and keeps completed chapters.

- Read now prepares one complete chapter before opening. It does not stream individual pages. If the shelf closes during the request, reopen the chapter when ready. Tap a pending chapter to cancel. Keep KOReader open while jobs finish.
- Temporary CBZs are under `koreader/cache/bookshelf-mangapill/`. Local cleanup targets 100 MiB of tracked temporary CBZs after a successful download. A new chapter needs free space before cleanup. The current file and changed files are protected. Covers, chapter lists, sidecars and incomplete jobs are separate from this limit.
- Permanent downloads go to **MangaPill/** inside your configured KOReader home. They include ComicInfo.xml. Choosing to keep an existing temporary chapter moves it and asks KOReader to relocate its metadata. Moving between filesystems may fail. An existing destination is never intentionally replaced.
- Followed titles, update markers and file locations are saved in `koreader/settings/bookshelf-mangapill.json`. Downloads shows permanent files tracked by this patch. Use that shelf offline. Search and recent results are kept in memory for the session. Pull down to refresh cached lists.
- No account sync, always-on update checks, or volume merging. MangaPill has its own catalog and does not inherit MangaDex account settings, content filters or parental controls. Keep this in mind on a shared device.
- Site HTML, CDN availability, Kindle TLS support, Wi-Fi or changes in Bookshelf can affect functionality. This patch reads public pages without a browser. It rejects unrecognized image hosts, redirects, invalid image signatures, page gaps, and unexpectedly large responses. It does not attempt to bypass access restrictions. A repeated HTTP failure means stop and check service availability.

## Troubleshooting and removal

- No source in the picker? Verify the two install paths, enable user patches and Bookshelf, restart, then look for MangaPill in KOReader's crash.log. Do not enable or disable Rakuyomi for this patch.
- **Cannot check storage. Download stopped.** Earlier previews expected three values from KOReader’s storage check. Versions from 0.3.1 onward also accept the older two-value report. Install the update, restart KOReader and choose **Download → Resume missing chapters**. Keep the queue and completed files. If the check still fails, note the displayed folder and reason along with your KOReader version.
- **Low storage** means the next write would leave too little headroom. Free space and resume. If a batch blocks cleanup for that series, cancel the remaining batch first. Completed downloads stay in place.
- Missing results? Verify Wi-Fi, pull down to refresh and try another title. A request interrupted during suspend may need retrying. If there is an unfinished .part file, close KOReader and inspect the specific temporary file before moving it aside.
- To disable, exit KOReader and rename `2-bookshelf-mangapill.lua` to `2-bookshelf-mangapill.lua.disabled`. Restart KOReader. Existing MangaPill shelves can be hidden or removed. To uninstall, remove just the loader and the accompanying mangapill folder. Saved manga remain on the device. Keep the JSON file for restores. Back up any progress you want before cleaning temporary data.

## Validation

Run `python tests/mangapill.py` from the repository root with Python and `lupa==2.9`. This uses LuaJIT and simulated KOReader widgets, networking, process scheduling and archive APIs. It checks registration, search, local follows, update counts, image failures, CBZ metadata, offline reopening, cache protection, chapter selection, duplicate uploads, overlapping transfers, two- and three-value storage reports, failed checks, low storage during a download, cancellation and restart recovery. The tests count image requests and verify that repeating a completed series fetches no additional pages. Storage tests cover all three sources with disposable files, confirmation, changed files, open chapters, out-of-folder entries, volumes, retained completion and the MangaPill search shortcut. It also checks cover placement, fractional numbering, shared lookups, page progress updates and time estimates. The test suite does not contact MangaPill.

The suite also runs `tests/page_session.lua`. It checks a simulated 20-page chapter on one connection, page contents, connection closure and recovery, proxy and older-build fallback, HTTP errors, size limits and interrupted bodies. Other checks cover foreground queue priority, folder scan counts and rechecking for downloads after a Wi-Fi prompt.

The reader simulation in `tests/reader.lua` checks chapter order, offline use, opening a saved chapter, one-chapter read-ahead, switching during a transfer, dismissal, failed requests, cleanup, CBZ defaults and unrelated files.

Desktop checks confirmed that the image server supports HTTP/1.1 connection reuse on sample covers. No physical Kindle or full live chapter download was tested. On device, try **Read now** in the middle of a series, turn past the last page, then try each direction. Confirm that a regular CBZ still uses the native end menu.
