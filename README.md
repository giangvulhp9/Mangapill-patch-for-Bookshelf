# MangaPill for Bookshelf

Search MangaPill, follow series and read chapters in KOReader’s Bookshelf. This user patch works alongside MangaDex. You don’t need Rakuyomi, an account or another plugin.

## Install or update

This **v0.4.0 preview** targets Bookshelf 6.9.0. Enable user patches in KOReader and make sure Bookshelf is installed.

1. [Get the MangaPill patch ZIP](./bookshelf-mangapill-patch-0.4.0.zip). On GitHub, click **Download raw file**.
2. Exit KOReader and unzip the download. Merge the included `patches` folder into `koreader/`. The loader should be at `koreader/patches/2-bookshelf-mangapill.lua`, with the modules in `koreader/patches/mangapill/`.
3. Restart KOReader and connect to Wi-Fi.

**Upgrading from an earlier preview?** Replace only the MangaPill patch files. Keep your settings, shelves and downloads.

**Install the full patch folder** to get the new cover boxes and progress bar. If you had a paused batch, long-press a series and choose **Download → Resume missing chapters**.

## Switching to MangaPill

You can use just **Recent chapters**, **Following** and **Downloads**. On Bookshelf Home, long-press an older linked Rakuyomi or downloaded MangaDex series and choose **Find on MangaPill**. Open the matching result, long-press its cover and choose **Follow**.

Check where you left off. Use **Chapter range** for your first download if you already have earlier chapters from another source. Reading progress and duplicate checks are separate for each source.

## Read your first chapter

1. Open Bookshelf and choose **Add shelf → Source / grouping → MangaPill → Recent chapters**.
2. Tap the search icon, enter a title and tap a series cover. Chapters appear newest first.
3. Tap a chapter. Choose **Read now** to open a temporary copy or **Download this chapter** to save it for offline reading. Both options download the whole chapter before you can read it.

The upper-right box on a series cover shows the total number of distinct chapters. Tap the cover to see the chapter numbers in the same corner, including decimals like **4.5**. A new total may take a moment to load.

## Choose your shelves

Start with **Recent chapters**. Add any other shelf you want using the same MangaPill menu.

| Shelf | What it shows |
| --- | --- |
| **Recent chapters** | Recent releases across MangaPill. Search here to find a series. |
| **Following** | Series you follow. Long-press a series cover and choose **Follow**. |
| **New chapters** | Releases since you followed the series or last acknowledged updates in an earlier version. |
| **Downloads** | Chapters you saved with this patch. You can read them offline. |

Pull down on **Following** or **New chapters** to check for updates.

## Download several chapters

1. Long-press a series cover and choose **Download**. From a chapter’s Actions tab, choose **More Download options**.
2. Try **Next 5 unread** if space is limited. You can also choose 10, 20, a custom count, a range such as `10-25`, **All unread** or **Entire series**.
3. Review the counts and tap **Start batch**. Keep KOReader open. Reopen **Download** to check progress, pause, resume or cancel. Completed chapters stay saved.

The progress bar shows the current chapter, overall percentage and estimated time left, such as **30s** or **2m**. Choose **Continue in background** to hide it while you browse.

Batches skip saved chapters, reuse unchanged temporary copies and keep one upload per chapter number. The patch may miss files from other apps or files you moved. It pauses when space runs low to help keep 100 MiB free.

## Free up space

1. Long-press a series on **Bookshelf Home** or a MangaPill shelf and choose **Delete options**. If you see several sources, choose one.
2. Choose **Delete read chapters** to keep unread files. You can also select files, enter a chapter range, keep the latest 10 saved chapters, clear temporary copies or delete all downloads for that series.
3. Check the file count, unread count and estimated space. Tap **Delete** only when ready. Deletion is permanent. The patch keeps your reading metadata and follows.

For one chapter, long-press it, open its source tab and choose **Delete options → Delete this file**. Finish or cancel any pending batch for that series first.

**Keeping older downloads?** Keep the old Rakuyomi files, Link metadata and `rakuyomi-link.json` so the patch can identify them. You can disable Rakuyomi and Link. Neither plugin needs to run.

See the [detailed guide](./bookshelf-mangapill-patch/README.md) for storage locations, troubleshooting and removal. Desktop tests passed. Kindle testing is still pending for this version.

## Development

[Lua source](./bookshelf-mangapill-patch/patches/) and [desktop tests](./tests/mangapill.py) are included. With Python and `lupa==2.9`, run `python tests/mangapill.py` from the repository root.
