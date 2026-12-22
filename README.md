# Mangapill patch for Bookshelf

A KOReader user patch that adds MangaPill as a Bookshelf source. Search manga, follow series locally, check for updates and choose temporary reading or saved CBZ chapters. No extra plugin or account is required.

## Install the 0.2.0 preview

[Download the patch ZIP](./bookshelf-mangapill-patch-0.2.0.zip) and merge its **patches** folder into **koreader/**. Restart KOReader, then choose **Add shelf > Source / grouping > MangaPill** in Bookshelf.

Already using 0.1.0? Exit KOReader, merge the new **patches** folder and update just the MangaPill files. Keep your settings, shelves and saved CBZs.

Long-press a series and choose **Download chapters…**. Select the next 5, 10 or 20 unread chapters, a custom count, a range, all unread chapters or the entire series. Check the preview before starting. Batches skip saved chapters and move cached copies into Downloads. Reopen the menu to check progress, pause, resume or cancel.

Read the [installation guide](./bookshelf-mangapill-patch/README.md) for storage, troubleshooting and removal. This preview targets Bookshelf 6.9.0. Desktop tests passed. Physical Kindle testing is still pending.

## Development

[Lua source](./bookshelf-mangapill-patch/patches/) and [desktop tests](./tests/mangapill.py) are included. With Python and `lupa==2.9`, run `python tests/mangapill.py` from the repository root.
