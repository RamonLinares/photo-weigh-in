# Photo Weigh In

A native macOS app for finding large photos and videos in your Photos library, previewing them, and backing up originals before deciding what to delete.

## Build and run

Requires macOS 27 or later and Xcode 27 or newer. The repository contains source code and a public city index. Build the app locally from the project directory.

```sh
./build.sh
open "Photo Weigh In.app"
```

**Deletion syncs across devices when iCloud Photos is enabled.** Check your backup before confirming a deletion.

## Using Photo Weigh In

Click **Scan library** and allow full Photos access for the widest coverage. Scanning does not modify the library.

Use the single search field for filenames, cities, countries and two-letter country codes. Each word must match somewhere on the item. For example, try **IMG Barcelona Spain**. Click **×** to clear all search terms. The media type and Hide favorites controls remain independent. The offline index uses the nearest listed town within 50 km, so matches can differ from municipal boundaries, especially near borders. Names returned by Maps during preview are also included when you type. Items without location data can still match by filename.

The city index is derived from [GeoNames cities500](https://download.geonames.org/export/dump/), © GeoNames contributors under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See Cities-LICENSE.txt for changes.

When you pause on a geotagged item, the app sends its location rounded to two decimal places (about 1 km) to Apple Maps for city and country names. Both previews show the result, which may be approximate near borders. Click to open the rounded location in Maps. Hover for the original coordinates or right-click to copy them. Coordinates appear if no name is available.

To back up files, select one or more items and click **Download…**. Choose or create a folder, then click **Download**. The app copies unmodified originals, fetching them from iCloud if needed. Live Photos include both the still and motion files. Existing files are kept and duplicate names get a number. Photos edits, albums and favorite status aren’t exported.

Check the completion report for failed or skipped items. **Stop After Current Item** keeps completed copies. Use **Show in Finder** and check your copies before deleting anything. Download never deletes from Photos.

To delete a photo or video, select it and click **Delete…**. Check the filename, date and size before choosing **Delete** or **Cancel**. macOS may also ask for confirmation. Deletion syncs across devices using iCloud Photos. The app removes the row and updates totals only after Photos reports success. To look for a deleted item, open Recently Deleted in Photos.

The scan covers accessible photos and videos in this Mac’s System Photo Library. Enable iCloud Photos in Photos settings and let it sync before scanning. Hidden items are excluded. Results can include local items that haven’t uploaded. Rescan after library changes.

Sizes are sums of original media resources, including Live Photo motion and alternate originals when available. They exclude edit files and rendered versions. Scanning does not download originals to fill gaps. **Unknown size** lists items with incomplete metadata. The total reflects the current filters and is not a prediction of iCloud space reclaimed.

Switching between **All**, **Videos**, **Photos** and **Unknown size** keeps selected items that still match and scrolls to the active one. If none match, the first available result is selected.

Click a column heading to sort by name, type, capture date, video duration or size. Click again to reverse the order. The arrow shows the current direction. The default is largest first. Missing values appear last, including photos when sorting by duration. Changing the sort keeps your selection and scrolls to the previewed item. For example, select a large video and click Name to find similarly named clips. Use Shift + ↑ or ↓ to extend the selection in the new order.

Drag the vertical divider between the library and preview to adjust their widths. Double-click the divider to reset it. Both panels stay visible and resizable when the separate preview is open. Your preferred split is remembered between launches. While the separate window is open, the side panel shows a still frame for videos. Only the separate window plays video. Double-click the video thumbnail or click the photo to bring the detached window to the front.

Photos and videos share a separate **Media Preview** window. Drag its title bar to move it, drag a corner to resize it, or move it to another display. It remembers its last frame. With the window open, selecting a different row in the library updates the preview. Click inside the preview to use its navigation keys. Close it with **Esc** or the red window button.

Select a photo and press **Space**, click its preview, or double-click its row to enlarge it. Press **Space** or **Esc** to close the large view. Opening or navigating the large preview may retrieve higher-resolution images from iCloud.

In the detached window, **↑ / ↓** follows the exact filtered list order, including photos, Live Photos and videos. **Shift + ↑ / ↓** extends or shrinks the selection across media types. Plain arrows select the new row. **Esc** closes the window and keeps the selection.

Press **Delete** to review selected items of the displayed media type. When a photo is displayed, selected videos are kept. When a video is displayed, selected photos are kept. **Return** confirms and **Esc** cancels. After deletion the preview advances to the row after the last removed item, falls back to the previous row at the end, and closes if no rows remain. macOS may also ask for confirmation.

In either photo preview, pinch or turn the mouse wheel to zoom. Pan with a two-finger scroll or by dragging the zoomed photo. For touch-sensitive mice, try Option-scroll to zoom. The large preview also has zoom buttons and **Fit**. Each new photo starts fitted to the window.

Double-click the video thumbnail, small player or video row to open the detached player. A single click on the picture shows or hides playback controls in either player. **Space** pauses or resumes a video and closes a photo. Opening or moving to a video may load it from iCloud.

The app checks the video track for a standard Apple Log tag when loading a preview or playing a clip. **Auto · Apple Log → Rec. 709** means the preview LUT was enabled automatically. For cloud-only media this may happen when you start playback. Untagged clips and Apple Log 2 stay unchanged. Click the button in either preview to override the setting manually. The setting is shared between windows per clip until you quit. It only affects previews. The technical conversion decodes standard Apple Log with BT.2020 primaries and clips out-of-range values for Rec. 709. It is intended for ungraded Apple Log footage. Apple Log 2 uses different primaries. Photos adjustments may be bypassed while the LUT is active. Toggle off to restore normal playback.

Select a video and press **Space** or click **Play video** below the preview. Press **Space** again to pause or resume. Move the pointer over either player to reveal the upper-right full-screen button. When controls are hidden, click the picture first. Full screen keeps the same inline bar. Double-click the detached video to enter or exit full screen, or press **Esc** to return to the detached window. After a short pause, the video thumbnail is upgraded with a frame from the local video when possible. Otherwise the app requests a higher-quality still from Photos, which may use iCloud. Playback requests the highest quality available from Photos and may take longer or use more data for iCloud videos. Choose another row to stop playback or cancel a pending request. Space works normally while typing in search.

Select a row for a local preview. **Show in Photos** may ask for Automation permission. Alternatively, copy the filename and search in Photos. Check the date and preview, especially when filenames repeat. If you delete an item in iCloud Photos, the deletion syncs to your other devices.

With photos or videos selected, press **Delete (⌫)** or **Forward Delete** to open the same confirmation as the Delete button. In the app’s confirmation, press **Return (Enter)** to delete or **Esc** to cancel. macOS may show its own additional confirmation. When editing the search field, Delete edits the text.

Select photos, Live Photos, videos or any combination in **All**. With the list focused, hold Shift and use ↑ or ↓ to extend the selection. Reverse direction to shrink it. You can also Command-click individual rows or Shift-click a range. The preview follows the last item selected or the moving end of a range. Space enlarges the photo or plays and pauses the video without clearing the selection. Click the selection count to review filenames. Delete applies to the whole selection. Press **Delete** and confirm once with **Return**, or cancel with **Esc**. The app submits one Photos request for the entire selection. macOS may ask for its own confirmation.

After deletion, the next item after the last selected row in the filtered list is selected automatically. At the end of the list, the previous item is selected. Press **Space** to play a newly selected video.

## Development

Run `./build.sh` with Xcode 27 or newer. The local build is ad hoc signed. Rebuilding can cause macOS to ask for permission again.

Run the sample tests with `xcrun swiftc Library.swift Tests.swift -o "$TMPDIR/WeighTests" && "$TMPDIR/WeighTests"`.

Run the download tests with `xcrun swiftc Library.swift Download.swift DownloadTests.swift -o "$TMPDIR/WeighDownloadTests" && "$TMPDIR/WeighDownloadTests"`. They use temporary sample files.
