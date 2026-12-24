# MangaPill for Bookshelf

Find manga in KOReader and save chapters to read offline. You’ll need **KOReader** with user patches enabled and **[Bookshelf](https://github.com/AndyHazz/bookshelf.koplugin)** installed. No Rakuyomi or account needed.

## 1. Install or update

1. [Download MangaPill v0.5.0](./bookshelf-mangapill-patch-0.5.0.zip). On GitHub, click **Download raw file** (↓), then unzip the file on your computer.
2. Exit KOReader. Connect your Kindle by USB and open its `koreader` folder.
3. Copy the unzipped **`patches`** folder into **`koreader`**. If `patches` already exists, open both `patches` folders and copy the **two items inside**. When updating, replace only the MangaPill files.
4. Eject your Kindle, restart KOReader and connect to Wi-Fi.

Your files should look like this. Avoid `patches/patches/` and keep your other patches.

```text
koreader/
└── patches/
    ├── 2-bookshelf-mangapill.lua
    └── mangapill/
        ├── badges.lua
        ├── batch.lua
        ├── library.lua
        ├── parser.lua
        ├── progress.lua
        ├── reader.lua
        ├── source.lua
        ├── storage.lua
        ├── store.lua
        └── worker.lua
```

## 2. Set up two shelves

In Bookshelf, tap **Add shelf → Source / grouping → MangaPill**. Repeat for each shelf.

| Shelf | What to do |
| --- | --- |
| **Recent chapters** | Tap the search icon, enter a title and open a series. |
| **Downloads** | Find saved chapters and read them offline. |

The small box in the top-right corner shows the **total chapter count** on a series cover. Tap the cover to see **chapter numbers** instead.

## 3. Try it

![Three illustrated examples showing how to save one chapter, download five unread chapters, and delete finished chapters. Text steps follow.](./docs/quick-guide.svg)

<details>
<summary><strong>Show the steps as text</strong></summary>

- **One chapter** — Open the series, tap chapter 4 and choose **Download this chapter**. Open **Downloads** to read it later.
- **Five chapters** — Press and hold the series cover → **Download → Next 5 unread → Start batch**. Keep KOReader open while it downloads.
- **Finished chapters** — Press and hold the series cover → **Delete options → Delete read chapters**. Check for **0 unread**, then tap **Delete**.

</details>

**Deletion is permanent.** To choose exactly what to remove, go to **Delete options → Select files**, tick the chapters and tap **Review selection**. Check the count before tapping **Delete**.

## Read from chapter to chapter

Choose **Read now**. While you read, MangaPill can load **one chapter ahead** into the temporary cache over Wi-Fi. Turn past the last page to choose **Next chapter**, **Previous chapter** or **Close chapter**. If the next chapter is ready, it opens without another download.

All CBZs start with **Fit: Full** and **View mode: Page** the first time you open them after installing this update. Later changes you make for that file are remembered.

## Quick tips

- **Reading offline?** Opening a saved chapter directly from Downloads does not start automatic read-ahead.
- **Download interrupted?** Press and hold the series cover → **Download → Resume missing chapters**. Saved chapters are skipped.
- **Want updates?** Press and hold a series cover → **Follow**. Add the **New chapters** shelf and pull down to refresh.

[More help with storage, older downloads and troubleshooting](./bookshelf-mangapill-patch/README.md)

<details>
<summary>Compatibility and testing</summary>

This preview targets Bookshelf 6.9.0. See the [Lua files](./bookshelf-mangapill-patch/patches/) and [desktop tests](./tests/mangapill.py). With Python and `lupa==2.9`, run `python tests/mangapill.py` from the repository root.

</details>
