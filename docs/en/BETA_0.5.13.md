# PN: DroidSim Manager 0.5.13 · M4 and Neo checks

**English** · [Русский](../ru/BETA_0.5.13.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

Build 26, Apple silicon, macOS 14+. Ad hoc signature without notarization. Use trusted test APKs and synthetic data. Full VM isolation is absent. Run only one Manager version at a time. Before rolling back, close the Manager and back up `~/Library/Application Support/dev.pn.droidsim.manager`. Older versions may lack new journal fields and hang status.

**0.5.13 priorities**

- Check all three Manage data tabs. Move only a disposable environment in Finder. Launch should be blocked until restored or switched. Test ADB insertion, Enter, ↑ and ↓, draft recovery and retained input on failure.
- Hover and click the question marks on all eight pages in both languages and themes. Selection should stay unchanged.
- Under Dependencies → Maintenance check available space, sorting, folders and large files for a test Counter instance. Nothing starts selected. Cancel the review.
- Active sessions and MCP must prevent cleanup. Stop them, select only disposable test data, check Trash and confirm the original APK still exists. Use a disposable environment without personal data.
- Check the explanation for protected pre-existing packages. Test removal, restore and reinstallation for Manager installations. Only test system removal on a dedicated test Mac.
- Open Manage data → Uninstall Manager. Switch to system tools. Selecting the entire private environment must exclude its individual items from the selection. Never remove a working environment during this test.

<!-- section: 1-installation-and-interface -->
## 1. Installation and interface

1. Verify the DMG SHA-256. Check the Finder layout and README.pdf. Check all six PDF pages, selectable commands and links. Compare first-launch dialogs with pages 2–3. Resize the window with empty Storage and no APK search results. The placeholders should stay centered. Copy PN DroidSim Manager.app to Applications and eject the image. About should show 0.5.13 (22). A versioned 0.5.8 copy may remain alongside it.
2. Installed components should hide their setup guide. Check a missing component if available. Leave system tools installed.
3. Open Counter launch options in both themes, including when macOS uses the opposite theme. Verify instance, profile, mode and available Activity before clicking. Reselect defaults, change values and check a saved named instance.

<!-- section: 2-compatibility-and-mcp -->
## 2. Compatibility and MCP

1. Complete a manual run. Add two ratings with different comments. Compare selected and observed Activity. Missing information should be marked unavailable. Check a single initial line, wrapping and a manual line break.
2. Expand two records at once in reports and the personal journal. Check 80%, 100% and 150%. Search, buttons and hint should stay the same size. Test catalog navigation, editing your own note and exporting. Comments may be included.
3. Update old versioned client registrations to `/Applications/PN DroidSim Manager.app/Contents/Helpers/DroidSimMCP` and restart the client.
4. Enable history and allow control of only the synthetic Counter. After stopping over MCP, verify the report source and absence of an operator rating button. MCP should show one pending entry with duration. After compatibility_rate the same ID should have a verdict. A second verdict is rejected. Editing and deletion should be unavailable. The personal journal should contain only owner entries.
5. Reconnect after expiry. With history disabled, new tests should leave no journal entries. Reopening the Manager should produce no duplicates. Clearing history should preserve both journals. Only try clearing disposable data.

<!-- section: 3-responsiveness-and-stopping -->
## 3. Responsiveness and stopping

1. Check the window with two test instances. A ping confirms the control channel. A window alone cannot establish interactivity. Stop one normally and verify the other.
2. Optionally reproduce the VLC case with a trusted build without personal files on Phone and Foldable. Check the hint and retry on timeout. For a reproducible hang, try normal stop before force stop. Unsaved data may be lost. Record the hang, profile and structured report.
3. On both Macs compare Phone with fixed sizing and maximized. Record memory and CPU after 1, 15 and 30 minutes. Fullscreen remains an engine risk.

Extract TestKit and select its APK folder in Applications. Use only your own trusted test builds. Media contains samples for manual transfers. No folder connection is needed.

<!-- section: 4-storage -->
## 4. Storage

1. Start Counter 1.0 and 2.0 with separate data. Open instance storage using the session Storage button. Verify version, profile, name, ID, folder and file counts. Logical totals include internal data and cache. Finder disk usage can differ.
2. Open Download or /sdcard. Drop Note.txt and PN.png, confirm the destination and repeat. Existing copies should survive. Add PN-Test.mp4 using Add file. Check preview, search, sort, copy paths, Finder and export to a fresh folder.
3. Inspect the other instance and stop the first. Copies should remain only in the first. Restart with the same data and compare IDs. Separate file identities use paths, main identities use packages, named ones also use UUIDs. Changing profile alone should copy nothing.
4. Move only the added test copies to Trash. Test cancellation before confirming and verify Mac originals. Reset is available only for inactive instances and permanently clears data including sdcard. Ordinary cleanup does not require reset.
5. Use a trusted fixture that writes nested files inside `Android/data/<package>/files` or `Android/media/<package>`. Check subfolders. Apps using an internal database or MediaStore may miss manually copied files.
6. Reopening Storage or refreshing recomputes the tree. Open folders refresh every ten seconds. Inaccessible, hidden and linked files are skipped. Totals can be incomplete at scan limits. Unknown directories are never removed automatically.
