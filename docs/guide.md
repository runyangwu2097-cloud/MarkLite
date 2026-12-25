# Writing in MarkLite

MarkLite watches open local documents and linked local images. A brief notice confirms updates. Click the refresh button in the title bar or press ⌘R to check now. Refresh tries to preserve the selection, reading position and folded headings. If both copies have changed, automatic reload pauses. Refresh to keep editing or save your changes separately.

Open a local .md, .markdown or .txt with ⌘O. From Finder use Open With → MarkLite. Start a blank document with ⌘N. Save with ⌘S, save a separate copy with ⇧⌘S, close with ⌘W. If another program modifies the file, save to a different name and compare the copies. Save a new document before inserting images.

Open a folder with ⇧⌘O. Click Files to browse, or Outline to jump to a heading. Drag the divider or press ⌃⌘S to hide the sidebar. Use ⌘/ for source, ⌘+ and ⌘− for size.

Right-click selected text and choose **Format** to apply bold, italics, a link or a heading level. Right-click a heading to fold or expand it, an image to preview it, or a task to toggle its status. While editing a paragraph, choose **Finish Editing** or press Esc to return to reading.

Choose **MarkLite → Language** to follow the system language or select 简体中文 or English. Menus, the sidebar and the status bar update immediately. Quit and reopen MarkLite to apply the change to system dialogs such as Open and Save. This setting affects only MarkLite.

Select text and press ⌘B, ⌘I or ⌘K for bold, italics or a link. Replace the link's url placeholder. Use ⌘1 through ⌘6 for headings, ⌘0 for body. Return continues lists, another Return on an empty item ends them. Tab inserts four spaces and Shift-Tab removes up to four leading spaces. ⌘Z undoes, ⇧⌘Z redoes. Find with ⌘F and replace with ⇧⌘F.

## Live editing

- Press Esc to hide Markdown markers without moving the caret. Click, move the caret or type to resume editing. The input method handles Esc during composition.
- Click the arrow beside a heading or press ⌥⌘L to toggle the current section, including its subheadings. Press ⇧⌥⌘L to expand all sections. Outline navigation reveals hidden destinations. Folds last only in the current live view. Saving keeps the full document.

- Click a heading or emphasized phrase to reveal its syntax. Move away to hide it. Select a range to reveal several spans or press ⌘/ for all source.
- Click a checkbox or press ⇧⌘D on a task. Return continues with an unchecked item. Click a table row to edit it. Use outer pipes, at least two cells and three or more dashes per separator cell.
- Double-click an image to preview it. Zoom with the wheel, pinch or + and −. Drag to pan, press 0 to fit and Esc to return to your reading position. Option-click to edit the link. Click a failed image to retry.
- Drop a local image file or paste a screenshot after saving. The Image Folder command sets a sibling subfolder for future imports (default assets). Removing links or undoing leaves files intact. Copy the folder when moving a document or using Save As. Preview requires a standalone relative image inside the document directory. Remote images stay offline.
- ⌘T creates a tab. ⌘W closes one. Auto-save is on by default for named files after three idle seconds. Turn it off in the MarkLite menu. On conflict, save under a new name.
- Local recovery checkpoints committed edits about every 0.8 s in ~/Library/Application Support/MarkLite/Recovery even with auto-save off. Recovered documents open as untitled copies. Review and save them separately. Uncommitted input and changes after the last checkpoint may be lost.
