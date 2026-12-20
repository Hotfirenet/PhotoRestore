# Albums, favorites and duplicates

[Français](../fr/albums-favorites-duplicates.md) · [Contents](README.md)

All three features require the app to have **full access** to photos. Without it, a restore imports everything, comparing nothing and restoring neither albums nor favorites.

## Duplicates

### The idea

Before each batch, the app re-reads the list of what is in the photo library ("Analyzing the photo library…"). A file that is already there is not imported a second time: it is counted under "Duplicates skipped" and recorded in the log ("Doublon sauté").

So you can safely:

- run an interrupted restore again;
- restore to an iPhone that already holds some of the photos;
- send the same folder twice.

The analysis only reads names, dates and dimensions, never the images. As an example: 24 seconds for 13,600 items on an iPhone 14.

### The rule

A file counts as already present only if **everything** matches an item in the photo library:

1. **The kind**: image with image, video with video.
2. **The original file name**, extension included, ignoring case. For a Live Photo, the image's name and its video's name.
3. **The capture date**, to the second.
4. **The pixel dimensions** for an image, or **the duration** within half a second for a video.

Two details:

- **Time zones.** The time written in a photo does not always say which time zone it is in. So for an image, the app accepts a date difference that is a possible UTC offset: an exact multiple of 15 minutes, 14 hours at most. Nothing else.
- **Edited items.** If the item already present was edited on the iPhone, its dimensions and duration are those of the edited version. The app does not compare them: name and date are enough.

### One exception: images without a name

For some images, for instance those received through a messaging app, Photos does not store the file name but a technical identifier (something like `34869bea-….jpg`). Matching by name cannot find them.

The app then recognizes them by their **exact date** (to the second, with no time-zone tolerance) and their **dimensions**, only among items that carry such an identifier, and only for images whose date is known exactly (a file with no internal date, or a folder that comes from a PhotoRestore export).

### When in doubt, the app imports

The name alone is not enough: iPhone `IMG_1234` counters wrap around and overlap from one device to another. And a false "duplicate" would be serious: a photo would not be restored, with no message at all.

So the rule is strict on purpose. **A duplicate is better than a missing photo.**

As a result, a photo that is already there but was **renamed**, **redated**, or **re-saved in another format or size** is added a second time. The "Duplicates" album in the Photos app can merge those afterwards.

When a file has the same name as an existing item but does not match, the log, which is always in French, says so: "… : même nom qu'un élément de la photothèque, mais date, dimensions ou durée différentes. Importé." (same name as a library item, but different date, dimensions or duration; imported).

Items in "Recently Deleted" do not count as present.

## Albums and favorites

### Where the information comes from

From one place only: the `photorestore.json` file the [export](export.md) writes in each batch. For each item it records its date, whether it is a favorite, whether it is hidden, whether it was edited, and the albums that contain it, with their folders.

A folder of photos obtained another way (Finder backup, manual copy, another phone) does not have that file: photos come back, without albums or favorites.

### When exporting

- Only **albums you created** are recorded, by name, with the **album folders** that contain them.
- Not recorded: **shared albums**, **empty albums** and **empty folders** (an album only exists in the export through the items it contains).
- The automatic albums in Photos (Favorites, Videos, Selfies…) are not albums of yours: they rebuild themselves.

### When restoring

For a **newly imported item**:

- it gets its exact date back;
- it becomes a favorite again if it was one;
- it becomes hidden again if it was;
- it is put into its albums.

For an **item already present** (a duplicate, so not imported again):

- it is still put into its albums;
- it is marked as a favorite if it was one in the export;
- its "hidden" state is left alone.

For albums: if an album with the **same name** already exists, it is reused; otherwise it is created. An album stored inside a folder gets its folder back: folders with the same name are reused, the others are created again, and the album is looked up in that folder. An export made before version 0.8 holds no folders: its albums come back at the top level. An item already in the album is not added twice.

This lets you **replay an export on an iPhone that has already been restored** to put the albums back: everything is skipped as a duplicate, but albums and favorites are completed.

### What is never removed

A restore only adds:

- it never removes an item from an album;
- it never removes a favorite;
- it never deletes an album;
- it never deletes anything from the photo library.

### Without full access

The app only uses the date from `photorestore.json`. Albums and favorites are ignored; the batch summary shows it with `"metadata":"ignorées"` ("ignored"; this value is in French whatever the language).

## Limitations to know about

- **Edits.** Edits made on the iPhone are neither exported nor reapplied. The original is what travels. In a backup extracted from an iPhone, `.AAE` files (which describe edits) are ignored.
- **Two albums with the same name.** Albums are recognized by name, within their folder: two same-named albums in the same folder (or both at the top level) on the original iPhone end up merged into one.
- **Favorites untested.** Putting favorites back is written in the code, but has not been checked on a real iPhone. Putting albums back has been, on a small sample.
