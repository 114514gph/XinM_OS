#!/bin/bash
# Verify the "System Tray Settings" dialog (right click the tray expander ->
# "Configure System Tray..."), including the Entries page that used to freeze
# the whole shell.
#
# Three separate defects met here:
#   * the plasma/containmentactions plugins were never built, so a right click
#     on the expander or on the panel showed no menu at all and the dialog
#     could not be reached (scripts/build-containmentactions.sh);
#   * switching to Entries blocked the plasmashell GUI thread inside access()
#     for tens of seconds: a stale icon-theme.cache made QIconLoader walk all
#     649 hicolor directories for every SNI item whose iconName is not a theme
#     icon (scripts/refresh-icon-cache.sh);
#   * ConfigEntries.qml reported
#     "KSortFilterProxyModel: Binding loop detected for property sourceModel".
#
# What is checked:
#   1. right click on the expander opens a menu (diff bbox, first row is the
#      "Configure System Tray..." action);
#   2. clicking the first row opens a window titled "System Tray Settings";
#   3. its General page renders (sidebar + content);
#   4. clicking "Entries" switches the page in bounded time: the dialog region
#      changes within MAX_SWITCH_MS and plasmashell answers
#      PlasmaShell.evaluateScript again right after (before the fix the thread
#      stayed blocked in access() and D-Bus calls timed out);
#   5. the Entries page shows the entry list (last screenshot is kept) and no
#      KSortFilterProxyModel binding-loop warning was logged;
#   6. the save path works: ticking "Always show all entries" in the Entries
#      footer marks the page dirty, Apply writes showAllItems=true into the
#      tray containment's General group and the panel re-lays out (every item
#      is forced into the main area); unticking + Apply writes the value back
#      and restores the panel pixels;
#   7. the "Keyboard Shortcuts" and "About" sidebar pages render (bounded
#      switch time, screenshots, text bands);
#   8. the Keyboard Shortcuts page really records a shortcut: clicking the
#      KeySequenceItem button enters recording mode (active X keyboard grab),
#      Ctrl+Alt+K is captured, the button text changes and Apply becomes
#      enabled; Apply registers the applet activation shortcut through
#      KGlobalAccel ("activate widget <id>" in kglobalshortcutsrc and
#      org.kde.kglobalaccel), and the clear button + Apply removes it again;
#   9. Cancel closes the dialog again and the desktop returns to baseline;
#  10. OK saves and closes in one step: after reopening the dialog, ticking
#      the checkbox and clicking OK both closes the dialog (no "Apply
#      Settings?" prompt) and writes showAllItems=true + re-lays out the
#      panel; reopening again, unticking and clicking OK restores the config
#      and the panel, back to the pre-dialog baseline.
#  11. shortcut conflict prompts: recording Ctrl+C (KStandardShortcut::Copy)
#      or Ctrl+F12 (plasmashell "Show Desktop") opens KMessageDialog with
#      Continue/Cancel; Cancel keeps the old shortcut, UI, config and
#      kglobalaccel unchanged; Continue on the standard conflict accepts
#      Ctrl+C (Apply writes it and registers it in kglobalaccel), and the
#      clear button + Apply removes it again.
#  12. About page links: the website UrlButton, the author mail ToolButton
#      and "Report a Bug..." each hand their exact URL (website, mailto,
#      bugReportUrl) to the desktop through Qt.openUrlExternally() ->
#      xdg-open, which the runner's logging xdg-open records; clicking them
#      leaves the dialog and page intact. The license LinkButton ("GPL-2.0+")
#      opens a Kirigami OverlaySheet inside the dialog window (dialog dims,
#      sheet card painted undimmed on top); Escape and the sheet's header
#      close button both dismiss it and restore the About page.
#  13. license sheet theme + interactions: the OverlaySheet card takes the
#      dialog's Window color set instead of the template's View color set
#      (undimmed #2B1450 purple card; no View gray #1a1c1e card pixels left),
#      the long GPL text scrolls with the mouse wheel while the sheet stays
#      open, and clicking the dimmed area outside the card dismisses the
#      sheet with the dialog staying open and the About page restored.
#  14. multi-key sequences: recording "Ctrl+K, Ctrl+L" (two chords recorded by
#      KKeySequenceRecorder inside its 600 ms idle window) shows the two-chord
#      text, enables Apply and raises no conflict dialog; Apply stores it as
#      one escaped KConfig list item (Ctrl+K\, Ctrl+L), kglobalaccel holds both
#      key codes, and real key presses prove chord semantics: Ctrl+K alone
#      emits no Component.globalShortcutPressed signal, Ctrl+L completing the
#      sequence does; clearing + Apply reverts config/D-Bus/pixels and the
#      same presses no longer trigger.
#  15. modifier-only shortcuts: recording Ctrl+Alt (both modifiers held, then
#      released within the recorder's 200 ms threshold; ConfigurationShortcuts
#      sets modifierOnlyAllowed) saves "Ctrl+Alt" in kglobalshortcutsrc and
#      registers key code 83886115 in kglobalaccel. The xcb backend refuses to
#      XGrab modifier-only keys, so the press is observed through its XRecord
#      context; releasing Ctrl+Alt emits globalShortcutPressed for the applet
#      action. Clearing + Apply removes the registration and the release no
#      longer triggers.
#  16. global conflict acceptance (reassign): recording Ctrl+F12 again and
#      clicking Continue in the "Found Conflict" dialog makes
#      KeySequenceHelper::updateKeySequence() call
#      KGlobalAccel::stealShortcutSystemwide(Ctrl+F12) before Apply: the
#      active key is stripped from plasmashell's "show dashboard" action
#      (kglobalshortcutsrc "show dashboard=none,Ctrl+F12,Show Desktop",
#      kglobalaccel keys=[]), the dialog shows Ctrl+F12 and enables Apply.
#      Apply writes "activate widget 6=Ctrl+F12" and registers 83886139; a
#      real Ctrl+F12 press fires only the applet action (the show dashboard
#      action no longer triggers). Clearing + Apply returns the applet to
#      none and leaves Ctrl+F12 dead until the test restores "show dashboard"
#      through org.kde.KGlobalAccel.setForeignShortcutKeys; real presses
#      then fire Show Desktop again and not the applet (the checkable
#      dashboard QAction toggles showingDesktop, so the script presses twice
#      to leave the desktop in its original state), leaving the stock
#      mapping for the session's system-shortcuts pass.
#  17. rejecting a conflict keeps the edited action's own live shortcut:
#      KeySequenceValidator::reject() emits finished() with the previous
#      sequence and KeySequenceItem passes it to
#      KeySequenceHelper::updateKeySequence(), which used to call
#      KGlobalAccel::stealShortcutSystemwide() unconditionally. Because
#      actionList(key) matches by key, that stripped the edited action's own
#      registration (kglobalshortcutsrc rewritten to none, D-Bus keys=[],
#      real press silent) while the UI still showed the old shortcut. Fixed
#      in patches/kdeclarative-keysequence-reject-keep-shortcut.patch (only
#      steal a sequence that differs from the last stable key sequence; the
#      recorder holds the candidate while finishing, so the accepted path
#      updates lastStable explicitly). The test
#      applies Ctrl+Alt+K, records Ctrl+C, cancels the standard conflict
#      dialog and verifies config, kglobalaccel and a real Ctrl+Alt+K press
#      still fire, then clears + Apply back to baseline.
#  18. "Global Shortcut Shadowing" (shadows) error dialog: with the applet's
#      own two-chord shortcut Ctrl+K, Ctrl+L registered, recording the single
#      chord Ctrl+K fails KGlobalAccel::isGlobalShortcutAvailable() (sequence
#      shadowing), KGlobalAccel::globalShortcutsByKey(..., Shadows) finds the
#      multi-chord action and KeySequenceValidator emits
#      error("Global Shortcut Shadowing", ...) + Reject; KeySequenceHelper
#      shows it as KMessageDialog(Error) with one OK button. The rejected
#      sequence must not steal the applet's own Ctrl+K, Ctrl+L: config, D-Bus
#      keys and a real Ctrl+K, Ctrl+L chord press keep working after the
#      dialog is dismissed; clearing + Apply returns to baseline.
#  19. "Global Shortcut Shadowing" (shadowed) error dialog: with show
#      dashboard holding Ctrl+F12, recording Ctrl+F12, Ctrl+K fails
#      availability, Equal lookup is empty and MatchType::Shadowed finds
#      Show Desktop; the error dialog is shown, the applet shortcut stays
#      none, show dashboard stays Ctrl+F12 in config and kglobalaccel, and
#      _NET_SHOWING_DESKTOP is left at its pre-test value (pressing the
#      registered Ctrl+F12 had toggled it, the script presses it again to
#      toggle back). The error dialog is dismissed with Escape here (Return is
#      only a fallback), proving the QDialog::rejected -> KeySequenceValidator
#      reject path keeps the state too.
#  20. multi-key boundary cases: recording "Ctrl+K, Ctrl+C" (second chord is
#      KStandardShortcut::Copy) raises no conflict dialog because
#      KStandardShortcut::find() matches whole single-chord sequences only;
#      Apply writes Ctrl+K\, Ctrl+C, kglobalaccel fires only when Ctrl+K is
#      followed by Ctrl+C (Ctrl+C alone and Ctrl+K alone stay silent).
#      Recording the three-chord sequence "Ctrl+K, Ctrl+L, Ctrl+J" (within
#      KKeySequenceRecorder's MaxKeyCount=4 and 600 ms idle window) also
#      succeeds with no dialog, writes three escaped chords, and kglobalaccel
#      fires only after the third chord. Both are cleared + Applied back to
#      baseline and pressed again to prove the registration is gone.
#  21. four-chord maximum: recording "Ctrl+K, Ctrl+L, Ctrl+J, Ctrl+H" reaches
#      KKeySequenceRecorder's MaxKeyCount=4; the fourth chord finishes the
#      recording immediately (no 600 ms idle wait), the button shows all four
#      chords and a following Ctrl+M press is ignored once recording has
#      stopped. Apply writes all four escaped chords, kglobalaccel stays
#      silent for the first three chords, fires on the fourth, and another
#      Ctrl+M does not trigger it again; clear + Apply restores none/keys=[0]
#      and the full four-chord press is silent.
#  22. Entries page key sequence items: the per-entry KeySequenceItem on the
#      Entries page (Clipboard plasmoid row) stages its shortcut instead of
#      writing Plasmoid.globalShortcut directly. Capturing Ctrl+Alt+K changes
#      the row and enables Apply, while the applet shortcut config and
#      kglobalaccel stay untouched until Apply; Apply writes the entry
#      applet's [Shortcuts] global and registers activate widget <id>
#      (real press triggers only that action), then clear + Apply removes
#      it and the press stays silent. Triggering the entry opens the tray
#      popup on that plasmoid's page; the new popup window is focused and
#      closed with Escape before the rest of the session continues.
#  23. Entries pending shortcut Cancel -> Discard: staging another Ctrl+Alt+K
#      on the Clipboard row enables Apply, so Cancel opens the "Apply
#      Settings" Kirigami PromptDialog. Clicking its middle Discard button
#      (KDE button order Apply, Discard, Cancel) closes the dialog without
#      calling saveConfig(): applet config stays "8 none", kglobalaccel has
#      no Ctrl+Alt+K, and a real press stays silent.
#  24. Clipboard popup interactions (two seeded entries): clicking the search
#      field and typing "r23" filters the 2-row list to the older, shorter
#      marker (1 text band, narrower than the unfiltered top row); appending
#      "zzz" leaves no rows and shows the centered "No matches" placeholder.
#      Escape in the focused search field clears the filter (the patched
#      SearchField Keys.onEscapePressed keeps the popup open; otherwise the
#      event bubbled to KlipperPopup and hid it), restoring the two-item
#      baseline; a second Escape closes the popup. Clicking the header Clear
#      History action opens the KMessageBox "Clear Clipboard History"
#      confirmation (419x122 at 741,439): Cancel keeps both entries in
#      Klipper's history; confirming Delete on a reopened popup empties
#      getClipboardHistoryMenu and hides the applet again.
#  25. Clipboard row tools and pushed pages: hovering a row exposes the four
#      action buttons; BarcodePage renders QR and Data Matrix (persisted in
#      barcodeType, Escape and the type menu's Escape return to the list),
#      EditPage discards on Escape/Cancel and saves + copies + reorders on
#      Save, clicking a row copies it to the top, and the trash button removes
#      one entry before the final Clear History Cancel/Delete flow.
#  26. Clipboard literal search: the search field must match typed text
#      literally, not as a regular expression. "." (which used to match every
#      row as a wildcard) and "[" (which used to throw a QML SyntaxError and
#      leave the previous list on screen) both show "No matches" with zero
#      SyntaxError lines in plasmashell.log; uppercase "R23" still finds the
#      lowercase r23 marker, and clicking the search field's clear X restores
#      the two-row baseline while keeping the popup open.
#  27. URL clipboard entries: a text/uri-list clipboard seeded through a real
#      QMimeData.setUrls() owner (scripts/clipboard-seed-url.py) renders the
#      UrlItemDelegate preview rows. With one URL the delegate must not show a
#      bogus "+1" overflow label (the old `length ?? 0 - max` precedence bug);
#      with six URLs it renders five preview tiles plus "+1", and the log has
#      no UrlItemDelegate "Cannot read property 'split' of undefined" errors.
#  28. Clear History "Do not ask again": ticking the checkbox before Delete
#      persists klipperClearHistoryAskAgain in the process's in-memory
#      KMessageBox storage; after seeding a second marker, clicking Clear
#      History clears immediately without showing the 419x122 confirmation
#      dialog (and the applet hides with an empty history).
#  29. Barcode types beyond Data Matrix + 1D fit: with the 32-character r24
#      clipboard marker, Aztec and Code 128 must both render (Prison reports
#      minimumWidth and a 2x implicitWidth; comparing the page width against
#      the preferred size used to hide Code 128 behind the "not enough space"
#      placeholder). Code 39 is exercised on the shorter 25-character r23 row
#      where its minimum width fits at 1x. Each switch persists barcodeType,
#      differs visibly from its QR baseline, and switching back to QR is
#      pixel-identical. Because Code 93 expands ASCII through shift
#      sequences, the 25-char marker exceeds its minimum width; a fresh short
#      "XINM28" entry then proves Code 93 renders and persists too. With
#      ZXing-cpp enabled in Prison, the 32-character r24 row also proves
#      PDF417 renders/persists, and a 12-digit "590123412345" entry proves
#      EAN-13 renders/persists before history is cleared. The BarcodePage
#      header save button writes the current barcode as
#      ~/Pictures/XinM-barcode-<Type>-<timestamp>.png, shows a transient
#      toast, and the toast clears back to the pixel-identical baseline. With
#      ~/Pictures chmod a-w (mode restored immediately afterwards) a second
#      click must fail over to ~/XinM-barcode-<Type>-<timestamp>.png with its
#      own toast and no new file in ~/Pictures, proving the fallback path.
#      r44 also moves ~/Pictures away entirely to prove the missing-directory
#      fallback restores the folder, exports to Home with a toast, and cleans
#      up; saving after the Data Matrix switch must use the DataMatrix type
#      code in the exported filename and clear its toast back to the page.
#      r45 saves from the other six barcode types as well (Aztec, Code 128,
#      PDF417, Code 39, Code 93 and EAN-13): each exported file must carry its
#      own type code, be a non-empty PNG with a toast, and clear back to the
#      pre-save page pixels.
#  30. Clear History cancel keeps the live search filter: with "r23" typed in
#      the search field, clicking Clear History and then Cancel must leave
#      the search text and its clear-X icon untouched (the old onClicked
#      cleared filter.text unconditionally after the blocking dialog, hiding
#      the filter even though history was kept). The modal dialog hides the
#      tray popup in this session, so the test reopens it with Ctrl+Alt+K and
#      compares the SearchField clear-X bright-pixel count before the dialog
#      (~218) and after reopening; the screenshot shows the still-filtered
#      popup. The same count-guarded cleanup is applied to main.qml's
#      action_clearHistory / contextual Clear History; clearSearchField also
#      tolerates a not-yet-created full representation.
#  31. Duplicate edit merge: history rows are keyed by the SHA1 of their text,
#      so editing one row to match another existing row used to fail the
#      PRIMARY KEY UPDATE silently while EditPage still closed and moved the
#      old row to the top (clipboard still showed the old text). With alpha
#      then beta seeded (beta top), edit row 2 (alpha) to the exact beta text
#      and Save: Klipper's history collapses to exactly one beta entry (the
#      alpha row is removed and beta stays), beta is copied to the clipboard,
#      the popup stays open and its selected row still shows visible text
#      (glyph ink, since the selected row's highlight/tool buttons make the
#      raw band count 3 rather than the unselected-row 1) and Klipper's
#      data/<beta-uuid>/<beta-uuid> file still exists with the beta text
#      (catching async deletion of the reused content-uuid folder). Also
#      covers the r30 empty/whitespace EditPage guard and selected-row text
#      ink before the row-click/remove steps.
#  32. Reverse duplicate merge + transactional rollback: editing the top row
#      (beta) to the existing lower row's text (alpha) exercises the
#      duplicateRow < row index adjustment, leaves one alpha entry, copies
#      alpha, keeps data/<alpha-uuid>/<alpha-uuid> and removes the old beta
#      folder. Then an injected SQLite BEFORE UPDATE trigger makes the merge's
#      UPDATE fail: duplicate deletion and the UPDATE/aux INSERT share one
#      transaction, so the merge rolls back instead of committing the beta
#      deletion before failing; both history entries and both data files
#      survive (the old two-transaction code lost the duplicate beta entry).
#  33. Save failure keeps EditPage open: EditPage.saveAndExit() now calls
#      Private.HistoryModel.edit(uuid, text), which returns false when the
#      edit was rejected or rolled back (same injected BEFORE UPDATE trigger as
#      r32). On failure the page must stay open with the red error label
#      visible, history order [beta, alpha] and clipboard contents [beta]
#      unchanged, both db rows and both data files intact, and focus returned
#      to the text area. Replacing the draft with a non-conflicting gamma text
#      and clicking Save again (trigger still installed) must then succeed:
#      history [gamma, beta], clipboard gamma, gamma data file written, alpha
#      data folder removed, popup still visible. Escape closes the list popup.
#      Also verifies an unchanged Save still closes the page without error and
#      keeps the single history entry and clipboard intact.
#  34. Real X11 clipboard sync: DatabaseRecordToMimeDataJob now resolves the
#      payload folder from Klipper's live database path (honouring
#      KLIPPER_DATABASE) instead of hard-coding ~/.local/share/klipper, and
#      refuses to overwrite the clipboard with empty mime data when a payload
#      file is missing. Also moveToTop(row 0) now emits changed(true) so
#      clicking the already-top row or saving an unchanged entry refreshes the
#      system clipboard. The test reads the actual X11 clipboard with xclip
#      (not only Klipper's D-Bus history): clicking row 2 copies alpha to both
#      CLIPBOARD and PRIMARY; a password-manager-hinted secret clipboard (which
#      Klipper ignores) is replaced by the top row on a top-row click and on an
#      unchanged EditPage Save; saving an edited text also updates the real
#      CLIPBOARD/PRIMARY.
#  35. Clipboard list keyboard shortcuts: with the history list focused (after
#      Down), Ctrl+C / Ctrl+A used to forward Qt's control characters into the
#      literal search filter, hiding every row; one Escape only cleared that
#      invisible filter instead of closing the popup. Ctrl/Alt/Meta combos
#      other than Ctrl+V are now ignored and non-printable text is rejected.
#      The test checks Ctrl+C and Ctrl+A leave the selected row pixel-identical
#      and history unchanged, a single Escape closes the popup because the
#      filter stayed empty, while Ctrl+V still pastes the clipboard into the
#      filter (one matching row), Escape restores both rows, and the second
#      Escape closes the popup.
#  36. Clipboard invisible Alt+letter mnemonics and search-focus restore:
#      PlasmaComponents3.ToolButton enables Kirigami automatic MnemonicData,
#      which assigned Alt+F to the icon-only "Remove from history" row action.
#      After EditPage returned (focus restored to a row delegate) and the popup
#      was reopened, pressing Alt+F silently deleted the top history entry and
#      switched the clipboard to the next row. The icon-only row tools and the
#      header Clear History button now disable Kirigami.MnemonicData, and the
#      popup's expanded handler forces keyboard focus back to the search field.
#      ClipboardMenu.onRemove also clears currentIndex and pauses the delegate
#      hover-selection Binding via resetSelectionAfterRemove, released by a
#      debounced HoverHandler after the pointer leaves, so deleting a row does
#      not select the row that slides under the idle pointer (keeps the older
#      removal/filter pixel checks at one unselected row).
#      The test edits row 2 (alpha) and saves unchanged, presses Alt+F while
#      the popup is still open and after closing/reopening it with Down on the
#      top row: history [alpha, beta] and clipboard/primary must stay intact,
#      typing z must show the No matches placeholder with the clear X visible,
#      Escape must clear the filter while keeping the popup open, and a second
#      Escape closes it. Screenshots: plasma-tray-clipboard-mnemonic-edit{,-crop}.png,
#      plasma-tray-clipboard-mnemonic-altf{,-crop}.png,
#      plasma-tray-clipboard-mnemonic-filter{,-crop}.png,
#      plasma-tray-clipboard-mnemonic-reopen{,-crop}.png.
#  37. XinM light icon overrides for About / Entries dark silhouettes: Breeze's
#      `user`, `mail-sent`, `globe`, `input-keyboard` and
#      `input-keyboard-virtual` SVGs use a hard-coded #232629 fill, which on
#      the dark purple settings dialog is a near-invisible silhouette. The XinM
#      theme now ships light purple/white Fluent overrides in scalable/actions
#      (user, mail-sent, globe) and scalable/devices (input-keyboard,
#      input-keyboard-virtual), synced into the prefix by
#      scripts/install-xinm-icons.sh on every session. The test measures bright
#      icon ink inside the Entries Keyboard Layout / Input Method rows and the
#      About author avatar / mail button (pre-fix each region had 0 bright
#      pixels; post-fix each has >= 25), while about_targets detects the mail
#      button whether it is drawn as the old dark icon or the new light one.
#  38. Barcode foreground/background colour presets (r46): BarcodePage's type
#      menu now continues with a disabled "Barcode colors" section header and
#      three appearance presets: Classic (black on white), Inverted (white on
#      black) and XinM purple on white (#4C1D95). Selecting one writes
#      barcodeForegroundColor and barcodeBackgroundColor to the applet
#      configuration, repaints the real Prison.Barcode item immediately and
#      keeps the choice across leaving and reopening BarcodePage as well as in
#      the exported PNG. The test captures the expanded menu, verifies exact
#      #000000/#FFFFFF/#4C1D95 pixel counts for inverted and purple pages,
#      checks config persistence, saves both routed through the header toast
#      and verifies the PNG's opaque pixels, then restores Classic and proves
#      the page returns pixel-identical to the original QR baseline before the
#      existing Data Matrix flow continues.
#  39. Barcode size/margin layout presets (r47): a dedicated header layout
#      button opens a second menu with Large/Medium/Small sizes and
#      None/Compact/Wide margins backed by barcodeSize/barcodeMargin applet
#      config keys. The test picks Medium, Small, Large+Compact and
#      Large+Wide, checks the rendered barcode bounding boxes shrink/grow as
#      expected and the config keys are written, saves PNGs for Medium,
#      Small and Wide (432x240, 432x160, 368x292), proves Wide survives
#      leaving/reopening BarcodePage, and restores Large + None
#      pixel-identically to the QR baseline before the Data Matrix flow.
#  40. Barcode custom foreground/background colors (r48): the type/colour
#      menu ends with a "Custom colors..." row that opens a modal purple card
#      inside BarcodePage with Foreground/Background #RRGGBB fields, live
#      swatches, a hint/error line, Swap, Cancel and Apply buttons. Escape
#      closes only the card (not BarcodePage); invalid or identical colors
#      keep the card open without writing config. The test opens the card,
#      cancels with Escape and proves the page returns to baseline; reopens it,
#      types an invalid value and checks the error leaves config untouched;
#      then enters #FDE68A/#1E1B4B, clicks Swap (so foreground=#1E1B4B,
#      background=#FDE68A), applies, verifies exact indigo/amber screenshot
#      counts and lowercase config keys, saves a PNG in the custom palette
#      through the header toast, proves the custom pair survives leaving and
#      reopening BarcodePage, and restores Classic pixel-identically.
#  41. Barcode custom layout height/margin (r49): the layout menu ends with a
#      "Custom layout..." row (9th row) that opens a modal purple card inside
#      BarcodePage with Max height (64-360 px) and Margin (0-48 px) fields,
#      a hint/error line, Cancel and Apply. Apply writes barcodeSize=custom +
#      barcodeMargin=custom plus the new integer keys barcodeCustomHeight and
#      barcodeCustomMargin; presets and custom axes stay independently
#      selectable and resetting to presets drops the dormant custom keys.
#      Escape and Cancel close only the card; invalid height/margin keep the
#      card open with an error and never write config. The test opens the
#      card, cancels with Escape, reopens and presses Cancel, rejects height
#      40 and margin 99, applies 208/20, checks the 185x185 rendered QR and
#      four config keys, saves a 392x208 PNG through the header toast, proves
#      the layout survives leaving/reopening BarcodePage, and restores
#      Large + None pixel-identically to the QR baseline and cleans config.
#  42. Barcode custom layout live preview + live validation (r50): the card is
#      now 360x340 with a scaled Prison.Barcode thumbnail of the real page
#      geometry, the exact output pixel size plus Height/Margin readouts, and
#      validation that updates as the user types (not only after Apply).
#      Invalid drafts show red feedback immediately, replace the thumbnail
#      with a hint and keep config untouched; fixing both fields restores the
#      preview and updates the readout before Apply. The test proves the
#      initial preview is painted, captures live red error pixels before
#      Apply for height 40, captures the 208/20 preview before Apply while
#      config still has no custom keys, then applies/persists/saves as before.
#  43. Barcode custom layout drag handles (r51): the preview frame carries a
#      purple Fluent height grip at its bottom edge and a margin grip at its
#      right edge. Dragging the bottom grip 20 px up maps through the preview
#      scale to height 302 (360 -> 302); dragging the right grip 10 px left
#      maps to margin 29 (0 -> 29); both update the draft fields, live
#      preview and readouts without writing config, clamp to 64-360 / 0-48,
#      and disable when an input is invalid. The test drags both grips with
#      real X pointer events before Escape (card closes, baseline unchanged),
#      drags again, checks config still untouched, applies and asserts
#      barcodeCustomHeight=302 / barcodeCustomMargin=29, then restores
#      Large + None pixel-identically with all custom keys removed.
#  44. Barcode custom layout keyboard grips (r52): both grips are tab-focusable
#      Fluent sliders with a light purple focus ring. From the initial Max
#      height field two Tabs reach the height grip, Up/Down nudge by 1 px and
#      Shift changes by 10 px (359, 358, 348, 349); Tab then reaches the margin
#      grip where Left/Right nudge by 1 px and Shift by 10 px (1, 2, 12, 11).
#      The test drives only the keyboard, captures the focused grip and the
#      349/11 readout before Apply while config still has no custom keys,
#      applies and asserts barcodeCustomHeight=349 / barcodeCustomMargin=11,
#      then restores Large + None pixel-identically with custom keys removed.
#      Escape still bubbles from a focused grip to discard a dirty draft
#      (covered by the Xvfb keyboard probe).
#  45. Barcode custom layout keyboard jumps (r53): the focused grips also
#      accept coarse keys. Page Up raises the numeric value by 10 px and
#      Page Down lowers it by 10 px; Home and End jump to the minimum and
#      maximum. Keyboard-only from 360/0: height PageDown->350, Home->64,
#      PageUp->74, End->360, PageDown->350; Tab; margin Home->0, PageUp->10,
#      End->48, PageDown->38. The test captures the focused grip and 350/38
#      readout before Apply while config still has no custom keys, applies
#      and asserts barcodeCustomHeight=350 / barcodeCustomMargin=38, then
#      restores Large + None pixel-identically with custom keys removed.
#
# usage: tray-settings-dialog-test.sh SHOT_DIR [SCREENSHOT]
set -uo pipefail

SHOT_DIR=${1:?usage: tray-settings-dialog-test.sh SHOT_DIR [SCREENSHOT]}
SHOT=${2:-$SHOT_DIR/xinm-plasma-xembed.png}
MENU_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-menu.png"
GENERAL_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-general.png"
GENERAL_CROP="$SHOT_DIR/xinm-plasma-tray-settings-general-crop.png"
ENTRIES_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-entries.png"
ENTRIES_CROP="$SHOT_DIR/xinm-plasma-tray-settings-entries-crop.png"
SHORTCUTS_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcuts.png"
SHORTCUTS_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcuts-crop.png"
ABOUT_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-about.png"
ABOUT_CROP="$SHOT_DIR/xinm-plasma-tray-settings-about-crop.png"
APPLIED_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-applied.png"
RECORDED_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-recorded.png"
RECORDED_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-recorded-crop.png"
MULTIKEY_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-multikey.png"
MULTIKEY_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-multikey-crop.png"
MODONLY_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-modonly.png"
MODONLY_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-modonly-crop.png"
STD2_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-multikey-std.png"
STD2_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-multikey-std-crop.png"
TRIPLE_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-triple.png"
TRIPLE_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-triple-crop.png"
QUAD_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-quad.png"
QUAD_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-quad-crop.png"
ENTRIES_SHORTCUT_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-entries-shortcut.png"
ENTRIES_SHORTCUT_CROP="$SHOT_DIR/xinm-plasma-tray-settings-entries-shortcut-crop.png"
CANCEL_DISCARD_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-cancel-discard.png"
CANCEL_DISCARD_CROP="$SHOT_DIR/xinm-plasma-tray-settings-cancel-discard-crop.png"
CLIPBOARD_APPLET_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-applet.png"
CLIPBOARD_APPLET_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-applet-crop.png"
CLIPBOARD_FILTER_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-filter.png"
CLIPBOARD_FILTER_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-crop.png"
CLIPBOARD_NOMATCH_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-nomatch.png"
CLIPBOARD_NOMATCH_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-nomatch-crop.png"
CLIPBOARD_TOOLS_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-tools.png"
CLIPBOARD_TOOLS_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-tools-crop.png"
CLIPBOARD_BARCODE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode.png"
CLIPBOARD_BARCODE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-crop.png"
CLIPBOARD_BARCODE_MENU_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-menu.png"
CLIPBOARD_BARCODE_MENU_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-menu-crop.png"
CLIPBOARD_BARCODE_DATAMATRIX_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-datamatrix.png"
CLIPBOARD_BARCODE_DATAMATRIX_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-datamatrix-crop.png"
CLIPBOARD_BARCODE_AZTEC_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-aztec.png"
CLIPBOARD_BARCODE_AZTEC_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-aztec-crop.png"
CLIPBOARD_BARCODE_CODE39_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-code39.png"
CLIPBOARD_BARCODE_CODE39_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-code39-crop.png"
CLIPBOARD_BARCODE_CODE128_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-code128.png"
CLIPBOARD_BARCODE_CODE128_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-code128-crop.png"
CLIPBOARD_BARCODE_CODE93_SHORT_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-code93-short.png"
CLIPBOARD_BARCODE_CODE93_SHORT_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-code93-short-crop.png"
CLIPBOARD_BARCODE_PDF417_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-pdf417.png"
CLIPBOARD_BARCODE_PDF417_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-pdf417-crop.png"
CLIPBOARD_BARCODE_EAN13_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-ean13.png"
CLIPBOARD_BARCODE_EAN13_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-ean13-crop.png"
CLIPBOARD_BARCODE_SAVE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save.png"
CLIPBOARD_BARCODE_SAVE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-crop.png"
CLIPBOARD_BARCODE_SAVE_FALLBACK_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-fallback.png"
CLIPBOARD_BARCODE_SAVE_FALLBACK_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-fallback-crop.png"
CLIPBOARD_BARCODE_SAVE_MISSING_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-missing-dir.png"
CLIPBOARD_BARCODE_SAVE_MISSING_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-missing-dir-crop.png"
CLIPBOARD_BARCODE_SAVE_DM_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-datamatrix.png"
CLIPBOARD_BARCODE_SAVE_DM_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-datamatrix-crop.png"
CLIPBOARD_BARCODE_SAVE_AZTEC_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-aztec.png"
CLIPBOARD_BARCODE_SAVE_AZTEC_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-aztec-crop.png"
CLIPBOARD_BARCODE_MENU_COLORS_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-menu-colors.png"
CLIPBOARD_BARCODE_MENU_COLORS_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-menu-colors-crop.png"
CLIPBOARD_BARCODE_COLORS_INVERTED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-colors-inverted.png"
CLIPBOARD_BARCODE_COLORS_INVERTED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-colors-inverted-crop.png"
CLIPBOARD_BARCODE_COLORS_PURPLE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-colors-purple.png"
CLIPBOARD_BARCODE_COLORS_PURPLE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-colors-purple-crop.png"
CLIPBOARD_BARCODE_SAVE_INVERTED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-inverted.png"
CLIPBOARD_BARCODE_SAVE_INVERTED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-inverted-crop.png"
CLIPBOARD_BARCODE_SAVE_PURPLE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-purple.png"
CLIPBOARD_BARCODE_SAVE_PURPLE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-purple-crop.png"
CLIPBOARD_BARCODE_MENU_LAYOUT_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-menu-layout.png"
CLIPBOARD_BARCODE_MENU_LAYOUT_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-menu-layout-crop.png"
CLIPBOARD_BARCODE_LAYOUT_MEDIUM_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-medium.png"
CLIPBOARD_BARCODE_LAYOUT_MEDIUM_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-medium-crop.png"
CLIPBOARD_BARCODE_LAYOUT_SMALL_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-small.png"
CLIPBOARD_BARCODE_LAYOUT_SMALL_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-small-crop.png"
CLIPBOARD_BARCODE_LAYOUT_COMPACT_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-compact.png"
CLIPBOARD_BARCODE_LAYOUT_COMPACT_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-compact-crop.png"
CLIPBOARD_BARCODE_LAYOUT_WIDE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-wide.png"
CLIPBOARD_BARCODE_LAYOUT_WIDE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-wide-crop.png"
CLIPBOARD_BARCODE_SAVE_MEDIUM_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-medium.png"
CLIPBOARD_BARCODE_SAVE_MEDIUM_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-medium-crop.png"
CLIPBOARD_BARCODE_SAVE_SMALL_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-small.png"
CLIPBOARD_BARCODE_SAVE_SMALL_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-small-crop.png"
CLIPBOARD_BARCODE_SAVE_WIDE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-wide.png"
CLIPBOARD_BARCODE_SAVE_WIDE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-wide-crop.png"
CLIPBOARD_BARCODE_CUSTOM_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom.png"
CLIPBOARD_BARCODE_CUSTOM_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom-crop.png"
CLIPBOARD_BARCODE_CUSTOM_INVALID_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom-invalid.png"
CLIPBOARD_BARCODE_CUSTOM_INVALID_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom-invalid-crop.png"
CLIPBOARD_BARCODE_CUSTOM_SWAPPED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom-swapped.png"
CLIPBOARD_BARCODE_CUSTOM_SWAPPED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom-swapped-crop.png"
CLIPBOARD_BARCODE_CUSTOM_APPLIED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom-applied.png"
CLIPBOARD_BARCODE_CUSTOM_APPLIED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-custom-applied-crop.png"
CLIPBOARD_BARCODE_SAVE_CUSTOM_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-custom.png"
CLIPBOARD_BARCODE_SAVE_CUSTOM_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-custom-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_LIVE_INVALID_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-live-invalid.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_LIVE_INVALID_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-live-invalid-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_PREVIEW_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-preview.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_PREVIEW_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-preview-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-drag.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-drag-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_APPLIED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-drag-applied.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_APPLIED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-drag-applied-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-keys.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-keys-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_APPLIED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-keys-applied.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_APPLIED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-keys-applied-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-jumps.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-jumps-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_APPLIED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-jumps-applied.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_APPLIED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-jumps-applied-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-invalid.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-invalid-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_MARGIN_INVALID_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-margin-invalid.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_MARGIN_INVALID_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-margin-invalid-crop.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-applied.png"
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-layout-custom-applied-crop.png"
CLIPBOARD_BARCODE_SAVE_LAYOUT_CUSTOM_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-layout-custom.png"
CLIPBOARD_BARCODE_SAVE_LAYOUT_CUSTOM_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-layout-custom-crop.png"
CLIPBOARD_BARCODE_SAVE_CODE128_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-code128.png"
CLIPBOARD_BARCODE_SAVE_CODE128_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-code128-crop.png"
CLIPBOARD_BARCODE_SAVE_PDF417_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-pdf417.png"
CLIPBOARD_BARCODE_SAVE_PDF417_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-pdf417-crop.png"
CLIPBOARD_BARCODE_SAVE_CODE39_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-code39.png"
CLIPBOARD_BARCODE_SAVE_CODE39_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-code39-crop.png"
CLIPBOARD_BARCODE_SAVE_CODE93_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-code93.png"
CLIPBOARD_BARCODE_SAVE_CODE93_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-code93-crop.png"
CLIPBOARD_BARCODE_SAVE_EAN13_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-ean13.png"
CLIPBOARD_BARCODE_SAVE_EAN13_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-barcode-save-ean13-crop.png"
CLIPBOARD_EDIT_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-edit.png"
CLIPBOARD_EDIT_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-crop.png"
CLIPBOARD_EDIT_SAVED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-saved.png"
CLIPBOARD_EDIT_SAVED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-saved-crop.png"
CLIPBOARD_EDIT_EMPTY_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-empty.png"
CLIPBOARD_EDIT_EMPTY_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-empty-crop.png"
CLIPBOARD_EDIT_MERGE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge.png"
CLIPBOARD_EDIT_MERGE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge-crop.png"
CLIPBOARD_EDIT_MERGE_REV_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge-reverse.png"
CLIPBOARD_EDIT_MERGE_REV_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge-reverse-crop.png"
CLIPBOARD_EDIT_MERGE_RB_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge-rollback.png"
CLIPBOARD_EDIT_MERGE_RB_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge-rollback-crop.png"
CLIPBOARD_EDIT_MERGE_RETRY_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge-retry.png"
CLIPBOARD_EDIT_MERGE_RETRY_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-edit-merge-retry-crop.png"
CLIPBOARD_REORDERED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-reordered.png"
CLIPBOARD_REORDERED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-reordered-crop.png"
CLIPBOARD_REMOVED_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-removed.png"
CLIPBOARD_REMOVED_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-removed-crop.png"
CLIPBOARD_LITERAL_DOT_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-literal-dot.png"
CLIPBOARD_LITERAL_DOT_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-literal-dot-crop.png"
CLIPBOARD_LITERAL_BRACKET_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-literal-bracket.png"
CLIPBOARD_LITERAL_BRACKET_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-literal-bracket-crop.png"
CLIPBOARD_UPPER_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-uppercase.png"
CLIPBOARD_UPPER_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-uppercase-crop.png"
CLIPBOARD_CLEARX_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-clear-x.png"
CLIPBOARD_CLEARX_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-filter-clear-x-crop.png"
CLIPBOARD_KBD_CTRL_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-kbd-ctrl.png"
CLIPBOARD_KBD_CTRL_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-kbd-ctrl-crop.png"
CLIPBOARD_KBD_PASTE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-kbd-paste.png"
CLIPBOARD_KBD_PASTE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-kbd-paste-crop.png"
CLIPBOARD_KBD_BEFORE=/tmp/xinm-tray-clipboard-r35-before.png
CLIPBOARD_KBD_CTRL_A=/tmp/xinm-tray-clipboard-r35-ctrl-a.png
CLIPBOARD_KBD_RESTORED=/tmp/xinm-tray-clipboard-r35-restored.png
CLIPBOARD_MNEMONIC_EDIT_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-edit.png"
CLIPBOARD_MNEMONIC_EDIT_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-edit-crop.png"
CLIPBOARD_MNEMONIC_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-altf.png"
CLIPBOARD_MNEMONIC_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-altf-crop.png"
CLIPBOARD_MNEMONIC_FILTER_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-filter.png"
CLIPBOARD_MNEMONIC_FILTER_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-filter-crop.png"
CLIPBOARD_MNEMONIC_REOPEN_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-reopen.png"
CLIPBOARD_MNEMONIC_REOPEN_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-mnemonic-reopen-crop.png"
CLIPBOARD_MNEMONIC_FILTER_CLEARED=/tmp/xinm-tray-clipboard-r36-filter-cleared.png
CLIPBOARD_MNEMONIC_REOPEN_Z=/tmp/xinm-tray-clipboard-r36-reopen-z.png
CLIPBOARD_MNEMONIC_REOPEN_CLEARED=/tmp/xinm-tray-clipboard-r36-reopen-cleared.png
CLIPBOARD_BARCODE_ESCAPED=/tmp/xinm-tray-clipboard-barcode-escaped.png
CLIPBOARD_BARCODE_REOPENED=/tmp/xinm-tray-clipboard-barcode-reopened.png
CLIPBOARD_BARCODE_MENU_ESCAPED=/tmp/xinm-tray-clipboard-barcode-menu-escaped.png
CLIPBOARD_BARCODE_RESTORED=/tmp/xinm-tray-clipboard-barcode-restored.png
CLIPBOARD_BARCODE_RESTORED_LIST=/tmp/xinm-tray-clipboard-barcode-restored-list.png
CLIPBOARD_BARCODE_EAN13_QR=/tmp/xinm-tray-clipboard-barcode-ean13-qr.png
CLIPBOARD_BARCODE_SAVE_RESTORED=/tmp/xinm-tray-clipboard-barcode-save-restored.png
CLIPBOARD_BARCODE_LAYOUT_WIDE_REOPENED=/tmp/xinm-tray-clipboard-barcode-layout-wide-reopened.png
CLIPBOARD_BARCODE_LAYOUT_RESTORED=/tmp/xinm-tray-clipboard-barcode-layout-restored.png
CLIPBOARD_BARCODE_CUSTOM_ESCAPED=/tmp/xinm-tray-clipboard-barcode-custom-escaped.png
CLIPBOARD_BARCODE_CUSTOM_REOPENED=/tmp/xinm-tray-clipboard-barcode-custom-reopened.png
CLIPBOARD_BARCODE_CUSTOM_CLASSIC_RESTORED=/tmp/xinm-tray-clipboard-barcode-custom-classic-restored.png
CLIPBOARD_BARCODE_SAVE_CUSTOM_RESTORED=/tmp/xinm-tray-clipboard-barcode-save-custom-restored.png
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_ESCAPED=/tmp/xinm-tray-clipboard-barcode-layout-custom-escaped.png
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_CANCELLED=/tmp/xinm-tray-clipboard-barcode-layout-custom-cancelled.png
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_REOPENED=/tmp/xinm-tray-clipboard-barcode-layout-custom-reopened.png
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_RESTORED=/tmp/xinm-tray-clipboard-barcode-layout-custom-restored.png
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_RESTORED=/tmp/xinm-tray-clipboard-barcode-layout-custom-drag-restored.png
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_RESTORED=/tmp/xinm-tray-clipboard-barcode-layout-custom-keys-restored.png
CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_RESTORED=/tmp/xinm-tray-clipboard-barcode-layout-custom-jumps-restored.png
CLIPBOARD_BARCODE_SAVE_LAYOUT_CUSTOM_RESTORED=/tmp/xinm-tray-clipboard-barcode-save-layout-custom-restored.png
CLIPBOARD_BARCODE_SAVE_FALLBACK_RESTORED=/tmp/xinm-tray-clipboard-barcode-save-fallback-restored.png
CLIPBOARD_BARCODE_SAVE_MISSING_RESTORED=/tmp/xinm-tray-clipboard-barcode-save-missing-dir-restored.png
CLIPBOARD_BARCODE_SAVE_DM_RESTORED=/tmp/xinm-tray-clipboard-barcode-save-datamatrix-restored.png
CLIPBOARD_BARCODE_SAVE_TYPED_RESTORED=/tmp/xinm-tray-clipboard-barcode-save-typed-restored.png
CLIPBOARD_EDIT_ESCAPED=/tmp/xinm-tray-clipboard-edit-escaped.png
CLIPBOARD_EDIT_CANCELLED=/tmp/xinm-tray-clipboard-edit-cancelled.png
CLIPBOARD_EDIT_CANCEL_DRAFT=/tmp/xinm-tray-clipboard-edit-cancel-draft.png
CLIPBOARD_EDIT_EMPTY_SAVED=/tmp/xinm-tray-clipboard-edit-empty-saved.png
CLIPBOARD_EDIT_EMPTY_RETURN=/tmp/xinm-tray-clipboard-edit-empty-return.png
CLIPBOARD_EDIT_EMPTY_WS=/tmp/xinm-tray-clipboard-edit-empty-ws.png
CLIPBOARD_EDIT_EMPTY_ESCAPED=/tmp/xinm-tray-clipboard-edit-empty-escaped.png
CLIPBOARD_EDIT_MERGE_DRAFT=/tmp/xinm-tray-clipboard-edit-merge-draft.png
CLIPBOARD_EDIT_MERGE_REV_DRAFT=/tmp/xinm-tray-clipboard-edit-merge-reverse-draft.png
CLIPBOARD_EDIT_MERGE_RB_DRAFT=/tmp/xinm-tray-clipboard-edit-merge-rollback-draft.png
CLIPBOARD_CLEAR_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-clear-confirm.png"
CLIPBOARD_CLEAR_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-clear-confirm-crop.png"
CLIPBOARD_CLEAR_FILTER_BEFORE=/tmp/xinm-tray-clipboard-clear-filter-before.png
CLIPBOARD_CLEAR_FILTER_CANCEL_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-clear-filter-cancel.png"
CLIPBOARD_CLEAR_FILTER_CANCEL_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-clear-filter-cancel-crop.png"
CLIPBOARD_FILTER_CLEARED=/tmp/xinm-tray-clipboard-filter-cleared.png
CLIPBOARD_CLEAR_CANCELED=/tmp/xinm-tray-clipboard-clear-canceled.png
CLIPBOARD_CLEAR_DONE=/tmp/xinm-tray-clipboard-clear-done.png
CLIPBOARD_URL_ONE_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-url-one.png"
CLIPBOARD_URL_ONE_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-url-one-crop.png"
CLIPBOARD_URL_MANY_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-url-many.png"
CLIPBOARD_URL_MANY_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-url-many-crop.png"
CLIPBOARD_CLEAR_DNA_SHOT="$SHOT_DIR/xinm-plasma-tray-clipboard-clear-do-not-ask.png"
CLIPBOARD_CLEAR_DNA_CROP="$SHOT_DIR/xinm-plasma-tray-clipboard-clear-do-not-ask-crop.png"
OK_APPLIED_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-ok-applied.png"
OK_REVERTED_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-ok-reverted.png"
CONFLICT_STD_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict.png"
CONFLICT_STD_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-crop.png"
CONFLICT_GLOBAL_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-global.png"
CONFLICT_GLOBAL_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-global-crop.png"
CONFLICT_ACCEPTED_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-accepted.png"
CONFLICT_ACCEPTED_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-accepted-crop.png"
GLOBAL_ACCEPT_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-global-accepted.png"
GLOBAL_ACCEPT_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-global-accepted-crop.png"
CANCEL_KEEPS_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-cancel-keeps.png"
CANCEL_KEEPS_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-cancel-keeps-crop.png"
SHADOW_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-shadow.png"
SHADOW_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-shadow-crop.png"
SHADOWED_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-shadowed.png"
SHADOWED_CROP="$SHOT_DIR/xinm-plasma-tray-settings-shortcut-conflict-shadowed-crop.png"
CANCEL_KEEPS_CLEARED=/tmp/xinm-tray-settings-cancel-keeps-cleared.png
SHADOW_BASE=/tmp/xinm-tray-settings-shadow-base.png
SHADOW_DISMISSED=/tmp/xinm-tray-settings-shadow-dismissed.png
SHADOW_CLEARED=/tmp/xinm-tray-settings-shadow-cleared.png
LICENSE_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-about-license.png"
LICENSE_CROP="$SHOT_DIR/xinm-plasma-tray-settings-about-license-crop.png"
LICENSE_SCROLLED_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-about-license-scrolled.png"
LICENSE_SCROLLED_CROP="$SHOT_DIR/xinm-plasma-tray-settings-about-license-scrolled-crop.png"
ABOUT_LINK_SHOT=/tmp/xinm-tray-settings-about-website-click.png
ABOUT_BUG_SHOT=/tmp/xinm-tray-settings-about-bug-click.png
ABOUT_MAIL_SHOT=/tmp/xinm-tray-settings-about-mail-click.png
LICENSE_CLOSED_SHOT=/tmp/xinm-tray-settings-about-license-escape.png
LICENSE_SHOT2=/tmp/xinm-tray-settings-about-license-2.png
LICENSE_CLOSED2_SHOT=/tmp/xinm-tray-settings-about-license-closed.png
LICENSE_SHOT3=/tmp/xinm-tray-settings-about-license-3.png
LICENSE_CLOSED3_SHOT=/tmp/xinm-tray-settings-about-license-outside.png
TOGGLED_SHOT=/tmp/xinm-tray-settings-toggled.png
RESTORED_SHOT=/tmp/xinm-tray-settings-restored.png
CAPTURING_SHOT=/tmp/xinm-tray-settings-capturing.png
CLEARED_SHOT=/tmp/xinm-tray-settings-cleared.png
MULTIKEY_CLEARED=/tmp/xinm-tray-settings-multikey-cleared.png
MODONLY_CLEARED=/tmp/xinm-tray-settings-modonly-cleared.png
STD2_CLEARED=/tmp/xinm-tray-settings-multikey-std-cleared.png
TRIPLE_CLEARED=/tmp/xinm-tray-settings-triple-cleared.png
QUAD_CLEARED=/tmp/xinm-tray-settings-quad-cleared.png
QUAD_FIFTH=/tmp/xinm-tray-settings-quad-fifth.png
ENTRIES_BASE=/tmp/xinm-tray-settings-entries-base.png
ENTRIES_CAPTURING=/tmp/xinm-tray-settings-entries-capturing.png
ENTRIES_DISMISSED=/tmp/xinm-tray-settings-entries-dismissed.png
ENTRIES_CLEARED=/tmp/xinm-tray-settings-entries-cleared.png
CANCEL_DISCARD_BASE=/tmp/xinm-tray-settings-cancel-discard-base.png
CANCEL_DISCARD_PENDING=/tmp/xinm-tray-settings-cancel-discard-pending.png
CANCEL_DISCARD_PROMPT=/tmp/xinm-tray-settings-cancel-discard-prompt.png
GLOBAL_ACCEPT_CLEARED=/tmp/xinm-tray-settings-global-accepted-cleared.png
REOPENED_SHOT=/tmp/xinm-tray-reopened.png
REOPENED_ENTRIES=/tmp/xinm-tray-reopened-entries.png
REOPENED_TOGGLED=/tmp/xinm-tray-reopened-toggled.png
REOPENED2_SHOT=/tmp/xinm-tray-reopened2.png
REOPENED2_ENTRIES=/tmp/xinm-tray-reopened2-entries.png
BEFORE=/tmp/xinm-tray-settings-before.png
POLL=/tmp/xinm-tray-settings-poll.png
AFTER=/tmp/xinm-tray-settings-after.png
XDOTOOL_LOG=/tmp/xinm-xdotool.log
PLASMA_LOG=${XINM_PLASMASHELL_LOG:-/tmp/xinm-plasmashell.log}
# Config file of the running session (run-xinm-plasma-xvfb.sh exports
# XDG_CONFIG_HOME). The tray containment group is located by its plugin id.
CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-org.kde.plasma.desktop-appletsrc"
# KGlobalAccel database of the session: the applet activation shortcut set on
# the Keyboard Shortcuts page is written under [plasmashell] as
# "activate widget <applet-id>".
SHORTCUT_CFG="${XDG_CONFIG_HOME:-$HOME/.config}/kglobalshortcutsrc"
# Bounds. With the fixes the page switch lands inside a second and the shell
# answers immediately; before them it never finished (the manual probe was
# still stuck in access() after minutes).
MAX_SWITCH_MS=${XINM_TRAY_SETTINGS_MAX_SWITCH_MS:-15000}

if ! command -v xdotool >/dev/null 2>&1 || ! command -v xwininfo >/dev/null 2>&1 \
   || ! command -v import >/dev/null 2>&1; then
    echo "status=skipped reason=tools-missing"
    exit 0
fi
if ! python3 -c 'import PIL' >/dev/null 2>&1; then
    echo "status=skipped reason=pillow-missing"
    exit 0
fi
if [ ! -r "$SHOT" ]; then
    echo "status=skipped reason=screenshot-missing shot=$SHOT"
    exit 0
fi

dialog_window() {
    local id
    id=$(xdotool search --onlyvisible --name '^System Tray Settings$' 2>/dev/null | head -1)
    if [ -z "$id" ]; then
        id=$(xwininfo -root -tree 2>/dev/null | grep '"System Tray Settings"' | head -1 | awk '{print $1}')
    fi
    printf '%s' "$id"
}

# ---------------------------------------------------------------- geometry --
# Clean baseline: close whatever the previous tray test left, park the pointer.
xdotool mousemove 900 400 click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool key Escape 2>>"$XDOTOOL_LOG" || true
sleep 1

panel=$(python3 - <<'PY'
import re
import subprocess

try:
    tree = subprocess.run(["xwininfo", "-root", "-tree"], capture_output=True,
                          text=True, timeout=20).stdout
    screen = subprocess.run(["xdotool", "getdisplaygeometry"], capture_output=True,
                            text=True, timeout=10).stdout.split()
    screen_w, screen_h = int(screen[0]), int(screen[1])
except Exception:
    print("0 0 0 0")
    raise SystemExit(0)

pattern = re.compile(r"\s(\d+)x(\d+)\+(-?\d+)\+(-?\d+)\s+\+(-?\d+)\+(-?\d+)")
top = height = 0
for line in tree.splitlines():
    m = pattern.search(line)
    if not m:
        continue
    w, h, x, y = (int(m.group(i)) for i in range(1, 5))
    if x == 0 and w >= screen_w - 4 and 20 <= h <= 200 and abs((y + h) - screen_h) <= 2:
        if y >= top:
            top, height = y, h
print(top, height, screen_w, screen_h)
PY
)
read -r panel_top panel_height screen_w screen_h <<<"$panel"
panel_top=${panel_top:-0}
panel_height=${panel_height:-0}
screen_w=${screen_w:-0}
screen_h=${screen_h:-0}
echo "panel_top=$panel_top panel_height=$panel_height screen=${screen_w}x${screen_h}"

# The expander chevron sits immediately left of the rightmost widget (clock),
# same derivation as tray-expander-test.sh.
clock_left=$(python3 - "$SHOT" "$panel_top" "$panel_height" <<'PY'
import sys
from PIL import Image

shot, top, height = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
img = Image.open(shot).convert("RGB")
w, h = img.size
if top <= 0 or height <= 0:
    print(0)
    raise SystemExit(0)
cols = {}
for y in range(top, min(h, top + height)):
    for x in range(w // 2, w):
        r, g, b = img.getpixel((x, y))
        if r + g + b >= 560 and b >= 180:
            cols.setdefault(x, []).append(y)
xs = sorted(cols)
clusters, run = [], []
for x in xs:
    if run and x - run[-1] > 6:
        clusters.append(run)
        run = []
    run.append(x)
if run:
    clusters.append(run)
candidates = [c for c in clusters if c[-1] - c[0] >= 30]
print(candidates[-1][0] if candidates else 0)
PY
)
if [ "${clock_left:-0}" -gt 0 ]; then
    chevron_x=$(( clock_left - 13 ))
else
    chevron_x=$(( screen_w - 69 ))
fi
chevron_y=$(( panel_top + panel_height / 2 ))
echo "chevron_at=${chevron_x},${chevron_y}"

# ------------------------------------------------------------- context menu --
import -window root "$BEFORE" 2>>/tmp/xinm-import.log || true
xdotool mousemove "$chevron_x" "$chevron_y" click 3 2>>"$XDOTOOL_LOG" || true
sleep 2
import -window root "$MENU_SHOT" 2>>/tmp/xinm-import.log || true

menu_info=$(python3 - "$BEFORE" "$MENU_SHOT" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(before, after).convert("L")
mask = diff.point(lambda v: 255 if v > 24 else 0)
pixels = sum(1 for v in mask.getdata() if v)
box = mask.getbbox() or (0, 0, 0, 0)
print(pixels, *box)
PY
)
read -r menu_pixels menu_x0 menu_y0 menu_x1 menu_y1 <<<"$menu_info"
menu_w=$(( menu_x1 - menu_x0 ))
menu_h=$(( menu_y1 - menu_y0 ))
echo "menu_changed_pixels=${menu_pixels:-0} menu_bbox=${menu_x0},${menu_y0}..${menu_x1},${menu_y1} menu_size=${menu_w}x${menu_h}"

if [ "${menu_pixels:-0}" -lt 1500 ] || [ "$menu_h" -lt 50 ] || [ "$menu_w" -lt 100 ]; then
    echo "status=failed reason=no-context-menu"
    exit 1
fi
# The menu is anchored at the pointer and hugs the right screen edge; a popup
# that opened somewhere else is not the expander's menu.
if [ "$menu_x1" -lt $(( screen_w - 400 )) ] || [ "$menu_y0" -lt $(( panel_top - 160 )) ]; then
    echo "status=failed reason=menu-not-at-expander"
    exit 1
fi

# First action row: measured on the Fusion QMenu (row text spans y0+13..y0+22,
# text column starts at x0+34). Clicking it opens "System Tray Settings".
item_x=$(( menu_x0 + 40 ))
item_y=$(( menu_y0 + 17 ))
echo "menu_first_item_at=${item_x},${item_y}"
xdotool mousemove "$item_x" "$item_y" click 1 2>>"$XDOTOOL_LOG" || true

win=""
for _ in $(seq 1 15); do
    sleep 1
    win=$(dialog_window)
    [ -n "$win" ] && break
done
if [ -z "$win" ]; then
    echo "status=failed reason=no-settings-dialog"
    exit 1
fi
echo "dialog_window=$win"
sleep 2
# No window manager under Xvfb: move the dialog off the origin so the archived
# screenshot shows it on the XinM wallpaper instead of covering the corner.
xdotool windowmove "$win" 600 270 2>/dev/null || true
sleep 1
eval "$(xdotool getwindowgeometry --shell "$win" 2>/dev/null || true)"
X=${X:-0}; Y=${Y:-0}; WIDTH=${WIDTH:-0}; HEIGHT=${HEIGHT:-0}
if [ "$WIDTH" -lt 200 ] || [ "$HEIGHT" -lt 200 ]; then
    echo "status=failed reason=bad-dialog-geometry geometry=${WIDTH}x${HEIGHT}+${X}+${Y}"
    exit 1
fi
echo "dialog_geometry=${WIDTH}x${HEIGHT}+${X}+${Y}"

# ------------------------------------------------------------- General page --
sleep 1
import -window root "$GENERAL_SHOT" 2>>/tmp/xinm-import.log || true

general_changed=$(python3 - "$BEFORE" "$GENERAL_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[3:7])
box = (max(0, x), max(0, y), min(before.size[0], x + w), min(before.size[1], y + h))
diff = ImageChops.difference(before.crop(box), after.crop(box)).convert("L")
print(sum(1 for v in diff.getdata() if v > 24))
PY
)
echo "general_page_changed_pixels=${general_changed:-0}"

python3 - "$GENERAL_SHOT" "$GENERAL_CROP" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1])
x, y, w, h = (int(v) for v in sys.argv[3:7])
pad = 8
img.crop((max(0, x - pad), max(0, y - pad),
          min(img.size[0], x + w + pad), min(img.size[1], y + h + pad))).save(sys.argv[2])
PY

if [ "${general_changed:-0}" -lt 20000 ]; then
    echo "status=failed reason=general-page-not-painted"
    exit 1
fi

# ------------------------------------------------------- Entries page switch --
# Coordinates inside the 720x540 dialog (see the archived General screenshot):
# sidebar column centre x=63, Entries row y=100.
entries_x=$(( X + WIDTH * 63 / 720 ))
entries_y=$(( Y + HEIGHT * 100 / 540 ))
echo "entries_item_at=${entries_x},${entries_y}"

diff_region() {
    python3 - "$1" "$2" "$3" "$4" "$5" "$6" <<'PY'
import sys
from PIL import Image, ImageChops

a = Image.open(sys.argv[1]).convert("RGB")
b = Image.open(sys.argv[2]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[3:7])
box = (max(0, x), max(0, y), min(a.size[0], x + w), min(a.size[1], y + h))
diff = ImageChops.difference(a.crop(box), b.crop(box)).convert("L")
print(sum(1 for v in diff.getdata() if v > 24))
PY
}
page_diff() { diff_region "$GENERAL_SHOT" "$1" "$X" "$Y" "$WIDTH" "$HEIGHT"; }
dialog_diff() { diff_region "$1" "$2" "$X" "$Y" "$WIDTH" "$HEIGHT"; }

crop_dialog() {
    python3 - "$1" "$2" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1])
x, y, w, h = (int(v) for v in sys.argv[3:7])
pad = 8
img.crop((max(0, x - pad), max(0, y - pad),
          min(img.size[0], x + w + pad), min(img.size[1], y + h + pad))).save(sys.argv[2])
PY
}

# Crop an arbitrary screen rectangle (x y w h) plus an 8 px context pad.
crop_region() {
    python3 - "$1" "$2" "$3" "$4" "$5" "$6" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1])
x, y, w, h = (int(v) for v in sys.argv[3:7])
pad = 8
img.crop((max(0, x - pad), max(0, y - pad),
          min(img.size[0], x + w + pad), min(img.size[1], y + h + pad))).save(sys.argv[2])
PY
}

# Count text bands in the top of the Clipboard popup's history list. The
# search field owns the first 42..71 px of the 444x444 popup; the list starts
# below it and rows are ~31 px apart. A bright-pixel row profile separates the
# item texts (2 items unfiltered, 1 item filtered, 0 in the top slice for the
# centered "No matches" placeholder). Prints "<band_count> <top_band_width>".
clipboard_list_bands() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
y0 = y + h * 80 // 444
y1 = y + h * 170 // 444
x0 = x + 14
x1 = x + w - 14
rows = []
for py in range(y0, y1):
    xs = [px for px in range(x0, x1) if sum(img.getpixel((px, py))) > 420]
    rows.append((py, xs))
bands = []
cur = None
for py, xs in rows:
    if len(xs) >= 4:
        if cur is None:
            cur = [py, py, min(xs), max(xs)]
        else:
            cur[1] = py
            cur[2] = min(cur[2], min(xs))
            cur[3] = max(cur[3], max(xs))
    elif cur is not None:
        bands.append(cur)
        cur = None
if cur is not None:
    bands.append(cur)
merged = []
for b in bands:
    if merged and b[0] - merged[-1][1] <= 2:
        merged[-1][1] = b[1]
        merged[-1][2] = min(merged[-1][2], b[2])
        merged[-1][3] = max(merged[-1][3], b[3])
    else:
        merged.append(b)
width = (merged[0][3] - merged[0][2]) if merged else 0
print(len(merged), width)
PY
}

# Count bright glyph pixels in the left part of the first Clipboard row.
# A selected/current row must still show its text beside the inline tools;
# the old OpacityMask path rendered blank there, leaving only ~474 highlight
# border pixels in this slice versus ~900 with visible glyphs.
clipboard_selected_row_ink() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0 = x + w * 18 // 444
x1 = x + w * 255 // 444
y0 = y + h * 84 // 444
y1 = y + h * 126 // 444
ink = 0
for py in range(y0, y1):
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r + g + b > 420:
            ink += 1
print(ink)
PY
}

# Count light glyph pixels inside an absolute screen rectangle, used to verify
# that the XinM icon-theme overrides (mail/user/keyboard/input-keyboard) are
# actually painted with light ink instead of Breeze's near-black #232629
# silhouette on the dark purple dialogs. Expects: image x0 y0 x1 y1.
icon_light_pixels() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x0, y0, x1, y1 = (int(v) for v in sys.argv[2:6])
img_w, img_h = img.size
count = 0
for py in range(max(0, y0), min(img_h, y1)):
    for px in range(max(0, x0), min(img_w, x1)):
        r, g, b = img.getpixel((px, py))
        if r + g + b >= 360:
            count += 1
print(count)
PY
}

# Count red/pink error-label glyph pixels in the strip between the EditPage
# text area and the Save/Cancel row. The empty strip has 0 such pixels; the
# "Could not save changes" label renders ~800 red-dominant pixels, and purple
# buttons/highlights keep blue high so they do not match r > g+30 && r > b+30.
clipboard_error_text_pixels() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0 = x + w * 8 // 444
x1 = x + w * 436 // 444
y0 = y + h * 318 // 444
y1 = y + h * 388 // 444
count = 0
for py in range(y0, y1):
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r > 120 and r > g + 30 and r > b + 30:
            count += 1
print(count)
PY
}

# Read the actual X11 CLIPBOARD/PRIMARY payloads with xclip. Klipper's D-Bus
# getClipboardContents() only returns history row 0, so these helpers are what
# prove that clicking/copying a row really updates what apps paste.
clipboard_x11_text() {
    timeout 2 xclip -selection clipboard -o -display "$DISPLAY" 2>/dev/null | tr '\n' '|' || true
}
clipboard_x11_primary_text() {
    timeout 2 xclip -selection primary -o -display "$DISPLAY" 2>/dev/null | tr '\n' '|' || true
}

# Measure the barcode render inside the Clipboard popup. The white QR/Data
# Matrix tile covers the central page below the header; a bright-pixel bounding
# box catches the white quiet zone and dark pixels inside it count the encoded
# modules. Prints "<bright_pixels> <dark_pixels> <bbox_w> <bbox_h>"; an empty
# or stale page reports 0 bright pixels, while QR and Data Matrix differ by tens
# of thousands of pixels so a retained old QR cannot pass as Data Matrix.
clipboard_barcode_metrics() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0 = x + w * 20 // 444
x1 = x + w - w * 20 // 444
y0 = y + h * 70 // 444
y1 = y + h - h * 16 // 444
bright = []
for py in range(y0, y1):
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r + g + b > 600:
            bright.append((px, py))
if not bright:
    print("0 0 0 0")
    raise SystemExit
xs = [p[0] for p in bright]
ys = [p[1] for p in bright]
bx0, bx1, by0, by1 = min(xs), max(xs), min(ys), max(ys)
dark = 0
for py in range(by0, by1 + 1):
    for px in range(bx0, bx1 + 1):
        r, g, b = img.getpixel((px, py))
        if r + g + b < 150:
            dark += 1
print(len(bright), dark, bx1 - bx0 + 1, by1 - by0 + 1)
PY
}

# Count exact solid RGB pixels in a cropped BarcodePage screenshot:
# #000000 barcode background, #FFFFFF quiet zone/modules, #4C1D95 XinM
# purple foreground. The popup background is #2B1450 and its accent #7C3AED,
# so neither collides with these three barcode colours.
clipboard_barcode_color_counts() {
    python3 - "$1" <<'PY'
import sys
from collections import Counter
from PIL import Image

counts = Counter(Image.open(sys.argv[1]).convert("RGB").getdata())
print(counts[(0, 0, 0)], counts[(255, 255, 255)], counts[(76, 29, 149)])
PY
}

# Count exact solid RGB pixels for two arbitrary #RRGGBB colours inside a
# cropped BarcodePage screenshot. Used by the r48 custom colour editor
# (#1E1B4B foreground on #FDE68A background), neither of which collides with
# the #2B1450 popup background or #7C3AED accent.
clipboard_barcode_rgb_counts() {
    python3 - "$1" "$2" "$3" <<'PY'
import sys
from collections import Counter
from PIL import Image

def rgb(value):
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))

counts = Counter(Image.open(sys.argv[1]).convert("RGB").getdata())
print(counts[rgb(sys.argv[2])], counts[rgb(sys.argv[3])])
PY
}

# Count red/pink validation glyph pixels in the custom layout card's message
# row (popup-relative x 62..382 / y 213..233 of 444x444). The normal hint
# (#B8A8D9) has r < b and never matches; the error colour #FFB4AB and its
# antialiased pixels are red-dominant, so 0 means no visible error feedback.
clipboard_barcode_card_red_pixels() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0 = x + w * 62 // 444
x1 = x + w * 382 // 444
y0 = y + h * 213 // 444
y1 = y + h * 233 // 444
count = 0
for py in range(max(0, y0), min(img.size[1], y1)):
    for px in range(max(0, x0), min(img.size[0], x1)):
        r, g, b = img.getpixel((px, py))
        if r > 120 and r > g + 30 and r > b + 30:
            count += 1
print(count)
PY
}

# Count opaque (alpha > 128) pixels equal to two #RRGGBB colours inside a
# saved barcode PNG. Transparent pixels outside Prison's square output are
# ignored, so a white-on-black or purple-on-white export cannot pass just by
# counting transparent RGB values.
saved_barcode_png_color_counts() {
    python3 - "$1" "$2" "$3" <<'PY'
import sys
from collections import Counter
from PIL import Image

def rgb(value):
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))

fg, bg = rgb(sys.argv[2]), rgb(sys.argv[3])
counts = Counter((r, g, b) for r, g, b, a in Image.open(sys.argv[1]).convert("RGBA").getdata() if a > 128)
print(counts[fg], counts[bg])
PY
}

# Click the BarcodePage header save button for one barcode type, capture the
# toast, verify the exported file name/type/PNG dimensions/ink, remove only
# that new file, and wait past the 3.2 s toast timer to prove the page pixels
# return to the given baseline. Appends any failed assertion token to
# BARCODE_SAVE_PROBLEMS so the final failure summary stays exhaustive.
# Optional args 11/12 are expected foreground/background #RRGGBB colours; when
# given, the saved PNG's opaque pixels must contain both colours. Optional
# args 13..16 override the accepted PNG width/height bounds (default 300x250
# minimum, no maximum) so Medium/Small/Wide layout exports can be checked.
BARCODE_SAVE_PROBLEMS=""
barcode_save_probe() {
    local label="$1" expected="$2" px="$3" py="$4" pw="$5" ph="$6" baseline="$7" shot="$8" crop="$9" restored_shot="${10}"
    local expected_fg="${11:-}" expected_bg="${12:-}"
    local min_w="${13:-300}" min_h="${14:-250}" max_w="${15:-9999}" max_h="${16:-9999}"
    local before after name="" file="" meta fmt bw bh colors ink toast_pixels restored_pixels captured=no named=no png=no cleaned=no
    local fg_pixels=0 bg_pixels=0 palette_fields=""
    local save_x=$(( px + pw * 386 / 444 ))
    local save_y=$(( py + ph * 52 / 444 ))
    before=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
    xdotool mousemove "$save_x" "$save_y" click 1 2>>"$XDOTOOL_LOG" || true
    for _ in $(seq 1 24); do
        after=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
        name=$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | head -1 || true)
        [ -n "$name" ] && break
        sleep 0.25
    done
    xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
    sleep 0.5
    import -window root "$shot" 2>>/tmp/xinm-import.log || true
    crop_region "$shot" "$crop" "$px" "$py" "$pw" "$ph"
    toast_pixels=$(diff_region "$baseline" "$shot" "$px" "$py" "$pw" "$ph")
    bw=0; bh=0; colors=0; ink=0
    if [ -n "$name" ] && [ -f "$HOME/Pictures/$name" ]; then
        file="$HOME/Pictures/$name"
        captured=yes
        if [[ "$name" =~ ^XinM-barcode-${expected}-[0-9]{8}-[0-9]{6}-[0-9]{3}[.]png$ ]]; then
            named=yes
        fi
        meta=$(identify -format '%m %w %h %k' "$file" 2>/dev/null || true)
        read -r fmt bw bh colors <<<"$meta" || true
        [ "$fmt" = PNG ] && png=yes
        ink=$(convert "$file" -background white -alpha remove -colorspace Gray -threshold 50% -negate -format '%[fx:mean*w*h]' info: 2>/dev/null | awk '{printf "%d", $1+0}')
        if [ -n "$expected_fg" ] && [ -n "$expected_bg" ]; then
            read -r fg_pixels bg_pixels <<<"$(saved_barcode_png_color_counts "$file" "$expected_fg" "$expected_bg")" || true
            palette_fields=" fg_pixels=${fg_pixels:-0} bg_pixels=${bg_pixels:-0}"
        fi
        rm -f "$file"
    fi
    if [ -z "$name" ] || [ ! -e "$HOME/Pictures/$name" ]; then
        cleaned=yes
    fi
    sleep 3.6
    import -window root "$restored_shot" 2>>/tmp/xinm-import.log || true
    restored_pixels=$(diff_region "$baseline" "$restored_shot" "$px" "$py" "$pw" "$ph")
    echo "entries_shortcut_clipboard_barcode_save_${label}=captured=${captured} named=${named} png=${png} size=${bw:-0}x${bh:-0} colors=${colors:-0} ink=${ink:-0}${palette_fields} toast_pixels=${toast_pixels:-0} restored_pixels=${restored_pixels:-999999} cleaned=${cleaned}"
    if [ "$captured" != yes ]; then
        BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-not-captured"
    fi
    if [ "$named" != yes ]; then
        BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-bad-name"
    fi
    if [ "$png" != yes ]; then
        BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-not-png"
    fi
    if [ "${bw:-0}" -lt "$min_w" ] || [ "${bh:-0}" -lt "$min_h" ] || \
       [ "${bw:-0}" -gt "$max_w" ] || [ "${bh:-0}" -gt "$max_h" ] || \
       [ "${colors:-0}" -lt 2 ] || [ "${ink:-0}" -lt 5000 ]; then
        BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-empty"
    fi
    if [ -n "$expected_fg" ] && [ -n "$expected_bg" ]; then
        if [ "${fg_pixels:-0}" -lt 5000 ] || [ "${bg_pixels:-0}" -lt 5000 ]; then
            BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-colors-wrong"
        fi
    fi
    if [ "${toast_pixels:-0}" -lt 500 ]; then
        BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-toast-missing"
    fi
    if [ "${restored_pixels:-999999}" -gt 200 ]; then
        BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-toast-not-cleared"
    fi
    if [ "$cleaned" != yes ]; then
        BARCODE_SAVE_PROBLEMS="${BARCODE_SAVE_PROBLEMS} entries-shortcut-clipboard-barcode-save-${label}-not-cleaned"
    fi
}

# Count ink pixels in the URL delegate's overflow label slot to the right of
# the five 72 px preview tiles (x 396..435, y 140..172 in the 444x444 popup).
# The purple background is 43+20+80=143; text at 0.6 opacity clears 190.
# A single/two-item URL row must leave this slot at 0; six URLs paint "+1"
# here (~25 ink pixels / 10 columns). Prints "<ink_pixels> <ink_columns>".
clipboard_url_overflow_metrics() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0 = x + w * 396 // 444
x1 = x + w * 435 // 444
y0 = y + h * 140 // 444
y1 = y + h * 172 // 444
pixels = 0
cols = set()
for py in range(y0, y1):
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r + g + b > 190:
            pixels += 1
            cols.add(px)
print(pixels, len(cols))
PY
}

# Count bright pixels of the SearchField clear-X icon, which is hidden when
# filter.text is empty (x 404..435, y 40..71 in the 444x444 popup). With an
# active filter the icon plus border paints ~220 bright pixels; a cleared
# field keeps only the ~64 px border. Prints the bright pixel count.
clipboard_search_clear_x_ink() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0 = x + w * 404 // 444
x1 = x + w * 436 // 444
y0 = y + h * 40 // 444
y1 = y + h * 72 // 444
pixels = 0
for py in range(y0, y1):
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r + g + b > 300:
            pixels += 1
print(pixels)
PY
}

# Visible top-level windows of the plasmashell process. The shortcut conflict
# prompt is a plain QDialog (KMessageDialog) created by KeySequenceHelper, which
# sets no caption, so it cannot be found by window title; it is located as the
# new window id that appears in this list after the conflict is triggered.
plasmashell_windows() {
    local pid
    pid=$(pgrep -x plasmashell 2>/dev/null | head -1)
    [ -z "$pid" ] && pid=$(pgrep -f 'plasma-workspace/bin/plasmashell' 2>/dev/null | head -1)
    [ -n "$pid" ] || return 0
    xdotool search --onlyvisible --pid "$pid" 2>/dev/null | sort -n | tr '\n' ' '
}

# Poll for a visible plasmashell window whose id is not in the baseline list
# "$1" and whose geometry is at least 180x80 (tooltips are smaller). Sets
# NEW_WIN, NEW_GEOM, NEW_MS and NEW_X/Y/W/H; returns non-zero on timeout.
wait_new_window() {
    local baseline=" $1 " limit="${2:-10}" min_h="${3:-80}" ticks=0 id ids info
    local X Y WIDTH HEIGHT SCREEN WINDOW
    NEW_WIN=""; NEW_GEOM=""; NEW_MS=""; NEW_X=0; NEW_Y=0; NEW_W=0; NEW_H=0
    while :; do
        ids=$(plasmashell_windows)
        for id in $ids; do
            case "$baseline" in *" $id "*) continue ;; esac
            info=$(xdotool getwindowgeometry --shell "$id" 2>/dev/null || true)
            eval "$info"
            # KMessageDialog(QuestionTwoActions) is ~90 px tall; the single
            # OK button Error dialog ("Global Shortcut Shadowing") is a flat
            # ~410x60 strip, so callers that expect an error dialog pass 40.
            if [ "${WIDTH:-0}" -ge 180 ] && [ "${HEIGHT:-0}" -ge "$min_h" ]; then
                NEW_WIN=$id
                NEW_GEOM="${WIDTH}x${HEIGHT}+${X}+${Y}"
                NEW_MS=$(( ticks * 250 ))
                NEW_X=$X; NEW_Y=$Y; NEW_W=$WIDTH; NEW_H=$HEIGHT
                return 0
            fi
        done
        [ "$ticks" -ge $(( limit * 4 )) ] && return 1
        sleep 0.25
        ticks=$(( ticks + 1 ))
    done
}

# Poll until the window id "$1" disappears from the visible plasmashell
# windows. Sets WIN_CLOSED_MS; returns non-zero on timeout.
wait_window_gone() {
    local win="$1" limit="${2:-8}" ticks=0 ids
    WIN_CLOSED_MS=""
    while :; do
        ids=$(plasmashell_windows)
        case " $ids " in
            *" $win "*) ;;
            *) WIN_CLOSED_MS=$(( ticks * 250 )); return 0 ;;
        esac
        [ "$ticks" -ge $(( limit * 4 )) ] && return 1
        sleep 0.25
        ticks=$(( ticks + 1 ))
    done
}

# Locate the two buttons of the KMessageDialog message window inside a root
# screenshot: scan the bottom band of the window for button-sized blocks that
# differ from the window background. The default (Continue) button carries the
# accent purple fill; when both buttons look the same, fall back to the KDE
# button order (affirmative left, Cancel right). Prints
# "cancel_x cancel_y continue_x continue_y left_accent right_accent" in root
# screen coordinates; "0 0 0 0 0 0" when nothing usable is found.
conflict_buttons() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from collections import Counter
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
crop = img.crop((x, y, x + w, y + h))
bg = Counter(crop.resize((max(1, w // 4), max(1, h // 4))).getdata()).most_common(1)[0][0]
# Buttons live in the bottom ~30 px of the frameless KMessageDialog (the whole
# window is only 90 px tall, so a 76 px band would swallow the message text).
band_top = max(0, h - 38)
band_bottom = max(band_top + 1, h - 4)

def ink(px, py):
    r, g, b = crop.getpixel((px, py))
    return max(abs(r - bg[0]), abs(g - bg[1]), abs(b - bg[2])) > 22

cols = [px for px in range(w) if any(ink(px, py) for py in range(band_top, band_bottom))]
runs = []
for c in cols:
    if runs and c - runs[-1][-1] <= 2:
        runs[-1].append(c)
    else:
        runs.append([c])

def bbox(run):
    x0, x1 = run[0], run[-1]
    rows = [py for py in range(band_top, band_bottom)
            if any(ink(px, py) for px in range(x0, x1 + 1))]
    if not rows:
        return None
    y0, y1 = min(rows), max(rows)
    acc = 0
    for py in range(y0, y1 + 1):
        for px in range(x0, x1 + 1):
            r, g, b = crop.getpixel((px, py))
            if b > 180 and b - g > 40:
                acc += 1
    return (x0, x1, y0, y1, acc)

boxes = []
for run in runs:
    if len(run) < 30:
        continue
    b = bbox(run)
    if b and b[3] - b[2] >= 16 and b[2] >= h * 0.55:
        boxes.append(b)
# Keep the two rightmost buttons.
boxes = sorted(boxes, key=lambda b: b[0])[-2:]
if len(boxes) == 1 and boxes[0][1] - boxes[0][0] >= 110:
    # Two buttons detected as one run (touching fills): split at the emptiest
    # column in the middle third.
    x0, x1, y0, y1, _ = boxes[0]
    counts = [(sum(1 for py in range(y0, y1 + 1) if ink(px, py)), px)
              for px in range(x0 + (x1 - x0) // 3, x1 - (x1 - x0) // 3)]
    _, cut = min(counts)
    boxes = [bbox(list(range(x0, cut - 1))), bbox(list(range(cut + 2, x1 + 1)))]
    boxes = [b for b in boxes if b]
if len(boxes) != 2:
    print("0 0 0 0 0 0")
    raise SystemExit(0)
left, right = boxes
if right[4] - left[4] >= 100:
    continue_box, cancel_box = (left, right) if left[4] > right[4] else (right, left)
else:
    continue_box, cancel_box = left, right
ccx = x + (cancel_box[0] + cancel_box[1]) // 2
ccy = y + (cancel_box[2] + cancel_box[3]) // 2
kcx = x + (continue_box[0] + continue_box[1]) // 2
kcy = y + (continue_box[2] + continue_box[3]) // 2
print(ccx, ccy, kcx, kcy, left[4], right[4])
PY
}

# Locate the clear button of the KeySequenceItem row: after recording, the main
# button is wider, so find the rightmost light-purple button cluster in the
# row band of the recorded frame (root screen coordinates).
find_clear_button() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0, x1 = x + w * 120 // 720, x + w * 360 // 720
y0, y1 = y + h * 70 // 540, y + h * 100 // 540

def on(px, py):
    r, g, b = img.getpixel((px, py))
    return b > 230 and r > 130 and g > 100 and r > g

cols = [px for px in range(x0, x1) if any(on(px, py) for py in range(y0, y1))]
runs = []
for px in cols:
    if runs and px - runs[-1][-1] <= 2:
        runs[-1].append(px)
    else:
        runs.append([px])
runs = [r for r in runs if r[-1] - r[0] >= 15]
if not runs:
    print("0 0")
else:
    r = runs[-1]
    ys = [py for py in range(y0, y1) if any(on(px, py) for px in range(r[0], r[-1] + 1))]
    print((r[0] + r[-1]) // 2, (min(ys) + max(ys)) // 2)
PY
}

# Locate the clear button in the Clipboard entry's shortcut column on the
# Entries page: the rightmost small purple button cluster in the row band
# (the widened main shortcut button is wider than 36 px and skipped).
# Prints "<x> <y>" in root coordinates, or "0 0" when nothing is found.
find_entries_clear_button() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0, x1 = x + w * 550 // 720, x + w * 705 // 720
y0, y1 = y + h * 382 // 540, y + h * 424 // 540

def on(px, py):
    r, g, b = img.getpixel((px, py))
    return b > 230 and r > 130 and g > 100 and r > g

cols = [px for px in range(x0, x1) if any(on(px, py) for py in range(y0, y1))]
runs = []
for px in cols:
    if runs and px - runs[-1][-1] <= 2:
        runs[-1].append(px)
    else:
        runs.append([px])
runs = [r for r in runs if 12 <= r[-1] - r[0] <= 36]
if not runs:
    print("0 0")
else:
    r = runs[-1]
    ys = [py for py in range(y0, y1) if any(on(px, py) for px in range(r[0], r[-1] + 1))]
    print((r[0] + r[-1]) // 2, (min(ys) + max(ys)) // 2)
PY
}

# Locate the four interactive items of the About page inside the dialog:
#   * the website UrlButton and the license LinkButton are the only blue
#     (#2980B9) text bands in the content area (topmost wide band = website,
#     the shorter band below it = "GPL-2.0+");
#   * "Report a Bug..." is the only wide light-purple filled button in the
#     content area above the footer (OK/Apply/Cancel live below 90% height);
#   * the author row's mail ToolButton is the rightmost dark-gray symbolic
#     icon cluster between the license band and that button.
# Locate the centered Kirigami PromptDialog buttons inside the config dialog.
# Its standardButtons Apply | Discard | Cancel use the KDE horizontal button
# order (ApplyRole, DestructiveRole, RejectRole), so left to right they are
# Apply, Discard, Cancel. The modal overlay dims the page and footer, while
# the prompt's three buttons keep bright purple fills: scan row bands for
# button-sized purple runs, require three boxes, and print the centres of the
# first three as "apply_x apply_y discard_x discard_y cancel_x cancel_y"
# (root coordinates) or "0 0 0 0 0 0" when nothing is found.
prompt_discard_buttons() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
crop = img.crop((x, y, x + w, y + h))

def is_button(px, py):
    r, g, b = crop.getpixel((px, py))
    return r > 100 and g > 65 and b > 170 and b - g > 40 and b - r > 20

rows = []
for py in range(h):
    rows.append(sum(1 for px in range(w) if is_button(px, py)))
bands, start = [], None
for py, count in enumerate(rows):
    if count >= 30:
        if start is None:
            start = py
    elif start is not None:
        bands.append((start, py - 1))
        start = None
if start is not None:
    bands.append((start, h - 1))

candidates = []
for y0, y1 in bands:
    bh = y1 - y0 + 1
    if bh < 12 or bh > 36:
        continue
    cols = [px for px in range(w)
            if any(is_button(px, py) for py in range(y0, y1 + 1))]
    runs = []
    for px in cols:
        if runs and px - runs[-1][-1] <= 4:
            runs[-1].append(px)
        else:
            runs.append([px])
    boxes = []
    for run in runs:
        if len(run) < 28:
            continue
        ys = [py for py in range(y0, y1 + 1)
              if any(is_button(px, py) for px in range(run[0], run[-1] + 1))]
        if ys:
            boxes.append((run[0], run[-1], min(ys), max(ys)))
    if len(boxes) >= 3:
        candidates.append((y0, y1, sorted(boxes, key=lambda b: b[0])[:3]))
if not candidates:
    print("0 0 0 0 0 0")
    raise SystemExit(0)
# The modal PromptDialog is centered: its buttons sit in the middle of the
# dialog height. The dimmed footer also shows three purple buttons near the
# bottom (OK / Apply / Cancel), so prefer a three-button band in 25%..75% of
# the dialog and only fall back to the topmost band.
middle = [c for c in candidates if c[0] >= h * 25 // 100 and c[1] <= h * 75 // 100]
boxes = (middle or candidates)[0][2]
def center(box):
    return (x + (box[0] + box[1]) // 2, y + (box[2] + box[3]) // 2)
apply_pos = center(boxes[0])
discard_pos = center(boxes[1])
cancel_pos = center(boxes[2])
print(apply_pos[0], apply_pos[1], discard_pos[0], discard_pos[1], cancel_pos[0], cancel_pos[1])
PY
}

# Prints "web_x web_y lic_x lic_y bug_x bug_y mail_x mail_y" (screen pixels,
# 0 0 for anything not found).
about_targets() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
x0, x1 = x + w * 150 // 720, x + w - 6
y0, y1 = y + 6, y + h * 78 // 100

def is_link(r, g, b):
    return 140 < b < 230 and r < 90 and 80 < g < 170 and b - g > 25

bands, cur = [], []
for py in range(y0, y1):
    xs = [px for px in range(x0, x1) if is_link(*img.getpixel((px, py)))]
    if xs:
        if cur and py - cur[-1][0] > 3:
            bands.append(cur)
            cur = []
        cur.append((py, xs))
    elif cur and py - cur[-1][0] > 3:
        bands.append(cur)
        cur = []
if cur:
    bands.append(cur)
infos = []
for band in bands:
    ys = [r[0] for r in band]
    xs = [px for r in band for px in r[1]]
    infos.append((min(ys), max(ys), min(xs), max(xs), len(xs)))
web = next((i for i in infos if i[4] >= 150 and i[3] - i[2] >= 100), None)
lic = next((i for i in infos
            if web and i[0] > web[1] and i[4] >= 30 and 15 <= i[3] - i[2] <= 120), None)

def center(box):
    return (box[2] + box[3]) // 2, (box[0] + box[1]) // 2

def is_fill(r, g, b):
    return b >= 235 and r >= 140 and g >= 100 and r - g >= 10

bug = mail = None
if lic:
    fills = []
    for py in range(lic[1] + 8, y1):
        xs = [px for px in range(x0, x1) if is_fill(*img.getpixel((px, py)))]
        if len(xs) >= 50:
            fills.append((py, xs))
    if fills:
        ys = [r[0] for r in fills]
        xs = [px for r in fills for px in r[1]]
        bug = (min(ys), max(ys), min(xs), max(xs))

def is_darkgray(r, g, b):
    return abs(r - g) < 20 and abs(g - b) < 20 and r < 95

if lic and bug:
    b0, b1 = lic[1] + 16, bug[0] - 14
    cols = [px for px in range(x0, x + w - 24)
            if any(is_darkgray(*img.getpixel((px, py))) for py in range(b0, b1))]
    runs = []
    for c in cols:
        if runs and c - runs[-1][-1] <= 3:
            runs[-1].append(c)
        else:
            runs.append([c])
    runs = [r for r in runs if 8 <= len(r) <= 34]
    if runs:
        r = runs[-1]
        ys = [py for py in range(b0, b1)
              if any(is_darkgray(*img.getpixel((px, py))) for px in range(r[0], r[-1] + 1))]
        mail = (min(ys), max(ys), r[0], r[-1])
    if not mail:
        # XinM light mail icon: the author row (avatar, name text, mail button)
        # now has light ink only. The rightmost isolated 8..34 px wide column
        # run in the author band is the mail ToolButton; the avatar sits at the
        # far left and the author name never reaches that far right.
        def is_icon_light(r, g, b):
            return r + g + b >= 360
        cols = [px for px in range(x0, x + w - 24)
                if any(is_icon_light(*img.getpixel((px, py))) for py in range(b0, b1))]
        runs = []
        for c in cols:
            if runs and c - runs[-1][-1] <= 3:
                runs[-1].append(c)
            else:
                runs.append([c])
        runs = [r for r in runs if 8 <= len(r) <= 34]
        if runs:
            r = runs[-1]
            ys = [py for py in range(b0, b1)
                  if any(is_icon_light(*img.getpixel((px, py))) for px in range(r[0], r[-1] + 1))]
            mail = (min(ys), max(ys), r[0], r[-1])

# Every box is (ymin, ymax, xmin, xmax); center() turns it into screen x, y.
res = []
for box in (web, lic, bug, mail):
    res += list(center(box)) if box else [0, 0]
print(*res)
PY
}

# Compare a screenshot with the clean About baseline over the dialog rect.
# Prints: changed pixels at max-channel-diff > 8, at > 24, then the pixels
# that got BRIGHTER than the baseline (sum of RGB up by > 18): the modal
# OverlaySheet dims the whole dialog (everything gets darker) while its card
# is painted undimmed on top, so the brighter pixels are exactly the sheet's
# text / border / icons on the card.
# Then the card body colour: pixels of the current frame that match the
# undimmed Window background #2B1450 (43,20,80, +-4) versus the stock View card
# colour #1a1c1e (26,28,30, +-4), and the dimmed Window background
# (30,14,56, +-4) that the 30% modal overlay paints around the card. With
# Kirigami.Theme.colorSet = Window the purple pixels are the card body and the
# gray ones must be gone, plus the bbox of the purple body (px0 py0 px1 py1)
# to aim at card-relative buttons: rows/columns need at least 20 purple
# pixels so seven stray anti-aliased pixels on the dialog frame cannot drag
# the bbox outside the card (they did move it to 652,302..1227,809 in r16a).
# Output: chg8 chg24 bright bx0 by0 bx1 by1 purple gray px0 py0 px1 py1 dim
about_sheet_metrics() {
    python3 - "$1" "$2" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

base = Image.open(sys.argv[1]).convert("RGB")
cur = Image.open(sys.argv[2]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[3:7])
chg8 = chg24 = bright = 0
bx0 = by0 = 10**9
bx1 = by1 = -1
purple = gray = dim = 0
rows_p = {}
cols_p = {}
for py in range(y, y + h):
    for px in range(x, x + w):
        a = base.getpixel((px, py))
        b = cur.getpixel((px, py))
        d = max(abs(a[0] - b[0]), abs(a[1] - b[1]), abs(a[2] - b[2]))
        if d > 8:
            chg8 += 1
            if d > 24:
                chg24 += 1
        if (b[0] + b[1] + b[2]) - (a[0] + a[1] + a[2]) > 18:
            bright += 1
            bx0 = min(bx0, px)
            bx1 = max(bx1, px)
            by0 = min(by0, py)
            by1 = max(by1, py)
        if abs(b[0] - 43) <= 4 and abs(b[1] - 20) <= 4 and abs(b[2] - 80) <= 4:
            purple += 1
            rows_p[py] = rows_p.get(py, 0) + 1
            cols_p[px] = cols_p.get(px, 0) + 1
        elif abs(b[0] - 26) <= 4 and abs(b[1] - 28) <= 4 and abs(b[2] - 30) <= 4:
            gray += 1
        elif abs(b[0] - 30) <= 4 and abs(b[1] - 14) <= 4 and abs(b[2] - 56) <= 4:
            dim += 1
if bright == 0:
    bx0 = by0 = bx1 = by1 = 0
prows = [k for k, v in rows_p.items() if v >= 20]
pcols = [k for k, v in cols_p.items() if v >= 20]
if purple == 0 or not prows or not pcols:
    px0 = py0 = px1 = py1 = 0
else:
    px0, px1 = min(pcols), max(pcols)
    py0, py1 = min(prows), max(prows)
print(chg8, chg24, bright, bx0, by0, bx1, by1, purple, gray, px0, py0, px1, py1, dim)
PY
}

# Locate the rose header close button of the opened license sheet. The
# OverlaySheet header close button is a negative-coloured icon
# (Kirigami.Theme.negative #DA4453 = 218,68,83) painted undimmed on the card;
# the dimmed copies of the same colour elsewhere in the dialog (e.g. Cancel)
# stay below r=200. Scans the top-right corner of the purple card body
# (x = px1-90..px1+4, y = py0-4..py0+56) for pixels with r>=200, r-g>=80,
# b<140 and prints "x y count" (screen px; "0 0 0" when none is found).
rose_close_button() {
    python3 - "$1" "$2" "$3" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
px1, py0 = int(sys.argv[2]), int(sys.argv[3])
x0, x1 = max(0, px1 - 90), min(img.size[0], px1 + 4)
y0, y1 = max(0, py0 - 4), min(img.size[1], py0 + 56)
xs, ys = [], []
for py in range(y0, y1):
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r >= 200 and r - g >= 80 and b < 140:
            xs.append(px)
            ys.append(py)
if not xs:
    print("0 0 0")
else:
    print((min(xs) + max(xs)) // 2, (min(ys) + max(ys)) // 2, len(xs))
PY
}

# Light ink pixels and text row bands of the page body (same region for every
# page: right of the sidebar, above the footer buttons).
text_metrics() {
    python3 - "$1" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
img_w, img_h = img.size
x0, x1 = max(0, x + 130), min(img_w, x + w - 6)
y0, y1 = max(0, y + 8), min(img_h, y + h - 52)
light = 0
rows = []
for py in range(y0, y1):
    cnt = 0
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r + g + b >= 520:
            cnt += 1
    if cnt:
        light += cnt
    rows.append(cnt)
bands, cur, gap = [], None, 0
for i, cnt in enumerate(rows):
    if cnt > 0:
        cur = [i, i] if cur is None else [cur[0], i]
        gap = 0
    elif cur is not None:
        gap += 1
        if gap > 2:
            if cur[1] - cur[0] >= 3:
                bands.append(tuple(cur))
            cur, gap = None, 0
if cur is not None and cur[1] - cur[0] >= 3:
    bands.append(tuple(cur))
print(light, len(bands))
PY
}

# Poll the dialog region until it differs from BASELINE by at least THRESHOLD
# pixels; sets PAGE_MS (empty on timeout). Uses the wall clock from before the
# click so the reported time includes the first half-second poll.
wait_page_switch() {
    local baseline=$1 threshold=$2 t0 deadline changed
    PAGE_MS=""
    t0=$(date +%s%3N)
    deadline=$(( t0 + MAX_SWITCH_MS ))
    while :; do
        sleep 0.5
        import -window root "$POLL" 2>/dev/null || true
        if [ -r "$POLL" ]; then
            changed=$(dialog_diff "$baseline" "$POLL")
            if [ "${changed:-0}" -ge "$threshold" ]; then
                PAGE_MS=$(( $(date +%s%3N) - t0 ))
                return 0
            fi
        fi
        [ "$(date +%s%3N)" -ge "$deadline" ] && return 1
    done
}

# Reads showAllItems out of the tray containment group of the session's
# plasma-org.kde.plasma.desktop-appletsrc: prints "<containment-id> <value>"
# or "none <reason>".
showall_config() {
    python3 - "$CONFIG_FILE" <<'PY'
import sys

path = sys.argv[1]
try:
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
except OSError:
    print("none no-config")
    raise SystemExit
# KConfig group headers look like [Containments][6][General]; stripping the
# outer brackets leaves "Containments][6][General", so split the inner text
# on "][" to get the real group path. (r12a compared against a key that kept
# a trailing "]" and therefore never matched, reporting every value unset.)
sections, cur = {}, None
for line in lines:
    s = line.strip()
    if s.startswith("[") and s.endswith("]"):
        cur = tuple(s[1:-1].split("]["))
        sections.setdefault(cur, {})
    elif cur is not None and "=" in s and not s.startswith("#") and not s.startswith(";"):
        k, v = s.split("=", 1)
        sections[cur][k.strip()] = v.strip()
cid = None
for parts, keys in sections.items():
    if len(parts) == 2 and parts[0] == "Containments" and parts[1].isdigit() \
            and keys.get("plugin") == "org.kde.plasma.private.systemtray":
        cid = parts[1]
        break
if cid is None:
    print("none no-containment")
    raise SystemExit
val = sections.get(("Containments", cid, "General"), {}).get("showAllItems", "unset")
print(cid, val)
PY
}

# Poll the on-disk value until it differs from $1. The Apply click is handled
# asynchronously by the software-rendered dialog, so the config write lands
# roughly 1.5-3 s after xdotool returns: a fixed sleep raced it in r12a.
# Sets SHOWALL_MS (elapsed) and SHOWALL_VAL (value seen), returns 0 on change.
wait_showall_change() {
    local prev="$1" limit="${2:-12}" ticks=0 state val
    while :; do
        state=$(showall_config)
        val=${state#* }
        SHOWALL_MS=$(( ticks * 250 ))
        SHOWALL_VAL="$val"
        [ "$val" != "$prev" ] && return 0
        [ "$ticks" -ge $(( limit * 4 )) ] && return 1
        sleep 0.25
        ticks=$(( ticks + 1 ))
    done
}

# Resolve a system tray plasmoid entry's applet id and saved activation
# shortcut from the session's plasma-org.kde.plasma.desktop-appletsrc.
# $1 is the entry's plugin id (e.g. org.kde.plasma.clipboard); prints
# "<applet-id> <shortcut>" with an absent/empty [Shortcuts] global normalised
# to "none", or "none none" when the containment or entry cannot be found.
tray_applet_config() {
    python3 - "$CONFIG_FILE" "$1" <<'PY'
import sys

path, want = sys.argv[1], sys.argv[2]
try:
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
except OSError:
    print("none none")
    raise SystemExit
sections, cur = {}, None
for line in lines:
    s = line.strip()
    if s.startswith("[") and s.endswith("]"):
        cur = tuple(s[1:-1].split("]["))
        sections.setdefault(cur, {})
    elif cur is not None and "=" in s and not s.startswith("#") and not s.startswith(";"):
        k, v = s.split("=", 1)
        sections[cur][k.strip()] = v.strip()
cid = None
for parts, keys in sections.items():
    if len(parts) == 2 and parts[0] == "Containments" and parts[1].isdigit() \
            and keys.get("plugin") == "org.kde.plasma.private.systemtray":
        cid = parts[1]
        break
aid = None
if cid is not None:
    for parts, keys in sections.items():
        if len(parts) == 4 and parts[0] == "Containments" and parts[1] == cid \
                and parts[2] == "Applets" and parts[3].isdigit() \
                and keys.get("plugin") == want:
            aid = parts[3]
            break
if aid is None:
    print("none none")
else:
    value = sections.get(("Containments", cid, "Applets", aid, "Shortcuts"), {}).get("global", "").strip()
    print(aid, value if value and value.lower() != "none" else "none")
PY
}

# Poll a plasmoid entry's "<applet-id> <shortcut>" state until it equals $2.
# Sets TRAY_APPLET_MS and TRAY_APPLET_STATE; returns 0 when the target is seen.
wait_tray_applet_value() {
    local plugin="$1" want="$2" limit="${3:-12}" ticks=0 state
    while :; do
        state=$(tray_applet_config "$plugin")
        TRAY_APPLET_MS=$(( ticks * 250 ))
        TRAY_APPLET_STATE="$state"
        [ "$state" = "$want" ] && return 0
        [ "$ticks" -ge $(( limit * 4 )) ] && return 1
        sleep 0.25
        ticks=$(( ticks + 1 ))
    done
}

# Active keys of a [plasmashell] global shortcut action, read from the
# KGlobalAccel database. $1 selects the action line prefix: "activate widget "
# for the System Tray activation shortcut, "show dashboard=" for Show
# Desktop. Prints "unset" when no such action is in the file, otherwise
# "<key>=<active>"; an empty or "none" active shortcut is normalised to "none".
#
# The value column is a KConfig string list (kconfiggroup.cpp serializeList:
# items joined by ",", literal commas escaped as "\,") that additionally went
# through the ini layer (kconfigini.cpp stringToPrintable: "\" -> "\\",
# tab -> "\t", newline -> "\n"; printableToString leaves "\," as two chars).
# A multi-key shortcut such as Ctrl+K, Ctrl+L is ONE list item that lands in
# the file as "Ctrl+K\\, Ctrl+L" (two backslashes, see r17a). Reading it
# back therefore needs both layers, like KConfig does: first the ini value
# unescape, then split the list on unescaped commas and unescape "\x" -> "x".
# (Splitting the raw line on the first comma gave "Ctrl+K\" in r17a.)
shortcut_config_active() {
    local prefix="${1:-activate widget }"
    python3 - "$SHORTCUT_CFG" "$prefix" <<'PY'
import sys

def ini_unescape(value):
    out, i, n = [], 0, len(value)
    while i < n:
        c = value[i]
        if c != "\\":
            out.append(c); i += 1; continue
        i += 1
        if i >= n:
            out.append("\\"); break
        e = value[i]; i += 1
        if e == "s":
            out.append(" ")
        elif e == "t":
            out.append("\t")
        elif e == "n":
            out.append("\n")
        elif e == "r":
            out.append("\r")
        elif e == "\\":
            out.append("\\")
        elif e in (";", ","):
            out.append("\\" + e)
        elif e == "x" and i + 2 <= n:
            out.append(chr(int(value[i:i + 2], 16))); i += 2
        else:
            out.append("\\")  # invalid escape: backslash kept, char dropped
    return "".join(out)

def kconfig_list(value):
    value = ini_unescape(value)
    if value == "":
        return []
    if value == "\\0":
        return [""]
    items, cur, i, n = [], [], 0, len(value)
    while i < n:
        c = value[i]
        if c == "\\" and i + 1 < n:
            cur.append(value[i + 1]); i += 2
        elif c == ",":
            items.append("".join(cur)); cur = []; i += 1
        else:
            cur.append(c); i += 1
    items.append("".join(cur))
    return items

path = sys.argv[1]
action_prefix = sys.argv[2]
try:
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
except OSError:
    print("unset")
    raise SystemExit(0)
sec, entries = None, []
for line in lines:
    s = line.strip()
    if s.startswith("[") and s.endswith("]"):
        sec = s[1:-1]
    elif sec == "plasmashell" and s.startswith(action_prefix) and "=" in s:
        k, v = s.split("=", 1)
        active = kconfig_list(v)[0].strip()
        if active in ("", "none"):
            active = "none"
        entries.append("%s=%s" % (k.strip(), active))
print(";".join(entries) if entries else "unset")
PY
}
# Active keys of the System Tray containment activation shortcut (widget 6).
# Per-entry Entries shortcuts write their own "activate widget <id>" actions
# (e.g. widget 8); the containment's Keyboard Shortcuts page and all its
# assertions read only widget 6.
activate_shortcut_config() { shortcut_config_active "activate widget 6="; }
# Active keys of ShellCorona's "show dashboard" action (Show Desktop).
show_dashboard_config() { shortcut_config_active "show dashboard="; }

# Summarise Component.allShortcutInfos output (saved to $1) for the System
# Tray activation action. Keys travel over D-Bus as integers (Qt key codes):
#   Ctrl+Alt+K = Qt::CTRL|Qt::ALT|'K'          = 201326667
#   Ctrl+C     = Qt::CTRL|'C'                  = 67108931
#   Ctrl+K     = Qt::CTRL|'K'                  = 67108939 (first chord)
#   Ctrl+L     = Qt::CTRL|'L'                  = 67108940
#   Ctrl+Alt   = Qt::CTRL|Qt::ALT|Qt::Key_Alt  = 83886115 (modifier-only)
#   Ctrl+F12   = Qt::CTRL|Qt::Key_F12          = 83886139 (key 0x0100003b
#                already carries bit 0x01000000, so combined = 0x0500003b)
# Note: KGlobalShortcutInfo::operator<< serialises only key[0] of every
# QKeySequence, so a multi-key shortcut shows its first chord here; the full
# multi-chord value is asserted in kglobalshortcutsrc.
# Prints "activate widget <id> keys=[...] ctrl_alt_k=... ctrl_c=... ctrl_k=... mod_ctrl_alt=... ctrl_f12=...".
kga_applet_summary() {
    python3 - "$1" "${2:-activate widget 6}" <<'PY'
import re
import sys

try:
    text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except OSError:
    text = ""
action = sys.argv[2]
m = re.search(r"\('" + re.escape(action) + r"',[^)]*(?:@[a-z]+ )?\[([0-9, ]*)\], (?:@[a-z]+ )?\[([0-9, ]*)\]\)", text)
if not m:
    print("%s keys=[] ctrl_alt_k=no ctrl_c=no ctrl_k=no mod_ctrl_alt=no ctrl_f12=no" % action)
else:
    cur = [int(v) for v in m.group(1).split(",") if v.strip()]
    print("%s keys=%s ctrl_alt_k=%s ctrl_c=%s ctrl_k=%s mod_ctrl_alt=%s ctrl_f12=%s"
          % (action, cur,
             "yes" if 201326667 in cur else "no",
             "yes" if 67108931 in cur else "no",
             "yes" if 67108939 in cur else "no",
             "yes" if 83886115 in cur else "no",
             "yes" if 83886139 in cur else "no"))
PY
}

# Summarise an arbitrary plasmashell global action from an
# allShortcutInfos dump ($1) for action $2: prints
# "<action> keys=[...] ctrl_alt_k=yes|no".
kga_action_summary() {
    python3 - "$1" "$2" <<'PY'
import re
import sys

try:
    text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except OSError:
    text = ""
action = sys.argv[2]
m = re.search(r"\('" + re.escape(action) + r"',[^)]*(?:@[a-z]+ )?\[([0-9, ]*)\], (?:@[a-z]+ )?\[([0-9, ]*)\]\)", text)
if not m:
    print("%s keys=[] ctrl_alt_k=no" % action)
else:
    cur = [int(v) for v in m.group(1).split(",") if v.strip()]
    print("%s keys=%s ctrl_alt_k=%s" % (action, cur, "yes" if 201326667 in cur else "no"))
PY
}

# Summarise any action of a Component.allShortcutInfos dump (saved to $1):
# prints "<action> keys=[...] has_ctrl_f12=yes|no". KGlobalShortcutInfo is
# serialised as (uniqueName, friendlyName, componentUnique, componentFriendly,
# contextUnique, contextFriendly, keys, defaultKeys); the regex skips the six
# strings and captures the current-keys and default-keys int arrays. Since the
# Klipper plugin registers its clipboard actions in the same plasmashell
# component, gdbus prints empty default key arrays as "@ai []" (typed empty
# array annotation), so the optional type prefix is accepted for both arrays.
kga_action_keys() {
    python3 - "$1" "$2" <<'PY'
import re
import sys

try:
    text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except OSError:
    text = ""
action = sys.argv[2]
m = re.search(r"\('" + re.escape(action) + r"',[^)]*(?:@[a-z]+ )?\[([0-9, ]*)\], (?:@[a-z]+ )?\[([0-9, ]*)\]\)", text)
if not m:
    print("%s keys=[] has_ctrl_f12=no" % action)
else:
    cur = [int(v) for v in m.group(1).split(",") if v.strip()]
    print("%s keys=%s has_ctrl_f12=%s" % (action, cur, "yes" if 83886139 in cur else "no"))
PY
}

# Watch org.kde.kglobalaccel on the session bus (gdbus monitor) and count
# Component.globalShortcutPressed signals for the System Tray activation
# action. A signal is printed as one line:
#   /component/plasmashell: org.kde.kglobalaccel.Component.globalShortcutPressed ('plasmashell', 'activate widget 6', int64 ...)
# stdbuf -oL keeps the redirected log line-flushed so counts taken while the
# monitor is still running are exact.
KGA_MON_PID=""
kga_monitor_start() {
    local out="$1"
    kga_monitor_stop
    : > "$out"
    if command -v stdbuf >/dev/null 2>&1; then
        stdbuf -oL gdbus monitor --session --dest org.kde.kglobalaccel > "$out" 2>&1 &
    else
        gdbus monitor --session --dest org.kde.kglobalaccel > "$out" 2>&1 &
    fi
    KGA_MON_PID=$!
    sleep 1
}
kga_monitor_stop() {
    if [ -n "${KGA_MON_PID:-}" ]; then
        kill "$KGA_MON_PID" 2>/dev/null || true
        wait "$KGA_MON_PID" 2>/dev/null || true
        KGA_MON_PID=""
    fi
}
kga_trigger_count() {
    local n
    n=$(grep -c "globalShortcutPressed.*activate widget " "$1" 2>/dev/null || true)
    echo "${n:-0}"
}
# Count Component.globalShortcutPressed signals of the "plasmashell" action
# "$2" in a gdbus monitor log "$1" (fixed-string match on the signal payload).
kga_action_trigger_count() {
    local n
    n=$(grep -cF "globalShortcutPressed ('plasmashell', '$2'" "$1" 2>/dev/null || true)
    echo "${n:-0}"
}

# _NET_SHOWING_DESKTOP on the root window as 0/1. The property is absent (or
# 0) while no desktop is shown, so treat a missing property as 0 instead of
# comparing raw xprop text across an absent -> "0" transition.
showing_desktop_state() {
    local v
    v=$(xprop -root _NET_SHOWING_DESKTOP 2>/dev/null | sed -n 's/.*= *//p' | tr -d ' ' || true)
    case "$v" in
        1|*1*) echo 1 ;;
        *) echo 0 ;;
    esac
}

# Poll kglobalshortcutsrc until the activation shortcut changes from $1.
# kglobalacceld batches its config write (scheduleWriteSettings), so the file
# lags behind the Apply click just like showAllItems did.
wait_shortcut_change() {
    local prev="$1" limit="${2:-12}" ticks=0 val
    while :; do
        val=$(activate_shortcut_config)
        SHORTCUT_MS=$(( ticks * 250 ))
        SHORTCUT_VAL="$val"
        [ "$val" != "$prev" ] && return 0
        [ "$ticks" -ge $(( limit * 4 )) ] && return 1
        sleep 0.25
        ticks=$(( ticks + 1 ))
    done
}

# Poll kglobalshortcutsrc until the active keys of action prefix "$1" change
# from "$2" (e.g. "show dashboard=" while kglobalacceld flushes the steal or
# the restore through scheduleWriteSettings). Sets WAIT_CFG_MS / WAIT_CFG_VAL.
wait_config_change() {
    local prefix="$1" prev="$2" limit="${3:-12}" ticks=0 val
    while :; do
        val=$(shortcut_config_active "$prefix")
        WAIT_CFG_MS=$(( ticks * 250 ))
        WAIT_CFG_VAL="$val"
        [ "$val" != "$prev" ] && return 0
        [ "$ticks" -ge $(( limit * 4 )) ] && return 1
        sleep 0.25
        ticks=$(( ticks + 1 ))
    done
}

# Poll until the "System Tray Settings" window is gone. Sets DIALOG_CLOSED_MS.
wait_dialog_closed() {
    local limit="${1:-12}" ticks=0
    DIALOG_CLOSED_MS=""
    while :; do
        if [ -z "$(dialog_window)" ]; then
            DIALOG_CLOSED_MS=$(( ticks * 250 ))
            return 0
        fi
        [ "$ticks" -ge $(( limit * 4 )) ] && return 1
        sleep 0.25
        ticks=$(( ticks + 1 ))
    done
}

# Right click the tray expander -> first menu row ("Configure System Tray...")
# -> wait for the dialog, park it at 600,270 and refresh X/Y/WIDTH/HEIGHT.
# Optional argument: full screenshot taken after the dialog opened. Sets
# REOPEN_WIN, REOPEN_GEOM and REOPEN_MENU_PIXELS; returns non-zero on failure.
reopen_dialog() {
    local shot="${1:-}" base=/tmp/xinm-tray-reopen-base.png menu=/tmp/xinm-tray-reopen-menu.png info
    REOPEN_WIN=""; REOPEN_GEOM=""; REOPEN_MENU_PIXELS=0
    import -window root "$base" 2>>/tmp/xinm-import.log || true
    xdotool mousemove "$chevron_x" "$chevron_y" click 3 2>>"$XDOTOOL_LOG" || true
    sleep 2
    import -window root "$menu" 2>>/tmp/xinm-import.log || true
    info=$(python3 - "$base" "$menu" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(before, after).convert("L")
mask = diff.point(lambda v: 255 if v > 24 else 0)
pixels = sum(1 for v in mask.getdata() if v)
box = mask.getbbox() or (0, 0, 0, 0)
print(pixels, *box)
PY
)
    read -r REOPEN_MENU_PIXELS menu_x0 menu_y0 menu_x1 menu_y1 <<<"$info"
    [ "${REOPEN_MENU_PIXELS:-0}" -lt 1500 ] && return 1
    xdotool mousemove $(( menu_x0 + 40 )) $(( menu_y0 + 17 )) click 1 2>>"$XDOTOOL_LOG" || true
    for _ in $(seq 1 15); do
        sleep 1
        REOPEN_WIN=$(dialog_window)
        [ -n "$REOPEN_WIN" ] && break
    done
    [ -z "$REOPEN_WIN" ] && return 1
    sleep 2
    xdotool windowmove "$REOPEN_WIN" 600 270 2>/dev/null || true
    sleep 1
    eval "$(xdotool getwindowgeometry --shell "$REOPEN_WIN" 2>/dev/null || true)"
    X=${X:-0}; Y=${Y:-0}; WIDTH=${WIDTH:-0}; HEIGHT=${HEIGHT:-0}
    REOPEN_GEOM="${WIDTH}x${HEIGHT}+${X}+${Y}"
    if [ "$WIDTH" -lt 200 ] || [ "$HEIGHT" -lt 200 ]; then
        return 1
    fi
    sleep 1
    if [ -n "$shot" ]; then
        import -window root "$shot" 2>>/tmp/xinm-import.log || true
    fi
    return 0
}

# Pixel diff restricted to the panel strip (panel_top-8 .. screen bottom),
# skipping the rightmost 90 px where the clock lives: its minute text can
# flip between two screenshots and is not part of the tray.
panel_strip_diff() {
    python3 - "$1" "$2" "$panel_top" "$screen_h" "$screen_w" <<'PY'
import sys
from PIL import Image, ImageChops

a = Image.open(sys.argv[1]).convert("RGB")
b = Image.open(sys.argv[2]).convert("RGB")
top, bottom, width = int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
if top <= 0:
    print(0, 0, 0, 0, 0)
    raise SystemExit(0)
y0 = max(0, top - 8)
x1 = min(a.size[0], b.size[0], width - 90) if width > 0 else min(a.size[0], b.size[0])
box = (0, y0, x1, min(a.size[1], b.size[1], bottom))
diff = ImageChops.difference(a.crop(box), b.crop(box)).convert("L")
mask = diff.point(lambda v: 255 if v > 24 else 0)
pixels = sum(1 for v in mask.getdata() if v)
bb = mask.getbbox() or (0, 0, 0, 0)
print(pixels, bb[0], bb[1] + y0, bb[2], bb[3] + y0)
PY
}

click_ms=$(date +%s%3N)
xdotool mousemove "$entries_x" "$entries_y" click 1 2>>"$XDOTOOL_LOG" || true

first_change_ms=""
deadline_ms=$(( click_ms + MAX_SWITCH_MS ))
while :; do
    sleep 0.5
    import -window root "$POLL" 2>/dev/null || true
    now_ms=$(( $(date +%s%3N) - click_ms ))
    if [ -r "$POLL" ]; then
        changed=$(page_diff "$POLL")
        if [ "${changed:-0}" -ge 12000 ]; then
            first_change_ms=$now_ms
            break
        fi
    fi
    [ "$(date +%s%3N)" -ge "$deadline_ms" ] && break
done
echo "entries_page_change_ms=${first_change_ms:-timeout}"

# The GUI thread must answer again as soon as (or before) the new page shows.
# Before the fix this D-Bus call never returned while the page was being built.
alive=""
if [ -n "$first_change_ms" ]; then
    for _ in $(seq 1 20); do
        if timeout 3 gdbus call --session --dest org.kde.plasmashell \
            --object-path /PlasmaShell \
            --method org.kde.PlasmaShell.evaluateScript "'1+1'" >/dev/null 2>&1; then
            alive=1
            break
        fi
        sleep 0.5
    done
fi
echo "shell_responsive_after_entries=${alive:-no}"
if [ -n "$alive" ]; then
    t0=$(date +%s%3N)
    timeout 3 gdbus call --session --dest org.kde.plasmashell \
        --object-path /PlasmaShell \
        --method org.kde.PlasmaShell.evaluateScript "'1+1'" >/dev/null 2>&1 || true
    echo "shell_ping_latency_ms=$(( $(date +%s%3N) - t0 ))"
else
    echo "shell_ping_latency_ms=timeout"
fi

sleep 1
import -window root "$ENTRIES_SHOT" 2>>/tmp/xinm-import.log || true
entries_changed=$(page_diff "$ENTRIES_SHOT")
echo "entries_page_changed_pixels=${entries_changed:-0}"

python3 - "$ENTRIES_SHOT" "$ENTRIES_CROP" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1])
x, y, w, h = (int(v) for v in sys.argv[3:7])
pad = 8
img.crop((max(0, x - pad), max(0, y - pad),
          min(img.size[0], x + w + pad), min(img.size[1], y + h + pad))).save(sys.argv[2])
PY

# Text rows of the page body: the list headers ("Entry", "Visibility",
# "Keyboard Shortcut"), section headers and one row per entry. General only
# has 4 text bands here; the Entries list has many.
entries_metrics=$(python3 - "$ENTRIES_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
img_w, img_h = img.size
x0, x1 = max(0, x + 130), min(img_w, x + w - 6)
y0, y1 = max(0, y + 8), min(img_h, y + h - 52)
light = 0
rows = []
for py in range(y0, y1):
    cnt = 0
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r + g + b >= 520:
            cnt += 1
    if cnt:
        light += cnt
    rows.append(cnt)
bands, cur, gap = [], None, 0
for i, cnt in enumerate(rows):
    if cnt > 0:
        cur = [i, i] if cur is None else [cur[0], i]
        gap = 0
    elif cur is not None:
        gap += 1
        if gap > 2:
            if cur[1] - cur[0] >= 3:
                bands.append(tuple(cur))
            cur, gap = None, 0
if cur is not None and cur[1] - cur[0] >= 3:
    bands.append(tuple(cur))
print(light, len(bands))
PY
)
read -r entries_light_pixels entries_text_bands <<<"$entries_metrics"
echo "entries_light_pixels=${entries_light_pixels:-0}"
echo "entries_text_bands=${entries_text_bands:-0}"
# r37: the Keyboard Layout and Input Method row icons are XinM light Fluent
# overrides now. Before the fix these two boxes contained only #232629 ink
# (0 bright pixels on the dark #1B1E20 list background).
entries_kbd_icon_light=$(icon_light_pixels "$ENTRIES_SHOT" \
    $((X + 130)) $((Y + 318)) $((X + 160)) $((Y + 344)))
entries_input_icon_light=$(icon_light_pixels "$ENTRIES_SHOT" \
    $((X + 130)) $((Y + 426)) $((X + 160)) $((Y + 450)))
echo "entries_kbd_icon_light_pixels=${entries_kbd_icon_light:-0} entries_input_method_icon_light_pixels=${entries_input_icon_light:-0}"

# QML must be clean: the binding-loop warning was raised while the page was
# created, and the audit at the end of the session counts every occurrence.
binding_loop=$(grep -c "KSortFilterProxyModel: Binding loop detected" "$PLASMA_LOG" 2>/dev/null || true)
binding_loop=${binding_loop:-0}
echo "binding_loop_warnings=$binding_loop"

# ------------------------------------------------- save path (Apply + config) --
# Footer checkbox "Always show all entries" is at (170, 480) on the 720x540
# dialog layout (archived Entries screenshot: box x=133..147, text baseline
# y~480). Apply is the middle footer button (581, 519).
check_x=$(( X + WIDTH * 170 / 720 ))
check_y=$(( Y + HEIGHT * 480 / 540 ))
apply_x=$(( X + WIDTH * 581 / 720 ))
apply_y=$(( Y + HEIGHT * 519 / 540 ))
echo "showall_checkbox_at=${check_x},${check_y} apply_button_at=${apply_x},${apply_y}"

# 1) tick the checkbox: page must react (check mark, comboboxes switch to the
#    single "Always shown" model / get disabled for non-plasmoid rows, Apply
#    becomes enabled).
xdotool mousemove "$check_x" "$check_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$TOGGLED_SHOT" 2>>/tmp/xinm-import.log || true
toggled_diff=$(dialog_diff "$ENTRIES_SHOT" "$TOGGLED_SHOT")
echo "showall_toggle_changed_pixels=${toggled_diff:-0}"

# 2) Apply: writes showAllItems=true into the private.systemtray
#    containment's General group and the tray re-lays the panel out. In this
#    session every entry except the Notifications plasmoid is already Active,
#    so the visible proof is the Notifications bell (Passive -> Active) moving
#    from the hidden popup onto the panel: one new ~14x16 icon (~70 px) left
#    of the tray icons, and nothing else in the panel strip changes.
xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_showall_change unset 12 || true
showall_apply_ms=$SHOWALL_MS
cfg_state=$(showall_config)
cfg_after_apply_cid=${cfg_state%% *}
cfg_after_apply_val=${cfg_state#* }
echo "showall_apply_wait_ms=${showall_apply_ms:-timeout}"
echo "config_containment=${cfg_after_apply_cid:-none} showall_after_apply=${cfg_after_apply_val:-unknown}"
sleep 1
apply_win=$(dialog_window)
echo "dialog_open_after_apply=$([ -n "$apply_win" ] && echo yes || echo no)"
import -window root "$APPLIED_SHOT" 2>>/tmp/xinm-import.log || true
panel_apply=$(panel_strip_diff "$BEFORE" "$APPLIED_SHOT")
read -r apply_panel_pixels apply_panel_x0 apply_panel_y0 apply_panel_x1 apply_panel_y1 <<<"$panel_apply"
echo "apply_panel_changed_pixels=${apply_panel_pixels:-0} apply_panel_bbox=${apply_panel_x0},${apply_panel_y0}..${apply_panel_x1},${apply_panel_y1}"

# 3) untick + Apply: config goes back and the panel returns to baseline.
xdotool mousemove "$check_x" "$check_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_showall_change "$cfg_after_apply_val" 12 || true
showall_revert_ms=$SHOWALL_MS
cfg_state=$(showall_config)
cfg_after_revert_val=${cfg_state#* }
echo "showall_revert_wait_ms=${showall_revert_ms:-timeout}"
echo "showall_after_revert=${cfg_after_revert_val:-unknown}"
sleep 1
import -window root "$RESTORED_SHOT" 2>>/tmp/xinm-import.log || true
panel_revert=$(panel_strip_diff "$BEFORE" "$RESTORED_SHOT")
read -r revert_panel_pixels revert_panel_x0 revert_panel_y0 revert_panel_x1 revert_panel_y1 <<<"$panel_revert"
echo "revert_panel_changed_pixels=${revert_panel_pixels:-0} revert_panel_bbox=${revert_panel_x0},${revert_panel_y0}..${revert_panel_x1},${revert_panel_y1}"

# --------------------------- Entries page key sequence item test -----------
# Every tray plasmoid row on the Entries page has its own KeySequenceItem
# (ConfigEntries.qml), separate from the containment's Keyboard Shortcuts
# page. Upstream wrote model.applet.plasmoid.globalShortcut directly in
# onCaptureFinished: that registered the shortcut before Apply, left Apply
# disabled (so Cancel skipped the unsaved-changes prompt) and made Cancel
# keep the change. ConfigEntries now stages the sequence per entry id and
# applies it in saveConfig(). The visible Clipboard row is targeted:
# capture Ctrl+Alt+K -> row changes + Apply enables while config and
# kglobalaccel stay untouched -> Apply saves activate widget <id> -> real
# press triggers only that entry action -> clear + Apply removes it.
entry_plugin=org.kde.plasma.clipboard
entry_before=$(tray_applet_config "$entry_plugin")
entry_id=${entry_before%% *}
entry_before_val=${entry_before#* }
echo "entries_shortcut_applet=${entry_id:-none} entries_shortcut_config_before=${entry_before_val:-none}"

# Clipboard row on the 720x540 Entries page: the visibility combobox fill
# spans x=386..503 and the KeySequenceItem main button ("None") x=510..587,
# y=398..419 (crop pad removed); the shortcut button centre is (548,400) in
# dialog coordinates. A fresh frame is taken after the showAllItems round
# trip so diffs are against the exact current page.
entries_shortcut_x=$(( X + WIDTH * 548 / 720 ))
entries_shortcut_y=$(( Y + HEIGHT * 400 / 540 ))
echo "entries_shortcut_button_at=${entries_shortcut_x},${entries_shortcut_y}"
sleep 1
import -window root "$ENTRIES_BASE" 2>>/tmp/xinm-import.log || true
entries_base_vs_shot=$(dialog_diff "$ENTRIES_SHOT" "$ENTRIES_BASE")
echo "entries_base_vs_entries_shot_pixels=${entries_base_vs_shot:-0}"

# Click the main shortcut button: recording mode shows "Input ..." and takes
# the active keyboard grab, like the Keyboard Shortcuts page row.
xdotool mousemove "$entries_shortcut_x" "$entries_shortcut_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$ENTRIES_CAPTURING" 2>>/tmp/xinm-import.log || true
entries_capture_diff=$(dialog_diff "$ENTRIES_BASE" "$ENTRIES_CAPTURING")
echo "entries_shortcut_capture_changed_pixels=${entries_capture_diff:-0}"

# Capture Ctrl+Alt+K (not used yet at this point of the session).
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$ENTRIES_SHORTCUT_SHOT" 2>>/tmp/xinm-import.log || true
entries_recorded_diff=$(dialog_diff "$ENTRIES_BASE" "$ENTRIES_SHORTCUT_SHOT")
echo "entries_shortcut_recorded_changed_pixels=${entries_recorded_diff:-0}"
entries_row_changed=$(diff_region "$ENTRIES_BASE" "$ENTRIES_SHORTCUT_SHOT" \
    $(( X + WIDTH * 380 / 720 )) $(( Y + HEIGHT * 382 / 540 )) \
    $(( WIDTH * 285 / 720 )) $(( HEIGHT * 44 / 540 )))
echo "entries_shortcut_row_changed_pixels=${entries_row_changed:-0}"
entries_apply_changed=$(diff_region "$ENTRIES_BASE" "$ENTRIES_SHORTCUT_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
echo "entries_shortcut_apply_changed_pixels=${entries_apply_changed:-0}"
crop_dialog "$ENTRIES_SHORTCUT_SHOT" "$ENTRIES_SHORTCUT_CROP"

# Pending semantics: before Apply neither the applet's on-disk shortcut nor
# kglobalaccel may have changed.
entries_pending_state=$(tray_applet_config "$entry_plugin")
entries_pending_val=${entries_pending_state#* }
entries_kga_before=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$entries_kga_before" > /tmp/xinm-kga-applet-entries-before-apply.txt
entries_kga_before_summary=$(kga_action_summary /tmp/xinm-kga-applet-entries-before-apply.txt "activate widget $entry_id")
echo "entries_shortcut_config_before_apply=${entries_pending_val:-none}"
echo "kglobalaccel_entries_before_apply=${entries_kga_before_summary:-none}"

# Apply saves the staged shortcut through ConfigEntries.saveConfig().
xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
entries_apply_target="$entry_id Ctrl+Alt+K"
wait_tray_applet_value "$entry_plugin" "$entries_apply_target" 12 || true
entries_apply_ms=$TRAY_APPLET_MS
entries_after_apply=$TRAY_APPLET_STATE
echo "entries_shortcut_apply_wait_ms=${entries_apply_ms:-timeout}"
echo "entries_shortcut_config_after_apply=${entries_after_apply:-unknown}"
sleep 1
entries_apply_win=$(dialog_window)
echo "entries_shortcut_dialog_open_after_apply=$([ -n "$entries_apply_win" ] && echo yes || echo no)"
entries_kga_after=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$entries_kga_after" > /tmp/xinm-kga-applet-entries.txt
entries_kga_after_summary=$(kga_action_summary /tmp/xinm-kga-applet-entries.txt "activate widget $entry_id")
echo "kglobalaccel_entries_after_apply=${entries_kga_after_summary:-none}"

# The private clipboard QML module is built in this round, so the Clipboard
# applet now shows its real history UI instead of the load-error page. Its
# Klipper backend hides the applet while the history is empty (status
# Hidden/Passive), and activating an empty hidden applet does not open a
# popup. Make sure Klipper is instantiated (warm-up trigger if the service is
# not already up), copy a known marker through X11, wait until Klipper's
# history model captured it, then trigger the shortcut again: the applet is
# Active and the system tray popup opens on the real Clipboard page.
entries_klipper_owner_before=$(gdbus call --session --dest org.freedesktop.DBus \
    --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner org.kde.klipper 2>/dev/null || true)
entries_klipper_warmup=no
case "$entries_klipper_owner_before" in
    *true*) ;;
    *)
        entries_klipper_warmup=yes
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        ;;
esac
entries_klipper_service=no
for _ in $(seq 1 24); do
    if gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.kde.klipper 2>/dev/null | grep -q true; then
        entries_klipper_service=yes
        break
    fi
    sleep 0.25
done
entries_clipboard_marker="XinM Clipboard r23 marker"
entries_clipboard_filter_marker="XinM Clipboard r24 search marker"
# Used by the failure summary even when the popup never opens and the
# interaction block is skipped; define it with the markers under set -u.
entries_expected_edited="${entries_clipboard_marker} edited"
printf '%s' "$entries_clipboard_marker" | xclip -selection clipboard -display "$DISPLAY" 2>/tmp/xinm-xclip.log || true
entries_clipboard_captured=no
entries_clipboard_wait_ms=timeout
entries_clipboard_history=""
for i in $(seq 1 32); do
    entries_clipboard_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
        --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
    case "$entries_clipboard_history" in
        *"$entries_clipboard_marker"*)
            entries_clipboard_captured=yes
            entries_clipboard_wait_ms=$(( i * 250 ))
            break
            ;;
    esac
    sleep 0.25
done
# Seed a second, newer item so filtering can distinguish the two rows: the
# unfiltered popup shows the r24 item on top and the r23 marker below it;
# searching "r23" leaves only the older, shorter item visible.
printf '%s' "$entries_clipboard_filter_marker" | xclip -selection clipboard -display "$DISPLAY" 2>>/tmp/xinm-xclip.log || true
entries_clipboard_second_captured=no
entries_clipboard_second_wait_ms=timeout
for i in $(seq 1 32); do
    entries_clipboard_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
        --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
    if [[ "$entries_clipboard_history" == *"$entries_clipboard_marker"* && "$entries_clipboard_history" == *"$entries_clipboard_filter_marker"* ]]; then
        entries_clipboard_second_captured=yes
        entries_clipboard_second_wait_ms=$(( i * 250 ))
        break
    fi
    sleep 0.25
done
entries_clipboard_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
    --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
echo "entries_shortcut_klipper_owner_before=${entries_klipper_owner_before:-unknown} entries_shortcut_klipper_warmup=$entries_klipper_warmup entries_shortcut_klipper_service=$entries_klipper_service"
echo "entries_shortcut_clipboard_captured=$entries_clipboard_captured entries_shortcut_clipboard_wait_ms=$entries_clipboard_wait_ms"
echo "entries_shortcut_clipboard_second_captured=$entries_clipboard_second_captured entries_shortcut_clipboard_second_wait_ms=$entries_clipboard_second_wait_ms"
echo "entries_shortcut_clipboard_contents=${entries_clipboard_contents:-none}"
echo "entries_shortcut_clipboard_history=${entries_clipboard_history:-none}"

entries_popup_baseline=$(plasmashell_windows)
kga_monitor_start /tmp/xinm-kga-mon-entries.log
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
entries_entry_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-entries.log "activate widget $entry_id")
entries_containment_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-entries.log "activate widget 6")
echo "entries_shortcut_triggers=$entries_entry_triggers entries_shortcut_containment_triggers=$entries_containment_triggers"

# Triggering a tray plasmoid's global shortcut expands that plasmoid's
# PlasmoidItem, which opens the system tray popup on the Clipboard applet
# page. Now that org.kde.plasma.private.clipboard is built, the page is the
# real ClipboardMenu with the captured marker items, not the load-error page.
# Locate the new visible plasmashell popup window, verify focus landed on it,
# then exercise the popup interactions before closing it with Escape:
#   * click the search field, type "r23" -> only the older item remains in the
#     top list slice; append "zzz" -> no rows, the centered "No matches"
#     placeholder shows; one Escape clears the filter and keeps the popup open
#     (the Clipboard representation clears filter.text before the system tray
#     popup can consume Escape) and the list returns to its two-item baseline;
#     an Escape with an empty filter closes the popup;
#   * click the header Clear History action -> KMessageBox confirmation
#     "Clear Clipboard History" opens; Cancel keeps both items, then reopening
#     the popup and confirming Delete empties the history (verified through
#     org.kde.klipper.klipper.getClipboardHistoryMenu) and hides the applet.
entries_popup_win=""
entries_popup_geometry=none
entries_popup_focus=no
entries_popup_name=""
if wait_new_window "$entries_popup_baseline" 6 200; then
    entries_popup_win=$NEW_WIN
    entries_popup_geometry=$NEW_GEOM
    entries_popup_name=$(xdotool getwindowname "$entries_popup_win" 2>/dev/null || true)
    xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
    sleep 0.4
    if [ "$(xdotool getwindowfocus 2>/dev/null || true)" = "$entries_popup_win" ]; then
        entries_popup_focus=yes
        sleep 1.2
        import -window root "$CLIPBOARD_APPLET_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_APPLET_CROP" \
            "$NEW_X" "$NEW_Y" "$NEW_W" "$NEW_H"
        entries_popup_x=$NEW_X; entries_popup_y=$NEW_Y
        entries_popup_w=$NEW_W; entries_popup_h=$NEW_H

        # Focus the search field explicitly (the plasmoid heading may have
        # moved keyboard focus to a header action while the popup was focused)
        # and type the unique part of the older marker.
        entries_search_x=$(( entries_popup_x + entries_popup_w * 200 / 444 ))
        entries_search_y=$(( entries_popup_y + entries_popup_h * 56 / 444 ))
        xdotool mousemove "$entries_search_x" "$entries_search_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool type --delay 60 'r23' 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_FILTER_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_FILTER_SHOT" "$CLIPBOARD_FILTER_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_bands_unfiltered entries_unfiltered_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_APPLET_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        read -r entries_bands_filtered entries_filtered_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_FILTER_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        echo "entries_shortcut_clipboard_bands_unfiltered=${entries_bands_unfiltered:-0} entries_shortcut_clipboard_unfiltered_top_width=${entries_unfiltered_top_w:-0}"
        echo "entries_shortcut_clipboard_bands_filtered=${entries_bands_filtered:-0} entries_shortcut_clipboard_filtered_top_width=${entries_filtered_top_w:-0}"

        # Append text so the filter matches nothing; the list rows disappear
        # and the centered PlaceholderMessage takes over.
        xdotool type --delay 60 'zzz' 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_NOMATCH_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_NOMATCH_SHOT" "$CLIPBOARD_NOMATCH_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_bands_nomatch entries_nomatch_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_NOMATCH_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        echo "entries_shortcut_clipboard_bands_nomatch=${entries_bands_nomatch:-0} entries_shortcut_clipboard_nomatch_top_width=${entries_nomatch_top_w:-0}"

        # Move the pointer off the search field before Escape so the
        # SearchField "Ctrl+F" hover tooltip does not contaminate the
        # restored-frame pixel comparison; keyboard focus stays in the popup.
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        # First Escape clears the non-empty filter (the outer Clipboard
        # representation handles it before the tray popup sees Escape) and
        # must keep the popup shown with both rows restored.
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_FILTER_CLEARED" 2>>/tmp/xinm-import.log || true
        entries_filter_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_filter_popup_visible=yes ;; esac
        read -r entries_bands_restored entries_restored_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_FILTER_CLEARED" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_filter_restored_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_FILTER_CLEARED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_filter_escape_popup_visible=${entries_filter_popup_visible}"
        echo "entries_shortcut_clipboard_bands_restored=${entries_bands_restored:-0} entries_shortcut_clipboard_restored_top_width=${entries_restored_top_w:-0}"
        echo "entries_shortcut_clipboard_filter_restored_pixels=${entries_filter_restored_pixels:-999999}"

        # Literal search regression: the filter used to build a RegExp from
        # the raw search text, so "." matched every row as a wildcard and
        # "[" or "(" threw a QML SyntaxError, leaving the previous unfiltered
        # list on screen. The filter now escapes regex metacharacters and
        # matches the typed text literally. Verify ".", "[", uppercase "R23"
        # (case-insensitive), and the search field's clear X button.
        entries_literal_dot_bands=99; entries_literal_dot_top_w=0
        entries_literal_bracket_bands=99; entries_literal_bracket_top_w=0
        entries_upper_bands=0; entries_upper_top_w=0
        entries_clearx_popup_visible=no
        entries_clearx_bands=0; entries_clearx_top_w=0; entries_clearx_pixels=999999
        entries_regex_errors=99
        entries_search_x=$(( entries_popup_x + entries_popup_w * 200 / 444 ))
        entries_search_y=$(( entries_popup_y + entries_popup_h * 56 / 444 ))
        entries_search_clear_x=$(( entries_popup_x + entries_popup_w * 420 / 444 ))
        entries_search_clear_y=$(( entries_popup_y + entries_popup_h * 56 / 444 ))
        xdotool mousemove "$entries_search_x" "$entries_search_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool key BackSpace 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool type --delay 80 '.' 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_LITERAL_DOT_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_LITERAL_DOT_SHOT" "$CLIPBOARD_LITERAL_DOT_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_literal_dot_bands entries_literal_dot_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_LITERAL_DOT_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        echo "entries_shortcut_clipboard_literal_dot_bands=${entries_literal_dot_bands:-99} entries_shortcut_clipboard_literal_dot_top_width=${entries_literal_dot_top_w:-0}"
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool key BackSpace 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool type --delay 80 '[' 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_LITERAL_BRACKET_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_LITERAL_BRACKET_SHOT" "$CLIPBOARD_LITERAL_BRACKET_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_literal_bracket_bands entries_literal_bracket_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_LITERAL_BRACKET_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        echo "entries_shortcut_clipboard_literal_bracket_bands=${entries_literal_bracket_bands:-99} entries_shortcut_clipboard_literal_bracket_top_width=${entries_literal_bracket_top_w:-0}"
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool key BackSpace 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool type --delay 80 'R23' 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_UPPER_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_UPPER_SHOT" "$CLIPBOARD_UPPER_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_upper_bands entries_upper_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_UPPER_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        echo "entries_shortcut_clipboard_upper_bands=${entries_upper_bands:-0} entries_shortcut_clipboard_upper_top_width=${entries_upper_top_w:-0}"
        xdotool mousemove "$entries_search_clear_x" "$entries_search_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        import -window root "$CLIPBOARD_CLEARX_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_CLEARX_SHOT" "$CLIPBOARD_CLEARX_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_clearx_popup_visible=yes ;; esac
        read -r entries_clearx_bands entries_clearx_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_CLEARX_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_clearx_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_CLEARX_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_regex_errors=$(grep -cE 'SyntaxError|Invalid regular expression' "$PLASMA_LOG" 2>/dev/null || true)
        echo "entries_shortcut_clipboard_clear_x_popup_visible=${entries_clearx_popup_visible} bands=${entries_clearx_bands:-0} top_width=${entries_clearx_top_w:-0} pixels=${entries_clearx_pixels:-999999}"
        echo "entries_shortcut_clipboard_regex_errors=${entries_regex_errors:-99}"

        # Row action buttons + pushed pages: hovering a Clipboard row reveals
        # invoke / QR / edit / remove buttons. Drive the real BarcodePage (QR
        # and Data Matrix with persistence, menu-close Escape focus and restore
        # to the default QR type), the EditPage (Escape discards, Save moves the
        # edited row to the top and copies it, Cancel discards), then select a
        # row to copy it and remove it from history before Clear History.
        entries_tool_row1_y=$(( entries_popup_y + entries_popup_h * 104 / 444 ))
        entries_tool_row2_y=$(( entries_popup_y + entries_popup_h * 139 / 444 ))
        entries_tool_text_x=$(( entries_popup_x + entries_popup_w * 120 / 444 ))
        entries_tool_qr_x=$(( entries_popup_x + entries_popup_w * 347 / 444 ))
        entries_tool_edit_x=$(( entries_popup_x + entries_popup_w * 379 / 444 ))
        entries_tool_remove_x=$(( entries_popup_x + entries_popup_w * 410 / 444 ))
        entries_barcode_cfg_x=$(( entries_popup_x + entries_popup_w * 427 / 444 ))
        entries_barcode_cfg_y=$(( entries_popup_y + entries_popup_h * 52 / 444 ))
        entries_barcode_menu_x=$(( entries_popup_x + entries_popup_w * 350 / 444 ))
        entries_barcode_menu_qr_y=$(( entries_popup_y + entries_popup_h * 87 / 444 ))
        entries_barcode_menu_dm_y=$(( entries_popup_y + entries_popup_h * 112 / 444 ))
        entries_barcode_menu_classic_y=$(( entries_popup_y + entries_popup_h * 312 / 444 ))
        entries_barcode_menu_inverted_y=$(( entries_popup_y + entries_popup_h * 337 / 444 ))
        entries_barcode_menu_purple_y=$(( entries_popup_y + entries_popup_h * 362 / 444 ))
        entries_barcode_menu_custom_y=$(( entries_popup_y + entries_popup_h * 387 / 444 ))
        entries_barcode_custom_fg_x=$(( entries_popup_x + entries_popup_w * 237 / 444 ))
        entries_barcode_custom_fg_y=$(( entries_popup_y + entries_popup_h * 214 / 444 ))
        entries_barcode_custom_bg_x=$(( entries_popup_x + entries_popup_w * 237 / 444 ))
        entries_barcode_custom_bg_y=$(( entries_popup_y + entries_popup_h * 255 / 444 ))
        entries_barcode_custom_swap_x=$(( entries_popup_x + entries_popup_w * 110 / 444 ))
        entries_barcode_custom_cancel_x=$(( entries_popup_x + entries_popup_w * 222 / 444 ))
        entries_barcode_custom_apply_x=$(( entries_popup_x + entries_popup_w * 330 / 444 ))
        entries_barcode_custom_button_y=$(( entries_popup_y + entries_popup_h * 342 / 444 ))
        entries_barcode_layout_x=$(( entries_popup_x + entries_popup_w * 359 / 444 ))
        entries_barcode_layout_y=$(( entries_popup_y + entries_popup_h * 52 / 444 ))
        entries_barcode_layout_menu_x=$(( entries_popup_x + entries_popup_w * 350 / 444 ))
        entries_barcode_layout_large_y=$(( entries_popup_y + entries_popup_h * 104 / 444 ))
        entries_barcode_layout_medium_y=$(( entries_popup_y + entries_popup_h * 130 / 444 ))
        entries_barcode_layout_small_y=$(( entries_popup_y + entries_popup_h * 156 / 444 ))
        entries_barcode_layout_none_y=$(( entries_popup_y + entries_popup_h * 208 / 444 ))
        entries_barcode_layout_compact_y=$(( entries_popup_y + entries_popup_h * 234 / 444 ))
        entries_barcode_layout_wide_y=$(( entries_popup_y + entries_popup_h * 260 / 444 ))
        entries_barcode_layout_menu_custom_y=$(( entries_popup_y + entries_popup_h * 286 / 444 ))
        entries_barcode_layout_custom_height_x=$(( entries_popup_x + entries_popup_w * 237 / 444 ))
        entries_barcode_layout_custom_height_y=$(( entries_popup_y + entries_popup_h * 154 / 444 ))
        entries_barcode_layout_custom_margin_x=$(( entries_popup_x + entries_popup_w * 237 / 444 ))
        entries_barcode_layout_custom_margin_y=$(( entries_popup_y + entries_popup_h * 192 / 444 ))
        entries_barcode_layout_custom_cancel_x=$(( entries_popup_x + entries_popup_w * 222 / 444 ))
        entries_barcode_layout_custom_apply_x=$(( entries_popup_x + entries_popup_w * 330 / 444 ))
        entries_barcode_layout_custom_button_y=$(( entries_popup_y + entries_popup_h * 402 / 444 ))
        entries_barcode_layout_custom_height_handle_x=$(( entries_popup_x + entries_popup_w * 152 / 444 ))
        entries_barcode_layout_custom_height_handle_y=$(( entries_popup_y + entries_popup_h * 365 / 444 ))
        entries_barcode_layout_custom_margin_handle_x=$(( entries_popup_x + entries_popup_w * 234 / 444 ))
        entries_barcode_layout_custom_margin_handle_y=$(( entries_popup_y + entries_popup_h * 305 / 444 ))
        entries_barcode_layout_custom_drag_delta_y=$(( entries_popup_h * 20 / 444 ))
        entries_barcode_layout_custom_drag_delta_x=$(( entries_popup_w * 10 / 444 ))
        entries_edit_save_x=$(( entries_popup_x + entries_popup_w * 327 / 444 ))
        entries_edit_save_y=$(( entries_popup_y + entries_popup_h * 415 / 444 ))
        entries_edit_cancel_x=$(( entries_popup_x + entries_popup_w * 396 / 444 ))
        entries_edit_cancel_y=$(( entries_popup_y + entries_popup_h * 415 / 444 ))
        entries_row_click_x=$(( entries_popup_x + entries_popup_w * 100 / 444 ))
        entries_row_click_y=$(( entries_popup_y + entries_popup_h * 139 / 444 ))

        entries_tools_diff=0
        entries_barcode_visible=no
        entries_barcode_bright=0; entries_barcode_dark=0; entries_barcode_bw=0; entries_barcode_bh=0
        entries_barcode_menu_diff=0
        entries_barcode_dm_bright=0; entries_barcode_dm_dark=0; entries_barcode_dm_bw=0; entries_barcode_dm_bh=0
        entries_barcode_dm_pixels=0
        entries_barcode_config_data=no
        entries_barcode_escaped_popup_visible=no
        entries_barcode_escaped_pixels=999999
        entries_barcode_persisted_pixels=999999
        entries_barcode_menu_escaped_popup_visible=no
        entries_barcode_menu_escaped_pixels=999999
        entries_barcode_restored_pixels=999999
        entries_barcode_restore_config_clean=no
        entries_barcode_restore_popup_visible=no
        entries_barcode_aztec_bright=0; entries_barcode_aztec_dark=0; entries_barcode_aztec_bw=0; entries_barcode_aztec_bh=0
        entries_barcode_aztec_pixels=0; entries_barcode_aztec_cfg=no
        entries_barcode_menu_colors_diff=0
        entries_barcode_inverted_captured=no; entries_barcode_inverted_black=0; entries_barcode_inverted_white=0; entries_barcode_inverted_purple=0
        entries_barcode_inverted_pixels=0; entries_barcode_inverted_cfg=no
        entries_barcode_purple_captured=no; entries_barcode_purple_black=0; entries_barcode_purple_white=0; entries_barcode_purple_purple=0
        entries_barcode_purple_pixels=0; entries_barcode_purple_cfg=no
        entries_barcode_purple_persisted_pixels=999999
        entries_barcode_colors_classic_pixels=999999; entries_barcode_colors_restored_cfg=no
        entries_barcode_layout_menu_diff=0
        entries_barcode_layout_medium_captured=no; entries_barcode_layout_medium_bright=0
        entries_barcode_layout_medium_dark=0; entries_barcode_layout_medium_bw=0; entries_barcode_layout_medium_bh=0
        entries_barcode_layout_medium_pixels=0; entries_barcode_layout_medium_cfg=no
        entries_barcode_layout_small_captured=no; entries_barcode_layout_small_bright=0
        entries_barcode_layout_small_dark=0; entries_barcode_layout_small_bw=0; entries_barcode_layout_small_bh=0
        entries_barcode_layout_small_pixels=0; entries_barcode_layout_small_cfg=no
        entries_barcode_layout_compact_captured=no; entries_barcode_layout_compact_bright=0
        entries_barcode_layout_compact_dark=0; entries_barcode_layout_compact_bw=0; entries_barcode_layout_compact_bh=0
        entries_barcode_layout_compact_pixels=0; entries_barcode_layout_compact_cfg=no
        entries_barcode_layout_wide_captured=no; entries_barcode_layout_wide_bright=0
        entries_barcode_layout_wide_dark=0; entries_barcode_layout_wide_bw=0; entries_barcode_layout_wide_bh=0
        entries_barcode_layout_wide_pixels=0; entries_barcode_layout_wide_cfg=no
        entries_barcode_layout_wide_persisted_pixels=999999
        entries_barcode_layout_restored_pixels=999999; entries_barcode_layout_restored_cfg=no
        entries_barcode_custom_overlay_pixels=0; entries_barcode_custom_escaped_pixels=999999
        entries_barcode_custom_invalid_pixels=0; entries_barcode_custom_invalid_baseline_pixels=0
        entries_barcode_custom_invalid_cfg=no; entries_barcode_custom_swapped_pixels=0
        entries_barcode_custom_applied_pixels=0; entries_barcode_custom_indigo=0
        entries_barcode_custom_amber=0; entries_barcode_custom_cfg=no
        entries_barcode_custom_captured=no; entries_barcode_custom_persisted_pixels=999999
        entries_barcode_custom_classic_pixels=999999; entries_barcode_custom_restored_cfg=no
        entries_barcode_layout_custom_captured=no; entries_barcode_layout_custom_overlay_pixels=0
        entries_barcode_layout_custom_escaped_pixels=999999; entries_barcode_layout_custom_cancelled_pixels=999999
        entries_barcode_layout_custom_cancelled_cfg=no; entries_barcode_layout_custom_invalid_pixels=0
        entries_barcode_layout_custom_invalid_open_pixels=0; entries_barcode_layout_custom_invalid_cfg=no
        entries_barcode_layout_custom_margin_invalid_pixels=0; entries_barcode_layout_custom_margin_open_pixels=0
        entries_barcode_layout_custom_margin_invalid_cfg=no; entries_barcode_layout_custom_applied_pixels=0
        entries_barcode_layout_custom_bright=0; entries_barcode_layout_custom_dark=0
        entries_barcode_layout_custom_bw=0; entries_barcode_layout_custom_bh=0; entries_barcode_layout_custom_cfg=no
        entries_barcode_layout_custom_persisted_pixels=999999; entries_barcode_layout_custom_restored_pixels=999999
        entries_barcode_layout_custom_restored_cfg=no
        entries_barcode_layout_custom_open_preview_light=0
        entries_barcode_layout_custom_live_invalid_pixels=0; entries_barcode_layout_custom_live_invalid_red=0
        entries_barcode_layout_custom_invalid_red=0
        entries_barcode_layout_custom_preview_pixels=0; entries_barcode_layout_custom_preview_light=0
        entries_barcode_layout_custom_preview_cfg=no
        entries_barcode_layout_custom_escaped_cfg=no
        entries_barcode_layout_custom_drag_captured=no; entries_barcode_layout_custom_drag_pixels=0
        entries_barcode_layout_custom_drag_cfg_before=no; entries_barcode_layout_custom_drag_applied_pixels=0
        entries_barcode_layout_custom_drag_applied_cfg=no
        entries_barcode_layout_custom_drag_restored_pixels=999999; entries_barcode_layout_custom_drag_restored_cfg=no
        entries_barcode_layout_custom_keys_captured=no; entries_barcode_layout_custom_keys_pixels=0
        entries_barcode_layout_custom_keys_cfg_before=no; entries_barcode_layout_custom_keys_applied_pixels=0
        entries_barcode_layout_custom_keys_applied_cfg=no
        entries_barcode_layout_custom_keys_restored_pixels=999999; entries_barcode_layout_custom_keys_restored_cfg=no
        entries_barcode_layout_custom_jumps_captured=no; entries_barcode_layout_custom_jumps_pixels=0
        entries_barcode_layout_custom_jumps_cfg_before=no; entries_barcode_layout_custom_jumps_applied_pixels=0
        entries_barcode_layout_custom_jumps_applied_cfg=no
        entries_barcode_layout_custom_jumps_restored_pixels=999999; entries_barcode_layout_custom_jumps_restored_cfg=no
        entries_barcode_code39_bright=0; entries_barcode_code39_dark=0; entries_barcode_code39_bw=0; entries_barcode_code39_bh=0
        entries_barcode_code39_pixels=0; entries_barcode_code39_cfg=no
        entries_barcode_code39_config_clean=no
        entries_barcode_code39_popup_visible=no
        entries_barcode_code128_bright=0; entries_barcode_code128_dark=0; entries_barcode_code128_bw=0; entries_barcode_code128_bh=0
        entries_barcode_code128_pixels=0; entries_barcode_code128_cfg=no
        entries_barcode_more_config_clean=no
        entries_barcode_code93_short_captured=no
        entries_barcode_code93_short_popup_win=""
        entries_barcode_code93_short_bright=0; entries_barcode_code93_short_dark=0
        entries_barcode_code93_short_bw=0; entries_barcode_code93_short_bh=0
        entries_barcode_code93_short_cfg=no
        entries_barcode_code93_short_config_clean=no
        entries_barcode_code93_short_popup_closed=no
        entries_barcode_code93_short_cleared=no
        entries_barcode_pdf417_bright=0; entries_barcode_pdf417_dark=0
        entries_barcode_pdf417_bw=0; entries_barcode_pdf417_bh=0
        entries_barcode_pdf417_pixels=0; entries_barcode_pdf417_cfg=no
        entries_barcode_ean13_captured=no
        entries_barcode_ean13_bright=0; entries_barcode_ean13_dark=0
        entries_barcode_ean13_bw=0; entries_barcode_ean13_bh=0
        entries_barcode_ean13_pixels=0; entries_barcode_ean13_cfg=no
        entries_barcode_ean13_config_clean=no
        entries_barcode_ean13_popup_closed=no; entries_barcode_ean13_cleared=no
        entries_barcode_save_captured=no; entries_barcode_save_named=no
        entries_barcode_save_png=no; entries_barcode_save_bw=0; entries_barcode_save_bh=0
        entries_barcode_save_colors=0; entries_barcode_save_ink=0
        entries_barcode_save_toast_pixels=0; entries_barcode_save_restored_pixels=999999
        entries_barcode_save_cleaned=no
        entries_barcode_save_fallback_captured=no; entries_barcode_save_fallback_named=no
        entries_barcode_save_fallback_png=no; entries_barcode_save_fallback_bw=0; entries_barcode_save_fallback_bh=0
        entries_barcode_save_fallback_colors=0; entries_barcode_save_fallback_ink=0
        entries_barcode_save_fallback_pics_untouched=no
        entries_barcode_save_fallback_toast_pixels=0; entries_barcode_save_fallback_restored_pixels=999999
        entries_barcode_save_fallback_cleaned=no; entries_barcode_save_fallback_mode_restored=no
        entries_barcode_save_missing_captured=no; entries_barcode_save_missing_named=no
        entries_barcode_save_missing_png=no; entries_barcode_save_missing_bw=0; entries_barcode_save_missing_bh=0
        entries_barcode_save_missing_colors=0; entries_barcode_save_missing_ink=0
        entries_barcode_save_missing_dir_restored=no
        entries_barcode_save_missing_toast_pixels=0; entries_barcode_save_missing_restored_pixels=999999
        entries_barcode_save_missing_cleaned=no
        entries_barcode_save_dm_captured=no; entries_barcode_save_dm_named=no
        entries_barcode_save_dm_png=no; entries_barcode_save_dm_bw=0; entries_barcode_save_dm_bh=0
        entries_barcode_save_dm_colors=0; entries_barcode_save_dm_ink=0
        entries_barcode_save_dm_toast_pixels=0; entries_barcode_save_dm_restored_pixels=999999
        entries_barcode_save_dm_cleaned=no
        entries_edit_open_pixels=0
        entries_edit_buttons_pixels=0
        entries_edit_popup_visible=no
        entries_edit_history_before=""
        entries_edit_history_after_escape=""
        entries_edit_contents_after_escape=""
        entries_edit_escape_popup_visible=no
        entries_edit_escape_bands=0
        entries_edit_escape_order_kept=no
        entries_edit_save_history=""
        entries_edit_save_contents=""
        entries_edit_save_order=no
        entries_edit_save_popup_visible=no
        entries_edit_save_bands=0
        entries_edit_save_top_w=0
        entries_edit_save_text_ink=0
        entries_edit_empty_history_before=""
        entries_edit_empty_contents_before=""
        entries_edit_empty_save_popup_visible=no
        entries_edit_empty_save_buttons_pixels=0
        entries_edit_empty_save_history=""
        entries_edit_empty_save_contents=""
        entries_edit_empty_save_clean=no
        entries_edit_empty_return_popup_visible=no
        entries_edit_empty_return_buttons_pixels=0
        entries_edit_empty_return_history=""
        entries_edit_empty_return_contents=""
        entries_edit_empty_return_clean=no
        entries_edit_empty_ws_save_popup_visible=no
        entries_edit_empty_ws_save_buttons_pixels=0
        entries_edit_empty_ws_save_history=""
        entries_edit_empty_ws_save_contents=""
        entries_edit_empty_ws_save_clean=no
        entries_edit_empty_escape_popup_visible=no
        entries_edit_empty_escape_bands=0
        entries_edit_empty_escape_history=""
        entries_edit_empty_escape_contents=""
        entries_edit_empty_escape_clean=no
        entries_edit_merge_win=""
        entries_edit_merge_captured=no
        entries_edit_merge_buttons_pixels=0
        entries_edit_merge_popup_visible=no
        entries_edit_merge_bands=0
        entries_edit_merge_top_w=0
        entries_edit_merge_text_ink=0
        entries_edit_merge_history=""
        entries_edit_merge_contents=""
        entries_edit_merge_done=no
        entries_edit_merge_copied=no
        entries_edit_merge_data_file=no
        entries_edit_merge_cleared=no
        entries_edit_merge_rev_win=""
        entries_edit_merge_rev_captured=no
        entries_edit_merge_rev_buttons_pixels=0
        entries_edit_merge_rev_popup_visible=no
        entries_edit_merge_rev_text_ink=0
        entries_edit_merge_rev_history=""
        entries_edit_merge_rev_contents=""
        entries_edit_merge_rev_done=no
        entries_edit_merge_rev_copied=no
        entries_edit_merge_rev_data_file=no
        entries_edit_merge_rev_old_removed=no
        entries_edit_merge_rev_cleared=no
        entries_edit_merge_rb_win=""
        entries_edit_merge_rb_captured=no
        entries_edit_merge_rb_buttons_pixels=0
        entries_edit_merge_rb_popup_visible=no
        entries_edit_merge_rb_error_pixels=0
        entries_edit_merge_rb_history=""
        entries_edit_merge_rb_contents=""
        entries_edit_merge_rb_db_count=0
        entries_edit_merge_rb_data_alpha=no
        entries_edit_merge_rb_data_beta=no
        entries_edit_merge_rb_trigger_created=no
        entries_edit_merge_rb_trigger_dropped=no
        entries_edit_merge_rb_history_preserved=no
        entries_edit_merge_rb_contents_unchanged=no
        entries_edit_merge_rb_retry_captured=no
        entries_edit_merge_rb_retry_popup_visible=no
        entries_edit_merge_rb_retry_text_ink=0
        entries_edit_merge_rb_retry_history=""
        entries_edit_merge_rb_retry_contents=""
        entries_edit_merge_rb_retry_db_count=0
        entries_edit_merge_rb_retry_data_gamma=no
        entries_edit_merge_rb_retry_old_removed=no
        entries_edit_merge_rb_retry_done=no
        entries_edit_merge_rb_retry_copied=no
        entries_edit_merge_rb_retry_unchanged_captured=no
        entries_edit_merge_rb_retry_unchanged_popup_visible=no
        entries_edit_merge_rb_retry_unchanged_error_pixels=0
        entries_edit_merge_rb_retry_unchanged_text_ink=0
        entries_edit_merge_rb_retry_unchanged_clean=no
        entries_edit_merge_rb_cleaned=no
        entries_edit_cancel_popup_visible=no
        entries_edit_cancel_buttons_pixels=0
        entries_edit_cancel_bands=0
        entries_edit_cancel_history=""
        entries_edit_cancel_clean=no
        entries_edit_cancel_text_ink=0
        entries_row_click_history=""
        entries_row_click_contents=""
        entries_row_click_order=no
        entries_row_click_popup_win=""
        entries_row_click_reopened=no
        entries_row_click_bands=0
        entries_row_click_top_w=0
        entries_remove_history=""
        entries_remove_done=no
        entries_remove_popup_visible=no
        entries_remove_bands=0
        entries_remove_top_w=0

        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        import -window root "$CLIPBOARD_TOOLS_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_TOOLS_SHOT" "$CLIPBOARD_TOOLS_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_tools_diff=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_TOOLS_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_tools_pixels=${entries_tools_diff:-0}"

        # Open BarcodePage from the first row's QR button.
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        entries_barcode_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_barcode_visible=yes ;; esac
        import -window root "$CLIPBOARD_BARCODE_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_bright entries_barcode_dark entries_barcode_bw entries_barcode_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        echo "entries_shortcut_clipboard_barcode_popup_visible=${entries_barcode_visible} bright=${entries_barcode_bright:-0} dark=${entries_barcode_dark:-0} size=${entries_barcode_bw:-0}x${entries_barcode_bh:-0}"

        # r42: the BarcodePage header save button exports the rendered barcode
        # into the Pictures folder as XinM-barcode-<Type>-<timestamp>.png, shows
        # a transient toast, and the toast disappears again without disturbing
        # the page. Snapshot only files created during this step and remove
        # exactly the new file afterwards.
        mkdir -p "$HOME/Pictures"
        entries_barcode_save_before=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
        entries_barcode_save_x=$(( entries_popup_x + entries_popup_w * 386 / 444 ))
        entries_barcode_save_y=$(( entries_popup_y + entries_popup_h * 52 / 444 ))
        xdotool mousemove "$entries_barcode_save_x" "$entries_barcode_save_y" click 1 2>>"$XDOTOOL_LOG" || true
        entries_barcode_save_name=""
        for _ in $(seq 1 24); do
            entries_barcode_save_after=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
            entries_barcode_save_name=$(comm -13 <(printf '%s\n' "$entries_barcode_save_before") <(printf '%s\n' "$entries_barcode_save_after") | head -1 || true)
            [ -n "$entries_barcode_save_name" ] && break
            sleep 0.25
        done
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        import -window root "$CLIPBOARD_BARCODE_SAVE_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_SAVE_SHOT" "$CLIPBOARD_BARCODE_SAVE_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_save_toast_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_SAVE_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -n "$entries_barcode_save_name" ] && [ -f "$HOME/Pictures/$entries_barcode_save_name" ]; then
            entries_barcode_save_file="$HOME/Pictures/$entries_barcode_save_name"
            entries_barcode_save_captured=yes
            if [[ "$entries_barcode_save_name" =~ ^XinM-barcode-QRCode-[0-9]{8}-[0-9]{6}-[0-9]{3}[.]png$ ]]; then
                entries_barcode_save_named=yes
            fi
            entries_barcode_save_meta=$(identify -format '%m %w %h %k' "$entries_barcode_save_file" 2>/dev/null || true)
            read -r entries_barcode_save_fmt entries_barcode_save_bw entries_barcode_save_bh entries_barcode_save_colors <<<"$entries_barcode_save_meta"
            [ "$entries_barcode_save_fmt" = PNG ] && entries_barcode_save_png=yes
            entries_barcode_save_ink=$(convert "$entries_barcode_save_file" -background white -alpha remove -colorspace Gray -threshold 50% -negate -format '%[fx:mean*w*h]' info: 2>/dev/null | awk '{printf "%d", $1+0}')
            rm -f "$entries_barcode_save_file"
        fi
        if [ -z "$entries_barcode_save_name" ] || [ ! -e "$HOME/Pictures/$entries_barcode_save_name" ]; then
            entries_barcode_save_cleaned=yes
        fi
        sleep 3.6
        import -window root "$CLIPBOARD_BARCODE_SAVE_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_save_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_SAVE_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_barcode_save_captured=${entries_barcode_save_captured} named=${entries_barcode_save_named} png=${entries_barcode_save_png} size=${entries_barcode_save_bw:-0}x${entries_barcode_save_bh:-0} colors=${entries_barcode_save_colors:-0} ink=${entries_barcode_save_ink:-0} toast_pixels=${entries_barcode_save_toast_pixels:-0} restored_pixels=${entries_barcode_save_restored_pixels:-999999} cleaned=${entries_barcode_save_cleaned}"

        # r43: with ~/Pictures temporarily read-only, the save button must retry
        # once in the home folder, show a transient toast for that saved path,
        # leave ~/Pictures untouched, and restore the folder mode immediately.
        entries_barcode_save_fallback_before=$(find "$HOME" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
        entries_barcode_save_pics_before=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
        entries_barcode_save_pics_mode=$(stat -c '%a' "$HOME/Pictures" 2>/dev/null || true)
        if [ -n "$entries_barcode_save_pics_mode" ]; then
            chmod a-w "$HOME/Pictures" 2>/dev/null || true
        fi
        entries_barcode_save_fallback_click_x=$(( entries_popup_x + entries_popup_w * 386 / 444 ))
        entries_barcode_save_fallback_click_y=$(( entries_popup_y + entries_popup_h * 52 / 444 ))
        xdotool mousemove "$entries_barcode_save_fallback_click_x" "$entries_barcode_save_fallback_click_y" click 1 2>>"$XDOTOOL_LOG" || true
        entries_barcode_save_fallback_name=""
        for _ in $(seq 1 24); do
            entries_barcode_save_home_after=$(find "$HOME" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
            entries_barcode_save_fallback_name=$(comm -13 <(printf '%s\n' "$entries_barcode_save_fallback_before") <(printf '%s\n' "$entries_barcode_save_home_after") | head -1 || true)
            [ -n "$entries_barcode_save_fallback_name" ] && break
            sleep 0.25
        done
        if [ -n "$entries_barcode_save_pics_mode" ]; then
            chmod "$entries_barcode_save_pics_mode" "$HOME/Pictures" 2>/dev/null || true
            if [ "$(stat -c '%a' "$HOME/Pictures" 2>/dev/null || true)" = "$entries_barcode_save_pics_mode" ]; then
                entries_barcode_save_fallback_mode_restored=yes
            fi
        fi
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        import -window root "$CLIPBOARD_BARCODE_SAVE_FALLBACK_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_SAVE_FALLBACK_SHOT" "$CLIPBOARD_BARCODE_SAVE_FALLBACK_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_save_fallback_toast_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_SAVE_FALLBACK_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -n "$entries_barcode_save_fallback_name" ] && [ -f "$HOME/$entries_barcode_save_fallback_name" ]; then
            entries_barcode_save_fallback_file="$HOME/$entries_barcode_save_fallback_name"
            entries_barcode_save_fallback_captured=yes
            if [[ "$entries_barcode_save_fallback_name" =~ ^XinM-barcode-QRCode-[0-9]{8}-[0-9]{6}-[0-9]{3}[.]png$ ]]; then
                entries_barcode_save_fallback_named=yes
            fi
            entries_barcode_save_fallback_meta=$(identify -format '%m %w %h %k' "$entries_barcode_save_fallback_file" 2>/dev/null || true)
            read -r entries_barcode_save_fallback_fmt entries_barcode_save_fallback_bw entries_barcode_save_fallback_bh entries_barcode_save_fallback_colors <<<"$entries_barcode_save_fallback_meta"
            [ "$entries_barcode_save_fallback_fmt" = PNG ] && entries_barcode_save_fallback_png=yes
            entries_barcode_save_fallback_ink=$(convert "$entries_barcode_save_fallback_file" -background white -alpha remove -colorspace Gray -threshold 50% -negate -format '%[fx:mean*w*h]' info: 2>/dev/null | awk '{printf "%d", $1+0}')
        fi
        entries_barcode_save_pics_after=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
        if [ "$entries_barcode_save_pics_after" = "$entries_barcode_save_pics_before" ]; then
            entries_barcode_save_fallback_pics_untouched=yes
        fi
        if [ -n "$entries_barcode_save_fallback_name" ] && [ -f "$HOME/$entries_barcode_save_fallback_name" ]; then
            rm -f "$HOME/$entries_barcode_save_fallback_name"
        fi
        if [ -z "$entries_barcode_save_fallback_name" ] || [ ! -e "$HOME/$entries_barcode_save_fallback_name" ]; then
            entries_barcode_save_fallback_cleaned=yes
        fi
        sleep 3.6
        import -window root "$CLIPBOARD_BARCODE_SAVE_FALLBACK_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_save_fallback_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_SAVE_FALLBACK_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_barcode_save_fallback_captured=${entries_barcode_save_fallback_captured} named=${entries_barcode_save_fallback_named} png=${entries_barcode_save_fallback_png} size=${entries_barcode_save_fallback_bw:-0}x${entries_barcode_save_fallback_bh:-0} colors=${entries_barcode_save_fallback_colors:-0} ink=${entries_barcode_save_fallback_ink:-0} pics_untouched=${entries_barcode_save_fallback_pics_untouched} toast_pixels=${entries_barcode_save_fallback_toast_pixels:-0} restored_pixels=${entries_barcode_save_fallback_restored_pixels:-999999} cleaned=${entries_barcode_save_fallback_cleaned} mode_restored=${entries_barcode_save_fallback_mode_restored}"

        # r44: remove ~/Pictures completely; the primary save must fail and
        # retry in Home, the folder must be back immediately afterwards, the
        # toast must report the saved Home path, and only the new file is
        # removed before waiting for the toast to clear.
        entries_barcode_save_missing_before=$(find "$HOME" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
        entries_barcode_save_missing_hold="$HOME/Pictures-xinm-r44-hold-$$"
        entries_barcode_save_missing_moved=no
        if [ -d "$HOME/Pictures" ] && [ ! -e "$entries_barcode_save_missing_hold" ]; then
            if mv "$HOME/Pictures" "$entries_barcode_save_missing_hold" 2>/dev/null; then
                entries_barcode_save_missing_moved=yes
            fi
        fi
        xdotool mousemove "$entries_barcode_save_x" "$entries_barcode_save_y" click 1 2>>"$XDOTOOL_LOG" || true
        entries_barcode_save_missing_name=""
        for _ in $(seq 1 24); do
            entries_barcode_save_missing_after=$(find "$HOME" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
            entries_barcode_save_missing_name=$(comm -13 <(printf '%s\n' "$entries_barcode_save_missing_before") <(printf '%s\n' "$entries_barcode_save_missing_after") | head -1 || true)
            [ -n "$entries_barcode_save_missing_name" ] && break
            sleep 0.25
        done
        if [ "$entries_barcode_save_missing_moved" = yes ]; then
            mv "$entries_barcode_save_missing_hold" "$HOME/Pictures" 2>/dev/null || true
        fi
        if [ -d "$HOME/Pictures" ] && [ ! -e "$entries_barcode_save_missing_hold" ]; then
            entries_barcode_save_missing_dir_restored=yes
        fi
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        import -window root "$CLIPBOARD_BARCODE_SAVE_MISSING_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_SAVE_MISSING_SHOT" "$CLIPBOARD_BARCODE_SAVE_MISSING_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_save_missing_toast_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_SAVE_MISSING_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -n "$entries_barcode_save_missing_name" ] && [ -f "$HOME/$entries_barcode_save_missing_name" ]; then
            entries_barcode_save_missing_file="$HOME/$entries_barcode_save_missing_name"
            entries_barcode_save_missing_captured=yes
            if [[ "$entries_barcode_save_missing_name" =~ ^XinM-barcode-QRCode-[0-9]{8}-[0-9]{6}-[0-9]{3}[.]png$ ]]; then
                entries_barcode_save_missing_named=yes
            fi
            entries_barcode_save_missing_meta=$(identify -format '%m %w %h %k' "$entries_barcode_save_missing_file" 2>/dev/null || true)
            read -r entries_barcode_save_missing_fmt entries_barcode_save_missing_bw entries_barcode_save_missing_bh entries_barcode_save_missing_colors <<<"$entries_barcode_save_missing_meta"
            [ "$entries_barcode_save_missing_fmt" = PNG ] && entries_barcode_save_missing_png=yes
            entries_barcode_save_missing_ink=$(convert "$entries_barcode_save_missing_file" -background white -alpha remove -colorspace Gray -threshold 50% -negate -format '%[fx:mean*w*h]' info: 2>/dev/null | awk '{printf "%d", $1+0}')
            rm -f "$entries_barcode_save_missing_file"
        fi
        if [ -z "$entries_barcode_save_missing_name" ] || [ ! -e "$HOME/$entries_barcode_save_missing_name" ]; then
            entries_barcode_save_missing_cleaned=yes
        fi
        sleep 3.6
        import -window root "$CLIPBOARD_BARCODE_SAVE_MISSING_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_save_missing_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_SAVE_MISSING_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_barcode_save_missing_captured=${entries_barcode_save_missing_captured} named=${entries_barcode_save_missing_named} png=${entries_barcode_save_missing_png} size=${entries_barcode_save_missing_bw:-0}x${entries_barcode_save_missing_bh:-0} colors=${entries_barcode_save_missing_colors:-0} ink=${entries_barcode_save_missing_ink:-0} dir_restored=${entries_barcode_save_missing_dir_restored} toast_pixels=${entries_barcode_save_missing_toast_pixels:-0} restored_pixels=${entries_barcode_save_missing_restored_pixels:-999999} cleaned=${entries_barcode_save_missing_cleaned}"

        # r46: barcode foreground/background colour presets. The type menu now
        # contains three trailing appearance choices after a separator; select
        # Inverted and purple, check exact pixel colours + applet config, save
        # PNGs in both palettes, prove purple survives leaving/reopening the
        # page, then restore Classic and verify the original QR baseline.
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        import -window root "$CLIPBOARD_BARCODE_MENU_COLORS_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_MENU_COLORS_SHOT" "$CLIPBOARD_BARCODE_MENU_COLORS_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_menu_colors_diff=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_MENU_COLORS_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_inverted_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_COLORS_INVERTED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_COLORS_INVERTED_SHOT" "$CLIPBOARD_BARCODE_COLORS_INVERTED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_inverted_black entries_barcode_inverted_white entries_barcode_inverted_purple <<<"$(clipboard_barcode_color_counts "$CLIPBOARD_BARCODE_COLORS_INVERTED_CROP")"
        entries_barcode_inverted_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_COLORS_INVERTED_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_COLORS_INVERTED_CROP" ] && [ "${entries_barcode_inverted_black:-0}" -ge 50000 ] && [ "${entries_barcode_inverted_white:-0}" -ge 20000 ]; then
            entries_barcode_inverted_captured=yes
        fi
        for _ in $(seq 1 16); do
            if grep -q 'barcodeForegroundColor=#FFFFFF' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeBackgroundColor=#000000' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_inverted_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_colors_menu_pixels=${entries_barcode_menu_colors_diff:-0} inverted_captured=${entries_barcode_inverted_captured} inverted_black=${entries_barcode_inverted_black:-0} inverted_white=${entries_barcode_inverted_white:-0} inverted_purple=${entries_barcode_inverted_purple:-0} inverted_pixels=${entries_barcode_inverted_pixels:-0} inverted_cfg=${entries_barcode_inverted_cfg}"
        barcode_save_probe inverted QRCode "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_COLORS_INVERTED_SHOT" "$CLIPBOARD_BARCODE_SAVE_INVERTED_SHOT" "$CLIPBOARD_BARCODE_SAVE_INVERTED_CROP" \
            "/tmp/xinm-tray-clipboard-barcode-save-inverted-restored.png" "#FFFFFF" "#000000"

        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_purple_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_COLORS_PURPLE_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_COLORS_PURPLE_SHOT" "$CLIPBOARD_BARCODE_COLORS_PURPLE_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_purple_black entries_barcode_purple_white entries_barcode_purple_purple <<<"$(clipboard_barcode_color_counts "$CLIPBOARD_BARCODE_COLORS_PURPLE_CROP")"
        entries_barcode_purple_pixels=$(diff_region "$CLIPBOARD_BARCODE_COLORS_INVERTED_SHOT" "$CLIPBOARD_BARCODE_COLORS_PURPLE_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_COLORS_PURPLE_CROP" ] && [ "${entries_barcode_purple_purple:-0}" -ge 20000 ] && [ "${entries_barcode_purple_white:-0}" -ge 50000 ]; then
            entries_barcode_purple_captured=yes
        fi
        for _ in $(seq 1 16); do
            # KConfig omits a key when it is written back to its schema default
            # (#FFFFFF), so purple may leave barcodeBackgroundColor absent.
            if grep -q 'barcodeForegroundColor=#4C1D95' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -q 'barcodeBackgroundColor=#000000' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_purple_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_colors_purple_captured=${entries_barcode_purple_captured} purple_black=${entries_barcode_purple_black:-0} purple_white=${entries_barcode_purple_white:-0} purple_fg=${entries_barcode_purple_purple:-0} purple_vs_inverted_pixels=${entries_barcode_purple_pixels:-0} purple_cfg=${entries_barcode_purple_cfg}"
        barcode_save_probe purple QRCode "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_COLORS_PURPLE_SHOT" "$CLIPBOARD_BARCODE_SAVE_PURPLE_SHOT" "$CLIPBOARD_BARCODE_SAVE_PURPLE_CROP" \
            "/tmp/xinm-tray-clipboard-barcode-save-purple-restored.png" "#4C1D95" "#FFFFFF"

        # Leaving BarcodePage and reopening it must retain the purple palette.
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "/tmp/xinm-tray-clipboard-barcode-colors-purple-reopened.png" 2>>/tmp/xinm-import.log || true
        entries_barcode_purple_persisted_pixels=$(diff_region "$CLIPBOARD_BARCODE_COLORS_PURPLE_SHOT" "/tmp/xinm-tray-clipboard-barcode-colors-purple-reopened.png" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        # Restore Classic so the existing Data Matrix/type/QR flows start from
        # the exact original QR baseline again.
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_classic_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "/tmp/xinm-tray-clipboard-barcode-colors-classic-restored.png" 2>>/tmp/xinm-import.log || true
        entries_barcode_colors_classic_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "/tmp/xinm-tray-clipboard-barcode-colors-classic-restored.png" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if ! grep -q 'barcodeForegroundColor=#FFFFFF' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -q 'barcodeForegroundColor=#4C1D95' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -q 'barcodeBackgroundColor=#000000' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_colors_restored_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_colors_purple_persisted_pixels=${entries_barcode_purple_persisted_pixels:-999999} classic_restored_pixels=${entries_barcode_colors_classic_pixels:-999999} colors_restored_cfg=${entries_barcode_colors_restored_cfg}"

        # r47: barcode size/margin layout presets in a dedicated header menu.
        # Open the layout menu (Large + None checked), pick Medium/Small with
        # None, then Compact/Wide with Large, save PNGs for Medium, Small and
        # Wide, prove Wide survives leaving/reopening BarcodePage, and return
        # to Large + None with a pixel-identical QR baseline.
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        import -window root "$CLIPBOARD_BARCODE_MENU_LAYOUT_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_MENU_LAYOUT_SHOT" "$CLIPBOARD_BARCODE_MENU_LAYOUT_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_menu_diff=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_MENU_LAYOUT_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_medium_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_layout_medium_bright entries_barcode_layout_medium_dark entries_barcode_layout_medium_bw entries_barcode_layout_medium_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_layout_medium_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_CROP" ] && \
           [ "${entries_barcode_layout_medium_bright:-0}" -ge 25000 ] && \
           [ "${entries_barcode_layout_medium_bright:-0}" -le 42000 ] && \
           [ "${entries_barcode_layout_medium_dark:-0}" -ge 10000 ] && \
           [ "${entries_barcode_layout_medium_bw:-0}" -ge 205 ] && [ "${entries_barcode_layout_medium_bw:-0}" -le 240 ] && \
           [ "${entries_barcode_layout_medium_bh:-0}" -ge 205 ] && [ "${entries_barcode_layout_medium_bh:-0}" -le 240 ]; then
            entries_barcode_layout_medium_captured=yes
        fi
        for _ in $(seq 1 16); do
            if grep -q 'barcodeSize=medium' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_medium_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_menu_pixels=${entries_barcode_layout_menu_diff:-0} medium_captured=${entries_barcode_layout_medium_captured} medium_bright=${entries_barcode_layout_medium_bright:-0} medium_dark=${entries_barcode_layout_medium_dark:-0} medium_size=${entries_barcode_layout_medium_bw:-0}x${entries_barcode_layout_medium_bh:-0} medium_pixels=${entries_barcode_layout_medium_pixels:-0} medium_cfg=${entries_barcode_layout_medium_cfg}"
        barcode_save_probe layout-medium QRCode "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_SHOT" "$CLIPBOARD_BARCODE_SAVE_MEDIUM_SHOT" "$CLIPBOARD_BARCODE_SAVE_MEDIUM_CROP" \
            "/tmp/xinm-tray-clipboard-barcode-save-layout-medium-restored.png" "" "" 420 225 444 255

        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_small_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_SMALL_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_SMALL_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_SMALL_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_layout_small_bright entries_barcode_layout_small_dark entries_barcode_layout_small_bw entries_barcode_layout_small_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_LAYOUT_SMALL_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_layout_small_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_MEDIUM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_SMALL_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_SMALL_CROP" ] && \
           [ "${entries_barcode_layout_small_bright:-0}" -ge 10000 ] && \
           [ "${entries_barcode_layout_small_bright:-0}" -le 20000 ] && \
           [ "${entries_barcode_layout_small_dark:-0}" -ge 4000 ] && \
           [ "${entries_barcode_layout_small_bw:-0}" -ge 132 ] && [ "${entries_barcode_layout_small_bw:-0}" -le 165 ] && \
           [ "${entries_barcode_layout_small_bh:-0}" -ge 132 ] && [ "${entries_barcode_layout_small_bh:-0}" -le 165 ]; then
            entries_barcode_layout_small_captured=yes
        fi
        for _ in $(seq 1 16); do
            if grep -q 'barcodeSize=small' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_small_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_small_captured=${entries_barcode_layout_small_captured} small_bright=${entries_barcode_layout_small_bright:-0} small_dark=${entries_barcode_layout_small_dark:-0} small_size=${entries_barcode_layout_small_bw:-0}x${entries_barcode_layout_small_bh:-0} small_pixels=${entries_barcode_layout_small_pixels:-0} small_cfg=${entries_barcode_layout_small_cfg}"
        barcode_save_probe layout-small QRCode "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_LAYOUT_SMALL_SHOT" "$CLIPBOARD_BARCODE_SAVE_SMALL_SHOT" "$CLIPBOARD_BARCODE_SAVE_SMALL_CROP" \
            "/tmp/xinm-tray-clipboard-barcode-save-layout-small-restored.png" "" "" 420 150 444 175

        # Return to Large/None, then test Compact and Wide margins at full size.
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_large_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_compact_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_COMPACT_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_COMPACT_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_COMPACT_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_layout_compact_bright entries_barcode_layout_compact_dark entries_barcode_layout_compact_bw entries_barcode_layout_compact_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_LAYOUT_COMPACT_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_layout_compact_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_COMPACT_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_COMPACT_CROP" ] && \
           [ "${entries_barcode_layout_compact_bright:-0}" -ge 50000 ] && \
           [ "${entries_barcode_layout_compact_bright:-0}" -le 70000 ] && \
           [ "${entries_barcode_layout_compact_dark:-0}" -ge 24000 ] && \
           [ "${entries_barcode_layout_compact_bw:-0}" -ge 275 ] && [ "${entries_barcode_layout_compact_bw:-0}" -le 315 ] && \
           [ "${entries_barcode_layout_compact_bh:-0}" -ge 275 ] && [ "${entries_barcode_layout_compact_bh:-0}" -le 315 ]; then
            entries_barcode_layout_compact_captured=yes
        fi
        for _ in $(seq 1 16); do
            if grep -q 'barcodeMargin=compact' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -qE 'barcodeSize=(medium|small)' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_compact_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_compact_captured=${entries_barcode_layout_compact_captured} compact_bright=${entries_barcode_layout_compact_bright:-0} compact_dark=${entries_barcode_layout_compact_dark:-0} compact_size=${entries_barcode_layout_compact_bw:-0}x${entries_barcode_layout_compact_bh:-0} compact_pixels=${entries_barcode_layout_compact_pixels:-0} compact_cfg=${entries_barcode_layout_compact_cfg}"

        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_wide_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_WIDE_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_WIDE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_WIDE_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_layout_wide_bright entries_barcode_layout_wide_dark entries_barcode_layout_wide_bw entries_barcode_layout_wide_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_LAYOUT_WIDE_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_layout_wide_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_COMPACT_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_WIDE_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_WIDE_CROP" ] && \
           [ "${entries_barcode_layout_wide_bright:-0}" -ge 38000 ] && \
           [ "${entries_barcode_layout_wide_bright:-0}" -le 55000 ] && \
           [ "${entries_barcode_layout_wide_dark:-0}" -ge 17000 ] && \
           [ "${entries_barcode_layout_wide_bw:-0}" -ge 238 ] && [ "${entries_barcode_layout_wide_bw:-0}" -le 280 ] && \
           [ "${entries_barcode_layout_wide_bh:-0}" -ge 238 ] && [ "${entries_barcode_layout_wide_bh:-0}" -le 280 ]; then
            entries_barcode_layout_wide_captured=yes
        fi
        for _ in $(seq 1 16); do
            if grep -q 'barcodeMargin=wide' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -qE 'barcodeSize=(medium|small)' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_wide_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_wide_captured=${entries_barcode_layout_wide_captured} wide_bright=${entries_barcode_layout_wide_bright:-0} wide_dark=${entries_barcode_layout_wide_dark:-0} wide_size=${entries_barcode_layout_wide_bw:-0}x${entries_barcode_layout_wide_bh:-0} wide_pixels=${entries_barcode_layout_wide_pixels:-0} wide_cfg=${entries_barcode_layout_wide_cfg}"
        barcode_save_probe layout-wide QRCode "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_LAYOUT_WIDE_SHOT" "$CLIPBOARD_BARCODE_SAVE_WIDE_SHOT" "$CLIPBOARD_BARCODE_SAVE_WIDE_CROP" \
            "/tmp/xinm-tray-clipboard-barcode-save-layout-wide-restored.png" "" "" 350 278 390 310

        # Leaving BarcodePage and reopening it must retain Wide/Large.
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_WIDE_REOPENED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_wide_persisted_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_WIDE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_WIDE_REOPENED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_none_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if ! grep -qE 'barcodeSize=(medium|small)' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -qE 'barcodeMargin=(compact|wide)' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_restored_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_wide_persisted_pixels=${entries_barcode_layout_wide_persisted_pixels:-999999} layout_restored_pixels=${entries_barcode_layout_restored_pixels:-999999} layout_restored_cfg=${entries_barcode_layout_restored_cfg}"

        # r48: custom foreground/background colours via the "Custom colors..."
        # row at the bottom of the type/colour menu. Open the inline editor,
        # prove Escape closes only the editor, reopen it, reject an invalid
        # entry without touching config, then enter #FDE68A/#1E1B4B, Swap to
        # foreground=#1E1B4B/background=#FDE68A, Apply, check exact pixel
        # counts + lowercase config keys + saved PNG palette, prove the pair
        # survives leaving/reopening BarcodePage, and restore Classic.
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_BARCODE_CUSTOM_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_custom_overlay_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_CUSTOM_CROP" ] && [ "${entries_barcode_custom_overlay_pixels:-0}" -ge 5000 ]; then
            entries_barcode_custom_captured=yes
        fi
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 0.9
        import -window root "$CLIPBOARD_BARCODE_CUSTOM_ESCAPED" 2>>/tmp/xinm-import.log || true
        entries_barcode_custom_escaped_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_ESCAPED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")

        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool mousemove "$entries_barcode_custom_fg_x" "$entries_barcode_custom_fg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool type --delay 60 'red' 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_barcode_custom_apply_x" "$entries_barcode_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.6
        import -window root "$CLIPBOARD_BARCODE_CUSTOM_INVALID_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_CUSTOM_INVALID_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_INVALID_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_custom_invalid_pixels=$(diff_region "$CLIPBOARD_BARCODE_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_custom_invalid_baseline_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if ! grep -qE 'barcodeForegroundColor=(red|#(1e1b4b|fde68a|1E1B4B|FDE68A))' "$CONFIG_FILE" 2>/dev/null && \
           ! grep -qE 'barcodeBackgroundColor=(red|#(1e1b4b|fde68a|1E1B4B|FDE68A))' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_custom_invalid_cfg=yes
        fi

        xdotool mousemove "$entries_barcode_custom_fg_x" "$entries_barcode_custom_fg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool type --delay 60 '#FDE68A' 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_barcode_custom_bg_x" "$entries_barcode_custom_bg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool type --delay 60 '#1E1B4B' 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_barcode_custom_swap_x" "$entries_barcode_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        import -window root "$CLIPBOARD_BARCODE_CUSTOM_SWAPPED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_CUSTOM_SWAPPED_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_SWAPPED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_custom_swapped_pixels=$(diff_region "$CLIPBOARD_BARCODE_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_SWAPPED_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_custom_apply_x" "$entries_barcode_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_CUSTOM_APPLIED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_CUSTOM_APPLIED_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_APPLIED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_custom_applied_pixels=$(diff_region "$CLIPBOARD_BARCODE_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_APPLIED_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        read -r entries_barcode_custom_indigo entries_barcode_custom_amber <<<"$(clipboard_barcode_rgb_counts "$CLIPBOARD_BARCODE_CUSTOM_APPLIED_CROP" "#1E1B4B" "#FDE68A")"
        for _ in $(seq 1 16); do
            if grep -q 'barcodeForegroundColor=#1e1b4b' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeBackgroundColor=#fde68a' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_custom_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_custom_editor=open_pixels=${entries_barcode_custom_overlay_pixels:-0} captured=${entries_barcode_custom_captured} escaped_pixels=${entries_barcode_custom_escaped_pixels:-999999} invalid_pixels=${entries_barcode_custom_invalid_pixels:-0} invalid_baseline_pixels=${entries_barcode_custom_invalid_baseline_pixels:-0} invalid_cfg=${entries_barcode_custom_invalid_cfg} swapped_pixels=${entries_barcode_custom_swapped_pixels:-0}"
        echo "entries_shortcut_clipboard_barcode_custom_colors=captured=${entries_barcode_custom_captured} indigo=${entries_barcode_custom_indigo:-0} amber=${entries_barcode_custom_amber:-0} applied_pixels=${entries_barcode_custom_applied_pixels:-0} cfg=${entries_barcode_custom_cfg}"
        barcode_save_probe custom QRCode "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_CUSTOM_APPLIED_SHOT" "$CLIPBOARD_BARCODE_SAVE_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_SAVE_CUSTOM_CROP" \
            "$CLIPBOARD_BARCODE_SAVE_CUSTOM_RESTORED" "#1E1B4B" "#FDE68A"

        # Custom colours must survive leaving and reopening BarcodePage, then
        # Classic restores the original QR baseline and clears the custom keys.
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_CUSTOM_REOPENED" 2>>/tmp/xinm-import.log || true
        entries_barcode_custom_persisted_pixels=$(diff_region "$CLIPBOARD_BARCODE_CUSTOM_APPLIED_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_REOPENED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_classic_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_CUSTOM_CLASSIC_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_custom_classic_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_CUSTOM_CLASSIC_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if ! grep -q 'barcodeForegroundColor=#1e1b4b' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -q 'barcodeForegroundColor=#FFFFFF' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -q 'barcodeBackgroundColor=#fde68a' "$CONFIG_FILE" 2>/dev/null && \
               ! grep -q 'barcodeBackgroundColor=#000000' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_custom_restored_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_custom_persist=persisted_pixels=${entries_barcode_custom_persisted_pixels:-999999} classic_pixels=${entries_barcode_custom_classic_pixels:-999999} restored_cfg=${entries_barcode_custom_restored_cfg}"

        # r49: arbitrary custom layout height/margin via the "Custom layout..."
        # row at the bottom of the layout menu. Open the card, prove Escape
        # closes only the card, reopen and press Cancel without changing
        # config, reject invalid height (40) and invalid margin (99), then
        # apply 208 px height + 20 px margin, check config + rendered 185x185
        # QR, save a 392x208 PNG, prove the layout survives leaving/reopening
        # BarcodePage, and restore Large + None pixel-identically.
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_overlay_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_layout_custom_open_preview_light=$(icon_light_pixels "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" \
            "$(( entries_popup_x + entries_popup_w * 64 / 444 ))" "$(( entries_popup_y + entries_popup_h * 239 / 444 ))" \
            "$(( entries_popup_x + entries_popup_w * 240 / 444 ))" "$(( entries_popup_y + entries_popup_h * 371 / 444 ))")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_CROP" ] && [ "${entries_barcode_layout_custom_overlay_pixels:-0}" -ge 5000 ]; then
            entries_barcode_layout_custom_captured=yes
        fi
        # r51: drag both preview grips before Escape (height 360 -> 302,
        # margin 0 -> 29). Escape must discard the dirty draft, close only
        # the card and leave config untouched.
        xdotool mousemove "$entries_barcode_layout_custom_height_handle_x" "$entries_barcode_layout_custom_height_handle_y" 2>>"$XDOTOOL_LOG" || true
        xdotool mousedown 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$entries_barcode_layout_custom_height_handle_x" "$(( entries_barcode_layout_custom_height_handle_y - entries_barcode_layout_custom_drag_delta_y / 2 ))" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$entries_barcode_layout_custom_height_handle_x" "$(( entries_barcode_layout_custom_height_handle_y - entries_barcode_layout_custom_drag_delta_y ))" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mouseup 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool mousemove "$entries_barcode_layout_custom_margin_handle_x" "$entries_barcode_layout_custom_margin_handle_y" 2>>"$XDOTOOL_LOG" || true
        xdotool mousedown 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$(( entries_barcode_layout_custom_margin_handle_x - entries_barcode_layout_custom_drag_delta_x / 2 ))" "$entries_barcode_layout_custom_margin_handle_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$(( entries_barcode_layout_custom_margin_handle_x - entries_barcode_layout_custom_drag_delta_x ))" "$entries_barcode_layout_custom_margin_handle_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mouseup 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 0.9
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_ESCAPED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_custom_escaped_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_ESCAPED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_escaped_cfg=yes
        fi

        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool mousemove "$entries_barcode_layout_custom_cancel_x" "$entries_barcode_layout_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.9
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_CANCELLED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_custom_cancelled_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_CANCELLED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_cancelled_cfg=yes
        fi

        # r51: real pointer drags on both grips, then Apply. Height 360->302
        # and margin 0->29 are computed through the preview scale (168/432
        # and 124/360 -> 0.344444). Config must stay untouched while dragging
        # and only change to custom/302/29 after Apply; Large + None then
        # restore the QR baseline and clean all custom keys.
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool mousemove "$entries_barcode_layout_custom_height_handle_x" "$entries_barcode_layout_custom_height_handle_y" 2>>"$XDOTOOL_LOG" || true
        xdotool mousedown 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$entries_barcode_layout_custom_height_handle_x" "$(( entries_barcode_layout_custom_height_handle_y - entries_barcode_layout_custom_drag_delta_y / 2 ))" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$entries_barcode_layout_custom_height_handle_x" "$(( entries_barcode_layout_custom_height_handle_y - entries_barcode_layout_custom_drag_delta_y ))" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mouseup 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool mousemove "$entries_barcode_layout_custom_margin_handle_x" "$entries_barcode_layout_custom_margin_handle_y" 2>>"$XDOTOOL_LOG" || true
        xdotool mousedown 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$(( entries_barcode_layout_custom_margin_handle_x - entries_barcode_layout_custom_drag_delta_x / 2 ))" "$entries_barcode_layout_custom_margin_handle_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mousemove "$(( entries_barcode_layout_custom_margin_handle_x - entries_barcode_layout_custom_drag_delta_x ))" "$entries_barcode_layout_custom_margin_handle_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.15
        xdotool mouseup 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_drag_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_CROP" ] && [ "${entries_barcode_layout_custom_drag_pixels:-0}" -ge 2500 ]; then
            entries_barcode_layout_custom_drag_captured=yes
        fi
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_drag_cfg_before=yes
        fi
        xdotool mousemove "$entries_barcode_layout_custom_apply_x" "$entries_barcode_layout_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_APPLIED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_APPLIED_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_APPLIED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_drag_applied_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_APPLIED_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if grep -q 'barcodeSize=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeMargin=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomHeight=302' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomMargin=29' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_drag_applied_cfg=yes
                break
            fi
            sleep 0.25
        done
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_large_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.1
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_none_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_custom_drag_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_DRAG_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_drag_restored_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_custom_drag=height=302 margin=29 escaped_cfg=${entries_barcode_layout_custom_escaped_cfg} captured=${entries_barcode_layout_custom_drag_captured} pixels=${entries_barcode_layout_custom_drag_pixels:-0} cfg_before=${entries_barcode_layout_custom_drag_cfg_before} applied_pixels=${entries_barcode_layout_custom_drag_applied_pixels:-0} applied_cfg=${entries_barcode_layout_custom_drag_applied_cfg} restored_pixels=${entries_barcode_layout_custom_drag_restored_pixels:-999999} restored_cfg=${entries_barcode_layout_custom_drag_restored_cfg}"

        # r52: keyboard operation of the two grips. Opening the card focuses
        # the Max height field; Tab twice lands on the height grip (Tab order:
        # height field, margin field, height grip, margin grip, Cancel, Apply).
        # Up/Down nudge by 1 px and Shift by 10 px: 360 -> 359 -> 358 -> 348
        # -> 349. Tab then focuses the margin grip; Left/Right match the drag
        # direction (left grows margin) and Shift steps 10 px: 0 -> 1 -> 2 ->
        # 12 -> 11. Keep the pointer away from the card when capturing so the
        # screenshot shows the keyboard focus ring, not hover. Config must stay
        # untouched until Apply writes custom/349/11; Large + None restore the
        # baseline pixels and remove every custom key.
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key Tab 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Tab 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Up 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key Up 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool keydown shift 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key Up 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool keyup shift 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Down 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Tab 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Left 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key Left 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool keydown shift 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key Left 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool keyup shift 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Right 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_keys_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_CROP" ] && [ "${entries_barcode_layout_custom_keys_pixels:-0}" -ge 600 ]; then
            entries_barcode_layout_custom_keys_captured=yes
        fi
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_keys_cfg_before=yes
        fi
        xdotool mousemove "$entries_barcode_layout_custom_apply_x" "$entries_barcode_layout_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_APPLIED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_APPLIED_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_APPLIED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_keys_applied_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_APPLIED_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if grep -q 'barcodeSize=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeMargin=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomHeight=349' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomMargin=11' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_keys_applied_cfg=yes
                break
            fi
            sleep 0.25
        done
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_large_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.1
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_none_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_custom_keys_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_KEYS_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_keys_restored_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_custom_keys=height=349 margin=11 tab_focus=yes cfg_before=${entries_barcode_layout_custom_keys_cfg_before} captured=${entries_barcode_layout_custom_keys_captured} pixels=${entries_barcode_layout_custom_keys_pixels:-0} applied_pixels=${entries_barcode_layout_custom_keys_applied_pixels:-0} applied_cfg=${entries_barcode_layout_custom_keys_applied_cfg} restored_pixels=${entries_barcode_layout_custom_keys_restored_pixels:-999999} restored_cfg=${entries_barcode_layout_custom_keys_restored_cfg}"

        # r53: coarse keyboard jumps on the grips. PageUp raises the numeric
        # value by 10 px and PageDown lowers it by 10 px; Home/End jump to the
        # lower/upper bound. From 360/0 the keyboard-only sequence is: height
        # PageDown 350, Home 64, PageUp 74, End 360, PageDown 350; Tab; margin
        # Home 0, PageUp 10, End 48, PageDown 38. Keep the pointer away from
        # the card so the screenshot shows the keyboard focus ring. Config
        # must stay untouched until Apply writes custom/350/38; Large + None
        # restore the baseline pixels and remove every custom key.
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key Tab 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Tab 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Page_Down 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key Home 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key Page_Up 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key End 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key Page_Down 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Tab 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Home 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key Page_Up 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key End 2>>"$XDOTOOL_LOG" || true
        sleep 0.25
        xdotool key Page_Down 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_jumps_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -s "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_CROP" ] && [ "${entries_barcode_layout_custom_jumps_pixels:-0}" -ge 600 ]; then
            entries_barcode_layout_custom_jumps_captured=yes
        fi
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_jumps_cfg_before=yes
        fi
        xdotool mousemove "$entries_barcode_layout_custom_apply_x" "$entries_barcode_layout_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_APPLIED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_APPLIED_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_APPLIED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_jumps_applied_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_APPLIED_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if grep -q 'barcodeSize=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeMargin=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomHeight=350' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomMargin=38' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_jumps_applied_cfg=yes
                break
            fi
            sleep 0.25
        done
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_large_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.1
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_none_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_custom_jumps_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_JUMPS_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_jumps_restored_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_custom_jumps=height=350 margin=38 jump_keys=Home,PageUp,PageDown,End cfg_before=${entries_barcode_layout_custom_jumps_cfg_before} captured=${entries_barcode_layout_custom_jumps_captured} pixels=${entries_barcode_layout_custom_jumps_pixels:-0} applied_pixels=${entries_barcode_layout_custom_jumps_applied_pixels:-0} applied_cfg=${entries_barcode_layout_custom_jumps_applied_cfg} restored_pixels=${entries_barcode_layout_custom_jumps_restored_pixels:-999999} restored_cfg=${entries_barcode_layout_custom_jumps_restored_cfg}"

        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_menu_custom_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool mousemove "$entries_barcode_layout_custom_height_x" "$entries_barcode_layout_custom_height_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool type --delay 60 '40' 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_LIVE_INVALID_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_LIVE_INVALID_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_LIVE_INVALID_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_live_invalid_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_LIVE_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_layout_custom_live_invalid_red=$(clipboard_barcode_card_red_pixels "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_LIVE_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_layout_custom_apply_x" "$entries_barcode_layout_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_invalid_red=$(clipboard_barcode_card_red_pixels "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_layout_custom_invalid_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_layout_custom_invalid_open_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_invalid_cfg=yes
        fi

        xdotool mousemove "$entries_barcode_layout_custom_height_x" "$entries_barcode_layout_custom_height_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool type --delay 60 '208' 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_barcode_layout_custom_margin_x" "$entries_barcode_layout_custom_margin_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool type --delay 60 '99' 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_barcode_layout_custom_apply_x" "$entries_barcode_layout_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_MARGIN_INVALID_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_MARGIN_INVALID_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_MARGIN_INVALID_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_margin_invalid_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_INVALID_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_MARGIN_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_layout_custom_margin_open_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_MARGIN_INVALID_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_margin_invalid_cfg=yes
        fi

        xdotool mousemove "$entries_barcode_layout_custom_margin_x" "$entries_barcode_layout_custom_margin_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key ctrl+a 2>>"$XDOTOOL_LOG" || true
        xdotool type --delay 60 '20' 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_PREVIEW_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_PREVIEW_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_PREVIEW_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_layout_custom_preview_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_PREVIEW_SHOT" \
            "$(( entries_popup_x + entries_popup_w * 55 / 444 ))" "$(( entries_popup_y + entries_popup_h * 232 / 444 ))" \
            "$(( entries_popup_w * 195 / 444 ))" "$(( entries_popup_h * 145 / 444 ))")
        entries_barcode_layout_custom_preview_light=$(icon_light_pixels "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_PREVIEW_SHOT" \
            "$(( entries_popup_x + entries_popup_w * 64 / 444 ))" "$(( entries_popup_y + entries_popup_h * 239 / 444 ))" \
            "$(( entries_popup_x + entries_popup_w * 240 / 444 ))" "$(( entries_popup_y + entries_popup_h * 371 / 444 ))")
        if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
            entries_barcode_layout_custom_preview_cfg=yes
        fi
        xdotool mousemove "$entries_barcode_layout_custom_apply_x" "$entries_barcode_layout_custom_button_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_layout_custom_bright entries_barcode_layout_custom_dark entries_barcode_layout_custom_bw entries_barcode_layout_custom_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_layout_custom_applied_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if grep -q 'barcodeSize=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeMargin=custom' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomHeight=208' "$CONFIG_FILE" 2>/dev/null && \
               grep -q 'barcodeCustomMargin=20' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_custom_editor=open_pixels=${entries_barcode_layout_custom_overlay_pixels:-0} captured=${entries_barcode_layout_custom_captured} escaped_pixels=${entries_barcode_layout_custom_escaped_pixels:-999999} cancelled_pixels=${entries_barcode_layout_custom_cancelled_pixels:-999999} cancelled_cfg=${entries_barcode_layout_custom_cancelled_cfg:-no} invalid_pixels=${entries_barcode_layout_custom_invalid_pixels:-0} invalid_open_pixels=${entries_barcode_layout_custom_invalid_open_pixels:-0} invalid_cfg=${entries_barcode_layout_custom_invalid_cfg:-no} margin_invalid_pixels=${entries_barcode_layout_custom_margin_invalid_pixels:-0} margin_open_pixels=${entries_barcode_layout_custom_margin_open_pixels:-0} margin_invalid_cfg=${entries_barcode_layout_custom_margin_invalid_cfg:-no}"
        echo "entries_shortcut_clipboard_barcode_layout_custom_live=open_preview_light=${entries_barcode_layout_custom_open_preview_light:-0} live_invalid_pixels=${entries_barcode_layout_custom_live_invalid_pixels:-0} live_red=${entries_barcode_layout_custom_live_invalid_red:-0} invalid_red=${entries_barcode_layout_custom_invalid_red:-0} preview_pixels=${entries_barcode_layout_custom_preview_pixels:-0} preview_light=${entries_barcode_layout_custom_preview_light:-0} preview_cfg=${entries_barcode_layout_custom_preview_cfg:-no}"
        echo "entries_shortcut_clipboard_barcode_layout_custom_applied=captured=${entries_barcode_layout_custom_captured} bright=${entries_barcode_layout_custom_bright:-0} dark=${entries_barcode_layout_custom_dark:-0} size=${entries_barcode_layout_custom_bw:-0}x${entries_barcode_layout_custom_bh:-0} pixels=${entries_barcode_layout_custom_applied_pixels:-0} cfg=${entries_barcode_layout_custom_cfg:-no}"
        barcode_save_probe layout-custom QRCode "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_SHOT" "$CLIPBOARD_BARCODE_SAVE_LAYOUT_CUSTOM_SHOT" "$CLIPBOARD_BARCODE_SAVE_LAYOUT_CUSTOM_CROP" \
            "$CLIPBOARD_BARCODE_SAVE_LAYOUT_CUSTOM_RESTORED" "" "" 375 195 410 222

        # Custom layout must survive leaving and reopening BarcodePage, then
        # Large + None restores the original QR baseline and drops custom keys.
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_REOPENED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_custom_persisted_pixels=$(diff_region "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_APPLIED_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_REOPENED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_large_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.1
        xdotool mousemove "$entries_barcode_layout_x" "$entries_barcode_layout_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_layout_menu_x" "$entries_barcode_layout_none_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_layout_custom_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_LAYOUT_CUSTOM_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 16); do
            if ! grep -qE 'barcodeSize=custom|barcodeMargin=custom|barcodeCustomHeight=|barcodeCustomMargin=' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_layout_custom_restored_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_layout_custom_persist=persisted_pixels=${entries_barcode_layout_custom_persisted_pixels:-999999} restored_pixels=${entries_barcode_layout_custom_restored_pixels:-999999} restored_cfg=${entries_barcode_layout_custom_restored_cfg:-no}"

        # Type menu -> Data Matrix must actually render (libdmtx in Prison) and persist in applet config.
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        import -window root "$CLIPBOARD_BARCODE_MENU_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_MENU_SHOT" "$CLIPBOARD_BARCODE_MENU_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_menu_diff=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_MENU_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_dm_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.4
        import -window root "$CLIPBOARD_BARCODE_DATAMATRIX_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_DATAMATRIX_SHOT" "$CLIPBOARD_BARCODE_DATAMATRIX_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_dm_bright entries_barcode_dm_dark entries_barcode_dm_bw entries_barcode_dm_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_DATAMATRIX_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_dm_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_DATAMATRIX_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_config_data=no
        for _ in $(seq 1 12); do
            if grep -q 'barcodeType=DataMatrix' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_config_data=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_menu_pixels=${entries_barcode_menu_diff:-0} datamatrix_bright=${entries_barcode_dm_bright:-0} datamatrix_dark=${entries_barcode_dm_dark:-0} datamatrix_size=${entries_barcode_dm_bw:-0}x${entries_barcode_dm_bh:-0} qr_to_datamatrix_pixels=${entries_barcode_dm_pixels:-0} config_data_matrix=${entries_barcode_config_data}"

        # Escape returns from BarcodePage to the Clipboard list, keeping the popup open.
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_BARCODE_ESCAPED" 2>>/tmp/xinm-import.log || true
        entries_barcode_escaped_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_barcode_escaped_popup_visible=yes ;; esac
        entries_barcode_escaped_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_BARCODE_ESCAPED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_barcode_escape_popup_visible=${entries_barcode_escaped_popup_visible} escape_list_pixels=${entries_barcode_escaped_pixels:-999999}"

        # Reopen BarcodePage: the persisted Data Matrix must be shown without touching the menu.
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        import -window root "$CLIPBOARD_BARCODE_REOPENED" 2>>/tmp/xinm-import.log || true
        entries_barcode_persisted_pixels=$(diff_region "$CLIPBOARD_BARCODE_DATAMATRIX_SHOT" "$CLIPBOARD_BARCODE_REOPENED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_barcode_persisted_pixels=${entries_barcode_persisted_pixels:-999999}"

        # r44: on the reopened persisted Data Matrix page, the header save
        # button must export a DataMatrix-named PNG, show its toast, and clear
        # back to the same page. The following menu open/Escape already
        # returns focus to BarcodePage before the Escape-to-list assertion.
        entries_barcode_save_dm_before=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
        xdotool mousemove "$entries_barcode_save_x" "$entries_barcode_save_y" click 1 2>>"$XDOTOOL_LOG" || true
        entries_barcode_save_dm_name=""
        for _ in $(seq 1 24); do
            entries_barcode_save_dm_after=$(find "$HOME/Pictures" -maxdepth 1 -type f -name 'XinM-barcode-*.png' -printf '%f\n' 2>/dev/null | sort || true)
            entries_barcode_save_dm_name=$(comm -13 <(printf '%s\n' "$entries_barcode_save_dm_before") <(printf '%s\n' "$entries_barcode_save_dm_after") | head -1 || true)
            [ -n "$entries_barcode_save_dm_name" ] && break
            sleep 0.25
        done
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        import -window root "$CLIPBOARD_BARCODE_SAVE_DM_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_SAVE_DM_SHOT" "$CLIPBOARD_BARCODE_SAVE_DM_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_barcode_save_dm_toast_pixels=$(diff_region "$CLIPBOARD_BARCODE_REOPENED" "$CLIPBOARD_BARCODE_SAVE_DM_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        if [ -n "$entries_barcode_save_dm_name" ] && [ -f "$HOME/Pictures/$entries_barcode_save_dm_name" ]; then
            entries_barcode_save_dm_file="$HOME/Pictures/$entries_barcode_save_dm_name"
            entries_barcode_save_dm_captured=yes
            if [[ "$entries_barcode_save_dm_name" =~ ^XinM-barcode-DataMatrix-[0-9]{8}-[0-9]{6}-[0-9]{3}[.]png$ ]]; then
                entries_barcode_save_dm_named=yes
            fi
            entries_barcode_save_dm_meta=$(identify -format '%m %w %h %k' "$entries_barcode_save_dm_file" 2>/dev/null || true)
            read -r entries_barcode_save_dm_fmt entries_barcode_save_dm_bw entries_barcode_save_dm_bh entries_barcode_save_dm_colors <<<"$entries_barcode_save_dm_meta"
            [ "$entries_barcode_save_dm_fmt" = PNG ] && entries_barcode_save_dm_png=yes
            entries_barcode_save_dm_ink=$(convert "$entries_barcode_save_dm_file" -background white -alpha remove -colorspace Gray -threshold 50% -negate -format '%[fx:mean*w*h]' info: 2>/dev/null | awk '{printf "%d", $1+0}')
            rm -f "$entries_barcode_save_dm_file"
        fi
        if [ -z "$entries_barcode_save_dm_name" ] || [ ! -e "$HOME/Pictures/$entries_barcode_save_dm_name" ]; then
            entries_barcode_save_dm_cleaned=yes
        fi
        sleep 3.6
        import -window root "$CLIPBOARD_BARCODE_SAVE_DM_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_save_dm_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_REOPENED" "$CLIPBOARD_BARCODE_SAVE_DM_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_barcode_save_datamatrix_captured=${entries_barcode_save_dm_captured} named=${entries_barcode_save_dm_named} png=${entries_barcode_save_dm_png} size=${entries_barcode_save_dm_bw:-0}x${entries_barcode_save_dm_bh:-0} colors=${entries_barcode_save_dm_colors:-0} ink=${entries_barcode_save_dm_ink:-0} toast_pixels=${entries_barcode_save_dm_toast_pixels:-0} restored_pixels=${entries_barcode_save_dm_restored_pixels:-999999} cleaned=${entries_barcode_save_dm_cleaned}"

        # Open the type menu then close it with Escape: keyboard focus must return to
        # BarcodePage so a second Escape goes back to the Clipboard list.
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_BARCODE_MENU_ESCAPED" 2>>/tmp/xinm-import.log || true
        entries_barcode_menu_escaped_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_barcode_menu_escaped_popup_visible=yes ;; esac
        entries_barcode_menu_escaped_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_BARCODE_MENU_ESCAPED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_barcode_menu_escape_popup_visible=${entries_barcode_menu_escaped_popup_visible} menu_escape_list_pixels=${entries_barcode_menu_escaped_pixels:-999999}"

        # Reopen BarcodePage and restore the default QR Code type.
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$entries_barcode_menu_qr_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$CLIPBOARD_BARCODE_RESTORED" 2>>/tmp/xinm-import.log || true
        entries_barcode_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_RESTORED" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_barcode_restore_config_clean=no
        entries_barcode_more_config_clean=no
        entries_barcode_more_restored_pixels=999999
        for _ in $(seq 1 12); do
            if ! grep -q 'barcodeType=DataMatrix' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_restore_config_clean=yes
                break
            fi
            sleep 0.25
        done

        # 1D barcode fit regression (r28): BarcodePage used to compare the
        # available width with Prison's implicitWidth (2x the unscaled cache)
        # instead of minimumWidth. That hid valid Code 128 / Code 39 symbols
        # behind "There is not enough space to display the QR code"
        # (diagnosed before the fix on build-persist/diag30). On this
        # 32-character r24 row, Aztec and Code 128 must render, persist their
        # type, and differ visibly from the QR baseline; Code 39 is checked
        # on the shorter 25-character r23 row below (its wider module layout
        # legitimately exceeds the page width for the r24 row at 1x).
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$(( entries_popup_y + entries_popup_h * 137 / 444 ))" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.4
        import -window root "$CLIPBOARD_BARCODE_AZTEC_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_AZTEC_SHOT" "$CLIPBOARD_BARCODE_AZTEC_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_aztec_bright entries_barcode_aztec_dark entries_barcode_aztec_bw entries_barcode_aztec_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_AZTEC_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_aztec_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_AZTEC_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 12); do
            if grep -q 'barcodeType=Aztec' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_aztec_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_aztec_bright=${entries_barcode_aztec_bright:-0} dark=${entries_barcode_aztec_dark:-0} size=${entries_barcode_aztec_bw:-0}x${entries_barcode_aztec_bh:-0} pixels=${entries_barcode_aztec_pixels:-0} config=${entries_barcode_aztec_cfg}"
        barcode_save_probe aztec Aztec "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_AZTEC_SHOT" "$CLIPBOARD_BARCODE_SAVE_AZTEC_SHOT" "$CLIPBOARD_BARCODE_SAVE_AZTEC_CROP" \
            "$CLIPBOARD_BARCODE_SAVE_TYPED_RESTORED"

        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$(( entries_popup_y + entries_popup_h * 212 / 444 ))" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.4
        import -window root "$CLIPBOARD_BARCODE_CODE128_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_CODE128_SHOT" "$CLIPBOARD_BARCODE_CODE128_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_code128_bright entries_barcode_code128_dark entries_barcode_code128_bw entries_barcode_code128_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_CODE128_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_code128_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_CODE128_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 12); do
            if grep -q 'barcodeType=Code128' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_code128_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_code128_bright=${entries_barcode_code128_bright:-0} dark=${entries_barcode_code128_dark:-0} size=${entries_barcode_code128_bw:-0}x${entries_barcode_code128_bh:-0} pixels=${entries_barcode_code128_pixels:-0} config=${entries_barcode_code128_cfg}"
        barcode_save_probe code128 Code128 "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_CODE128_SHOT" "$CLIPBOARD_BARCODE_SAVE_CODE128_SHOT" "$CLIPBOARD_BARCODE_SAVE_CODE128_CROP" \
            "$CLIPBOARD_BARCODE_SAVE_TYPED_RESTORED"

        # PDF417 via ZXing-cpp in Prison (r41): the r24 row carries 32 ASCII
        # characters, which PDF417 can encode. It must render an actual
        # symbol, differ from the QR baseline, and persist barcodeType=PDF417;
        # the shared restore-to-QR step below then clears it again.
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$(( entries_popup_y + entries_popup_h * 237 / 444 ))" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.4
        import -window root "$CLIPBOARD_BARCODE_PDF417_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_PDF417_SHOT" "$CLIPBOARD_BARCODE_PDF417_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_pdf417_bright entries_barcode_pdf417_dark entries_barcode_pdf417_bw entries_barcode_pdf417_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_PDF417_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_pdf417_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" "$CLIPBOARD_BARCODE_PDF417_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 12); do
            if grep -q 'barcodeType=PDF417' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_pdf417_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_pdf417_bright=${entries_barcode_pdf417_bright:-0} dark=${entries_barcode_pdf417_dark:-0} size=${entries_barcode_pdf417_bw:-0}x${entries_barcode_pdf417_bh:-0} pixels=${entries_barcode_pdf417_pixels:-0} config=${entries_barcode_pdf417_cfg}"
        barcode_save_probe pdf417 PDF417 "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_PDF417_SHOT" "$CLIPBOARD_BARCODE_SAVE_PDF417_SHOT" "$CLIPBOARD_BARCODE_SAVE_PDF417_CROP" \
            "$CLIPBOARD_BARCODE_SAVE_TYPED_RESTORED"

        # Return to the default QR Code and verify the popup is pixel-identical
        # to the pre-switch baseline and no non-QR barcodeType remains.
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$(( entries_popup_y + entries_popup_h * 87 / 444 ))" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root /tmp/xinm-tray-clipboard-barcode-after-types.png 2>>/tmp/xinm-import.log || true
        entries_barcode_more_restored_pixels=$(diff_region "$CLIPBOARD_BARCODE_SHOT" /tmp/xinm-tray-clipboard-barcode-after-types.png \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 12); do
            entries_barcode_type_val=$(grep -o 'barcodeType=[A-Za-z0-9]*' "$CONFIG_FILE" 2>/dev/null | tail -1 || true)
            if [ -z "$entries_barcode_type_val" ] || [ "$entries_barcode_type_val" = "barcodeType=QRCode" ]; then
                entries_barcode_more_config_clean=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_more_restored_pixels=${entries_barcode_more_restored_pixels:-999999} config_clean=${entries_barcode_more_config_clean}"
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_BARCODE_RESTORED_LIST" 2>>/tmp/xinm-import.log || true
        entries_barcode_restore_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_barcode_restore_popup_visible=yes ;; esac
        echo "entries_shortcut_clipboard_barcode_restored_pixels=${entries_barcode_restored_pixels:-999999} config_clean=${entries_barcode_restore_config_clean} popup_visible=${entries_barcode_restore_popup_visible}"

        # Code 39 on row 2 (25-character r23 marker): its minimum width fits
        # the page at 1x, unlike the 32-character r24 row above. Open
        # BarcodePage from row 2's QR button, compare Code 39 against that
        # row's own QR baseline, persist Code 39, then restore QR and return
        # to the list with the popup still open.
        entries_barcode_code39_qr=/tmp/xinm-tray-clipboard-barcode-row2-qr.png
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row2_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.7
        xdotool mousemove "$entries_tool_qr_x" "$entries_tool_row2_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        import -window root "$entries_barcode_code39_qr" 2>>/tmp/xinm-import.log || true
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$(( entries_popup_y + entries_popup_h * 162 / 444 ))" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.4
        import -window root "$CLIPBOARD_BARCODE_CODE39_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_BARCODE_CODE39_SHOT" "$CLIPBOARD_BARCODE_CODE39_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        read -r entries_barcode_code39_bright entries_barcode_code39_dark entries_barcode_code39_bw entries_barcode_code39_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_CODE39_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_barcode_code39_pixels=$(diff_region "$entries_barcode_code39_qr" "$CLIPBOARD_BARCODE_CODE39_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        for _ in $(seq 1 12); do
            if grep -q 'barcodeType=Code39' "$CONFIG_FILE" 2>/dev/null; then
                entries_barcode_code39_cfg=yes
                break
            fi
            sleep 0.25
        done
        echo "entries_shortcut_clipboard_barcode_code39_bright=${entries_barcode_code39_bright:-0} dark=${entries_barcode_code39_dark:-0} size=${entries_barcode_code39_bw:-0}x${entries_barcode_code39_bh:-0} pixels=${entries_barcode_code39_pixels:-0} config=${entries_barcode_code39_cfg}"
        barcode_save_probe code39 Code39 "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h" \
            "$CLIPBOARD_BARCODE_CODE39_SHOT" "$CLIPBOARD_BARCODE_SAVE_CODE39_SHOT" "$CLIPBOARD_BARCODE_SAVE_CODE39_CROP" \
            "$CLIPBOARD_BARCODE_SAVE_TYPED_RESTORED"
        xdotool mousemove "$entries_barcode_cfg_x" "$entries_barcode_cfg_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_barcode_menu_x" "$(( entries_popup_y + entries_popup_h * 87 / 444 ))" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.3
        for _ in $(seq 1 12); do
            entries_barcode_type_val=$(grep -o 'barcodeType=[A-Za-z0-9]*' "$CONFIG_FILE" 2>/dev/null | tail -1 || true)
            if [ -z "$entries_barcode_type_val" ] || [ "$entries_barcode_type_val" = "barcodeType=QRCode" ]; then
                entries_barcode_code39_config_clean=yes
                break
            fi
            sleep 0.25
        done
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_barcode_code39_popup_visible=yes ;; esac
        echo "entries_shortcut_clipboard_barcode_code39_config_clean=${entries_barcode_code39_config_clean} popup_visible=${entries_barcode_code39_popup_visible}"

        # EditPage row 1: append a draft and press Escape -> discard, list restored.
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_tool_edit_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        entries_edit_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_popup_visible=yes ;; esac
        entries_edit_history_before=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        xdotool type --delay 50 ' discard' 2>>"$XDOTOOL_LOG" || true
        sleep 0.6
        import -window root "$CLIPBOARD_EDIT_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_EDIT_SHOT" "$CLIPBOARD_EDIT_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_edit_open_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_SHOT" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        # The Save/Cancel button strip at the popup bottom is empty on the list,
        # so it proves the EditPage itself opened even when row selection already
        # changed the list pixels above. The title bar remains visible there.
        entries_edit_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_SHOT" \
            "$(( entries_popup_x + entries_popup_w * 280 / 444 ))" \
            "$(( entries_popup_y + entries_popup_h * 388 / 444 ))" \
            "$(( entries_popup_w * 164 / 444 ))" \
            "$(( entries_popup_h * 56 / 444 ))")
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.0
        import -window root "$CLIPBOARD_EDIT_ESCAPED" 2>>/tmp/xinm-import.log || true
        entries_edit_escape_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_escape_popup_visible=yes ;; esac
        read -r entries_edit_escape_bands _ <<<"$(clipboard_list_bands "$CLIPBOARD_EDIT_ESCAPED" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_edit_history_after_escape=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_contents_after_escape=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        entries_edit_escape_order_kept=no
        if [[ "$entries_edit_history_after_escape" == *"$entries_clipboard_filter_marker"* && \
              "$entries_edit_history_after_escape" == *"$entries_clipboard_marker"* && \
              "$entries_edit_history_after_escape" != *"discard"* && \
              "$entries_edit_contents_after_escape" == *"$entries_clipboard_filter_marker"* ]]; then
            entries_edit_escape_order_kept=yes
        fi
        echo "entries_shortcut_clipboard_edit_pixels=${entries_edit_open_pixels:-0} buttons_pixels=${entries_edit_buttons_pixels:-0} popup_visible=${entries_edit_popup_visible} escape_popup_visible=${entries_edit_escape_popup_visible} escape_bands=${entries_edit_escape_bands:-0} escape_kept=${entries_edit_escape_order_kept}"

        # EditPage row 2: append ' edited', click Save at y=415 -> row saved and moved to top.
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row2_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_tool_edit_x" "$entries_tool_row2_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        xdotool type --delay 50 ' edited' 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        xdotool mousemove "$entries_edit_save_x" "$entries_edit_save_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.5
        import -window root "$CLIPBOARD_EDIT_SAVED_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_EDIT_SAVED_SHOT" "$CLIPBOARD_EDIT_SAVED_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        entries_edit_save_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_save_popup_visible=yes ;; esac
        read -r entries_edit_save_bands entries_edit_save_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_EDIT_SAVED_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_edit_save_text_ink=$(clipboard_selected_row_ink "$CLIPBOARD_EDIT_SAVED_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_edit_save_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_save_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        entries_saved_pair="'${entries_expected_edited}', '${entries_clipboard_filter_marker}'"
        entries_edit_save_order=no
        if [[ "$entries_edit_save_history" == *"$entries_saved_pair"* ]]; then
            entries_edit_save_order=yes
        fi
        echo "entries_shortcut_clipboard_edit_save_popup_visible=${entries_edit_save_popup_visible} bands=${entries_edit_save_bands:-0} top_width=${entries_edit_save_top_w:-0} text_ink=${entries_edit_save_text_ink:-0} order=${entries_edit_save_order} history=${entries_edit_save_history:-none} contents=${entries_edit_save_contents:-none}"

        # EditPage row 1 again: append ' nope' and click Cancel -> list restored, no change.
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_tool_edit_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        xdotool type --delay 50 ' nope' 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        import -window root "$CLIPBOARD_EDIT_CANCEL_DRAFT" 2>>/tmp/xinm-import.log || true
        entries_edit_cancel_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_CANCEL_DRAFT" \
            "$(( entries_popup_x + entries_popup_w * 280 / 444 ))" \
            "$(( entries_popup_y + entries_popup_h * 388 / 444 ))" \
            "$(( entries_popup_w * 164 / 444 ))" \
            "$(( entries_popup_h * 56 / 444 ))")
        xdotool mousemove "$entries_edit_cancel_x" "$entries_edit_cancel_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        import -window root "$CLIPBOARD_EDIT_CANCELLED" 2>>/tmp/xinm-import.log || true
        entries_edit_cancel_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_cancel_popup_visible=yes ;; esac
        read -r entries_edit_cancel_bands _ <<<"$(clipboard_list_bands "$CLIPBOARD_EDIT_CANCELLED" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_edit_cancel_text_ink=$(clipboard_selected_row_ink "$CLIPBOARD_EDIT_CANCELLED" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        entries_edit_cancel_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_cancel_clean=no
        if [[ "$entries_edit_cancel_history" == *"$entries_expected_edited"* && \
              "$entries_edit_cancel_history" == *"$entries_clipboard_filter_marker"* && \
              "$entries_edit_cancel_history" != *"nope"* ]]; then
            entries_edit_cancel_clean=yes
        fi
        echo "entries_shortcut_clipboard_edit_cancel_popup_visible=${entries_edit_cancel_popup_visible} buttons_pixels=${entries_edit_cancel_buttons_pixels:-0} bands=${entries_edit_cancel_bands:-0} text_ink=${entries_edit_cancel_text_ink:-0} clean=${entries_edit_cancel_clean}"

        # EditPage empty guard: clearing row 1 and clicking Save (or pressing
        # Return) must keep the EditPage open, leave the two real history
        # entries in place, and never write an empty/whitespace-only row or
        # clear the clipboard. Escape then returns to the list with its text
        # visible on the selected row.
        entries_edit_empty_history_before=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_empty_contents_before=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove "$entries_tool_edit_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        xdotool key --clearmodifiers ctrl+a 2>>"$XDOTOOL_LOG" || true
        sleep 0.2
        xdotool key --clearmodifiers BackSpace 2>>"$XDOTOOL_LOG" || true
        sleep 0.6
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        import -window root "$CLIPBOARD_EDIT_EMPTY_SHOT" 2>>/tmp/xinm-import.log || true
        crop_region "$CLIPBOARD_EDIT_EMPTY_SHOT" "$CLIPBOARD_EDIT_EMPTY_CROP" \
            "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
        xdotool mousemove "$entries_edit_save_x" "$entries_edit_save_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        import -window root "$CLIPBOARD_EDIT_EMPTY_SAVED" 2>>/tmp/xinm-import.log || true
        entries_edit_empty_save_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_empty_save_popup_visible=yes ;; esac
        entries_edit_empty_save_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_EMPTY_SAVED" \
            "$(( entries_popup_x + entries_popup_w * 280 / 444 ))" \
            "$(( entries_popup_y + entries_popup_h * 388 / 444 ))" \
            "$(( entries_popup_w * 164 / 444 ))" \
            "$(( entries_popup_h * 56 / 444 ))")
        entries_edit_empty_save_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_empty_save_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        entries_edit_empty_save_clean=no
        if [[ "$entries_edit_empty_save_history" == "$entries_edit_empty_history_before" && \
              "$entries_edit_empty_save_contents" == "$entries_edit_empty_contents_before" && \
              "$entries_edit_empty_save_history" != *"''"* ]]; then
            entries_edit_empty_save_clean=yes
        fi
        echo "entries_shortcut_clipboard_edit_empty_save popup_visible=${entries_edit_empty_save_popup_visible} buttons_pixels=${entries_edit_empty_save_buttons_pixels:-0} clean=${entries_edit_empty_save_clean} history=${entries_edit_empty_save_history:-none}"
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key --clearmodifiers Return 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        import -window root "$CLIPBOARD_EDIT_EMPTY_RETURN" 2>>/tmp/xinm-import.log || true
        entries_edit_empty_return_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_empty_return_popup_visible=yes ;; esac
        entries_edit_empty_return_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_EMPTY_RETURN" \
            "$(( entries_popup_x + entries_popup_w * 280 / 444 ))" \
            "$(( entries_popup_y + entries_popup_h * 388 / 444 ))" \
            "$(( entries_popup_w * 164 / 444 ))" \
            "$(( entries_popup_h * 56 / 444 ))")
        entries_edit_empty_return_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_empty_return_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        entries_edit_empty_return_clean=no
        if [[ "$entries_edit_empty_return_history" == "$entries_edit_empty_history_before" && \
              "$entries_edit_empty_return_contents" == "$entries_edit_empty_contents_before" && \
              "$entries_edit_empty_return_history" != *"''"* ]]; then
            entries_edit_empty_return_clean=yes
        fi
        # Whitespace-only drafts are blank rows too: type spaces and click Save.
        xdotool type --delay 50 '   ' 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool mousemove "$entries_edit_save_x" "$entries_edit_save_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        import -window root "$CLIPBOARD_EDIT_EMPTY_WS" 2>>/tmp/xinm-import.log || true
        entries_edit_empty_ws_save_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_empty_ws_save_popup_visible=yes ;; esac
        entries_edit_empty_ws_save_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_EMPTY_WS" \
            "$(( entries_popup_x + entries_popup_w * 280 / 444 ))" \
            "$(( entries_popup_y + entries_popup_h * 388 / 444 ))" \
            "$(( entries_popup_w * 164 / 444 ))" \
            "$(( entries_popup_h * 56 / 444 ))")
        entries_edit_empty_ws_save_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_empty_ws_save_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        entries_edit_empty_ws_save_clean=no
        if [[ "$entries_edit_empty_ws_save_history" == "$entries_edit_empty_history_before" && \
              "$entries_edit_empty_ws_save_contents" == "$entries_edit_empty_contents_before" && \
              "$entries_edit_empty_ws_save_history" != *"''"* ]]; then
            entries_edit_empty_ws_save_clean=yes
        fi
        echo "entries_shortcut_clipboard_edit_empty_ws_save popup_visible=${entries_edit_empty_ws_save_popup_visible} buttons_pixels=${entries_edit_empty_ws_save_buttons_pixels:-0} clean=${entries_edit_empty_ws_save_clean} history=${entries_edit_empty_ws_save_history:-none}"
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        import -window root "$CLIPBOARD_EDIT_EMPTY_ESCAPED" 2>>/tmp/xinm-import.log || true
        entries_edit_empty_escape_popup_visible=no
        case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_edit_empty_escape_popup_visible=yes ;; esac
        read -r entries_edit_empty_escape_bands _ <<<"$(clipboard_list_bands "$CLIPBOARD_EDIT_EMPTY_ESCAPED" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_edit_empty_escape_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_edit_empty_escape_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        entries_edit_empty_escape_clean=no
        if [[ "$entries_edit_empty_escape_history" == "$entries_edit_empty_history_before" && \
              "$entries_edit_empty_escape_contents" == "$entries_edit_empty_contents_before" && \
              "$entries_edit_empty_escape_history" != *"''"* ]]; then
            entries_edit_empty_escape_clean=yes
        fi
        echo "entries_shortcut_clipboard_edit_empty_escape popup_visible=${entries_edit_empty_escape_popup_visible} bands=${entries_edit_empty_escape_bands:-0} clean=${entries_edit_empty_escape_clean} history=${entries_edit_empty_escape_history:-none} contents=${entries_edit_empty_escape_contents:-none}"

        # Click the second row text: it copies that entry to the clipboard and moves it to the top.
        xdotool mousemove "$entries_row_click_x" "$entries_row_click_y" 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.5
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        entries_row_click_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_row_click_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
        entries_row_click_order=no
        entries_click_pair="'${entries_clipboard_filter_marker}', '${entries_expected_edited}'"
        if [[ "$entries_row_click_history" == *"$entries_click_pair"* && \
              "$entries_row_click_contents" == *"$entries_clipboard_filter_marker"* ]]; then
            entries_row_click_order=yes
        fi
        entries_row_click_popup_win=""
        entries_row_click_reopened=no
        case " $(plasmashell_windows) " in
            *" $entries_popup_win "*)
                entries_row_click_popup_win=$entries_popup_win
                xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
                sleep 0.4
                ;;
            *)
                entries_row_click_baseline=$(plasmashell_windows)
                xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
                xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
                xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
                xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
                xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
                if wait_new_window "$entries_row_click_baseline" 6 200; then
                    entries_row_click_reopened=yes
                    entries_row_click_popup_win=$NEW_WIN
                    entries_popup_win=$NEW_WIN
                    entries_popup_x=$NEW_X; entries_popup_y=$NEW_Y
                    entries_popup_w=$NEW_W; entries_popup_h=$NEW_H
                    xdotool windowfocus "$entries_row_click_popup_win" 2>>"$XDOTOOL_LOG" || true
                    sleep 0.8
                fi
                ;;
        esac
        if [ -n "$entries_row_click_popup_win" ]; then
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_REORDERED_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_REORDERED_SHOT" "$CLIPBOARD_REORDERED_CROP" \
                "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
            read -r entries_row_click_bands entries_row_click_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_REORDERED_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        fi
        echo "entries_shortcut_clipboard_row_click_order=${entries_row_click_order} reopened=${entries_row_click_reopened} bands=${entries_row_click_bands:-0} top_width=${entries_row_click_top_w:-0} history=${entries_row_click_history:-none} contents=${entries_row_click_contents:-none}"

        # Remove the top row via its trash button; the popup must stay open with one row left.
        if [ -n "$entries_row_click_popup_win" ]; then
            entries_tool_row1_y=$(( entries_popup_y + entries_popup_h * 104 / 444 ))
            entries_tool_text_x=$(( entries_popup_x + entries_popup_w * 120 / 444 ))
            entries_tool_remove_x=$(( entries_popup_x + entries_popup_w * 410 / 444 ))
            xdotool mousemove "$entries_tool_text_x" "$entries_tool_row1_y" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$entries_tool_remove_x" "$entries_tool_row1_y" click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_REMOVED_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_REMOVED_SHOT" "$CLIPBOARD_REMOVED_CROP" \
                "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
            entries_remove_popup_visible=no
            case " $(plasmashell_windows) " in *" $entries_row_click_popup_win "*) entries_remove_popup_visible=yes ;; esac
            read -r entries_remove_bands entries_remove_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_REMOVED_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
            entries_remove_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_remove_done=no
            if [[ "$entries_remove_history" == *"$entries_expected_edited"* && \
                  "$entries_remove_history" != *"$entries_clipboard_filter_marker"* ]]; then
                entries_remove_done=yes
            fi
        fi
        echo "entries_shortcut_clipboard_remove_popup_visible=${entries_remove_popup_visible} bands=${entries_remove_bands:-0} top_width=${entries_remove_top_w:-0} done=${entries_remove_done} history=${entries_remove_history:-none}"

        # Clear History action in the popup title bar (leftmost of the three
        # header actions, at 352,20 of the 444x444 popup). The row remove step
        # above left one edited entry; Cancel must keep it, then confirm deletion
        # from a fresh popup.
        entries_clear_action_x=$(( entries_popup_x + entries_popup_w * 352 / 444 ))
        entries_clear_action_y=$(( entries_popup_y + entries_popup_h * 20 / 444 ))
        entries_clear_dialog_win=""
        entries_clear_dialog_geometry=none
        entries_clear_dialog_name=""
        entries_clear_dialog_buttons=""
        entries_clear_cancelled=no
        entries_clear_cancel_close_ms=""
        entries_clear_cancel_kept=no
        entries_clear_cancel_popup_visible=no
        entries_clear_filter_search_x=$(( entries_popup_x + entries_popup_w * 200 / 444 ))
        entries_clear_filter_search_y=$(( entries_popup_y + entries_popup_h * 56 / 444 ))
        entries_clear_filter_bands_before=0
        entries_clear_filter_ink_before=0
        entries_clear_filter_ink_after=0
        entries_clear_filter_kept=no
        # Type a filter before opening the confirmation dialog: cancelling
        # Clear History must leave the typed text and the clear-X icon intact
        # (the old onClicked ran filter.clear() unconditionally after the
        # blocking KMessageBox returned, wiping a live search on Cancel).
        xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool mousemove "$entries_clear_filter_search_x" "$entries_clear_filter_search_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        xdotool type --delay 60 'r23' 2>>"$XDOTOOL_LOG" || true
        sleep 0.8
        xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
        sleep 0.4
        import -window root "$CLIPBOARD_CLEAR_FILTER_BEFORE" 2>>/tmp/xinm-import.log || true
        read -r entries_clear_filter_bands_before _ <<<"$(clipboard_list_bands "$CLIPBOARD_CLEAR_FILTER_BEFORE" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")"
        entries_clear_filter_ink_before=$(clipboard_search_clear_x_ink "$CLIPBOARD_CLEAR_FILTER_BEFORE" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
        echo "entries_shortcut_clipboard_clear_filter_ink_before=${entries_clear_filter_ink_before:-0} bands_before=${entries_clear_filter_bands_before:-0}"
        entries_clear_wins_before=$(plasmashell_windows)
        xdotool mousemove "$entries_clear_action_x" "$entries_clear_action_y" click 1 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_clear_wins_before" 8 80; then
            entries_clear_dialog_win=$NEW_WIN
            entries_clear_dialog_geometry=$NEW_GEOM
            entries_clear_dialog_name=$(xdotool getwindowname "$entries_clear_dialog_win" 2>/dev/null || true)
            sleep 0.4
            import -window root "$CLIPBOARD_CLEAR_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_CLEAR_SHOT" "$CLIPBOARD_CLEAR_CROP" \
                "$NEW_X" "$NEW_Y" "$NEW_W" "$NEW_H"
            entries_clear_dialog_buttons=$(conflict_buttons "$CLIPBOARD_CLEAR_SHOT" "$NEW_X" "$NEW_Y" "$NEW_W" "$NEW_H")
            read -r entries_clear_cancel_x entries_clear_cancel_y entries_clear_ok_x entries_clear_ok_y _ _ <<<"$entries_clear_dialog_buttons"
            echo "entries_shortcut_clipboard_clear_dialog=${entries_clear_dialog_geometry} name=${entries_clear_dialog_name:-none}"
            echo "entries_shortcut_clipboard_clear_dialog_buttons=${entries_clear_dialog_buttons:-none}"
            if [ "${entries_clear_cancel_x:-0}" -gt 0 ]; then
                xdotool mousemove "$entries_clear_cancel_x" "$entries_clear_cancel_y" click 1 2>>"$XDOTOOL_LOG" || true
                if wait_window_gone "$entries_clear_dialog_win" 8; then
                    entries_clear_cancelled=yes
                    entries_clear_cancel_close_ms=$WIN_CLOSED_MS
                fi
                sleep 0.8
                entries_clear_cancel_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                    --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
                if [[ "$entries_clear_cancel_history" == *"$entries_clipboard_marker"* && "$entries_clear_cancel_history" != *"$entries_clipboard_filter_marker"* ]]; then
                    entries_clear_cancel_kept=yes
                fi
                case " $(plasmashell_windows) " in *" $entries_popup_win "*) entries_clear_cancel_popup_visible=yes ;; esac
                echo "entries_shortcut_clipboard_clear_cancelled=$entries_clear_cancelled entries_shortcut_clipboard_clear_cancel_close_ms=${entries_clear_cancel_close_ms:-timeout} entries_shortcut_clipboard_clear_cancel_kept=$entries_clear_cancel_kept entries_shortcut_clipboard_clear_cancel_popup_visible=$entries_clear_cancel_popup_visible"
            fi
        fi

        # If the modal dialog hid the tray popup, trigger the shortcut again
        # (history is still non-empty, so the applet is Active and reopens on
        # the Clipboard page). Otherwise reuse the focused popup.
        entries_clear2_popup_win=""
        entries_clear2_reopened=no
        entries_clear2_geom=""
        case " $(plasmashell_windows) " in
            *" $entries_popup_win "*)
                entries_clear2_popup_win=$entries_popup_win
                entries_clear2_geom="${entries_popup_w}x${entries_popup_h}+${entries_popup_x}+${entries_popup_y}"
                xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
                sleep 0.4
                ;;
            *)
                entries_clear2_baseline=$(plasmashell_windows)
                xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
                xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
                xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
                xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
                xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
                if wait_new_window "$entries_clear2_baseline" 6 200; then
                    entries_clear2_reopened=yes
                    entries_clear2_popup_win=$NEW_WIN
                    entries_clear2_geom=$NEW_GEOM
                    entries_popup_x=$NEW_X; entries_popup_y=$NEW_Y
                    entries_popup_w=$NEW_W; entries_popup_h=$NEW_H
                    xdotool windowfocus "$entries_clear2_popup_win" 2>>"$XDOTOOL_LOG" || true
                    sleep 0.8
                fi
                ;;
        esac
        echo "entries_shortcut_clipboard_clear2_popup=${entries_clear2_geom:-none} reopened=$entries_clear2_reopened"
        # The modal KMessageBox takes focus from the tray popup and Plasma
        # hides the popup while it is open; once Cancel closes the dialog the
        # popup is reopened above (shortcut) with the same ClipboardMenu. The
        # filter guard must survive that round trip: the reopened 444x444
        # popup still shows "r23" and its clear-X icon (checked before the
        # second Clear History click, which confirms Delete and empties the
        # history).
        if [ -n "$entries_clear2_popup_win" ]; then
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            import -window root "$CLIPBOARD_CLEAR_FILTER_CANCEL_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_CLEAR_FILTER_CANCEL_SHOT" "$CLIPBOARD_CLEAR_FILTER_CANCEL_CROP" \
                "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h"
            entries_clear_filter_ink_after=$(clipboard_search_clear_x_ink "$CLIPBOARD_CLEAR_FILTER_CANCEL_SHOT" "$entries_popup_x" "$entries_popup_y" "$entries_popup_w" "$entries_popup_h")
            if [ "${entries_clear_filter_ink_before:-0}" -ge 150 ] && [ "${entries_clear_filter_ink_after:-0}" -ge 150 ]; then
                entries_clear_filter_kept=yes
            fi
        fi
        echo "entries_shortcut_clipboard_clear_filter_ink_after=${entries_clear_filter_ink_after:-0} kept=${entries_clear_filter_kept}"
        entries_clear_confirmed=no
        entries_clear_dialog2_win=""
        entries_clear_dialog2_geometry=none
        entries_clear_dialog2_buttons=""
        entries_clear_popup_after_confirm=no
        entries_clear_history_after=""
        if [ -n "$entries_clear2_popup_win" ]; then
            entries_clear_action_x=$(( entries_popup_x + entries_popup_w * 352 / 444 ))
            entries_clear_action_y=$(( entries_popup_y + entries_popup_h * 20 / 444 ))
            entries_clear2_wins_before=$(plasmashell_windows)
            xdotool mousemove "$entries_clear_action_x" "$entries_clear_action_y" click 1 2>>"$XDOTOOL_LOG" || true
            if wait_new_window "$entries_clear2_wins_before" 8 80; then
                entries_clear_dialog2_win=$NEW_WIN
                entries_clear_dialog2_geometry=$NEW_GEOM
                sleep 0.4
                import -window root "$CLIPBOARD_CLEAR_DONE" 2>>/tmp/xinm-import.log || true
                entries_clear_dialog2_buttons=$(conflict_buttons "$CLIPBOARD_CLEAR_DONE" "$NEW_X" "$NEW_Y" "$NEW_W" "$NEW_H")
                read -r entries_clear2_cancel_x entries_clear2_cancel_y entries_clear2_ok_x entries_clear2_ok_y _ _ <<<"$entries_clear_dialog2_buttons"
                echo "entries_shortcut_clipboard_clear2_dialog=${entries_clear_dialog2_geometry} buttons=${entries_clear_dialog2_buttons:-none}"
                if [ "${entries_clear2_ok_x:-0}" -gt 0 ]; then
                    xdotool mousemove "$entries_clear2_ok_x" "$entries_clear2_ok_y" click 1 2>>"$XDOTOOL_LOG" || true
                    wait_window_gone "$entries_clear_dialog2_win" 8 || true
                    for _ in $(seq 1 32); do
                        entries_clear_history_after=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
                        if [[ "$entries_clear_history_after" != *"$entries_clipboard_marker"* && "$entries_clear_history_after" != *"$entries_clipboard_filter_marker"* ]]; then
                            entries_clear_confirmed=yes
                            break
                        fi
                        sleep 0.25
                    done
                    sleep 0.8
                    case " $(plasmashell_windows) " in *" $entries_clear2_popup_win "*) entries_clear_popup_after_confirm=yes ;; esac
                    if [ "$entries_clear_popup_after_confirm" = yes ]; then
                        xdotool windowfocus "$entries_clear2_popup_win" 2>>"$XDOTOOL_LOG" || true
                        sleep 0.3
                        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
                        sleep 0.8
                        wait_window_gone "$entries_clear2_popup_win" 3 || true
                    fi
                fi
            fi
        fi
        echo "entries_shortcut_clipboard_clear_confirmed=$entries_clear_confirmed entries_shortcut_clipboard_clear_popup_after=$entries_clear_popup_after_confirm entries_shortcut_clipboard_clear_history_after=${entries_clear_history_after:-none}"

        # Code 93 positive render on short text (r28): Code 93 expands ASCII
        # through shift sequences, so the 25-character marker is wider than
        # the 420px BarcodePage even at 1x and legitimately shows the space
        # placeholder. With a 6-character uppercase clipboard entry it must
        # render an actual symbol (minimumWidth <= width, so the old implicit
        # 2x preferred-width check would have hidden it too).
        printf '%s' 'XINM28' | xclip -selection clipboard -display "$DISPLAY" 2>>/tmp/xinm-xclip.log || true
        for entries_barcode_c93_i in $(seq 1 32); do
            entries_barcode_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_barcode_hist" in
                *"XINM28"*) entries_barcode_code93_short_captured=yes; break ;;
            esac
            sleep 0.25
        done
        entries_barcode_c93_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_barcode_c93_baseline" 6 200; then
            entries_barcode_code93_short_popup_win=$NEW_WIN
            entries_barcode_c93_px=$NEW_X; entries_barcode_c93_py=$NEW_Y
            entries_barcode_c93_pw=$NEW_W; entries_barcode_c93_ph=$NEW_H
            xdotool windowfocus "$entries_barcode_code93_short_popup_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove $((entries_barcode_c93_px + entries_barcode_c93_pw * 120 / 444)) \
                $((entries_barcode_c93_py + entries_barcode_c93_ph * 104 / 444)) 2>>"$XDOTOOL_LOG" || true
            sleep 0.7
            xdotool mousemove $((entries_barcode_c93_px + entries_barcode_c93_pw * 347 / 444)) \
                $((entries_barcode_c93_py + entries_barcode_c93_ph * 104 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.3
            xdotool mousemove $((entries_barcode_c93_px + entries_barcode_c93_pw * 427 / 444)) \
                $((entries_barcode_c93_py + entries_barcode_c93_ph * 52 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove $((entries_barcode_c93_px + entries_barcode_c93_pw * 350 / 444)) \
                $((entries_barcode_c93_py + entries_barcode_c93_ph * 187 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.4
            import -window root "$CLIPBOARD_BARCODE_CODE93_SHORT_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_BARCODE_CODE93_SHORT_SHOT" "$CLIPBOARD_BARCODE_CODE93_SHORT_CROP" \
                "$entries_barcode_c93_px" "$entries_barcode_c93_py" "$entries_barcode_c93_pw" "$entries_barcode_c93_ph"
            read -r entries_barcode_code93_short_bright entries_barcode_code93_short_dark entries_barcode_code93_short_bw entries_barcode_code93_short_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_CODE93_SHORT_SHOT" "$entries_barcode_c93_px" "$entries_barcode_c93_py" "$entries_barcode_c93_pw" "$entries_barcode_c93_ph")"
            for _ in $(seq 1 12); do
                if grep -q 'barcodeType=Code93' "$CONFIG_FILE" 2>/dev/null; then
                    entries_barcode_code93_short_cfg=yes
                    break
                fi
                sleep 0.25
            done
            barcode_save_probe code93 Code93 "$entries_barcode_c93_px" "$entries_barcode_c93_py" "$entries_barcode_c93_pw" "$entries_barcode_c93_ph" \
                "$CLIPBOARD_BARCODE_CODE93_SHORT_SHOT" "$CLIPBOARD_BARCODE_SAVE_CODE93_SHOT" "$CLIPBOARD_BARCODE_SAVE_CODE93_CROP" \
                "$CLIPBOARD_BARCODE_SAVE_TYPED_RESTORED"
            # Restore the default QR type and make sure it is clean again.
            xdotool mousemove $((entries_barcode_c93_px + entries_barcode_c93_pw * 427 / 444)) \
                $((entries_barcode_c93_py + entries_barcode_c93_ph * 52 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove $((entries_barcode_c93_px + entries_barcode_c93_pw * 350 / 444)) \
                $((entries_barcode_c93_py + entries_barcode_c93_ph * 87 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.3
            for _ in $(seq 1 12); do
                entries_barcode_type_val=$(grep -o 'barcodeType=[A-Za-z0-9]*' "$CONFIG_FILE" 2>/dev/null | tail -1 || true)
                if [ -z "$entries_barcode_type_val" ] || [ "$entries_barcode_type_val" = "barcodeType=QRCode" ]; then
                    entries_barcode_code93_short_config_clean=yes
                    break
                fi
                sleep 0.25
            done
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            if wait_window_gone "$entries_barcode_code93_short_popup_win" 3; then
                entries_barcode_code93_short_popup_closed=yes
            else
                xdotool mousemove 100 100 click 1 2>>"$XDOTOOL_LOG" || true
                sleep 0.8
                if wait_window_gone "$entries_barcode_code93_short_popup_win" 3; then
                    entries_barcode_code93_short_popup_closed=yes
                fi
            fi
        fi

        # EAN-13 via ZXing-cpp in Prison (r41): seed a 12-digit numeric entry
        # (ZXing computes the check digit) because EAN-13 cannot encode the
        # earlier alphanumeric markers. It becomes the newest row; open its
        # BarcodePage, switch to EAN-13, verify render/persistence, restore QR,
        # close the popup and fall through to the history cleanup below.
        printf '%s' '590123412345' | xclip -selection clipboard -display "$DISPLAY" 2>>/tmp/xinm-xclip.log || true
        for entries_barcode_ean_i in $(seq 1 32); do
            entries_barcode_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_barcode_hist" in
                *"590123412345"*) entries_barcode_ean13_captured=yes; break ;;
            esac
            sleep 0.25
        done
        entries_barcode_ean13_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_barcode_ean13_baseline" 6 200; then
            entries_barcode_ean13_win=$NEW_WIN
            entries_barcode_ean_px=$NEW_X; entries_barcode_ean_py=$NEW_Y
            entries_barcode_ean_pw=$NEW_W; entries_barcode_ean_ph=$NEW_H
            xdotool windowfocus "$entries_barcode_ean13_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove $((entries_barcode_ean_px + entries_barcode_ean_pw * 120 / 444)) \
                $((entries_barcode_ean_py + entries_barcode_ean_ph * 104 / 444)) 2>>"$XDOTOOL_LOG" || true
            sleep 0.7
            xdotool mousemove $((entries_barcode_ean_px + entries_barcode_ean_pw * 347 / 444)) \
                $((entries_barcode_ean_py + entries_barcode_ean_ph * 104 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.3
            import -window root "$CLIPBOARD_BARCODE_EAN13_QR" 2>>/tmp/xinm-import.log || true
            xdotool mousemove $((entries_barcode_ean_px + entries_barcode_ean_pw * 427 / 444)) \
                $((entries_barcode_ean_py + entries_barcode_ean_ph * 52 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove $((entries_barcode_ean_px + entries_barcode_ean_pw * 350 / 444)) \
                $((entries_barcode_ean_py + entries_barcode_ean_ph * 262 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.4
            import -window root "$CLIPBOARD_BARCODE_EAN13_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_BARCODE_EAN13_SHOT" "$CLIPBOARD_BARCODE_EAN13_CROP" \
                "$entries_barcode_ean_px" "$entries_barcode_ean_py" "$entries_barcode_ean_pw" "$entries_barcode_ean_ph"
            read -r entries_barcode_ean13_bright entries_barcode_ean13_dark entries_barcode_ean13_bw entries_barcode_ean13_bh <<<"$(clipboard_barcode_metrics "$CLIPBOARD_BARCODE_EAN13_SHOT" "$entries_barcode_ean_px" "$entries_barcode_ean_py" "$entries_barcode_ean_pw" "$entries_barcode_ean_ph")"
            entries_barcode_ean13_pixels=$(diff_region "$CLIPBOARD_BARCODE_EAN13_QR" "$CLIPBOARD_BARCODE_EAN13_SHOT" \
                "$entries_barcode_ean_px" "$entries_barcode_ean_py" "$entries_barcode_ean_pw" "$entries_barcode_ean_ph")
            for _ in $(seq 1 12); do
                if grep -q 'barcodeType=EAN13' "$CONFIG_FILE" 2>/dev/null; then
                    entries_barcode_ean13_cfg=yes
                    break
                fi
                sleep 0.25
            done
            barcode_save_probe ean13 EAN13 "$entries_barcode_ean_px" "$entries_barcode_ean_py" "$entries_barcode_ean_pw" "$entries_barcode_ean_ph" \
                "$CLIPBOARD_BARCODE_EAN13_SHOT" "$CLIPBOARD_BARCODE_SAVE_EAN13_SHOT" "$CLIPBOARD_BARCODE_SAVE_EAN13_CROP" \
                "$CLIPBOARD_BARCODE_SAVE_TYPED_RESTORED"
            # Restore QR Code and verify the config is clean again.
            xdotool mousemove $((entries_barcode_ean_px + entries_barcode_ean_pw * 427 / 444)) \
                $((entries_barcode_ean_py + entries_barcode_ean_ph * 52 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove $((entries_barcode_ean_px + entries_barcode_ean_pw * 350 / 444)) \
                $((entries_barcode_ean_py + entries_barcode_ean_ph * 87 / 444)) click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.3
            for _ in $(seq 1 12); do
                entries_barcode_type_val=$(grep -o 'barcodeType=[A-Za-z0-9]*' "$CONFIG_FILE" 2>/dev/null | tail -1 || true)
                if [ -z "$entries_barcode_type_val" ] || [ "$entries_barcode_type_val" = "barcodeType=QRCode" ]; then
                    entries_barcode_ean13_config_clean=yes
                    break
                fi
                sleep 0.25
            done
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            if wait_window_gone "$entries_barcode_ean13_win" 3; then
                entries_barcode_ean13_popup_closed=yes
            else
                xdotool mousemove 100 100 click 1 2>>"$XDOTOOL_LOG" || true
                sleep 0.8
                if wait_window_gone "$entries_barcode_ean13_win" 3; then
                    entries_barcode_ean13_popup_closed=yes
                fi
            fi
        fi
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for _ in $(seq 1 20); do
            entries_barcode_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_barcode_hist" in
                "(@as [],)"*) entries_barcode_code93_short_cleared=yes; entries_barcode_ean13_cleared=yes; break ;;
            esac
            sleep 0.2
        done
        echo "entries_shortcut_clipboard_barcode_code93_short_captured=${entries_barcode_code93_short_captured} bright=${entries_barcode_code93_short_bright:-0} dark=${entries_barcode_code93_short_dark:-0} size=${entries_barcode_code93_short_bw:-0}x${entries_barcode_code93_short_bh:-0} config=${entries_barcode_code93_short_cfg} config_clean=${entries_barcode_code93_short_config_clean} popup_closed=${entries_barcode_code93_short_popup_closed} cleared=${entries_barcode_code93_short_cleared}"
        echo "entries_shortcut_clipboard_barcode_ean13_captured=${entries_barcode_ean13_captured} bright=${entries_barcode_ean13_bright:-0} dark=${entries_barcode_ean13_dark:-0} size=${entries_barcode_ean13_bw:-0}x${entries_barcode_ean13_bh:-0} pixels=${entries_barcode_ean13_pixels:-0} config=${entries_barcode_ean13_cfg} config_clean=${entries_barcode_ean13_config_clean} popup_closed=${entries_barcode_ean13_popup_closed} cleared=${entries_barcode_ean13_cleared}"

        # URL clipboard entries: seed a real text/uri-list owner through
        # PySide6. Klipper only selects UrlItemDelegate when the MIME list
        # contains text/uri-list. The fix under test splits the joined URL
        # string once (empty display during delegate reuse used to throw
        # "Cannot read property 'split' of undefined") and computes the
        # overflow badge as Math.max(0, count - maximumNumberOfPreviews)
        # instead of the old `length ?? 0 - max` precedence bug that showed
        # "+1" even for a single URL.
        entries_kde_root="${XINM_KDE_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
        entries_url_helper="$entries_kde_root/scripts/clipboard-seed-url.py"
        entries_url_dir=/tmp/xinm-clipboard-urls
        rm -rf "$entries_url_dir"
        mkdir -p "$entries_url_dir"
        python3 - "$entries_url_dir" <<'PY'
import sys
from pathlib import Path
from PIL import Image, ImageDraw

out = Path(sys.argv[1])
for i in range(1, 7):
    im = Image.new("RGB", (96, 96), (56 + i * 8, 30, 128 + i * 10))
    draw = ImageDraw.Draw(im)
    draw.rectangle((16, 16, 80, 80), fill=(124, 58, 237) if i % 2 else (168, 85, 247))
    im.save(out / f"xinm-url-{i}.png")
PY
        entries_url_files=()
        for entries_url_i in 1 2 3 4 5 6; do
            entries_url_files+=("$entries_url_dir/xinm-url-${entries_url_i}.png")
        done
        entries_url_seed_log=/tmp/xinm-clipboard-url-seed.log
        entries_url_one_win=""
        entries_url_one_geom=none
        entries_url_one_closed=no
        entries_url_one_captured=no
        entries_url_one_overflow_pixels=999
        entries_url_one_overflow_cols=999
        entries_url_many_win=""
        entries_url_many_geom=none
        entries_url_many_captured=no
        entries_url_many_overflow_pixels=0
        entries_url_many_overflow_cols=0
        entries_url_qml_errors=99
        entries_url_seed_pid=""

        python3 "$entries_url_helper" --hold 120 "${entries_url_files[0]}" >"$entries_url_seed_log" 2>&1 &
        entries_url_seed_pid=$!
        for entries_url_i in $(seq 1 48); do
            entries_url_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_url_hist" in
                *"xinm-url-1.png"*) entries_url_one_captured=yes; break ;;
            esac
            sleep 0.25
        done
        entries_url_one_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_url_one_baseline" 6 200; then
            entries_url_one_win=$NEW_WIN
            entries_url_one_geom=$NEW_GEOM
            entries_url_one_x=$NEW_X; entries_url_one_y=$NEW_Y
            entries_url_one_w=$NEW_W; entries_url_one_h=$NEW_H
            xdotool windowfocus "$entries_url_one_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            import -window root "$CLIPBOARD_URL_ONE_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_URL_ONE_SHOT" "$CLIPBOARD_URL_ONE_CROP" \
                "$entries_url_one_x" "$entries_url_one_y" "$entries_url_one_w" "$entries_url_one_h"
            read -r entries_url_one_overflow_pixels entries_url_one_overflow_cols <<<"$(clipboard_url_overflow_metrics "$CLIPBOARD_URL_ONE_SHOT" "$entries_url_one_x" "$entries_url_one_y" "$entries_url_one_w" "$entries_url_one_h")"
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.6
            if wait_window_gone "$entries_url_one_win" 4; then
                entries_url_one_closed=yes
            fi
        fi
        if [ -n "$entries_url_seed_pid" ]; then
            kill "$entries_url_seed_pid" 2>/dev/null || true
            wait "$entries_url_seed_pid" 2>/dev/null || true
            entries_url_seed_pid=""
        fi
        sleep 0.5

        python3 "$entries_url_helper" --hold 120 "${entries_url_files[@]}" >"$entries_url_seed_log" 2>&1 &
        entries_url_seed_pid=$!
        for entries_url_i in $(seq 1 48); do
            entries_url_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_url_hist" in
                *"xinm-url-6.png"*) entries_url_many_captured=yes; break ;;
            esac
            sleep 0.25
        done
        entries_url_many_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_url_many_baseline" 6 200; then
            entries_url_many_win=$NEW_WIN
            entries_url_many_geom=$NEW_GEOM
            entries_url_many_x=$NEW_X; entries_url_many_y=$NEW_Y
            entries_url_many_w=$NEW_W; entries_url_many_h=$NEW_H
            xdotool windowfocus "$entries_url_many_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.9
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            import -window root "$CLIPBOARD_URL_MANY_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_URL_MANY_SHOT" "$CLIPBOARD_URL_MANY_CROP" \
                "$entries_url_many_x" "$entries_url_many_y" "$entries_url_many_w" "$entries_url_many_h"
            read -r entries_url_many_overflow_pixels entries_url_many_overflow_cols <<<"$(clipboard_url_overflow_metrics "$CLIPBOARD_URL_MANY_SHOT" "$entries_url_many_x" "$entries_url_many_y" "$entries_url_many_w" "$entries_url_many_h")"
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.6
            wait_window_gone "$entries_url_many_win" 4 || true
        fi
        if [ -n "$entries_url_seed_pid" ]; then
            kill "$entries_url_seed_pid" 2>/dev/null || true
            wait "$entries_url_seed_pid" 2>/dev/null || true
            entries_url_seed_pid=""
        fi
        entries_url_qml_errors=$(grep -cE 'UrlItemDelegate|Cannot read property .split. of undefined' "$PLASMA_LOG" 2>/dev/null || true)
        echo "entries_shortcut_clipboard_url_one_captured=$entries_url_one_captured popup=${entries_url_one_geom:-none} closed=$entries_url_one_closed overflow_pixels=${entries_url_one_overflow_pixels:-999} overflow_cols=${entries_url_one_overflow_cols:-999}"
        echo "entries_shortcut_clipboard_url_many_captured=$entries_url_many_captured popup=${entries_url_many_geom:-none} overflow_pixels=${entries_url_many_overflow_pixels:-0} overflow_cols=${entries_url_many_overflow_cols:-0} qml_errors=${entries_url_qml_errors:-99}"
        rm -rf "$entries_url_dir"

        # Clear History "Do not ask again": the checkbox persists
        # klipperClearHistoryAskAgain = SecondaryAction in KMessageBox's
        # in-memory QSettings storage, so the next Clear History click skips
        # the 419x122 confirmation dialog and clears immediately. Reset the
        # URL row first via D-Bus so the two text markers are the only items.
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        sleep 0.6
        entries_dna_marker1="XinM Clipboard r27 dna marker"
        entries_dna_marker2="XinM Clipboard r27 dna second"
        entries_dna1_captured=no
        entries_dna1_popup_win=""
        entries_dna1_dialog_win=""
        entries_dna1_dialog_geometry=none
        entries_dna1_checked_screenshot=no
        entries_dna1_dialog_closed=no
        entries_dna1_cleared=no
        entries_dna2_captured=no
        entries_dna2_popup_win=""
        entries_dna2_dialog_found=no
        entries_dna2_cleared=no
        entries_dna2_popup_closed=no

        printf '%s' "$entries_dna_marker1" | xclip -selection clipboard -display "$DISPLAY" 2>>/tmp/xinm-xclip.log || true
        for entries_dna_i in $(seq 1 32); do
            entries_dna_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_dna_hist" in
                *"$entries_dna_marker1"*) entries_dna1_captured=yes; break ;;
            esac
            sleep 0.25
        done
        entries_dna1_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_dna1_baseline" 6 200; then
            entries_dna1_popup_win=$NEW_WIN
            entries_dna1_px=$NEW_X; entries_dna1_py=$NEW_Y
            entries_dna1_pw=$NEW_W; entries_dna1_ph=$NEW_H
            xdotool windowfocus "$entries_dna1_popup_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            entries_dna1_wins_before=$(plasmashell_windows)
            xdotool mousemove $((entries_dna1_px + entries_dna1_pw * 352 / 444)) \
                $((entries_dna1_py + entries_dna1_ph * 20 / 444)) 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            if wait_new_window "$entries_dna1_wins_before" 8 80; then
                entries_dna1_dialog_win=$NEW_WIN
                entries_dna1_dialog_geometry=$NEW_GEOM
                entries_dna1_dx=$NEW_X; entries_dna1_dy=$NEW_Y
                entries_dna1_dw=$NEW_W; entries_dna1_dh=$NEW_H
                sleep 0.4
                import -window root /tmp/xinm-dna-dialog.png 2>/dev/null || true
                entries_dna_buttons=$(conflict_buttons /tmp/xinm-dna-dialog.png \
                    "$entries_dna1_dx" "$entries_dna1_dy" "$entries_dna1_dw" "$entries_dna1_dh")
                read -r entries_dna_cancel_x entries_dna_cancel_y entries_dna_del_x entries_dna_del_y _ _ <<<"$entries_dna_buttons"
                # Tick "Do not ask again" (relative 27,63 in the 419x122
                # KMessageBox), capture the checked state, then click Delete.
                xdotool mousemove $((entries_dna1_dx + entries_dna1_dw * 27 / 419)) \
                    $((entries_dna1_dy + entries_dna1_dh * 63 / 122)) 2>>"$XDOTOOL_LOG" || true
                sleep 0.4
                xdotool click 1 2>>"$XDOTOOL_LOG" || true
                sleep 0.6
                import -window root "$CLIPBOARD_CLEAR_DNA_SHOT" 2>>/tmp/xinm-import.log || true
                crop_region "$CLIPBOARD_CLEAR_DNA_SHOT" "$CLIPBOARD_CLEAR_DNA_CROP" \
                    "$entries_dna1_dx" "$entries_dna1_dy" "$entries_dna1_dw" "$entries_dna1_dh"
                entries_dna1_checked_screenshot=yes
                if [ "${entries_dna_del_x:-0}" -gt 0 ]; then
                    xdotool mousemove "$entries_dna_del_x" "$entries_dna_del_y" click 1 2>>"$XDOTOOL_LOG" || true
                    if wait_window_gone "$entries_dna1_dialog_win" 8; then
                        entries_dna1_dialog_closed=yes
                    fi
                    for entries_dna_i in $(seq 1 32); do
                        entries_dna_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
                        case "$entries_dna_hist" in
                            "(@as [],)"*) entries_dna1_cleared=yes; break ;;
                        esac
                        sleep 0.25
                    done
                fi
            fi
        fi
        sleep 0.8

        printf '%s' "$entries_dna_marker2" | xclip -selection clipboard -display "$DISPLAY" 2>>/tmp/xinm-xclip.log || true
        for entries_dna_i in $(seq 1 32); do
            entries_dna_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_dna_hist" in
                *"$entries_dna_marker2"*) entries_dna2_captured=yes; break ;;
            esac
            sleep 0.25
        done
        entries_dna2_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_dna2_baseline" 6 200; then
            entries_dna2_popup_win=$NEW_WIN
            entries_dna2_px=$NEW_X; entries_dna2_py=$NEW_Y
            entries_dna2_pw=$NEW_W; entries_dna2_ph=$NEW_H
            xdotool windowfocus "$entries_dna2_popup_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove $((entries_dna2_px + entries_dna2_pw * 352 / 444)) \
                $((entries_dna2_py + entries_dna2_ph * 20 / 444)) 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.4
            for entries_dna_id in $(plasmashell_windows); do
                eval "$(xdotool getwindowgeometry --shell "$entries_dna_id" 2>/dev/null || true)"
                if [ "${WIDTH:-0}" -eq 419 ] && [ "${HEIGHT:-0}" -eq 122 ]; then
                    entries_dna2_dialog_found=yes
                fi
            done
            for entries_dna_i in $(seq 1 16); do
                entries_dna_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                    --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
                case "$entries_dna_hist" in
                    "(@as [],)"*) entries_dna2_cleared=yes; break ;;
                esac
                sleep 0.25
            done
            if case " $(plasmashell_windows) " in *" $entries_dna2_popup_win "*) true ;; *) false ;; esac; then
                xdotool key Escape 2>>"$XDOTOOL_LOG" || true
                sleep 0.6
            fi
            if ! case " $(plasmashell_windows) " in *" $entries_dna2_popup_win "*) true ;; *) false ;; esac; then
                entries_dna2_popup_closed=yes
            fi
        fi
        # If the skip failed and a confirmation dialog stayed open, dismiss it
        # so the rest of the session's panel/settings assertions still run.
        if [ "$entries_dna2_dialog_found" = yes ]; then
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.6
        fi
        echo "entries_shortcut_clipboard_clear_dna_captured=${entries_dna1_captured:-no}/${entries_dna2_captured:-no} dialog1=${entries_dna1_dialog_geometry:-none} checked=${entries_dna1_checked_screenshot:-no} dialog_closed=${entries_dna1_dialog_closed:-no} cleared1=${entries_dna1_cleared:-no}"
        echo "entries_shortcut_clipboard_clear_dna_second_dialog=${entries_dna2_dialog_found:-no} cleared2=${entries_dna2_cleared:-no} popup_closed=${entries_dna2_popup_closed:-no}"

        # Duplicate edit merge (r31): editing a row to text that already exists
        # in history must merge the two entries instead of failing the
        # content-uuid PRIMARY KEY UPDATE silently. Seed alpha then beta (beta
        # ends up on top), open the popup, edit row 2 (alpha) to the exact beta
        # text and Save: the list must collapse to one beta row while the popup
        # stays open, beta must become the clipboard text, and alpha must be
        # gone from Klipper's history.
        entries_edit_merge_alpha="XinM Clipboard r31 alpha"
        entries_edit_merge_beta="XinM Clipboard r31 beta"
        printf '%s' "$entries_edit_merge_alpha" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_merge_i in $(seq 1 40); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in *"$entries_edit_merge_alpha"*) break ;; esac
            sleep 0.25
        done
        printf '%s' "$entries_edit_merge_beta" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_merge_i in $(seq 1 40); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in *"$entries_edit_merge_beta"*) break ;; esac
            sleep 0.25
        done
        entries_edit_merge_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_edit_merge_baseline" 6 200; then
            entries_edit_merge_win=$NEW_WIN
            entries_edit_merge_x=$NEW_X; entries_edit_merge_y=$NEW_Y
            entries_edit_merge_w=$NEW_W; entries_edit_merge_h=$NEW_H
            xdotool windowfocus "$entries_edit_merge_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$(( entries_edit_merge_x + entries_edit_merge_w * 120 / 444 ))" \
                "$(( entries_edit_merge_y + entries_edit_merge_h * 139 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove "$(( entries_edit_merge_x + entries_edit_merge_w * 379 / 444 ))" \
                "$(( entries_edit_merge_y + entries_edit_merge_h * 139 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool key --clearmodifiers ctrl+a 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key --clearmodifiers BackSpace 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool type --delay 40 "$entries_edit_merge_beta" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_EDIT_MERGE_DRAFT" 2>>/tmp/xinm-import.log || true
            entries_edit_merge_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_MERGE_DRAFT" \
                "$(( entries_edit_merge_x + entries_edit_merge_w * 280 / 444 ))" \
                "$(( entries_edit_merge_y + entries_edit_merge_h * 388 / 444 ))" \
                "$(( entries_edit_merge_w * 164 / 444 ))" \
                "$(( entries_edit_merge_h * 56 / 444 ))")
            xdotool mousemove "$(( entries_edit_merge_x + entries_edit_merge_w * 327 / 444 ))" \
                "$(( entries_edit_merge_y + entries_edit_merge_h * 415 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_EDIT_MERGE_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_EDIT_MERGE_SHOT" "$CLIPBOARD_EDIT_MERGE_CROP" \
                "$entries_edit_merge_x" "$entries_edit_merge_y" "$entries_edit_merge_w" "$entries_edit_merge_h"
            entries_edit_merge_captured=yes
            case " $(plasmashell_windows) " in *" $entries_edit_merge_win "*) entries_edit_merge_popup_visible=yes ;; esac
            read -r entries_edit_merge_bands entries_edit_merge_top_w <<<"$(clipboard_list_bands "$CLIPBOARD_EDIT_MERGE_SHOT" "$entries_edit_merge_x" "$entries_edit_merge_y" "$entries_edit_merge_w" "$entries_edit_merge_h")"
            entries_edit_merge_text_ink=$(clipboard_selected_row_ink "$CLIPBOARD_EDIT_MERGE_SHOT" "$entries_edit_merge_x" "$entries_edit_merge_y" "$entries_edit_merge_w" "$entries_edit_merge_h")
            entries_edit_merge_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_edit_merge_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
            if [ "$entries_edit_merge_history" = "(['${entries_edit_merge_beta}'],)" ]; then
                entries_edit_merge_done=yes
            fi
            if [ "$entries_edit_merge_contents" = "('${entries_edit_merge_beta}',)" ]; then
                entries_edit_merge_copied=yes
            fi
            if [ -n "${KLIPPER_DATABASE:-}" ]; then
                entries_edit_merge_uuid=$(printf '%s' "$entries_edit_merge_beta" | sha1sum | cut -d' ' -f1)
                entries_edit_merge_data_path="$(dirname "$KLIPPER_DATABASE")/data/${entries_edit_merge_uuid}/${entries_edit_merge_uuid}"
                if [ -s "$entries_edit_merge_data_path" ] && [ "$(cat "$entries_edit_merge_data_path")" = "$entries_edit_merge_beta" ]; then
                    entries_edit_merge_data_file=yes
                fi
            fi
        fi
        echo "entries_shortcut_clipboard_edit_merge_captured=${entries_edit_merge_captured:-no} popup=${entries_edit_merge_win:-none} popup_visible=${entries_edit_merge_popup_visible:-no} buttons_pixels=${entries_edit_merge_buttons_pixels:-0} bands=${entries_edit_merge_bands:-0} top_width=${entries_edit_merge_top_w:-0} text_ink=${entries_edit_merge_text_ink:-0} merged=${entries_edit_merge_done:-no} copied=${entries_edit_merge_copied:-no} data_file=${entries_edit_merge_data_file:-no} history=${entries_edit_merge_history:-none} contents=${entries_edit_merge_contents:-none}"
        if [ -n "${entries_edit_merge_win:-}" ]; then
            if case " $(plasmashell_windows) " in *" $entries_edit_merge_win "*) true ;; *) false ;; esac; then
                xdotool windowfocus "$entries_edit_merge_win" 2>>"$XDOTOOL_LOG" || true
                sleep 0.3
                xdotool key Escape 2>>"$XDOTOOL_LOG" || true
                sleep 0.6
                wait_window_gone "$entries_edit_merge_win" 4 || true
            fi
        fi
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_merge_i in $(seq 1 20); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in
                "(@as [],)"*) entries_edit_merge_cleared=yes; break ;;
            esac
            sleep 0.2
        done
        echo "entries_shortcut_clipboard_edit_merge_cleared=${entries_edit_merge_cleared:-no}"

        # Reverse duplicate edit merge (r32): seed alpha then beta (beta top),
        # edit row 1 (beta) to the lower row's alpha text. This exercises the
        # duplicateRow < row index adjustment; the old row's data folder must
        # be deleted while data/<alpha-uuid>/ is overwritten and kept.
        entries_edit_merge_rev_alpha="XinM Clipboard r32 reverse alpha"
        entries_edit_merge_rev_beta="XinM Clipboard r32 reverse beta"
        printf '%s' "$entries_edit_merge_rev_alpha" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_merge_i in $(seq 1 40); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in *"$entries_edit_merge_rev_alpha"*) break ;; esac
            sleep 0.25
        done
        printf '%s' "$entries_edit_merge_rev_beta" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_merge_i in $(seq 1 40); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in *"$entries_edit_merge_rev_beta"*) break ;; esac
            sleep 0.25
        done
        entries_edit_merge_rev_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_edit_merge_rev_baseline" 6 200; then
            entries_edit_merge_rev_win=$NEW_WIN
            entries_edit_merge_rev_x=$NEW_X; entries_edit_merge_rev_y=$NEW_Y
            entries_edit_merge_rev_w=$NEW_W; entries_edit_merge_rev_h=$NEW_H
            xdotool windowfocus "$entries_edit_merge_rev_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$(( entries_edit_merge_rev_x + entries_edit_merge_rev_w * 120 / 444 ))" \
                "$(( entries_edit_merge_rev_y + entries_edit_merge_rev_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove "$(( entries_edit_merge_rev_x + entries_edit_merge_rev_w * 379 / 444 ))" \
                "$(( entries_edit_merge_rev_y + entries_edit_merge_rev_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool key --clearmodifiers ctrl+a 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key --clearmodifiers BackSpace 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool type --delay 40 "$entries_edit_merge_rev_alpha" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_EDIT_MERGE_REV_DRAFT" 2>>/tmp/xinm-import.log || true
            entries_edit_merge_rev_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_MERGE_REV_DRAFT" \
                "$(( entries_edit_merge_rev_x + entries_edit_merge_rev_w * 280 / 444 ))" \
                "$(( entries_edit_merge_rev_y + entries_edit_merge_rev_h * 388 / 444 ))" \
                "$(( entries_edit_merge_rev_w * 164 / 444 ))" \
                "$(( entries_edit_merge_rev_h * 56 / 444 ))")
            xdotool mousemove "$(( entries_edit_merge_rev_x + entries_edit_merge_rev_w * 327 / 444 ))" \
                "$(( entries_edit_merge_rev_y + entries_edit_merge_rev_h * 415 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_EDIT_MERGE_REV_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_EDIT_MERGE_REV_SHOT" "$CLIPBOARD_EDIT_MERGE_REV_CROP" \
                "$entries_edit_merge_rev_x" "$entries_edit_merge_rev_y" "$entries_edit_merge_rev_w" "$entries_edit_merge_rev_h"
            entries_edit_merge_rev_captured=yes
            case " $(plasmashell_windows) " in *" $entries_edit_merge_rev_win "*) entries_edit_merge_rev_popup_visible=yes ;; esac
            entries_edit_merge_rev_text_ink=$(clipboard_selected_row_ink "$CLIPBOARD_EDIT_MERGE_REV_SHOT" "$entries_edit_merge_rev_x" "$entries_edit_merge_rev_y" "$entries_edit_merge_rev_w" "$entries_edit_merge_rev_h")
            entries_edit_merge_rev_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_edit_merge_rev_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
            if [ "$entries_edit_merge_rev_history" = "(['${entries_edit_merge_rev_alpha}'],)" ]; then
                entries_edit_merge_rev_done=yes
            fi
            if [ "$entries_edit_merge_rev_contents" = "('${entries_edit_merge_rev_alpha}',)" ]; then
                entries_edit_merge_rev_copied=yes
            fi
            if [ -n "${KLIPPER_DATABASE:-}" ]; then
                entries_edit_merge_rev_uuid=$(printf '%s' "$entries_edit_merge_rev_alpha" | sha1sum | cut -d' ' -f1)
                entries_edit_merge_rev_data_path="$(dirname "$KLIPPER_DATABASE")/data/${entries_edit_merge_rev_uuid}/${entries_edit_merge_rev_uuid}"
                if [ -s "$entries_edit_merge_rev_data_path" ] && [ "$(cat "$entries_edit_merge_rev_data_path")" = "$entries_edit_merge_rev_alpha" ]; then
                    entries_edit_merge_rev_data_file=yes
                fi
                entries_edit_merge_rev_old_uuid=$(printf '%s' "$entries_edit_merge_rev_beta" | sha1sum | cut -d' ' -f1)
                entries_edit_merge_rev_old_path="$(dirname "$KLIPPER_DATABASE")/data/${entries_edit_merge_rev_old_uuid}"
                for entries_merge_i in $(seq 1 16); do
                    if [ ! -e "$entries_edit_merge_rev_old_path" ]; then
                        entries_edit_merge_rev_old_removed=yes
                        break
                    fi
                    sleep 0.25
                done
            fi
        fi
        echo "entries_shortcut_clipboard_edit_merge_reverse_captured=${entries_edit_merge_rev_captured:-no} popup=${entries_edit_merge_rev_win:-none} popup_visible=${entries_edit_merge_rev_popup_visible:-no} buttons_pixels=${entries_edit_merge_rev_buttons_pixels:-0} text_ink=${entries_edit_merge_rev_text_ink:-0} merged=${entries_edit_merge_rev_done:-no} copied=${entries_edit_merge_rev_copied:-no} data_file=${entries_edit_merge_rev_data_file:-no} old_data_removed=${entries_edit_merge_rev_old_removed:-no} history=${entries_edit_merge_rev_history:-none} contents=${entries_edit_merge_rev_contents:-none}"
        if [ -n "${entries_edit_merge_rev_win:-}" ]; then
            if case " $(plasmashell_windows) " in *" $entries_edit_merge_rev_win "*) true ;; *) false ;; esac; then
                xdotool windowfocus "$entries_edit_merge_rev_win" 2>>"$XDOTOOL_LOG" || true
                sleep 0.3
                xdotool key Escape 2>>"$XDOTOOL_LOG" || true
                sleep 0.6
                wait_window_gone "$entries_edit_merge_rev_win" 4 || true
            fi
        fi
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_merge_i in $(seq 1 20); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in
                "(@as [],)"*) entries_edit_merge_rev_cleared=yes; break ;;
            esac
            sleep 0.2
        done
        echo "entries_shortcut_clipboard_edit_merge_reverse_cleared=${entries_edit_merge_rev_cleared:-no}"

        # Save failure handling (r33): install a SQLite BEFORE UPDATE trigger
        # that aborts an UPDATE targeting the exact rollback beta text, then
        # try to merge row 2 (alpha) into the existing beta row. The duplicate
        # deletion and UPDATE/aux INSERT must roll back together: both history
        # entries, their order and both data files survive, and the clipboard
        # contents keep beta. EditPage must now stay open with the red error
        # label visible instead of closing and moving alpha to the top. The
        # failed save returns focus to the text area, so replacing the draft
        # with non-conflicting gamma text and saving again (trigger still
        # installed) must succeed, copy gamma and remove the old alpha data
        # folder. Then re-open EditPage and Save without changing gamma: that
        # unchanged save still closes the page without showing the error and
        # keeps history/clipboard intact.
        entries_edit_merge_rb_alpha="XinM Clipboard r33 rollback alpha"
        entries_edit_merge_rb_beta="XinM Clipboard r33 rollback beta"
        entries_edit_merge_rb_gamma="XinM Clipboard r33 retry gamma"
        printf '%s' "$entries_edit_merge_rb_alpha" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_merge_i in $(seq 1 40); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in *"$entries_edit_merge_rb_alpha"*) break ;; esac
            sleep 0.25
        done
        printf '%s' "$entries_edit_merge_rb_beta" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_merge_i in $(seq 1 40); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in *"$entries_edit_merge_rb_beta"*) break ;; esac
            sleep 0.25
        done
        if [ -n "${KLIPPER_DATABASE:-}" ]; then
            entries_edit_merge_rb_trigger_out=$(python3 -c 'import sqlite3, sys
c = sqlite3.connect(sys.argv[1], timeout=10)
c.execute("DROP TRIGGER IF EXISTS xinm_fail_update")
target = sys.argv[2].replace("\x27", "\x27\x27")
c.execute(f"""CREATE TRIGGER xinm_fail_update BEFORE UPDATE ON main
WHEN NEW.text = \x27{target}\x27
BEGIN SELECT RAISE(ABORT, \x27xinm injected failure\x27); END;""")
c.commit(); c.close(); print("yes")' "$KLIPPER_DATABASE" "$entries_edit_merge_rb_beta" 2>/dev/null || true)
            if [ "$entries_edit_merge_rb_trigger_out" = yes ]; then
                entries_edit_merge_rb_trigger_created=yes
            fi
        fi
        entries_edit_merge_rb_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_edit_merge_rb_baseline" 6 200; then
            entries_edit_merge_rb_win=$NEW_WIN
            entries_edit_merge_rb_x=$NEW_X; entries_edit_merge_rb_y=$NEW_Y
            entries_edit_merge_rb_w=$NEW_W; entries_edit_merge_rb_h=$NEW_H
            xdotool windowfocus "$entries_edit_merge_rb_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 120 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 139 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 379 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 139 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool key --clearmodifiers ctrl+a 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key --clearmodifiers BackSpace 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool type --delay 40 "$entries_edit_merge_rb_beta" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_EDIT_MERGE_RB_DRAFT" 2>>/tmp/xinm-import.log || true
            entries_edit_merge_rb_buttons_pixels=$(diff_region "$CLIPBOARD_APPLET_SHOT" "$CLIPBOARD_EDIT_MERGE_RB_DRAFT" \
                "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 280 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 388 / 444 ))" \
                "$(( entries_edit_merge_rb_w * 164 / 444 ))" \
                "$(( entries_edit_merge_rb_h * 56 / 444 ))")
            xdotool mousemove "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 327 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 416 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_EDIT_MERGE_RB_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_EDIT_MERGE_RB_SHOT" "$CLIPBOARD_EDIT_MERGE_RB_CROP" \
                "$entries_edit_merge_rb_x" "$entries_edit_merge_rb_y" "$entries_edit_merge_rb_w" "$entries_edit_merge_rb_h"
            entries_edit_merge_rb_captured=yes
            case " $(plasmashell_windows) " in *" $entries_edit_merge_rb_win "*) entries_edit_merge_rb_popup_visible=yes ;; esac
            entries_edit_merge_rb_error_pixels=$(clipboard_error_text_pixels "$CLIPBOARD_EDIT_MERGE_RB_SHOT" \
                "$entries_edit_merge_rb_x" "$entries_edit_merge_rb_y" "$entries_edit_merge_rb_w" "$entries_edit_merge_rb_h")
            entries_edit_merge_rb_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_edit_merge_rb_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
            if [ "$entries_edit_merge_rb_history" = "(['${entries_edit_merge_rb_beta}', '${entries_edit_merge_rb_alpha}'],)" ]; then
                entries_edit_merge_rb_history_preserved=yes
            fi
            if [ "$entries_edit_merge_rb_contents" = "('${entries_edit_merge_rb_beta}',)" ]; then
                entries_edit_merge_rb_contents_unchanged=yes
            fi
            if [ -n "${KLIPPER_DATABASE:-}" ]; then
                entries_edit_merge_rb_db_count=$(python3 -c 'import sqlite3, sys
c = sqlite3.connect(sys.argv[1], timeout=10)
print(c.execute("SELECT count(*) FROM main").fetchone()[0])
c.close()' "$KLIPPER_DATABASE" 2>/dev/null || echo 0)
                entries_edit_merge_rb_alpha_uuid=$(printf '%s' "$entries_edit_merge_rb_alpha" | sha1sum | cut -d' ' -f1)
                entries_edit_merge_rb_beta_uuid=$(printf '%s' "$entries_edit_merge_rb_beta" | sha1sum | cut -d' ' -f1)
                entries_edit_merge_rb_alpha_path="$(dirname "$KLIPPER_DATABASE")/data/${entries_edit_merge_rb_alpha_uuid}/${entries_edit_merge_rb_alpha_uuid}"
                entries_edit_merge_rb_beta_path="$(dirname "$KLIPPER_DATABASE")/data/${entries_edit_merge_rb_beta_uuid}/${entries_edit_merge_rb_beta_uuid}"
                if [ -s "$entries_edit_merge_rb_alpha_path" ] && [ "$(cat "$entries_edit_merge_rb_alpha_path")" = "$entries_edit_merge_rb_alpha" ]; then
                    entries_edit_merge_rb_data_alpha=yes
                fi
                if [ -s "$entries_edit_merge_rb_beta_path" ] && [ "$(cat "$entries_edit_merge_rb_beta_path")" = "$entries_edit_merge_rb_beta" ]; then
                    entries_edit_merge_rb_data_beta=yes
                fi
            fi
            # The failed save returns keyboard focus to the text area, so the
            # draft can be replaced directly and saved again. Gamma does not
            # match the injected trigger and must apply normally.
            xdotool key --clearmodifiers ctrl+a 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key --clearmodifiers BackSpace 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool type --delay 40 "$entries_edit_merge_rb_gamma" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool mousemove "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 327 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 416 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root "$CLIPBOARD_EDIT_MERGE_RETRY_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_EDIT_MERGE_RETRY_SHOT" "$CLIPBOARD_EDIT_MERGE_RETRY_CROP" \
                "$entries_edit_merge_rb_x" "$entries_edit_merge_rb_y" "$entries_edit_merge_rb_w" "$entries_edit_merge_rb_h"
            entries_edit_merge_rb_retry_captured=yes
            case " $(plasmashell_windows) " in *" $entries_edit_merge_rb_win "*) entries_edit_merge_rb_retry_popup_visible=yes ;; esac
            entries_edit_merge_rb_retry_text_ink=$(clipboard_selected_row_ink "$CLIPBOARD_EDIT_MERGE_RETRY_SHOT" \
                "$entries_edit_merge_rb_x" "$entries_edit_merge_rb_y" "$entries_edit_merge_rb_w" "$entries_edit_merge_rb_h")
            entries_edit_merge_rb_retry_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_edit_merge_rb_retry_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
            if [ "$entries_edit_merge_rb_retry_history" = "(['${entries_edit_merge_rb_gamma}', '${entries_edit_merge_rb_beta}'],)" ]; then
                entries_edit_merge_rb_retry_done=yes
            fi
            if [ "$entries_edit_merge_rb_retry_contents" = "('${entries_edit_merge_rb_gamma}',)" ]; then
                entries_edit_merge_rb_retry_copied=yes
            fi
            if [ -n "${KLIPPER_DATABASE:-}" ]; then
                entries_edit_merge_rb_retry_db_count=$(python3 -c 'import sqlite3, sys
c = sqlite3.connect(sys.argv[1], timeout=10)
print(c.execute("SELECT count(*) FROM main").fetchone()[0])
c.close()' "$KLIPPER_DATABASE" 2>/dev/null || echo 0)
                entries_edit_merge_rb_gamma_uuid=$(printf '%s' "$entries_edit_merge_rb_gamma" | sha1sum | cut -d' ' -f1)
                entries_edit_merge_rb_gamma_path="$(dirname "$KLIPPER_DATABASE")/data/${entries_edit_merge_rb_gamma_uuid}/${entries_edit_merge_rb_gamma_uuid}"
                if [ -s "$entries_edit_merge_rb_gamma_path" ] && [ "$(cat "$entries_edit_merge_rb_gamma_path")" = "$entries_edit_merge_rb_gamma" ]; then
                    entries_edit_merge_rb_retry_data_gamma=yes
                fi
                for entries_merge_i in $(seq 1 24); do
                    if [ ! -e "$(dirname "$KLIPPER_DATABASE")/data/${entries_edit_merge_rb_alpha_uuid}" ]; then
                        entries_edit_merge_rb_retry_old_removed=yes
                        break
                    fi
                    sleep 0.25
                done
            fi
            # Unchanged Save on the top gamma row: skip setData, close EditPage
            # normally, show no error and keep history/clipboard as-is.
            xdotool mousemove "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 120 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 379 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool mousemove "$(( entries_edit_merge_rb_x + entries_edit_merge_rb_w * 327 / 444 ))" \
                "$(( entries_edit_merge_rb_y + entries_edit_merge_rb_h * 416 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root /tmp/xinm-tray-clipboard-edit-unchanged.png 2>>/tmp/xinm-import.log || true
            entries_edit_merge_rb_retry_unchanged_captured=yes
            case " $(plasmashell_windows) " in *" $entries_edit_merge_rb_win "*) entries_edit_merge_rb_retry_unchanged_popup_visible=yes ;; esac
            entries_edit_merge_rb_retry_unchanged_error_pixels=$(clipboard_error_text_pixels /tmp/xinm-tray-clipboard-edit-unchanged.png \
                "$entries_edit_merge_rb_x" "$entries_edit_merge_rb_y" "$entries_edit_merge_rb_w" "$entries_edit_merge_rb_h")
            entries_edit_merge_rb_retry_unchanged_text_ink=$(clipboard_selected_row_ink /tmp/xinm-tray-clipboard-edit-unchanged.png \
                "$entries_edit_merge_rb_x" "$entries_edit_merge_rb_y" "$entries_edit_merge_rb_w" "$entries_edit_merge_rb_h")
            entries_edit_merge_rb_retry_unchanged_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_edit_merge_rb_retry_unchanged_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
            if [ "${entries_edit_merge_rb_retry_unchanged_error_pixels:-1}" -eq 0 ] \
               && [ "$entries_edit_merge_rb_retry_unchanged_history" = "(['${entries_edit_merge_rb_gamma}', '${entries_edit_merge_rb_beta}'],)" ] \
               && [ "$entries_edit_merge_rb_retry_unchanged_contents" = "('${entries_edit_merge_rb_gamma}',)" ]; then
                entries_edit_merge_rb_retry_unchanged_clean=yes
            fi
        fi
        if [ -n "${KLIPPER_DATABASE:-}" ]; then
            entries_edit_merge_rb_drop_out=$(python3 -c 'import sqlite3, sys
c = sqlite3.connect(sys.argv[1], timeout=10)
c.execute("DROP TRIGGER IF EXISTS xinm_fail_update")
c.commit(); c.close(); print("yes")' "$KLIPPER_DATABASE" 2>/dev/null || true)
            if [ "$entries_edit_merge_rb_drop_out" = yes ]; then
                entries_edit_merge_rb_trigger_dropped=yes
            fi
        fi
        echo "entries_shortcut_clipboard_edit_merge_rollback_captured=${entries_edit_merge_rb_captured:-no} popup=${entries_edit_merge_rb_win:-none} popup_visible=${entries_edit_merge_rb_popup_visible:-no} buttons_pixels=${entries_edit_merge_rb_buttons_pixels:-0} error_pixels=${entries_edit_merge_rb_error_pixels:-0} trigger_created=${entries_edit_merge_rb_trigger_created:-no} trigger_dropped=${entries_edit_merge_rb_trigger_dropped:-no} preserved=${entries_edit_merge_rb_history_preserved:-no} unchanged=${entries_edit_merge_rb_contents_unchanged:-no} db_count=${entries_edit_merge_rb_db_count:-0} data_alpha=${entries_edit_merge_rb_data_alpha:-no} data_beta=${entries_edit_merge_rb_data_beta:-no} history=${entries_edit_merge_rb_history:-none} contents=${entries_edit_merge_rb_contents:-none}"
        echo "entries_shortcut_clipboard_edit_merge_rollback_retry_captured=${entries_edit_merge_rb_retry_captured:-no} popup_visible=${entries_edit_merge_rb_retry_popup_visible:-no} text_ink=${entries_edit_merge_rb_retry_text_ink:-0} applied=${entries_edit_merge_rb_retry_done:-no} copied=${entries_edit_merge_rb_retry_copied:-no} db_count=${entries_edit_merge_rb_retry_db_count:-0} data_gamma=${entries_edit_merge_rb_retry_data_gamma:-no} old_data_removed=${entries_edit_merge_rb_retry_old_removed:-no} history=${entries_edit_merge_rb_retry_history:-none} contents=${entries_edit_merge_rb_retry_contents:-none}"
        echo "entries_shortcut_clipboard_edit_merge_rollback_unchanged_captured=${entries_edit_merge_rb_retry_unchanged_captured:-no} popup_visible=${entries_edit_merge_rb_retry_unchanged_popup_visible:-no} error_pixels=${entries_edit_merge_rb_retry_unchanged_error_pixels:-99} text_ink=${entries_edit_merge_rb_retry_unchanged_text_ink:-0} clean=${entries_edit_merge_rb_retry_unchanged_clean:-no}"
        if [ -n "${entries_edit_merge_rb_win:-}" ]; then
            if case " $(plasmashell_windows) " in *" $entries_edit_merge_rb_win "*) true ;; *) false ;; esac; then
                xdotool windowfocus "$entries_edit_merge_rb_win" 2>>"$XDOTOOL_LOG" || true
                sleep 0.3
                xdotool key Escape 2>>"$XDOTOOL_LOG" || true
                sleep 0.6
                wait_window_gone "$entries_edit_merge_rb_win" 4 || true
            fi
        fi
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_merge_i in $(seq 1 20); do
            entries_merge_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_merge_hist" in
                "(@as [],)"*) entries_edit_merge_rb_cleaned=yes; break ;;
            esac
            sleep 0.2
        done
        echo "entries_shortcut_clipboard_edit_merge_rollback_cleaned=${entries_edit_merge_rb_cleaned:-no}"

        # Real X11 clipboard sync (r34): HistoryModel writes payload files under
        # its database folder, but DatabaseRecordToMimeDataJob used to read
        # ~/.local/share/klipper/data, which made the actual CLIPBOARD/PRIMARY
        # empty after clicking a row or saving an edit. Verify the real X11
        # clipboard with xclip, including top-row click and unchanged Save when
        # the clipboard holds a password-hinted secret that Klipper ignores.
        entries_clip_sync_root="${XINM_KDE_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
        entries_clip_sync_helper="$entries_clip_sync_root/scripts/clipboard-seed-secret.py"
        entries_clip_sync_alpha="XinM Clipboard r34 alpha"
        entries_clip_sync_beta="XinM Clipboard r34 beta"
        entries_clip_sync_secret="XinM Clipboard r34 secret"
        entries_clip_sync_secret2="XinM Clipboard r34 secret2"
        entries_clip_sync_edited="XinM Clipboard r34 edited gamma"
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_clip_sync_i in $(seq 1 20); do
            entries_clip_sync_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_clip_sync_hist" in "(@as [],)"*) break ;; esac
            sleep 0.2
        done
        printf '%s' "$entries_clip_sync_alpha" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_clip_sync_i in $(seq 1 40); do
            entries_clip_sync_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_clip_sync_hist" in *"$entries_clip_sync_alpha"*) break ;; esac
            sleep 0.25
        done
        printf '%s' "$entries_clip_sync_beta" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_clip_sync_i in $(seq 1 40); do
            entries_clip_sync_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_clip_sync_hist" in *"$entries_clip_sync_beta"*) break ;; esac
            sleep 0.25
        done

        # A) Click row 2 (alpha): it moves to the top and both real X11
        # selections must carry alpha.
        entries_clip_sync_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_clip_sync_baseline" 6 200; then
            entries_clip_sync_row_win=$NEW_WIN
            entries_clip_sync_row_x=$NEW_X; entries_clip_sync_row_y=$NEW_Y
            entries_clip_sync_row_w=$NEW_W; entries_clip_sync_row_h=$NEW_H
            xdotool windowfocus "$entries_clip_sync_row_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$(( entries_clip_sync_row_x + entries_clip_sync_row_w * 120 / 444 ))" \
                "$(( entries_clip_sync_row_y + entries_clip_sync_row_h * 139 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            for entries_clip_sync_i in $(seq 1 20); do
                [ "$(clipboard_x11_text)" = "$entries_clip_sync_alpha" ] && break
                sleep 0.2
            done
            entries_clip_sync_row_clipboard=$(clipboard_x11_text)
            entries_clip_sync_row_primary=$(clipboard_x11_primary_text)
            entries_clip_sync_row_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "$entries_clip_sync_row_clipboard" = "$entries_clip_sync_alpha" ] \
               && [ "$entries_clip_sync_row_primary" = "$entries_clip_sync_alpha" ] \
               && [ "$entries_clip_sync_row_history" = "(['${entries_clip_sync_alpha}', '${entries_clip_sync_beta}'],)" ]; then
                entries_clip_sync_row_ok=yes
            fi
        fi

        # B) Put a secret-hinted clipboard in place (Klipper ignores it, so the
        # history top remains alpha), then click the top row: the real
        # clipboard must switch from the secret to alpha.
        python3 "$entries_clip_sync_helper" --hold 30 "$entries_clip_sync_secret" \
            >>/tmp/xinm-clipboard-seed-secret.log 2>&1 &
        entries_clip_sync_secret_pid=$!
        for entries_clip_sync_i in $(seq 1 30); do
            [ "$(clipboard_x11_text)" = "$entries_clip_sync_secret" ] && break
            sleep 0.2
        done
        entries_clip_sync_secret_before=$(clipboard_x11_text)
        entries_clip_sync_secret_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
        entries_clip_sync_top_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_clip_sync_top_baseline" 6 200; then
            entries_clip_sync_top_win=$NEW_WIN
            entries_clip_sync_top_x=$NEW_X; entries_clip_sync_top_y=$NEW_Y
            entries_clip_sync_top_w=$NEW_W; entries_clip_sync_top_h=$NEW_H
            xdotool windowfocus "$entries_clip_sync_top_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$(( entries_clip_sync_top_x + entries_clip_sync_top_w * 120 / 444 ))" \
                "$(( entries_clip_sync_top_y + entries_clip_sync_top_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            for entries_clip_sync_i in $(seq 1 20); do
                [ "$(clipboard_x11_text)" = "$entries_clip_sync_alpha" ] && break
                sleep 0.2
            done
            entries_clip_sync_top_clipboard=$(clipboard_x11_text)
            entries_clip_sync_top_primary=$(clipboard_x11_primary_text)
            entries_clip_sync_top_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "$entries_clip_sync_secret_before" = "$entries_clip_sync_secret" ] \
               && [ "$entries_clip_sync_secret_hist" = "(['${entries_clip_sync_alpha}', '${entries_clip_sync_beta}'],)" ] \
               && [ "$entries_clip_sync_top_clipboard" = "$entries_clip_sync_alpha" ] \
               && [ "$entries_clip_sync_top_primary" = "$entries_clip_sync_alpha" ] \
               && [ "$entries_clip_sync_top_history" = "(['${entries_clip_sync_alpha}', '${entries_clip_sync_beta}'],)" ]; then
                entries_clip_sync_top_ok=yes
            fi
        fi
        kill "$entries_clip_sync_secret_pid" 2>/dev/null || true
        wait "$entries_clip_sync_secret_pid" 2>/dev/null || true

        # C) Same secret clipboard, then open EditPage on alpha and Save without
        # changing the text: moveToTop(0) must refresh the real clipboard too.
        python3 "$entries_clip_sync_helper" --hold 30 "$entries_clip_sync_secret2" \
            >>/tmp/xinm-clipboard-seed-secret.log 2>&1 &
        entries_clip_sync_secret_pid=$!
        for entries_clip_sync_i in $(seq 1 30); do
            [ "$(clipboard_x11_text)" = "$entries_clip_sync_secret2" ] && break
            sleep 0.2
        done
        entries_clip_sync_secret2_before=$(clipboard_x11_text)
        entries_clip_sync_unchanged_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_clip_sync_unchanged_baseline" 6 200; then
            entries_clip_sync_unchanged_win=$NEW_WIN
            entries_clip_sync_unchanged_x=$NEW_X; entries_clip_sync_unchanged_y=$NEW_Y
            entries_clip_sync_unchanged_w=$NEW_W; entries_clip_sync_unchanged_h=$NEW_H
            xdotool windowfocus "$entries_clip_sync_unchanged_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$(( entries_clip_sync_unchanged_x + entries_clip_sync_unchanged_w * 120 / 444 ))" \
                "$(( entries_clip_sync_unchanged_y + entries_clip_sync_unchanged_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove "$(( entries_clip_sync_unchanged_x + entries_clip_sync_unchanged_w * 379 / 444 ))" \
                "$(( entries_clip_sync_unchanged_y + entries_clip_sync_unchanged_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool mousemove "$(( entries_clip_sync_unchanged_x + entries_clip_sync_unchanged_w * 327 / 444 ))" \
                "$(( entries_clip_sync_unchanged_y + entries_clip_sync_unchanged_h * 415 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root /tmp/xinm-tray-clipboard-r34-unchanged.png 2>>/tmp/xinm-import.log || true
            for entries_clip_sync_i in $(seq 1 20); do
                [ "$(clipboard_x11_text)" = "$entries_clip_sync_alpha" ] && break
                sleep 0.2
            done
            entries_clip_sync_unchanged_popup=no
            case " $(plasmashell_windows) " in *" $entries_clip_sync_unchanged_win "*) entries_clip_sync_unchanged_popup=yes ;; esac
            entries_clip_sync_unchanged_error_pixels=$(clipboard_error_text_pixels /tmp/xinm-tray-clipboard-r34-unchanged.png \
                "$entries_clip_sync_unchanged_x" "$entries_clip_sync_unchanged_y" \
                "$entries_clip_sync_unchanged_w" "$entries_clip_sync_unchanged_h")
            entries_clip_sync_unchanged_clipboard=$(clipboard_x11_text)
            entries_clip_sync_unchanged_primary=$(clipboard_x11_primary_text)
            entries_clip_sync_unchanged_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "$entries_clip_sync_secret2_before" = "$entries_clip_sync_secret2" ] \
               && [ "$entries_clip_sync_unchanged_popup" = yes ] \
               && [ "${entries_clip_sync_unchanged_error_pixels:-1}" -eq 0 ] \
               && [ "$entries_clip_sync_unchanged_clipboard" = "$entries_clip_sync_alpha" ] \
               && [ "$entries_clip_sync_unchanged_primary" = "$entries_clip_sync_alpha" ] \
               && [ "$entries_clip_sync_unchanged_history" = "(['${entries_clip_sync_alpha}', '${entries_clip_sync_beta}'],)" ]; then
                entries_clip_sync_unchanged_ok=yes
            fi
            xdotool windowfocus "$entries_clip_sync_unchanged_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.6
            wait_window_gone "$entries_clip_sync_unchanged_win" 4 || true
        fi
        kill "$entries_clip_sync_secret_pid" 2>/dev/null || true
        wait "$entries_clip_sync_secret_pid" 2>/dev/null || true

        # D) Edit alpha to gamma and Save: the real clipboard/selection must
        # carry gamma as well as Klipper's history.
        entries_clip_sync_edited_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_clip_sync_edited_baseline" 6 200; then
            entries_clip_sync_edited_win=$NEW_WIN
            entries_clip_sync_edited_x=$NEW_X; entries_clip_sync_edited_y=$NEW_Y
            entries_clip_sync_edited_w=$NEW_W; entries_clip_sync_edited_h=$NEW_H
            xdotool windowfocus "$entries_clip_sync_edited_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove "$(( entries_clip_sync_edited_x + entries_clip_sync_edited_w * 120 / 444 ))" \
                "$(( entries_clip_sync_edited_y + entries_clip_sync_edited_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove "$(( entries_clip_sync_edited_x + entries_clip_sync_edited_w * 379 / 444 ))" \
                "$(( entries_clip_sync_edited_y + entries_clip_sync_edited_h * 104 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool key --clearmodifiers ctrl+a 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key --clearmodifiers BackSpace 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool type --delay 40 "$entries_clip_sync_edited" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool mousemove "$(( entries_clip_sync_edited_x + entries_clip_sync_edited_w * 327 / 444 ))" \
                "$(( entries_clip_sync_edited_y + entries_clip_sync_edited_h * 415 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            import -window root /tmp/xinm-tray-clipboard-r34-edited.png 2>>/tmp/xinm-import.log || true
            for entries_clip_sync_i in $(seq 1 20); do
                [ "$(clipboard_x11_text)" = "$entries_clip_sync_edited" ] && break
                sleep 0.2
            done
            entries_clip_sync_edited_popup=no
            case " $(plasmashell_windows) " in *" $entries_clip_sync_edited_win "*) entries_clip_sync_edited_popup=yes ;; esac
            entries_clip_sync_edited_clipboard=$(clipboard_x11_text)
            entries_clip_sync_edited_primary=$(clipboard_x11_primary_text)
            entries_clip_sync_edited_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_clip_sync_edited_contents=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardContents 2>/dev/null || true)
            if [ "$entries_clip_sync_edited_popup" = yes ] \
               && [ "$entries_clip_sync_edited_history" = "(['${entries_clip_sync_edited}', '${entries_clip_sync_beta}'],)" ] \
               && [ "$entries_clip_sync_edited_contents" = "('${entries_clip_sync_edited}',)" ] \
               && [ "$entries_clip_sync_edited_clipboard" = "$entries_clip_sync_edited" ] \
               && [ "$entries_clip_sync_edited_primary" = "$entries_clip_sync_edited" ]; then
                entries_clip_sync_edited_ok=yes
            fi
            xdotool windowfocus "$entries_clip_sync_edited_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.6
            wait_window_gone "$entries_clip_sync_edited_win" 4 || true
        fi
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_clip_sync_i in $(seq 1 20); do
            entries_clip_sync_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_clip_sync_hist" in "(@as [],)"*) entries_clip_sync_cleaned=yes; break ;; esac
            sleep 0.2
        done
        echo "entries_shortcut_clipboard_x11_row_copy=${entries_clip_sync_row_ok:-no} clipboard=${entries_clip_sync_row_clipboard:-|none} primary=${entries_clip_sync_row_primary:-|none} history=${entries_clip_sync_row_history:-none}"
        echo "entries_shortcut_clipboard_x11_top_row=${entries_clip_sync_top_ok:-no} secret=${entries_clip_sync_secret_before:-|none} clipboard=${entries_clip_sync_top_clipboard:-|none} primary=${entries_clip_sync_top_primary:-|none} history=${entries_clip_sync_top_history:-none}"
        echo "entries_shortcut_clipboard_x11_unchanged_save=${entries_clip_sync_unchanged_ok:-no} secret=${entries_clip_sync_secret2_before:-|none} popup=${entries_clip_sync_unchanged_popup:-no} error_pixels=${entries_clip_sync_unchanged_error_pixels:-99} clipboard=${entries_clip_sync_unchanged_clipboard:-|none} primary=${entries_clip_sync_unchanged_primary:-|none} history=${entries_clip_sync_unchanged_history:-none}"
        echo "entries_shortcut_clipboard_x11_edit_save=${entries_clip_sync_edited_ok:-no} popup=${entries_clip_sync_edited_popup:-no} clipboard=${entries_clip_sync_edited_clipboard:-|none} primary=${entries_clip_sync_edited_primary:-|none} history=${entries_clip_sync_edited_history:-none}"
        echo "entries_shortcut_clipboard_x11_cleaned=${entries_clip_sync_cleaned:-no}"

        # Keyboard shortcuts while the history list has focus (r35): ignore
        # Ctrl/Alt/Meta combinations (except Ctrl+V paste) and non-printable
        # text so shortcuts such as Ctrl+C/Ctrl+A cannot leak control
        # characters into the literal search filter and hide every row.
        entries_kbd_alpha="XinM Clipboard r35 alpha"
        entries_kbd_beta="XinM Clipboard r35 beta"
        entries_kbd_ctrl_ok=no
        entries_kbd_ctrl_a_ok=no
        entries_kbd_escape_closed=no
        entries_kbd_paste_ok=no
        entries_kbd_restored_ok=no
        entries_kbd_cleaned=no
        entries_kbd_before_history='none'
        entries_kbd_ctrl_history='none'
        entries_kbd_ctrl_a_history='none'
        entries_kbd_paste_history='none'
        entries_kbd_restored_history='none'
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_kbd_i in $(seq 1 20); do
            entries_kbd_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_kbd_hist" in "(@as [],)"*) break ;; esac
            sleep 0.2
        done
        printf '%s' "$entries_kbd_alpha" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_kbd_i in $(seq 1 40); do
            entries_kbd_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_kbd_hist" in *"$entries_kbd_alpha"*) break ;; esac
            sleep 0.25
        done
        printf '%s' "$entries_kbd_beta" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_kbd_i in $(seq 1 40); do
            entries_kbd_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_kbd_hist" in *"$entries_kbd_beta"*) break ;; esac
            sleep 0.25
        done
        entries_kbd_expected_history="(['${entries_kbd_beta}', '${entries_kbd_alpha}'],)"
        entries_kbd_before_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)

        entries_kbd_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_kbd_baseline" 6 200; then
            entries_kbd_win=$NEW_WIN
            entries_kbd_x=$NEW_X; entries_kbd_y=$NEW_Y
            entries_kbd_w=$NEW_W; entries_kbd_h=$NEW_H
            xdotool windowfocus "$entries_kbd_win" 2>>"$XDOTOOL_LOG" || true
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool key --clearmodifiers Down 2>>"$XDOTOOL_LOG" || true
            sleep 0.6
            import -window root "$CLIPBOARD_KBD_BEFORE" 2>>/tmp/xinm-import.log || true
            read -r entries_kbd_before_bands entries_kbd_before_w <<<"$(clipboard_list_bands "$CLIPBOARD_KBD_BEFORE" "$entries_kbd_x" "$entries_kbd_y" "$entries_kbd_w" "$entries_kbd_h")"
            xdotool key --clearmodifiers ctrl+c 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            import -window root "$CLIPBOARD_KBD_CTRL_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_KBD_CTRL_SHOT" "$CLIPBOARD_KBD_CTRL_CROP" \
                "$entries_kbd_x" "$entries_kbd_y" "$entries_kbd_w" "$entries_kbd_h"
            read -r entries_kbd_ctrl_bands entries_kbd_ctrl_w <<<"$(clipboard_list_bands "$CLIPBOARD_KBD_CTRL_SHOT" "$entries_kbd_x" "$entries_kbd_y" "$entries_kbd_w" "$entries_kbd_h")"
            entries_kbd_ctrl_diff=$(diff_region "$CLIPBOARD_KBD_BEFORE" "$CLIPBOARD_KBD_CTRL_SHOT" \
                "$entries_kbd_x" "$entries_kbd_y" "$entries_kbd_w" "$entries_kbd_h")
            entries_kbd_ctrl_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "${entries_kbd_before_bands:-0}" -ge 2 ] \
               && [ "${entries_kbd_ctrl_bands:-0}" -eq "${entries_kbd_before_bands:-0}" ] \
               && [ "${entries_kbd_ctrl_w:-0}" -eq "${entries_kbd_before_w:-0}" ] \
               && [ "${entries_kbd_ctrl_diff:-999}" -le 200 ] \
               && [ "$entries_kbd_ctrl_history" = "$entries_kbd_expected_history" ]; then
                entries_kbd_ctrl_ok=yes
            fi
            xdotool key --clearmodifiers ctrl+a 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            import -window root "$CLIPBOARD_KBD_CTRL_A" 2>>/tmp/xinm-import.log || true
            read -r entries_kbd_ctrl_a_bands entries_kbd_ctrl_a_w <<<"$(clipboard_list_bands "$CLIPBOARD_KBD_CTRL_A" "$entries_kbd_x" "$entries_kbd_y" "$entries_kbd_w" "$entries_kbd_h")"
            entries_kbd_ctrl_a_diff=$(diff_region "$CLIPBOARD_KBD_BEFORE" "$CLIPBOARD_KBD_CTRL_A" \
                "$entries_kbd_x" "$entries_kbd_y" "$entries_kbd_w" "$entries_kbd_h")
            entries_kbd_ctrl_a_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "${entries_kbd_ctrl_a_bands:-0}" -eq "${entries_kbd_before_bands:-0}" ] \
               && [ "${entries_kbd_ctrl_a_w:-0}" -eq "${entries_kbd_before_w:-0}" ] \
               && [ "${entries_kbd_ctrl_a_diff:-999}" -le 200 ] \
               && [ "$entries_kbd_ctrl_a_history" = "$entries_kbd_expected_history" ]; then
                entries_kbd_ctrl_a_ok=yes
            fi
            # Filter is still empty, so one Escape closes the popup directly.
            xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
            if wait_window_gone "$entries_kbd_win" 4; then
                entries_kbd_escape_closed=yes
            fi
            wait_window_gone "$entries_kbd_win" 1 || true

            # Reopen the popup and verify Ctrl+V still pastes into the filter.
            entries_kbd_baseline2=$(plasmashell_windows)
            xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
            xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
            xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
            xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
            xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
            if wait_new_window "$entries_kbd_baseline2" 6 200; then
                entries_kbd_paste_win=$NEW_WIN
                entries_kbd_paste_x=$NEW_X; entries_kbd_paste_y=$NEW_Y
                entries_kbd_paste_w=$NEW_W; entries_kbd_paste_h=$NEW_H
                xdotool windowfocus "$entries_kbd_paste_win" 2>>"$XDOTOOL_LOG" || true
                xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
                sleep 0.8
                xdotool key --clearmodifiers Down 2>>"$XDOTOOL_LOG" || true
                sleep 0.6
                xdotool key --clearmodifiers ctrl+v 2>>"$XDOTOOL_LOG" || true
                sleep 1.0
                import -window root "$CLIPBOARD_KBD_PASTE_SHOT" 2>>/tmp/xinm-import.log || true
                crop_region "$CLIPBOARD_KBD_PASTE_SHOT" "$CLIPBOARD_KBD_PASTE_CROP" \
                    "$entries_kbd_paste_x" "$entries_kbd_paste_y" "$entries_kbd_paste_w" "$entries_kbd_paste_h"
                read -r entries_kbd_paste_bands entries_kbd_paste_w <<<"$(clipboard_list_bands "$CLIPBOARD_KBD_PASTE_SHOT" "$entries_kbd_paste_x" "$entries_kbd_paste_y" "$entries_kbd_paste_w" "$entries_kbd_paste_h")"
                entries_kbd_paste_popup=no
                case " $(plasmashell_windows) " in *" $entries_kbd_paste_win "*) entries_kbd_paste_popup=yes ;; esac
                entries_kbd_paste_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                    --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
                if [ "$entries_kbd_paste_popup" = yes ] \
                   && [ "${entries_kbd_paste_bands:-0}" -eq 1 ] \
                   && [ "${entries_kbd_paste_w:-0}" -gt 0 ] \
                   && [ "$entries_kbd_paste_history" = "$entries_kbd_expected_history" ]; then
                    entries_kbd_paste_ok=yes
                fi
                xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
                sleep 0.8
                import -window root "$CLIPBOARD_KBD_RESTORED" 2>>/tmp/xinm-import.log || true
                read -r entries_kbd_restored_bands entries_kbd_restored_w <<<"$(clipboard_list_bands "$CLIPBOARD_KBD_RESTORED" "$entries_kbd_paste_x" "$entries_kbd_paste_y" "$entries_kbd_paste_w" "$entries_kbd_paste_h")"
                entries_kbd_restored_popup=no
                case " $(plasmashell_windows) " in *" $entries_kbd_paste_win "*) entries_kbd_restored_popup=yes ;; esac
                entries_kbd_restored_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                    --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
                if [ "$entries_kbd_restored_popup" = yes ] \
                   && [ "${entries_kbd_restored_bands:-0}" -ge 2 ] \
                   && [ "$entries_kbd_restored_history" = "$entries_kbd_expected_history" ]; then
                    entries_kbd_restored_ok=yes
                fi
                xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
                wait_window_gone "$entries_kbd_paste_win" 4 || true
            fi
        fi
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_kbd_i in $(seq 1 20); do
            entries_kbd_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_kbd_hist" in "(@as [],)"*) entries_kbd_cleaned=yes; break ;; esac
            sleep 0.2
        done
        echo "entries_shortcut_clipboard_kbd_ctrl=${entries_kbd_ctrl_ok:-no} bands_before=${entries_kbd_before_bands:-0}/${entries_kbd_before_w:-0} bands_after=${entries_kbd_ctrl_bands:-0}/${entries_kbd_ctrl_w:-0} diff=${entries_kbd_ctrl_diff:-999} history=${entries_kbd_ctrl_history:-none}"
        echo "entries_shortcut_clipboard_kbd_ctrl_a=${entries_kbd_ctrl_a_ok:-no} bands=${entries_kbd_ctrl_a_bands:-0}/${entries_kbd_ctrl_a_w:-0} diff=${entries_kbd_ctrl_a_diff:-999} history=${entries_kbd_ctrl_a_history:-none}"
        echo "entries_shortcut_clipboard_kbd_escape_closed=${entries_kbd_escape_closed:-no}"
        echo "entries_shortcut_clipboard_kbd_paste=${entries_kbd_paste_ok:-no} popup=${entries_kbd_paste_popup:-no} bands=${entries_kbd_paste_bands:-0}/${entries_kbd_paste_w:-0} history=${entries_kbd_paste_history:-none}"
        echo "entries_shortcut_clipboard_kbd_restore=${entries_kbd_restored_ok:-no} popup=${entries_kbd_restored_popup:-no} bands=${entries_kbd_restored_bands:-0}/${entries_kbd_restored_w:-0} history=${entries_kbd_restored_history:-none}"
        echo "entries_shortcut_clipboard_kbd_cleaned=${entries_kbd_cleaned:-no}"
        # Invisible Alt+letter tool-button mnemonics and search focus restore
        # (r36). Edit alpha unchanged (it moves to the top), then Alt+F must
        # not delete it while the popup stays open and after reopen + Down.
        entries_mnemonic_edit_ok=no
        entries_mnemonic_altf_ok=no
        entries_mnemonic_filter_ok=no
        entries_mnemonic_reopen_ok=no
        entries_mnemonic_cleaned=no
        entries_mnemonic_alpha="XinM Clipboard r36 alpha"
        entries_mnemonic_beta="XinM Clipboard r36 beta"
        entries_mnemonic_secret="XinM Clipboard r36 secret"
        entries_mnemonic_secret2="XinM Clipboard r36 secret2"
        entries_mnemonic_expected_history="(['${entries_mnemonic_alpha}', '${entries_mnemonic_beta}'],)"
        entries_mnemonic_helper="$entries_clip_sync_helper"
        entries_mnemonic_win=""
        entries_mnemonic_reopen_win=""
        entries_mnemonic_edit_popup=no
        entries_mnemonic_altf_popup=no
        entries_mnemonic_filter_popup=no
        entries_mnemonic_filter_bands=99
        entries_mnemonic_filter_w=0
        entries_mnemonic_filter_clearx=0
        entries_mnemonic_filter_cleared_bands=0
        entries_mnemonic_filter_cleared_popup=no
        entries_mnemonic_closed_after_escape=no
        entries_mnemonic_reopen_popup=no
        entries_mnemonic_reopen_history=none
        entries_mnemonic_reopen_clip=none
        entries_mnemonic_reopen_z_bands=99
        entries_mnemonic_reopen_z_clearx=0
        entries_mnemonic_reopen_cleared_bands=0
        entries_mnemonic_reopen_cleared_popup=no
        entries_mnemonic_after_save_popup=no
        entries_mnemonic_after_save_clip=none
        entries_mnemonic_after_save_primary=none
        entries_mnemonic_after_save_history=none
        entries_mnemonic_altf_history=none
        entries_mnemonic_altf_clip=none
        entries_mnemonic_altf_error_pixels=99
        entries_mnemonic_filter_history=none
        entries_mnemonic_filter_cleared_history=none
        entries_mnemonic_secret_pid=""
        entries_mnemonic_secret2_pid=""
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_mnemonic_i in $(seq 1 20); do
            entries_mnemonic_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_mnemonic_hist" in "(@as [],)"*) break ;; esac
            sleep 0.2
        done
        sleep 1.6
        printf '%s' "$entries_mnemonic_alpha" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_mnemonic_i in $(seq 1 40); do
            entries_mnemonic_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_mnemonic_hist" in *"$entries_mnemonic_alpha"*) break ;; esac
            sleep 0.25
        done
        printf '%s' "$entries_mnemonic_beta" | xclip -selection clipboard -display "$DISPLAY" 2>/dev/null || true
        for entries_mnemonic_i in $(seq 1 40); do
            entries_mnemonic_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_mnemonic_hist" in *"$entries_mnemonic_beta"*) break ;; esac
            sleep 0.25
        done
        python3 "$entries_mnemonic_helper" --hold 90 "$entries_mnemonic_secret" \
            >>/tmp/xinm-clipboard-seed-secret.log 2>&1 &
        entries_mnemonic_secret_pid=$!
        for entries_mnemonic_i in $(seq 1 40); do
            [ "$(clipboard_x11_text)" = "$entries_mnemonic_secret" ] && break
            sleep 0.2
        done
        entries_mnemonic_baseline=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_mnemonic_baseline" 6 200; then
            entries_mnemonic_win=$NEW_WIN
            entries_mnemonic_x=$NEW_X; entries_mnemonic_y=$NEW_Y
            entries_mnemonic_w=$NEW_W; entries_mnemonic_h=$NEW_H
            xdotool windowfocus "$entries_mnemonic_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            # Row 2 (alpha, older): hover then click its Edit tool button.
            xdotool mousemove "$(( entries_mnemonic_x + entries_mnemonic_w * 120 / 444 ))" \
                "$(( entries_mnemonic_y + entries_mnemonic_h * 139 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool mousemove "$(( entries_mnemonic_x + entries_mnemonic_w * 379 / 444 ))" \
                "$(( entries_mnemonic_y + entries_mnemonic_h * 139 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.5
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            import -window root "$CLIPBOARD_MNEMONIC_EDIT_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_MNEMONIC_EDIT_SHOT" "$CLIPBOARD_MNEMONIC_EDIT_CROP" \
                "$entries_mnemonic_x" "$entries_mnemonic_y" "$entries_mnemonic_w" "$entries_mnemonic_h"
            # Save without changing alpha: it moves to the top and becomes the
            # real clipboard contents.
            xdotool mousemove "$(( entries_mnemonic_x + entries_mnemonic_w * 327 / 444 ))" \
                "$(( entries_mnemonic_y + entries_mnemonic_h * 415 / 444 ))" 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            xdotool click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.5
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.4
            for entries_mnemonic_i in $(seq 1 20); do
                [ "$(clipboard_x11_text)" = "$entries_mnemonic_alpha" ] && break
                sleep 0.2
            done
            entries_mnemonic_after_save_popup=no
            case " $(plasmashell_windows) " in *" $entries_mnemonic_win "*) entries_mnemonic_after_save_popup=yes ;; esac
            entries_mnemonic_after_save_clip=$(clipboard_x11_text)
            entries_mnemonic_after_save_primary=$(clipboard_x11_primary_text)
            entries_mnemonic_after_save_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "$entries_mnemonic_after_save_popup" = yes ] \
               && [ "$entries_mnemonic_after_save_clip" = "$entries_mnemonic_alpha" ] \
               && [ "$entries_mnemonic_after_save_primary" = "$entries_mnemonic_alpha" ] \
               && [ "$entries_mnemonic_after_save_history" = "$entries_mnemonic_expected_history" ]; then
                entries_mnemonic_edit_ok=yes
            fi
            # A2: Alt+F while the popup is still open after EditPage save.
            xdotool key --clearmodifiers alt+f 2>>"$XDOTOOL_LOG" || true
            sleep 0.9
            import -window root "$CLIPBOARD_MNEMONIC_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_MNEMONIC_SHOT" "$CLIPBOARD_MNEMONIC_CROP" \
                "$entries_mnemonic_x" "$entries_mnemonic_y" "$entries_mnemonic_w" "$entries_mnemonic_h"
            entries_mnemonic_altf_popup=no
            case " $(plasmashell_windows) " in *" $entries_mnemonic_win "*) entries_mnemonic_altf_popup=yes ;; esac
            entries_mnemonic_altf_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_mnemonic_altf_clip=$(clipboard_x11_text)
            entries_mnemonic_altf_error_pixels=$(clipboard_error_text_pixels "$CLIPBOARD_MNEMONIC_SHOT" \
                "$entries_mnemonic_x" "$entries_mnemonic_y" "$entries_mnemonic_w" "$entries_mnemonic_h")
            if [ "$entries_mnemonic_altf_popup" = yes ] \
               && [ "$entries_mnemonic_altf_history" = "$entries_mnemonic_expected_history" ] \
               && [ "$entries_mnemonic_altf_clip" = "$entries_mnemonic_alpha" ] \
               && [ "${entries_mnemonic_altf_error_pixels:-1}" -eq 0 ]; then
                entries_mnemonic_altf_ok=yes
            fi
            # Type z: focus was reset to the search field, so the list shows
            # No matches with the clear X visible while history stays intact.
            xdotool key --clearmodifiers z 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            import -window root "$CLIPBOARD_MNEMONIC_FILTER_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_MNEMONIC_FILTER_SHOT" "$CLIPBOARD_MNEMONIC_FILTER_CROP" \
                "$entries_mnemonic_x" "$entries_mnemonic_y" "$entries_mnemonic_w" "$entries_mnemonic_h"
            read -r entries_mnemonic_filter_bands entries_mnemonic_filter_w <<<"$(clipboard_list_bands "$CLIPBOARD_MNEMONIC_FILTER_SHOT" \
                "$entries_mnemonic_x" "$entries_mnemonic_y" "$entries_mnemonic_w" "$entries_mnemonic_h")"
            entries_mnemonic_filter_clearx=$(clipboard_search_clear_x_ink "$CLIPBOARD_MNEMONIC_FILTER_SHOT" \
                "$entries_mnemonic_x" "$entries_mnemonic_y" "$entries_mnemonic_w" "$entries_mnemonic_h")
            entries_mnemonic_filter_popup=no
            case " $(plasmashell_windows) " in *" $entries_mnemonic_win "*) entries_mnemonic_filter_popup=yes ;; esac
            entries_mnemonic_filter_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.7
            import -window root "$CLIPBOARD_MNEMONIC_FILTER_CLEARED" 2>>/tmp/xinm-import.log || true
            read -r entries_mnemonic_filter_cleared_bands entries_mnemonic_filter_cleared_w <<<"$(clipboard_list_bands "$CLIPBOARD_MNEMONIC_FILTER_CLEARED" \
                "$entries_mnemonic_x" "$entries_mnemonic_y" "$entries_mnemonic_w" "$entries_mnemonic_h")"
            entries_mnemonic_filter_cleared_popup=no
            case " $(plasmashell_windows) " in *" $entries_mnemonic_win "*) entries_mnemonic_filter_cleared_popup=yes ;; esac
            entries_mnemonic_filter_cleared_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "$entries_mnemonic_filter_popup" = yes ] \
               && [ "${entries_mnemonic_filter_bands:-99}" -eq 0 ] \
               && [ "${entries_mnemonic_filter_clearx:-0}" -ge 150 ] \
               && [ "$entries_mnemonic_filter_history" = "$entries_mnemonic_expected_history" ] \
               && [ "$entries_mnemonic_filter_cleared_popup" = yes ] \
               && [ "${entries_mnemonic_filter_cleared_bands:-0}" -ge 2 ] \
               && [ "$entries_mnemonic_filter_cleared_history" = "$entries_mnemonic_expected_history" ]; then
                entries_mnemonic_filter_ok=yes
            fi
            xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.7
            if wait_window_gone "$entries_mnemonic_win" 4; then
                entries_mnemonic_closed_after_escape=yes
            fi
        fi
        kill "$entries_mnemonic_secret_pid" 2>/dev/null || true
        wait "$entries_mnemonic_secret_pid" 2>/dev/null || true
        sleep 0.6
        sleep 0.4

        # B: reopen the popup with another secret owner, select the top row
        # with Down, and press Alt+F again: history and clipboard stay intact.
        python3 "$entries_mnemonic_helper" --hold 90 "$entries_mnemonic_secret2" \
            >>/tmp/xinm-clipboard-seed-secret.log 2>&1 &
        entries_mnemonic_secret2_pid=$!
        for entries_mnemonic_i in $(seq 1 40); do
            [ "$(clipboard_x11_text)" = "$entries_mnemonic_secret2" ] && break
            sleep 0.2
        done
        entries_mnemonic_baseline2=$(plasmashell_windows)
        xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
        xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
        xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
        xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
        if wait_new_window "$entries_mnemonic_baseline2" 6 200; then
            entries_mnemonic_reopen_win=$NEW_WIN
            entries_mnemonic_rx=$NEW_X; entries_mnemonic_ry=$NEW_Y
            entries_mnemonic_rw=$NEW_W; entries_mnemonic_rh=$NEW_H
            xdotool windowfocus "$entries_mnemonic_reopen_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            xdotool mousemove 100 100 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key --clearmodifiers Down 2>>"$XDOTOOL_LOG" || true
            sleep 0.6
            xdotool key --clearmodifiers alt+f 2>>"$XDOTOOL_LOG" || true
            sleep 0.9
            import -window root "$CLIPBOARD_MNEMONIC_REOPEN_SHOT" 2>>/tmp/xinm-import.log || true
            crop_region "$CLIPBOARD_MNEMONIC_REOPEN_SHOT" "$CLIPBOARD_MNEMONIC_REOPEN_CROP" \
                "$entries_mnemonic_rx" "$entries_mnemonic_ry" "$entries_mnemonic_rw" "$entries_mnemonic_rh"
            entries_mnemonic_reopen_popup=no
            case " $(plasmashell_windows) " in *" $entries_mnemonic_reopen_win "*) entries_mnemonic_reopen_popup=yes ;; esac
            entries_mnemonic_reopen_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            entries_mnemonic_reopen_clip=$(clipboard_x11_text)
            xdotool key --clearmodifiers z 2>>"$XDOTOOL_LOG" || true
            sleep 0.8
            import -window root "$CLIPBOARD_MNEMONIC_REOPEN_Z" 2>>/tmp/xinm-import.log || true
            read -r entries_mnemonic_reopen_z_bands entries_mnemonic_reopen_z_w <<<"$(clipboard_list_bands "$CLIPBOARD_MNEMONIC_REOPEN_Z" \
                "$entries_mnemonic_rx" "$entries_mnemonic_ry" "$entries_mnemonic_rw" "$entries_mnemonic_rh")"
            entries_mnemonic_reopen_z_clearx=$(clipboard_search_clear_x_ink "$CLIPBOARD_MNEMONIC_REOPEN_Z" \
                "$entries_mnemonic_rx" "$entries_mnemonic_ry" "$entries_mnemonic_rw" "$entries_mnemonic_rh")
            entries_mnemonic_reopen_z_popup=no
            case " $(plasmashell_windows) " in *" $entries_mnemonic_reopen_win "*) entries_mnemonic_reopen_z_popup=yes ;; esac
            xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
            sleep 0.7
            import -window root "$CLIPBOARD_MNEMONIC_REOPEN_CLEARED" 2>>/tmp/xinm-import.log || true
            read -r entries_mnemonic_reopen_cleared_bands entries_mnemonic_reopen_cleared_w <<<"$(clipboard_list_bands "$CLIPBOARD_MNEMONIC_REOPEN_CLEARED" \
                "$entries_mnemonic_rx" "$entries_mnemonic_ry" "$entries_mnemonic_rw" "$entries_mnemonic_rh")"
            entries_mnemonic_reopen_cleared_popup=no
            case " $(plasmashell_windows) " in *" $entries_mnemonic_reopen_win "*) entries_mnemonic_reopen_cleared_popup=yes ;; esac
            entries_mnemonic_reopen_cleared_history=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            if [ "$entries_mnemonic_reopen_popup" = yes ] \
               && [ "$entries_mnemonic_reopen_history" = "$entries_mnemonic_expected_history" ] \
               && [ "$entries_mnemonic_reopen_clip" = "$entries_mnemonic_secret2" ] \
               && [ "$entries_mnemonic_reopen_z_popup" = yes ] \
               && [ "${entries_mnemonic_reopen_z_bands:-99}" -eq 0 ] \
               && [ "${entries_mnemonic_reopen_z_clearx:-0}" -ge 150 ] \
               && [ "$entries_mnemonic_reopen_cleared_popup" = yes ] \
               && [ "${entries_mnemonic_reopen_cleared_bands:-0}" -ge 2 ] \
               && [ "$entries_mnemonic_reopen_cleared_history" = "$entries_mnemonic_expected_history" ]; then
                entries_mnemonic_reopen_ok=yes
            fi
            xdotool key --clearmodifiers Escape 2>>"$XDOTOOL_LOG" || true
            wait_window_gone "$entries_mnemonic_reopen_win" 4 || true
        fi
        kill "$entries_mnemonic_secret2_pid" 2>/dev/null || true
        wait "$entries_mnemonic_secret2_pid" 2>/dev/null || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardHistory >/dev/null 2>&1 || true
        gdbus call --session --dest org.kde.klipper --object-path /klipper \
            --method org.kde.klipper.klipper.clearClipboardContents >/dev/null 2>&1 || true
        for entries_mnemonic_i in $(seq 1 20); do
            entries_mnemonic_hist=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
                --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
            case "$entries_mnemonic_hist" in "(@as [],)"*) entries_mnemonic_cleaned=yes; break ;; esac
            sleep 0.2
        done
        echo "entries_shortcut_clipboard_mnemonic_edit=${entries_mnemonic_edit_ok:-no} clipboard=${entries_mnemonic_after_save_clip:-none} primary=${entries_mnemonic_after_save_primary:-none} history=${entries_mnemonic_after_save_history:-none}"
        echo "entries_shortcut_clipboard_mnemonic_altf=${entries_mnemonic_altf_ok:-no} popup=${entries_mnemonic_altf_popup:-no} error_pixels=${entries_mnemonic_altf_error_pixels:-99} clipboard=${entries_mnemonic_altf_clip:-none} history=${entries_mnemonic_altf_history:-none}"
        echo "entries_shortcut_clipboard_mnemonic_filter=${entries_mnemonic_filter_ok:-no} popup=${entries_mnemonic_filter_popup:-no} bands=${entries_mnemonic_filter_bands:-0}/${entries_mnemonic_filter_w:-0} clearx=${entries_mnemonic_filter_clearx:-0} after_escape_popup=${entries_mnemonic_filter_cleared_popup:-no} after_escape_bands=${entries_mnemonic_filter_cleared_bands:-0}/${entries_mnemonic_filter_cleared_w:-0} history=${entries_mnemonic_filter_history:-none}"
        echo "entries_shortcut_clipboard_mnemonic_reopen=${entries_mnemonic_reopen_ok:-no} popup=${entries_mnemonic_reopen_popup:-no} clipboard=${entries_mnemonic_reopen_clip:-none} history=${entries_mnemonic_reopen_history:-none} z_bands=${entries_mnemonic_reopen_z_bands:-0}/${entries_mnemonic_reopen_z_w:-0} z_clearx=${entries_mnemonic_reopen_z_clearx:-0} cleared_popup=${entries_mnemonic_reopen_cleared_popup:-no} cleared_bands=${entries_mnemonic_reopen_cleared_bands:-0}/${entries_mnemonic_reopen_cleared_w:-0} cleared_history=${entries_mnemonic_reopen_cleared_history:-none}"
        echo "entries_shortcut_clipboard_mnemonic_escape_closed=${entries_mnemonic_closed_after_escape:-no}"
        echo "entries_shortcut_clipboard_mnemonic_cleaned=${entries_mnemonic_cleaned:-no}"
        # Escape with an empty filter closes the popup when it is still open
        # after search testing / cancel path.
        if case " $(plasmashell_windows) " in *" $entries_popup_win "*) true ;; *) false ;; esac; then
            xdotool windowfocus "$entries_popup_win" 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        fi
    else
        xdotool key --window "$entries_popup_win" Escape 2>>"$XDOTOOL_LOG" || true
    fi
    sleep 1.2
    wait_window_gone "$entries_popup_win" 5 || true
fi
entries_dismiss_x=$(( X + WIDTH * 63 / 720 ))
entries_dismiss_y=$(( Y + HEIGHT * 300 / 540 ))
xdotool mousemove "$entries_dismiss_x" "$entries_dismiss_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 0.8
import -window root "$ENTRIES_DISMISSED" 2>>/tmp/xinm-import.log || true
entries_popup_dismissed=$(diff_region "$ENTRIES_BASE" "$ENTRIES_DISMISSED" 1350 0 570 "${panel_top:-1016}")
echo "entries_shortcut_popup_geometry=$entries_popup_geometry entries_shortcut_popup_focus=$entries_popup_focus entries_shortcut_popup_name=${entries_popup_name:-none}"
echo "entries_shortcut_popup_dismissed_pixels=${entries_popup_dismissed:-999999}"
entries_clipboard_load_errors=$(grep -c 'error when loading applet "org.kde.plasma.clipboard"' /tmp/xinm-plasmashell.log 2>/dev/null || true)
echo "entries_shortcut_clipboard_load_errors=${entries_clipboard_load_errors:-0}"
pkill -x xclip 2>/dev/null || true
# Restore the empty-clipboard tray state so the marker item does not leave the
# Clipboard applet Active/visible in the panel during the later OK/OK2 panel
# baseline checks. The UI Clear History path above already does this when it
# succeeds; the D-Bus calls remain as an idempotent fallback.
gdbus call --session --dest org.kde.klipper --object-path /klipper \
    --method org.kde.klipper.klipper.clearClipboardHistory > /tmp/xinm-klipper-clear.txt 2>&1 || true
gdbus call --session --dest org.kde.klipper --object-path /klipper \
    --method org.kde.klipper.klipper.clearClipboardContents >> /tmp/xinm-klipper-clear.txt 2>&1 || true
sleep 0.8
entries_clipboard_history_after_clear=$(gdbus call --session --dest org.kde.klipper --object-path /klipper \
    --method org.kde.klipper.klipper.getClipboardHistoryMenu 2>/dev/null || true)
entries_clipboard_cleared=yes
case "$entries_clipboard_history_after_clear" in
    *"$entries_clipboard_marker"*|*"$entries_clipboard_filter_marker"*) entries_clipboard_cleared=no ;;
esac
echo "entries_shortcut_clipboard_cleared=$entries_clipboard_cleared entries_shortcut_clipboard_history_after_clear=${entries_clipboard_history_after_clear:-none}"

# Clear button: the recorded row can be wider, so locate the rightmost small
# purple cluster in the shortcut column instead of reusing the initial x.
entries_clear_pos=$(find_entries_clear_button "$ENTRIES_SHORTCUT_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r entries_clear_x entries_clear_y <<<"$entries_clear_pos"
echo "entries_shortcut_clear_button_at=${entries_clear_x:-0},${entries_clear_y:-0}"
entries_cleared_row_diff=0
entries_before_clear_apply_state=""
entries_before_clear_apply_kga=""
entries_clear_ms=""
entries_after_clear_state=""
entries_after_clear_kga=""
entries_cleared_triggers=""
if [ "${entries_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$entries_clear_x" "$entries_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$ENTRIES_CLEARED" 2>>/tmp/xinm-import.log || true
    entries_cleared_row_diff=$(diff_region "$ENTRIES_SHORTCUT_SHOT" "$ENTRIES_CLEARED" \
        $(( X + WIDTH * 380 / 720 )) $(( Y + HEIGHT * 382 / 540 )) \
        $(( WIDTH * 285 / 720 )) $(( HEIGHT * 44 / 540 )))
    entries_before_clear_apply_state=$(tray_applet_config "$entry_plugin")
    entries_kga_before_clear_apply=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
        --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
    printf '%s\n' "$entries_kga_before_clear_apply" > /tmp/xinm-kga-applet-entries-before-clear-apply.txt
    entries_before_clear_apply_kga=$(kga_action_summary /tmp/xinm-kga-applet-entries-before-clear-apply.txt "activate widget $entry_id")
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    entries_clear_target="$entry_id none"
    wait_tray_applet_value "$entry_plugin" "$entries_clear_target" 12 || true
    entries_clear_ms=$TRAY_APPLET_MS
    entries_after_clear_state=$TRAY_APPLET_STATE
    sleep 1
    entries_kga_after_clear=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
        --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
    printf '%s\n' "$entries_kga_after_clear" > /tmp/xinm-kga-applet-entries-after-clear.txt
    entries_after_clear_kga=$(kga_action_summary /tmp/xinm-kga-applet-entries-after-clear.txt "activate widget $entry_id")
    kga_monitor_start /tmp/xinm-kga-mon-entries-cleared.log
    xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
    xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
    xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
    xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
    xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
    sleep 1.5
    kga_monitor_stop
    entries_cleared_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-entries-cleared.log "activate widget $entry_id")
fi
echo "entries_shortcut_cleared_row_changed_pixels=${entries_cleared_row_diff:-0}"
echo "entries_shortcut_config_before_clear_apply=${entries_before_clear_apply_state:-unknown}"
echo "kglobalaccel_entries_before_clear_apply=${entries_before_clear_apply_kga:-none}"
echo "entries_shortcut_clear_wait_ms=${entries_clear_ms:-timeout} entries_shortcut_config_after_clear=${entries_after_clear_state:-unknown}"
echo "kglobalaccel_entries_after_clear=${entries_after_clear_kga:-none}"
echo "entries_shortcut_triggers_after_clear=${entries_cleared_triggers:-0}"
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
entries_page_restored=$(dialog_diff "$ENTRIES_BASE" "$POLL")
echo "entries_shortcut_page_restored_pixels=${entries_page_restored:-0}"

# ------------------------------------------------- Keyboard Shortcuts page --
# Sidebar rows on the 720x540 layout: General 33, Entries 100, Keyboard
# Shortcuts 160, About 225 (column centre x=63).
side_x=$(( X + WIDTH * 63 / 720 ))
shortcuts_y=$(( Y + HEIGHT * 160 / 540 ))
about_y=$(( Y + HEIGHT * 225 / 540 ))
echo "shortcuts_item_at=${side_x},${shortcuts_y} about_item_at=${side_x},${about_y}"

xdotool mousemove "$side_x" "$shortcuts_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_page_switch "$ENTRIES_SHOT" 6000
shortcuts_ms=$PAGE_MS
echo "shortcuts_page_change_ms=${shortcuts_ms:-timeout}"
sleep 1
import -window root "$SHORTCUTS_SHOT" 2>>/tmp/xinm-import.log || true
shortcuts_changed=$(dialog_diff "$ENTRIES_SHOT" "$SHORTCUTS_SHOT")
echo "shortcuts_page_changed_pixels=${shortcuts_changed:-0}"
crop_dialog "$SHORTCUTS_SHOT" "$SHORTCUTS_CROP"
shortcuts_metrics=$(text_metrics "$SHORTCUTS_SHOT")
read -r shortcuts_light_pixels shortcuts_text_bands <<<"$shortcuts_metrics"
echo "shortcuts_light_pixels=${shortcuts_light_pixels:-0}"
echo "shortcuts_text_bands=${shortcuts_text_bands:-0}"

# ------------------------------------------- Keyboard Shortcuts capture test --
# KeySequenceItem row under the page description (archived shortcuts crop,
# pad 8): main button fill x=142..219 y=75..96 -> centre (172,77); clear
# button x=227..248 -> centre (229,77), in 720x540 dialog coordinates.
keyseq_x=$(( X + WIDTH * 172 / 720 ))
keyseq_y=$(( Y + HEIGHT * 77 / 540 ))
echo "shortcut_button_at=${keyseq_x},${keyseq_y}"

kga_owner=$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.GetNameOwner org.kde.kglobalaccel 2>/dev/null || true)
if printf '%s' "$kga_owner" | grep -q "':1\."; then
    kglobalaccel_running=yes
else
    kglobalaccel_running=no
fi
echo "kglobalaccel_running=$kglobalaccel_running"

shortcut_before=$(activate_shortcut_config)
echo "shortcut_config_before=${shortcut_before}"

# Click the main button: KeySequenceItem enters recording mode (text becomes
# "Input ...", the clear button hides and KKeySequenceRecorder takes an
# active X keyboard grab through QWindow::setKeyboardGrabEnabled).
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$CAPTURING_SHOT" 2>>/tmp/xinm-import.log || true
capturing_diff=$(dialog_diff "$SHORTCUTS_SHOT" "$CAPTURING_SHOT")
echo "shortcut_capture_changed_pixels=${capturing_diff:-0}"

# Ctrl+Alt+K: modifiers down, K down (recorded at once with Ctrl|Alt),
# modifiers up. 600 ms after the last release the recorder finishes; the
# KeySequenceValidator checks global conflicts and emits finished, so the
# button shows "Ctrl+Alt+K" and ConfigurationShortcuts emits
# configurationChanged (Apply becomes enabled).
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
# Park the pointer away from the button so its hover tooltip ("Click on the
# button, then enter the shortcut...") is not baked into the archived shot.
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$RECORDED_SHOT" 2>>/tmp/xinm-import.log || true
recorded_changed=$(dialog_diff "$SHORTCUTS_SHOT" "$RECORDED_SHOT")
echo "shortcut_recorded_changed_pixels=${recorded_changed:-0}"
row_changed=$(diff_region "$SHORTCUTS_SHOT" "$RECORDED_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 190 / 720 )) $(( HEIGHT * 38 / 540 )))
echo "shortcut_row_changed_pixels=${row_changed:-0}"
apply_state_changed=$(diff_region "$SHORTCUTS_SHOT" "$RECORDED_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
echo "shortcut_apply_state_changed_pixels=${apply_state_changed:-0}"
crop_dialog "$RECORDED_SHOT" "$RECORDED_CROP"

# Apply: Plasmoid.globalShortcut = button.keySequence -> KGlobalAccel
# registers "activate widget <id>" for plasmashell; the active keys land in
# kglobalshortcutsrc and show up in org.kde.kglobalaccel's shortcut infos.
xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$shortcut_before" 12 || true
shortcut_apply_ms=$SHORTCUT_MS
shortcut_after_apply=$SHORTCUT_VAL
echo "shortcut_apply_wait_ms=${shortcut_apply_ms:-timeout}"
echo "shortcut_config_after_apply=${shortcut_after_apply:-unknown}"
sleep 1
shortcut_win=$(dialog_window)
echo "dialog_open_after_shortcut_apply=$([ -n "$shortcut_win" ] && echo yes || echo no)"
kga_infos=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos" > /tmp/xinm-kga-applet.txt
kga_after_apply=$(kga_applet_summary /tmp/xinm-kga-applet.txt)
echo "kglobalaccel_after_apply=${kga_after_apply:-none}"

# Clear button: after recording the main button is wider, so locate the
# rightmost light-purple button cluster of the row in the recorded frame
# instead of assuming the original x=229 position.
clear_pos=$(find_clear_button "$RECORDED_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r clear_x clear_y <<<"$clear_pos"
echo "shortcut_clear_button_at=${clear_x:-0},${clear_y:-0}"
shortcut_cleared_diff=0
if [ "${clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$clear_x" "$clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$CLEARED_SHOT" 2>>/tmp/xinm-import.log || true
    shortcut_cleared_diff=$(diff_region "$RECORDED_SHOT" "$CLEARED_SHOT" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_apply" 12 || true
    shortcut_revert_ms=$SHORTCUT_MS
    shortcut_after_clear=$SHORTCUT_VAL
fi
echo "shortcut_cleared_row_changed_pixels=${shortcut_cleared_diff:-0}"
echo "shortcut_revert_wait_ms=${shortcut_revert_ms:-timeout}"
echo "shortcut_config_after_clear=${shortcut_after_clear:-unknown}"
sleep 1
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
shortcut_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
echo "shortcut_page_restored_pixels=${shortcut_page_restored:-0}"
kga_infos_after=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_after" > /tmp/xinm-kga-applet-after-clear.txt
kga_after_clear=$(kga_applet_summary /tmp/xinm-kga-applet-after-clear.txt)
echo "kglobalaccel_after_clear=${kga_after_clear:-none}"

# ------------------------------- Keyboard Shortcuts multi-key sequence test --
# (d) Chord sequences ("Ctrl+K, Ctrl+L"): ConfigurationShortcuts allows
# multi-key shortcuts (KeySequenceItem default multiKeyShortcutsAllowed).
# KKeySequenceRecorder appends the first chord when its modifiers are released
# and starts a 600 ms idle timer; the second chord arrives well inside that
# window (one xdotool invocation, 150 ms apart), so the recorder keeps going
# and finishes 600 ms after the second chord. No conflict dialog is expected
# (KeySequenceValidator finds no other owner of the sequence). Apply passes
# the two-element QKeySequence to KGlobalAccel, which writes it as one
# escaped KConfig list item ("Ctrl+K\, Ctrl+L") and grabs both chords.
# kglobalacceld's registry only fires on the complete sequence: Ctrl+K alone
# must not emit Component.globalShortcutPressed, Ctrl+L while the registry
# still holds Ctrl+K completes [Ctrl+K, Ctrl+L] and triggers the action.
multikey_prev=$shortcut_after_clear
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
multikey_capturing_diff=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
echo "multikey_capture_changed_pixels=${multikey_capturing_diff:-0}"
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$MULTIKEY_SHOT" 2>>/tmp/xinm-import.log || true
multikey_changed=$(dialog_diff "$SHORTCUTS_SHOT" "$MULTIKEY_SHOT")
multikey_row_changed=$(diff_region "$SHORTCUTS_SHOT" "$MULTIKEY_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 190 / 720 )) $(( HEIGHT * 38 / 540 )))
multikey_apply_changed=$(diff_region "$SHORTCUTS_SHOT" "$MULTIKEY_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
crop_dialog "$MULTIKEY_SHOT" "$MULTIKEY_CROP"
multikey_conflict=no
if [ "$(plasmashell_windows)" != "$wins_before" ]; then
    multikey_conflict=yes
fi
echo "multikey_recorded_changed_pixels=${multikey_changed:-0} multikey_row_changed_pixels=${multikey_row_changed:-0} multikey_apply_changed_pixels=${multikey_apply_changed:-0}"
echo "multikey_conflict_dialog=$multikey_conflict"

xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$multikey_prev" 12 || true
multikey_apply_ms=$SHORTCUT_MS
shortcut_after_multikey_apply=$SHORTCUT_VAL
echo "multikey_apply_wait_ms=${multikey_apply_ms:-timeout}"
echo "shortcut_config_after_multikey_apply=${shortcut_after_multikey_apply:-unknown}"
sleep 1
multikey_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "multikey_apply_dialog_open=$multikey_dialog_open"
kga_infos_multikey=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_multikey" > /tmp/xinm-kga-applet-multikey.txt
kga_after_multikey_apply=$(kga_applet_summary /tmp/xinm-kga-applet-multikey.txt)
echo "kglobalaccel_after_multikey_apply=${kga_after_multikey_apply:-none}"

# Real key presses against the registered two-chord shortcut (pointer parked
# at 1500,500 the whole time).
KGA_MON_MULTI=/tmp/xinm-kga-mon-multikey.log
kga_monitor_start "$KGA_MON_MULTI"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1
multikey_first_chord_triggers=$(kga_trigger_count "$KGA_MON_MULTI")
xdotool keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
multikey_complete_triggers=$(kga_trigger_count "$KGA_MON_MULTI")
kga_monitor_stop
echo "multikey_triggers_first_chord=${multikey_first_chord_triggers:-0} multikey_triggers_complete=${multikey_complete_triggers:-0}"

# Clear the recorded sequence again (the wider two-chord button shifts the
# clear button, so locate it in the multikey frame) and Apply: config back to
# none, no Ctrl+K code in kglobalaccel, the page back on baseline pixels and
# Ctrl+K then Ctrl+L no longer trigger anything.
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
multikey_clear_pos=$(find_clear_button "$MULTIKEY_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r multikey_clear_x multikey_clear_y <<<"$multikey_clear_pos"
echo "multikey_clear_button_at=${multikey_clear_x:-0},${multikey_clear_y:-0}"
multikey_cleared_diff=0
if [ "${multikey_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$multikey_clear_x" "$multikey_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$MULTIKEY_CLEARED" 2>>/tmp/xinm-import.log || true
    multikey_cleared_diff=$(diff_region "$MULTIKEY_SHOT" "$MULTIKEY_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_multikey_apply" 12 || true
    multikey_clear_wait_ms=$SHORTCUT_MS
    shortcut_after_multikey_clear=$SHORTCUT_VAL
fi
echo "multikey_cleared_row_changed_pixels=${multikey_cleared_diff:-0}"
echo "multikey_clear_wait_ms=${multikey_clear_wait_ms:-timeout}"
echo "shortcut_config_after_multikey_clear=${shortcut_after_multikey_clear:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
multikey_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
kga_infos_multikey_clear=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_multikey_clear" > /tmp/xinm-kga-applet-multikey-after-clear.txt
kga_after_multikey_clear=$(kga_applet_summary /tmp/xinm-kga-applet-multikey-after-clear.txt)
echo "multikey_page_restored_pixels=${multikey_page_restored:-0}"
echo "kglobalaccel_after_multikey_clear=${kga_after_multikey_clear:-none}"
KGA_MON_MULTI_CLEAR=/tmp/xinm-kga-mon-multikey-cleared.log
kga_monitor_start "$KGA_MON_MULTI_CLEAR"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.2 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
multikey_cleared_triggers=$(kga_trigger_count "$KGA_MON_MULTI_CLEAR")
kga_monitor_stop
echo "multikey_triggers_after_clear=${multikey_cleared_triggers:-0}"

# ----------------------------------- Keyboard Shortcuts modifier-only test --
# (e) Modifier-only shortcut Ctrl+Alt: ConfigurationShortcuts sets
# modifierOnlyAllowed, so holding Ctrl and Alt and releasing both inside the
# recorder's 200 ms threshold records "Ctrl+Alt" (prettifyModifierOnly →
# Ctrl+Alt, QKeyCombination Qt::CTRL|Qt::ALT|Qt::Key_Alt = 83886115). Apply
# stores the plain "Ctrl+Alt" active key and registers it; the xcb backend
# refuses to XGrab modifier-only keys ("don't grab modifier only keys") and
# instead observes them through its XRecord context: releasing the modifiers
# maps the release state to processKey(m_currentModifiers), which matches the
# registered key and emits Component.globalShortcutPressed.
modonly_prev=$shortcut_after_multikey_clear
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
modonly_capturing_diff=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
echo "modonly_capture_changed_pixels=${modonly_capturing_diff:-0}"
xdotool keydown ctrl sleep 0.06 keydown alt sleep 0.06 keyup alt sleep 0.02 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$MODONLY_SHOT" 2>>/tmp/xinm-import.log || true
modonly_changed=$(dialog_diff "$SHORTCUTS_SHOT" "$MODONLY_SHOT")
modonly_row_changed=$(diff_region "$SHORTCUTS_SHOT" "$MODONLY_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 190 / 720 )) $(( HEIGHT * 38 / 540 )))
modonly_apply_changed=$(diff_region "$SHORTCUTS_SHOT" "$MODONLY_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
crop_dialog "$MODONLY_SHOT" "$MODONLY_CROP"
modonly_conflict=no
if [ "$(plasmashell_windows)" != "$wins_before" ]; then
    modonly_conflict=yes
fi
echo "modonly_recorded_changed_pixels=${modonly_changed:-0} modonly_row_changed_pixels=${modonly_row_changed:-0} modonly_apply_changed_pixels=${modonly_apply_changed:-0}"
echo "modonly_conflict_dialog=$modonly_conflict"

xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$modonly_prev" 12 || true
modonly_apply_ms=$SHORTCUT_MS
shortcut_after_modonly_apply=$SHORTCUT_VAL
echo "modonly_apply_wait_ms=${modonly_apply_ms:-timeout}"
echo "shortcut_config_after_modonly_apply=${shortcut_after_modonly_apply:-unknown}"
sleep 1
modonly_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "modonly_apply_dialog_open=$modonly_dialog_open"
kga_infos_modonly=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_modonly" > /tmp/xinm-kga-applet-modonly.txt
kga_after_modonly_apply=$(kga_applet_summary /tmp/xinm-kga-applet-modonly.txt)
echo "kglobalaccel_after_modonly_apply=${kga_after_modonly_apply:-none}"

# Real Ctrl+Alt press/release observed through kglobalacceld's XRecord path.
KGA_MON_MOD=/tmp/xinm-kga-mon-modonly.log
kga_monitor_start "$KGA_MON_MOD"
sleep 0.5
xdotool keydown ctrl sleep 0.06 keydown alt sleep 0.06 keyup alt sleep 0.02 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
modonly_triggers=$(kga_trigger_count "$KGA_MON_MOD")
kga_monitor_stop
echo "modonly_triggers=${modonly_triggers:-0}"

# Clear + Apply so the modifier-only registration does not linger (a stale
# Ctrl+Alt would otherwise show up in the later system-shortcut regression).
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
modonly_clear_pos=$(find_clear_button "$MODONLY_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r modonly_clear_x modonly_clear_y <<<"$modonly_clear_pos"
echo "modonly_clear_button_at=${modonly_clear_x:-0},${modonly_clear_y:-0}"
modonly_cleared_diff=0
if [ "${modonly_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$modonly_clear_x" "$modonly_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$MODONLY_CLEARED" 2>>/tmp/xinm-import.log || true
    modonly_cleared_diff=$(diff_region "$MODONLY_SHOT" "$MODONLY_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_modonly_apply" 12 || true
    modonly_clear_wait_ms=$SHORTCUT_MS
    shortcut_after_modonly_clear=$SHORTCUT_VAL
fi
echo "modonly_cleared_row_changed_pixels=${modonly_cleared_diff:-0}"
echo "modonly_clear_wait_ms=${modonly_clear_wait_ms:-timeout}"
echo "shortcut_config_after_modonly_clear=${shortcut_after_modonly_clear:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
modonly_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
kga_infos_modonly_clear=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_modonly_clear" > /tmp/xinm-kga-applet-modonly-after-clear.txt
kga_after_modonly_clear=$(kga_applet_summary /tmp/xinm-kga-applet-modonly-after-clear.txt)
echo "modonly_page_restored_pixels=${modonly_page_restored:-0}"
echo "kglobalaccel_after_modonly_clear=${kga_after_modonly_clear:-none}"
KGA_MON_MOD_CLEAR=/tmp/xinm-kga-mon-modonly-cleared.log
kga_monitor_start "$KGA_MON_MOD_CLEAR"
sleep 0.5
xdotool keydown ctrl sleep 0.06 keydown alt sleep 0.06 keyup alt sleep 0.02 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
modonly_cleared_triggers=$(kga_trigger_count "$KGA_MON_MOD_CLEAR")
kga_monitor_stop
echo "modonly_triggers_after_clear=${modonly_cleared_triggers:-0}"
# From here on the page, the config and kglobalaccel are back on the state
# the single-chord section left behind ($shortcut_after_clear = none).
echo "shortcut_config_after_extra=${shortcut_after_modonly_clear:-unknown}"

# ------------- Keyboard Shortcuts multi-key boundary tests (h1 / h2) ------
# (h1) Second chord is a standard application shortcut ("Ctrl+K, Ctrl+C"):
# KeySequenceValidator::validateStandardShortcut() passes the whole
# QKeySequence to KStandardShortcut::find(), whose per-action cut lists only
# contain single chords, so a two-chord sequence cannot match Copy exactly.
# No "Conflict with Standard Application Shortcut" dialog is expected;
# Apply stores "Ctrl+K, Ctrl+C" and kglobalaccel must fire only on the
# complete pair: Ctrl+C alone emits nothing, Ctrl+K alone emits nothing
# (pending first chord), Ctrl+K then Ctrl+C completes and triggers once.
ms_prev=$shortcut_after_modonly_clear
ms_conflict=no; ms_dialog_open=""; ms_clear_wait_ms=""; ms_cleared_diff=0
shortcut_after_multikey_std_apply=""; shortcut_after_multikey_std_clear=""
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
ms_capturing_diff=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
echo "multikey_std_capture_changed_pixels=${ms_capturing_diff:-0}"
# Ctrl+K, then 150 ms later Ctrl+C while the recorder's 600 ms idle timer is
# still running, so both chords land in one QKeySequence.
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key c sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$STD2_SHOT" 2>>/tmp/xinm-import.log || true
ms_changed=$(dialog_diff "$SHORTCUTS_SHOT" "$STD2_SHOT")
ms_row_changed=$(diff_region "$SHORTCUTS_SHOT" "$STD2_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
ms_apply_changed=$(diff_region "$SHORTCUTS_SHOT" "$STD2_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
crop_dialog "$STD2_SHOT" "$STD2_CROP"
if [ "$(plasmashell_windows)" != "$wins_before" ]; then
    ms_conflict=yes
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 1
fi
echo "multikey_std_recorded_changed_pixels=${ms_changed:-0} multikey_std_row_changed_pixels=${ms_row_changed:-0} multikey_std_apply_changed_pixels=${ms_apply_changed:-0}"
echo "multikey_std_conflict_dialog=$ms_conflict"

xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$ms_prev" 12 || true
ms_apply_ms=$SHORTCUT_MS
shortcut_after_multikey_std_apply=$SHORTCUT_VAL
echo "multikey_std_apply_wait_ms=${ms_apply_ms:-timeout}"
echo "shortcut_config_after_multikey_std_apply=${shortcut_after_multikey_std_apply:-unknown}"
sleep 1
ms_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "multikey_std_apply_dialog_open=$ms_dialog_open"
kga_infos_ms=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_ms" > /tmp/xinm-kga-applet-multikey-std.txt
kga_after_multikey_std_apply=$(kga_applet_summary /tmp/xinm-kga-applet-multikey-std.txt)
echo "kglobalaccel_after_multikey_std_apply=${kga_after_multikey_std_apply:-none}"

# Real presses against the registered Ctrl+K, Ctrl+C sequence: the order is
# deliberate - second chord alone first (must not match any registered
# sequence), then the first chord (pending, silent), then the second chord
# (completes the pair and fires once).
KGA_MON_MULTI_STD=/tmp/xinm-kga-mon-multikey-std.log
kga_monitor_start "$KGA_MON_MULTI_STD"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key c sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1
ms_c_alone_triggers=$(kga_trigger_count "$KGA_MON_MULTI_STD")
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 0.8
ms_first_triggers=$(kga_trigger_count "$KGA_MON_MULTI_STD")
xdotool keydown ctrl sleep 0.05 key c sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
ms_complete_triggers=$(kga_trigger_count "$KGA_MON_MULTI_STD")
kga_monitor_stop
echo "multikey_std_triggers_second_chord_alone=${ms_c_alone_triggers:-0} multikey_std_triggers_first_chord=${ms_first_triggers:-0} multikey_std_triggers_complete=${ms_complete_triggers:-0}"

xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
ms_clear_pos=$(find_clear_button "$STD2_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r ms_clear_x ms_clear_y <<<"$ms_clear_pos"
echo "multikey_std_clear_button_at=${ms_clear_x:-0},${ms_clear_y:-0}"
if [ "${ms_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$ms_clear_x" "$ms_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$STD2_CLEARED" 2>>/tmp/xinm-import.log || true
    ms_cleared_diff=$(diff_region "$STD2_SHOT" "$STD2_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_multikey_std_apply" 12 || true
    ms_clear_wait_ms=$SHORTCUT_MS
    shortcut_after_multikey_std_clear=$SHORTCUT_VAL
fi
echo "multikey_std_cleared_row_changed_pixels=${ms_cleared_diff:-0}"
echo "multikey_std_clear_wait_ms=${ms_clear_wait_ms:-timeout}"
echo "shortcut_config_after_multikey_std_clear=${shortcut_after_multikey_std_clear:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
ms_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
kga_infos_ms_clear=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_ms_clear" > /tmp/xinm-kga-applet-multikey-std-after-clear.txt
kga_after_multikey_std_clear=$(kga_applet_summary /tmp/xinm-kga-applet-multikey-std-after-clear.txt)
echo "multikey_std_page_restored_pixels=${ms_page_restored:-0}"
echo "kglobalaccel_after_multikey_std_clear=${kga_after_multikey_std_clear:-none}"
KGA_MON_MULTI_STD_CLEAR=/tmp/xinm-kga-mon-multikey-std-cleared.log
kga_monitor_start "$KGA_MON_MULTI_STD_CLEAR"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.2 \
    keydown ctrl sleep 0.05 key c sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
ms_cleared_triggers=$(kga_trigger_count "$KGA_MON_MULTI_STD_CLEAR")
kga_monitor_stop
echo "multikey_std_triggers_after_clear=${ms_cleared_triggers:-0}"

# (h2) Three chords ("Ctrl+K, Ctrl+L, Ctrl+J"): KKeySequenceRecorder allows up
# to four chords (MaxKeyCount=4, 600 ms idle gap between chords), so a third
# chord must be recorded, written as one escaped KConfig list item with two
# escaped commas, and matched incrementally by kglobalaccel: Ctrl+K and
# Ctrl+K, Ctrl+L stay silent, Ctrl+J completes the sequence and triggers.
t3_prev=$shortcut_after_multikey_std_clear
t3_conflict=no; t3_dialog_open=""; t3_clear_wait_ms=""; t3_cleared_diff=0
shortcut_after_triple_apply=""; shortcut_after_triple_clear=""
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
t3_capturing_diff=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
echo "triple_capture_changed_pixels=${t3_capturing_diff:-0}"
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key j sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$TRIPLE_SHOT" 2>>/tmp/xinm-import.log || true
t3_changed=$(dialog_diff "$SHORTCUTS_SHOT" "$TRIPLE_SHOT")
t3_row_changed=$(diff_region "$SHORTCUTS_SHOT" "$TRIPLE_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
t3_apply_changed=$(diff_region "$SHORTCUTS_SHOT" "$TRIPLE_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
crop_dialog "$TRIPLE_SHOT" "$TRIPLE_CROP"
if [ "$(plasmashell_windows)" != "$wins_before" ]; then
    t3_conflict=yes
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 1
fi
echo "triple_recorded_changed_pixels=${t3_changed:-0} triple_row_changed_pixels=${t3_row_changed:-0} triple_apply_changed_pixels=${t3_apply_changed:-0}"
echo "triple_conflict_dialog=$t3_conflict"

xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$t3_prev" 12 || true
t3_apply_ms=$SHORTCUT_MS
shortcut_after_triple_apply=$SHORTCUT_VAL
echo "triple_apply_wait_ms=${t3_apply_ms:-timeout}"
echo "shortcut_config_after_triple_apply=${shortcut_after_triple_apply:-unknown}"
sleep 1
t3_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "triple_apply_dialog_open=$t3_dialog_open"
kga_infos_t3=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_t3" > /tmp/xinm-kga-applet-triple.txt
kga_after_triple_apply=$(kga_applet_summary /tmp/xinm-kga-applet-triple.txt)
echo "kglobalaccel_after_triple_apply=${kga_after_triple_apply:-none}"

KGA_MON_TRIPLE=/tmp/xinm-kga-mon-triple.log
kga_monitor_start "$KGA_MON_TRIPLE"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 0.6
t3_first_triggers=$(kga_trigger_count "$KGA_MON_TRIPLE")
xdotool keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 0.6
t3_two_triggers=$(kga_trigger_count "$KGA_MON_TRIPLE")
xdotool keydown ctrl sleep 0.05 key j sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
t3_complete_triggers=$(kga_trigger_count "$KGA_MON_TRIPLE")
kga_monitor_stop
echo "triple_triggers_first_chord=${t3_first_triggers:-0} triple_triggers_two_chords=${t3_two_triggers:-0} triple_triggers_complete=${t3_complete_triggers:-0}"

xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
t3_clear_pos=$(find_clear_button "$TRIPLE_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r t3_clear_x t3_clear_y <<<"$t3_clear_pos"
echo "triple_clear_button_at=${t3_clear_x:-0},${t3_clear_y:-0}"
if [ "${t3_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$t3_clear_x" "$t3_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$TRIPLE_CLEARED" 2>>/tmp/xinm-import.log || true
    t3_cleared_diff=$(diff_region "$TRIPLE_SHOT" "$TRIPLE_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_triple_apply" 12 || true
    t3_clear_wait_ms=$SHORTCUT_MS
    shortcut_after_triple_clear=$SHORTCUT_VAL
fi
echo "triple_cleared_row_changed_pixels=${t3_cleared_diff:-0}"
echo "triple_clear_wait_ms=${t3_clear_wait_ms:-timeout}"
echo "shortcut_config_after_triple_clear=${shortcut_after_triple_clear:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
t3_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
kga_infos_t3_clear=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_t3_clear" > /tmp/xinm-kga-applet-triple-after-clear.txt
kga_after_triple_clear=$(kga_applet_summary /tmp/xinm-kga-applet-triple-after-clear.txt)
echo "triple_page_restored_pixels=${t3_page_restored:-0}"
echo "kglobalaccel_after_triple_clear=${kga_after_triple_clear:-none}"
KGA_MON_TRIPLE_CLEAR=/tmp/xinm-kga-mon-triple-cleared.log
kga_monitor_start "$KGA_MON_TRIPLE_CLEAR"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.2 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl sleep 0.2 \
    keydown ctrl sleep 0.05 key j sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
t3_cleared_triggers=$(kga_trigger_count "$KGA_MON_TRIPLE_CLEAR")
kga_monitor_stop
echo "triple_triggers_after_clear=${t3_cleared_triggers:-0}"

# (h3) Four chords ("Ctrl+K, Ctrl+L, Ctrl+J, Ctrl+H"): MaxKeyCount=4 is the
# recorder's hard limit. Reaching the fourth chord calls finishRecording()
# immediately (no 600 ms idle wait), the button shows all four chords and a
# fifth chord pressed afterwards (Ctrl+M) must be ignored because recording
# has already stopped. Apply stores all four escaped chords, kglobalaccel
# stays silent for the first three chords and fires on the fourth; Ctrl+M
# afterwards must not fire it again. Clear + Apply returns to none/keys=[0]
# and the complete four-chord press is silent.
t4_prev=$shortcut_after_triple_clear
t4_conflict=no; t4_dialog_open=""; t4_clear_wait_ms=""; t4_cleared_diff=0
shortcut_after_quad_apply=""; shortcut_after_quad_clear=""
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
t4_capturing_diff=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
echo "quad_capture_changed_pixels=${t4_capturing_diff:-0}"
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key j sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key h sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$QUAD_SHOT" 2>>/tmp/xinm-import.log || true
t4_changed=$(dialog_diff "$SHORTCUTS_SHOT" "$QUAD_SHOT")
t4_row_changed=$(diff_region "$SHORTCUTS_SHOT" "$QUAD_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
t4_apply_changed=$(diff_region "$SHORTCUTS_SHOT" "$QUAD_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
crop_dialog "$QUAD_SHOT" "$QUAD_CROP"
if [ "$(plasmashell_windows)" != "$wins_before" ]; then
    t4_conflict=yes
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 1
fi
echo "quad_recorded_changed_pixels=${t4_changed:-0} quad_row_changed_pixels=${t4_row_changed:-0} quad_apply_changed_pixels=${t4_apply_changed:-0}"
echo "quad_conflict_dialog=$t4_conflict"

# The recorder stopped on the fourth chord; a fifth chord right afterwards
# must not enter the sequence (row stays pixel-identical to QUAD_SHOT).
xdotool keydown ctrl sleep 0.05 key m sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 1.5
import -window root "$QUAD_FIFTH" 2>>/tmp/xinm-import.log || true
t4_fifth_diff=$(diff_region "$QUAD_SHOT" "$QUAD_FIFTH" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 280 / 720 )) $(( HEIGHT * 38 / 540 )))
echo "quad_fifth_chord_row_changed_pixels=${t4_fifth_diff:-0}"

xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$t4_prev" 12 || true
t4_apply_ms=$SHORTCUT_MS
shortcut_after_quad_apply=$SHORTCUT_VAL
echo "quad_apply_wait_ms=${t4_apply_ms:-timeout}"
echo "shortcut_config_after_quad_apply=${shortcut_after_quad_apply:-unknown}"
sleep 1
t4_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "quad_apply_dialog_open=$t4_dialog_open"
kga_infos_t4=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_t4" > /tmp/xinm-kga-applet-quad.txt
kga_after_quad_apply=$(kga_applet_summary /tmp/xinm-kga-applet-quad.txt)
echo "kglobalaccel_after_quad_apply=${kga_after_quad_apply:-none}"

KGA_MON_QUAD=/tmp/xinm-kga-mon-quad.log
kga_monitor_start "$KGA_MON_QUAD"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 0.6
t4_first_triggers=$(kga_trigger_count "$KGA_MON_QUAD")
xdotool keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 0.6
t4_two_triggers=$(kga_trigger_count "$KGA_MON_QUAD")
xdotool keydown ctrl sleep 0.05 key j sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 0.6
t4_three_triggers=$(kga_trigger_count "$KGA_MON_QUAD")
xdotool keydown ctrl sleep 0.05 key h sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
t4_complete_triggers=$(kga_trigger_count "$KGA_MON_QUAD")
xdotool keydown ctrl sleep 0.05 key m sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.2
t4_fifth_triggers=$(kga_trigger_count "$KGA_MON_QUAD")
kga_monitor_stop
echo "quad_triggers_first_chord=${t4_first_triggers:-0} quad_triggers_two_chords=${t4_two_triggers:-0} quad_triggers_three_chords=${t4_three_triggers:-0} quad_triggers_complete=${t4_complete_triggers:-0} quad_triggers_after_fifth=${t4_fifth_triggers:-0}"

xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
t4_clear_pos=$(find_clear_button "$QUAD_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r t4_clear_x t4_clear_y <<<"$t4_clear_pos"
echo "quad_clear_button_at=${t4_clear_x:-0},${t4_clear_y:-0}"
if [ "${t4_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$t4_clear_x" "$t4_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$QUAD_CLEARED" 2>>/tmp/xinm-import.log || true
    t4_cleared_diff=$(diff_region "$QUAD_SHOT" "$QUAD_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_quad_apply" 12 || true
    t4_clear_wait_ms=$SHORTCUT_MS
    shortcut_after_quad_clear=$SHORTCUT_VAL
fi
echo "quad_cleared_row_changed_pixels=${t4_cleared_diff:-0}"
echo "quad_clear_wait_ms=${t4_clear_wait_ms:-timeout}"
echo "shortcut_config_after_quad_clear=${shortcut_after_quad_clear:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
t4_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
kga_infos_t4_clear=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_t4_clear" > /tmp/xinm-kga-applet-quad-after-clear.txt
kga_after_quad_clear=$(kga_applet_summary /tmp/xinm-kga-applet-quad-after-clear.txt)
echo "quad_page_restored_pixels=${t4_page_restored:-0}"
echo "kglobalaccel_after_quad_clear=${kga_after_quad_clear:-none}"
KGA_MON_QUAD_CLEAR=/tmp/xinm-kga-mon-quad-cleared.log
kga_monitor_start "$KGA_MON_QUAD_CLEAR"
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key j sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key h sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
t4_cleared_triggers=$(kga_trigger_count "$KGA_MON_QUAD_CLEAR")
kga_monitor_stop
echo "quad_triggers_after_clear=${t4_cleared_triggers:-0}"
# Back on the baseline state (shortcut none, page restored) for the conflict
# section below.

# ------------------------------------------- Keyboard Shortcuts conflicts --
# KeySequenceValidator checks a newly recorded sequence before accepting it.
# Ctrl+C is KStandardShortcut::Copy -> "Conflict with Standard Application
# Shortcut" question; Ctrl+F12 is already kglobalaccel's "Show Desktop" action
# of plasmashell -> "Found Conflict" question. Both are shown by
# KeySequenceHelper::showQuestionDialog() as a KMessageDialog (separate Qt
# Widgets window with Continue/Cancel, no caption set), so the tests locate it
# through the visible window list of plasmashell, click its real buttons and
# verify the outcome in the UI, kglobalshortcutsrc and kglobalaccel.
std_conflict=no; std_conflict_win=""; std_conflict_geom=""
std_conflict_close_ms=""; std_conflict_reject_restored=""
std_accept_conflict=no; std_accept_win=""; std_accept_close_ms=""
conflict_accepted_row=""; conflict_accepted_apply=""
global_conflict=no; global_conflict_win=""; global_conflict_geom=""
global_conflict_close_ms=""; global_conflict_restored=""
conflict_clear_x=0; conflict_clear_y=0; conflict_cleared_diff=""
conflict_clear_wait_ms=""; conflict_page_restored=""

# (a) Record Ctrl+C, wait for the standard-shortcut conflict dialog, click its
# Cancel button: the recording must be rejected cleanly - button text, Apply
# sensitivity, config file and the open settings dialog stay as before.
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key c 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
std_cancel_btn_x=0; std_cancel_btn_y=0
if wait_new_window "$wins_before" 10; then
    std_conflict=yes
    std_conflict_win=$NEW_WIN
    std_conflict_geom=$NEW_GEOM
    std_conflict_ms=$NEW_MS
    std_x=$NEW_X; std_y=$NEW_Y; std_w=$NEW_W; std_h=$NEW_H
    sleep 1
    import -window root "$CONFLICT_STD_SHOT" 2>>/tmp/xinm-import.log || true
    crop_region "$CONFLICT_STD_SHOT" "$CONFLICT_STD_CROP" "$std_x" "$std_y" "$std_w" "$std_h"
    std_buttons=$(conflict_buttons "$CONFLICT_STD_SHOT" "$std_x" "$std_y" "$std_w" "$std_h")
    read -r std_cancel_btn_x std_cancel_btn_y std_continue_btn_x std_continue_btn_y std_acc_l std_acc_r <<<"$std_buttons"
    if [ "${std_cancel_btn_x:-0}" -gt 0 ]; then
        xdotool mousemove "$std_cancel_btn_x" "$std_cancel_btn_y" click 1 2>>"$XDOTOOL_LOG" || true
    else
        # Fallback: focus the dialog and reject it with Escape (QDialog::rejected
        # is mapped to KMessageDialog::Cancel).
        xdotool mousemove $(( std_x + std_w / 2 )) $(( std_y + 24 )) click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    fi
    wait_window_gone "$std_conflict_win" 8 || true
    std_conflict_close_ms=$WIN_CLOSED_MS
fi
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 1
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
std_conflict_reject_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
config_after_conflict_cancel=$(activate_shortcut_config)
std_conflict_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "std_conflict=$std_conflict std_conflict_geometry=${std_conflict_geom:-none} std_conflict_detect_ms=${std_conflict_ms:-timeout}"
echo "std_conflict_cancel_at=${std_cancel_btn_x:-0},${std_cancel_btn_y:-0} std_conflict_continue_at=${std_continue_btn_x:-0},${std_continue_btn_y:-0} accents=${std_acc_l:-0},${std_acc_r:-0}"
echo "std_conflict_close_wait_ms=${std_conflict_close_ms:-timeout} std_conflict_reject_restored_pixels=${std_conflict_reject_restored:-0}"
echo "std_conflict_reject_dialog_open=$std_conflict_dialog_open config_after_conflict_cancel=${config_after_conflict_cancel:-unknown}"

# (b) Record Ctrl+C again and click Continue: the conflict is accepted, the
# button shows Ctrl+C and Apply becomes enabled; Apply then writes the
# shortcut into kglobalshortcutsrc and registers it in kglobalaccel.
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key c 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
std_accept_continue_x=0; std_accept_continue_y=0
if wait_new_window "$wins_before" 10; then
    std_accept_conflict=yes
    std_accept_win=$NEW_WIN
    std_accept_geom=$NEW_GEOM
    accept_x=$NEW_X; accept_y=$NEW_Y; accept_w=$NEW_W; accept_h=$NEW_H
    sleep 1
    import -window root /tmp/xinm-conflict-accept-dialog.png 2>>/tmp/xinm-import.log || true
    accept_buttons=$(conflict_buttons /tmp/xinm-conflict-accept-dialog.png "$accept_x" "$accept_y" "$accept_w" "$accept_h")
    read -r accept_cancel_x accept_cancel_y std_accept_continue_x std_accept_continue_y accept_acc_l accept_acc_r <<<"$accept_buttons"
    if [ "${std_accept_continue_x:-0}" -gt 0 ]; then
        xdotool mousemove "$std_accept_continue_x" "$std_accept_continue_y" click 1 2>>"$XDOTOOL_LOG" || true
    else
        # Fallback: focus the dialog and activate the default button (Continue).
        xdotool mousemove $(( accept_x + accept_w / 2 )) $(( accept_y + 24 )) click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Return 2>>"$XDOTOOL_LOG" || true
    fi
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    wait_window_gone "$std_accept_win" 8 || true
    std_accept_close_ms=$WIN_CLOSED_MS
fi
sleep 1.5
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$CONFLICT_ACCEPTED_SHOT" 2>>/tmp/xinm-import.log || true
crop_region "$CONFLICT_ACCEPTED_SHOT" "$CONFLICT_ACCEPTED_CROP" "$X" "$Y" "$WIDTH" "$HEIGHT"
conflict_accepted_row=$(diff_region "$SHORTCUTS_SHOT" "$CONFLICT_ACCEPTED_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 190 / 720 )) $(( HEIGHT * 38 / 540 )))
conflict_accepted_apply=$(diff_region "$SHORTCUTS_SHOT" "$CONFLICT_ACCEPTED_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
config_after_conflict_accepted=$(activate_shortcut_config)
conflict_accepted_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "std_accept_conflict=$std_accept_conflict std_accept_geometry=${std_accept_geom:-none} std_accept_continue_at=${std_accept_continue_x:-0},${std_accept_continue_y:-0} accents=${accept_acc_l:-0},${accept_acc_r:-0}"
echo "std_accept_close_wait_ms=${std_accept_close_ms:-timeout} conflict_accepted_row_changed_pixels=${conflict_accepted_row:-0} conflict_accepted_apply_changed_pixels=${conflict_accepted_apply:-0}"
echo "conflict_accepted_dialog_open=$conflict_accepted_dialog_open config_after_conflict_accepted=${config_after_conflict_accepted:-unknown}"

xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$shortcut_after_clear" 12 || true
conflict_apply_ms=$SHORTCUT_MS
shortcut_after_conflict_apply=$SHORTCUT_VAL
echo "conflict_apply_wait_ms=${conflict_apply_ms:-timeout}"
echo "shortcut_config_after_conflict_apply=${shortcut_after_conflict_apply:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
conflict_apply_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
kga_infos_conflict=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_conflict" > /tmp/xinm-kga-applet-conflict.txt
kga_after_conflict_apply=$(kga_applet_summary /tmp/xinm-kga-applet-conflict.txt)
echo "conflict_apply_dialog_open=$conflict_apply_dialog_open"
echo "kglobalaccel_after_conflict_apply=${kga_after_conflict_apply:-none}"

# Clear the Ctrl+C shortcut again so the dialog and config return to baseline.
conflict_clear_pos=$(find_clear_button "$CONFLICT_ACCEPTED_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r conflict_clear_x conflict_clear_y <<<"$conflict_clear_pos"
echo "conflict_clear_button_at=${conflict_clear_x:-0},${conflict_clear_y:-0}"
CONFLICT_CLEARED=/tmp/xinm-tray-settings-conflict-cleared.png
if [ "${conflict_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$conflict_clear_x" "$conflict_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$CONFLICT_CLEARED" 2>>/tmp/xinm-import.log || true
    conflict_cleared_diff=$(diff_region "$CONFLICT_ACCEPTED_SHOT" "$CONFLICT_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_conflict_apply" 12 || true
    conflict_clear_wait_ms=$SHORTCUT_MS
    shortcut_after_conflict_clear=$SHORTCUT_VAL
fi
echo "conflict_cleared_row_changed_pixels=${conflict_cleared_diff:-0}"
echo "conflict_clear_wait_ms=${conflict_clear_wait_ms:-timeout}"
echo "shortcut_config_after_conflict_clear=${shortcut_after_conflict_clear:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
conflict_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
kga_infos_conflict_clear=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_conflict_clear" > /tmp/xinm-kga-applet-conflict-after-clear.txt
kga_after_conflict_clear=$(kga_applet_summary /tmp/xinm-kga-applet-conflict-after-clear.txt)
echo "conflict_page_restored_pixels=${conflict_page_restored:-0}"
echo "kglobalaccel_after_conflict_clear=${kga_after_conflict_clear:-none}"

# (c) Record Ctrl+F12 (already registered globally as plasmashell's Show
# Desktop action) and click Cancel in the "Found Conflict" dialog: the global
# shortcut must stay untouched and the settings UI must return to baseline.
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key F12 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
global_cancel_x=0; global_cancel_y=0
if wait_new_window "$wins_before" 10; then
    global_conflict=yes
    global_conflict_win=$NEW_WIN
    global_conflict_geom=$NEW_GEOM
    global_conflict_ms=$NEW_MS
    glob_x=$NEW_X; glob_y=$NEW_Y; glob_w=$NEW_W; glob_h=$NEW_H
    sleep 1
    import -window root "$CONFLICT_GLOBAL_SHOT" 2>>/tmp/xinm-import.log || true
    crop_region "$CONFLICT_GLOBAL_SHOT" "$CONFLICT_GLOBAL_CROP" "$glob_x" "$glob_y" "$glob_w" "$glob_h"
    glob_buttons=$(conflict_buttons "$CONFLICT_GLOBAL_SHOT" "$glob_x" "$glob_y" "$glob_w" "$glob_h")
    read -r global_cancel_x global_cancel_y global_continue_x global_continue_y glob_acc_l glob_acc_r <<<"$glob_buttons"
    if [ "${global_cancel_x:-0}" -gt 0 ]; then
        xdotool mousemove "$global_cancel_x" "$global_cancel_y" click 1 2>>"$XDOTOOL_LOG" || true
    else
        xdotool mousemove $(( glob_x + glob_w / 2 )) $(( glob_y + 24 )) click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    fi
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    wait_window_gone "$global_conflict_win" 8 || true
    global_conflict_close_ms=$WIN_CLOSED_MS
fi
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
global_conflict_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
config_after_global_cancel=$(activate_shortcut_config)
kga_infos_global=$(gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos 2>/dev/null || true)
printf '%s\n' "$kga_infos_global" > /tmp/xinm-kga-applet-global-cancel.txt
kga_after_global_cancel=$(kga_applet_summary /tmp/xinm-kga-applet-global-cancel.txt)
global_conflict_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
echo "global_conflict=$global_conflict global_conflict_geometry=${global_conflict_geom:-none} global_conflict_detect_ms=${global_conflict_ms:-timeout}"
echo "global_conflict_cancel_at=${global_cancel_x:-0},${global_cancel_y:-0} global_conflict_continue_at=${global_continue_x:-0},${global_continue_y:-0} accents=${glob_acc_l:-0},${glob_acc_r:-0}"
echo "global_conflict_close_wait_ms=${global_conflict_close_ms:-timeout} global_conflict_restored_pixels=${global_conflict_restored:-0}"
echo "global_conflict_dialog_open=$global_conflict_dialog_open config_after_global_cancel=${config_after_global_cancel:-unknown} kglobalaccel_after_global_cancel=${kga_after_global_cancel:-unknown}"

# (d) Record Ctrl+F12 again and click Continue in the "Found Conflict"
# dialog: accepting reassigns the shortcut. KeySequenceValidator::accept()
# -> finished(Ctrl+F12) -> KeySequenceHelper::updateKeySequence() calls
# KGlobalAccel::stealShortcutSystemwide(Ctrl+F12) BEFORE Apply, which strips
# Ctrl+F12 from plasmashell's "show dashboard" action through
# setForeignShortcutKeys (KConfig: show dashboard=,Ctrl+F12,Show Desktop).
# The main dialog then shows Ctrl+F12 and enables Apply; Apply writes
# "activate widget 6=Ctrl+F12" and registers 83886139 in kglobalaccel.
# A real Ctrl+F12 press now emits globalShortcutPressed for the applet
# action only. Clearing + Apply removes the applet shortcut (Ctrl+F12 is
# then dead: nothing triggers). Finally the test gives "show dashboard" its
# Ctrl+F12 back through org.kde.KGlobalAccel.setForeignShortcutKeys and
# proves with another real press that Show Desktop responds again, so the
# later system-shortcuts pass still sees the stock mapping.
show_dash_before=$(show_dashboard_config)
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-global-baseline.txt 2>&1 || true
kga_dash_before=$(kga_action_keys /tmp/xinm-kga-applet-global-baseline.txt "show dashboard")
echo "show_dashboard_config_before=${show_dash_before:-unknown} kglobalaccel_show_dashboard_before=${kga_dash_before:-unknown}"

global_accept=no; ga_win=""; ga_geom=""; ga_close_ms=""; ga_ms=""
ga_cancel_x=0; ga_cancel_y=0; ga_continue_x=0; ga_continue_y=0
global_accept_row=""; global_accept_apply=""
global_accept_steal_ms=""; show_dash_after_accept=""
ga_kga_preapply=""; ga_dash_preapply=""
ga_apply_ms=""; shortcut_after_global_accept=""
ga_kga_after=""; ga_dash_after_apply=""; show_dash_after_apply=""
ga_triggers=""; ga_dash_triggers=""
ga_clear_x=0; ga_clear_y=0; ga_cleared_diff=""; ga_clear_ms=""
shortcut_after_global_accept_clear=""; ga_page_restored=""; ga_kga_after_clear=""
ga_cleared_triggers=""; ga_cleared_dash_triggers=""
ga_restore_ms=""; show_dash_after_restore=""; ga_kga_dash_after_restore=""
ga_kga_applet_after_restore=""; ga_restore_applet_triggers=""; ga_restore_dash_triggers=""

xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
ga_wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key F12 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
if wait_new_window "$ga_wins_before" 10; then
    global_accept=yes
    ga_win=$NEW_WIN
    ga_geom=$NEW_GEOM
    ga_ms=$NEW_MS
    ga_x=$NEW_X; ga_y=$NEW_Y; ga_w=$NEW_W; ga_h=$NEW_H
    sleep 1
    import -window root /tmp/xinm-conflict-global-accept-dialog.png 2>>/tmp/xinm-import.log || true
    ga_buttons=$(conflict_buttons /tmp/xinm-conflict-global-accept-dialog.png "$ga_x" "$ga_y" "$ga_w" "$ga_h")
    read -r ga_cancel_x ga_cancel_y ga_continue_x ga_continue_y ga_acc_l ga_acc_r <<<"$ga_buttons"
    if [ "${ga_continue_x:-0}" -gt 0 ]; then
        xdotool mousemove "$ga_continue_x" "$ga_continue_y" click 1 2>>"$XDOTOOL_LOG" || true
    else
        # Fallback: focus the dialog and activate the default button (Continue).
        xdotool mousemove $(( ga_x + ga_w / 2 )) $(( ga_y + 24 )) click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Return 2>>"$XDOTOOL_LOG" || true
    fi
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    wait_window_gone "$ga_win" 8 || true
    ga_close_ms=$WIN_CLOSED_MS
fi
sleep 1.5
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$GLOBAL_ACCEPT_SHOT" 2>>/tmp/xinm-import.log || true
crop_dialog "$GLOBAL_ACCEPT_SHOT" "$GLOBAL_ACCEPT_CROP"
global_accept_row=$(diff_region "$SHORTCUTS_SHOT" "$GLOBAL_ACCEPT_SHOT" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 190 / 720 )) $(( HEIGHT * 38 / 540 )))
global_accept_apply=$(diff_region "$SHORTCUTS_SHOT" "$GLOBAL_ACCEPT_SHOT" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
config_after_global_accept=$(activate_shortcut_config)
ga_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
wait_config_change "show dashboard=" "$show_dash_before" 12 || true
global_accept_steal_ms=$WAIT_CFG_MS
show_dash_after_accept=$WAIT_CFG_VAL
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-global-accept-preapply.txt 2>&1 || true
ga_kga_preapply=$(kga_applet_summary /tmp/xinm-kga-applet-global-accept-preapply.txt)
ga_dash_preapply=$(kga_action_keys /tmp/xinm-kga-applet-global-accept-preapply.txt "show dashboard")
echo "global_accept_conflict=$global_accept global_accept_geometry=${ga_geom:-none} global_accept_detect_ms=${ga_ms:-timeout}"
echo "global_accept_cancel_at=${ga_cancel_x:-0},${ga_cancel_y:-0} global_accept_continue_at=${ga_continue_x:-0},${ga_continue_y:-0} accents=${ga_acc_l:-0},${ga_acc_r:-0}"
echo "global_accept_close_wait_ms=${ga_close_ms:-timeout} global_accept_row_changed_pixels=${global_accept_row:-0} global_accept_apply_changed_pixels=${global_accept_apply:-0}"
echo "global_accept_dialog_open=$ga_dialog_open config_after_global_accept=${config_after_global_accept:-unknown}"
echo "global_accept_steal_wait_ms=${global_accept_steal_ms:-timeout} show_dashboard_config_after_accept=${show_dash_after_accept:-unknown}"
echo "kglobalaccel_after_global_accept_preapply=${ga_kga_preapply:-none} kglobalaccel_show_dashboard_after_accept=${ga_dash_preapply:-none}"

# Apply: activate widget 6 becomes Ctrl+F12 (83886139); Show Desktop stays
# without a shortcut.
xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$config_after_global_accept" 12 || true
ga_apply_ms=$SHORTCUT_MS
shortcut_after_global_accept=$SHORTCUT_VAL
echo "global_accept_apply_wait_ms=${ga_apply_ms:-timeout}"
echo "shortcut_config_after_global_accept=${shortcut_after_global_accept:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
ga_apply_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-global-accept.txt 2>&1 || true
ga_kga_after=$(kga_applet_summary /tmp/xinm-kga-applet-global-accept.txt)
ga_dash_after_apply=$(kga_action_keys /tmp/xinm-kga-applet-global-accept.txt "show dashboard")
show_dash_after_apply=$(show_dashboard_config)
echo "global_accept_apply_dialog_open=$ga_apply_dialog_open"
echo "kglobalaccel_after_global_accept=${ga_kga_after:-none}"
echo "kglobalaccel_show_dashboard_after_apply=${ga_dash_after_apply:-none} show_dashboard_config_after_apply=${show_dash_after_apply:-unknown}"

# Real Ctrl+F12 press: only the applet action may fire.
kga_monitor_start /tmp/xinm-kga-mon-global-accept.log
xdotool key --clearmodifiers ctrl+F12 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
ga_triggers=$(kga_trigger_count /tmp/xinm-kga-mon-global-accept.log)
ga_dash_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-global-accept.log "show dashboard")
echo "global_accept_triggers=$ga_triggers global_accept_show_dashboard_triggers=$ga_dash_triggers"

# Clear + Apply: activate widget 6 returns to none; Ctrl+F12 is dead until
# Show Desktop is restored.
ga_clear_pos=$(find_clear_button "$GLOBAL_ACCEPT_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r ga_clear_x ga_clear_y <<<"$ga_clear_pos"
echo "global_accept_clear_button_at=${ga_clear_x:-0},${ga_clear_y:-0}"
if [ "${ga_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$ga_clear_x" "$ga_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$GLOBAL_ACCEPT_CLEARED" 2>>/tmp/xinm-import.log || true
    ga_cleared_diff=$(diff_region "$GLOBAL_ACCEPT_SHOT" "$GLOBAL_ACCEPT_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$shortcut_after_global_accept" 12 || true
    ga_clear_ms=$SHORTCUT_MS
    shortcut_after_global_accept_clear=$SHORTCUT_VAL
fi
echo "global_accept_cleared_row_changed_pixels=${ga_cleared_diff:-0}"
echo "global_accept_clear_wait_ms=${ga_clear_ms:-timeout}"
echo "shortcut_config_after_global_accept_clear=${shortcut_after_global_accept_clear:-unknown}"
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
ga_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-global-accept-after-clear.txt 2>&1 || true
ga_kga_after_clear=$(kga_applet_summary /tmp/xinm-kga-applet-global-accept-after-clear.txt)
show_dash_after_clear=$(show_dashboard_config)
echo "global_accept_page_restored_pixels=${ga_page_restored:-0}"
echo "kglobalaccel_after_global_accept_clear=${ga_kga_after_clear:-none} show_dashboard_config_after_clear=${show_dash_after_clear:-unknown}"
kga_monitor_start /tmp/xinm-kga-mon-global-cleared.log
xdotool key --clearmodifiers ctrl+F12 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
ga_cleared_triggers=$(kga_trigger_count /tmp/xinm-kga-mon-global-cleared.log)
ga_cleared_dash_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-global-cleared.log "show dashboard")
echo "global_accept_cleared_triggers=$ga_cleared_triggers global_accept_cleared_show_dashboard_triggers=$ga_cleared_dash_triggers"

# Give "show dashboard" its stock Ctrl+F12 back (what the user would do in
# System Settings > Shortcuts): setForeignShortcutKeys writes the active key
# and kglobalacceld flushes kglobalshortcutsrc; a real press must fire the
# Show Desktop action again and no longer the applet action.
gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
    --method org.kde.KGlobalAccel.setForeignShortcutKeys \
    "['plasmashell', 'show dashboard', 'plasmashell', 'Show Desktop']" \
    "[([83886139, 0, 0, 0],)]" > /tmp/xinm-kga-global-restore-call.txt 2>&1 || true
wait_config_change "show dashboard=" "$show_dash_after_clear" 12 || true
ga_restore_ms=$WAIT_CFG_MS
show_dash_after_restore=$WAIT_CFG_VAL
sleep 1
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-global-restore.txt 2>&1 || true
ga_kga_dash_after_restore=$(kga_action_keys /tmp/xinm-kga-applet-global-restore.txt "show dashboard")
ga_kga_applet_after_restore=$(kga_applet_summary /tmp/xinm-kga-applet-global-restore.txt)
echo "show_dashboard_restore_wait_ms=${ga_restore_ms:-timeout} show_dashboard_config_after_restore=${show_dash_after_restore:-unknown}"
echo "kglobalaccel_show_dashboard_after_restore=${ga_kga_dash_after_restore:-none} kglobalaccel_applet_after_restore=${ga_kga_applet_after_restore:-none}"
# A real press now fires the Show Desktop action again (and not the applet
# action). "show dashboard" is a checkable QAction connected to
# ShellCorona::setDashboardShown(bool), so every trigger toggles
# KWindowSystem::showingDesktop(): press twice to leave the desktop in its
# original non-showing state (the later system-shortcuts pass then observes
# _NET_SHOWING_DESKTOP data=[1, 0, 0, 0, 0] again).
kga_monitor_start /tmp/xinm-kga-mon-global-restore.log
xdotool key --clearmodifiers ctrl+F12 2>>"$XDOTOOL_LOG" || true
sleep 1.5
xdotool key --clearmodifiers ctrl+F12 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
ga_restore_applet_triggers=$(kga_trigger_count /tmp/xinm-kga-mon-global-restore.log)
ga_restore_dash_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-global-restore.log "show dashboard")
echo "global_accept_restore_applet_triggers=$ga_restore_applet_triggers global_accept_restore_show_dashboard_triggers=$ga_restore_dash_triggers"
# ------------------------------- Keyboard Shortcuts reject keeps own key --
# (e) Rejecting a conflict dialog must keep the edited action's own live
# shortcut. KeySequenceValidator::reject() emits finished(m_currentKeySequence)
# with the *previous* sequence; KeySequenceItem's onFinished passes it to
# KeySequenceHelper::updateKeySequence(), which used to call
# KGlobalAccel::stealShortcutSystemwide(old) unconditionally. That stripped
# the action's own registration in kglobalaccel (actionList(key) matches by
# key, including the action being edited) and rewrote kglobalshortcutsrc to
# none while the UI, Plasmoid.globalShortcut and Apply button still showed
# the old shortcut. Fixed in patches/kdeclarative-keysequence-reject-keep-shortcut.patch
# (only steal a sequence that differs from currentKeySequence()). Here:
# apply Ctrl+Alt+K, record Ctrl+C, Cancel the standard conflict, then check
# the action is still saved, registered and fires on a real press.
ck_prev=$(activate_shortcut_config)
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$ck_prev" 12 || true
ck_apply_ms=$SHORTCUT_MS
ck_after_apply=$SHORTCUT_VAL
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$CANCEL_KEEPS_SHOT" 2>>/tmp/xinm-import.log || true
crop_dialog "$CANCEL_KEEPS_SHOT" "$CANCEL_KEEPS_CROP"
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-cancel-keeps-baseline.txt 2>&1 || true
ck_kga_baseline=$(kga_applet_summary /tmp/xinm-kga-applet-cancel-keeps-baseline.txt)
echo "cancel_keeps_apply_wait_ms=${ck_apply_ms:-timeout} cancel_keeps_config_after_apply=${ck_after_apply:-unknown}"
echo "kglobalaccel_cancel_keeps_baseline=${ck_kga_baseline:-none}"

# Record Ctrl+C (standard conflict) and click Cancel.
ck_conflict=no; ck_conflict_win=""; ck_geom=""; ck_ms=""; ck_cancel_x=0; ck_cancel_y=0; ck_close_ms=""
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key c 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
if wait_new_window "$wins_before" 10; then
    ck_conflict=yes
    ck_conflict_win=$NEW_WIN
    ck_geom=$NEW_GEOM
    ck_ms=$NEW_MS
    ck_x=$NEW_X; ck_y=$NEW_Y; ck_w=$NEW_W; ck_h=$NEW_H
    sleep 1
    import -window root /tmp/xinm-conflict-cancel-keeps.png 2>>/tmp/xinm-import.log || true
    ck_buttons=$(conflict_buttons /tmp/xinm-conflict-cancel-keeps.png "$ck_x" "$ck_y" "$ck_w" "$ck_h")
    read -r ck_cancel_x ck_cancel_y ck_continue_x ck_continue_y ck_acc_l ck_acc_r <<<"$ck_buttons"
    if [ "${ck_cancel_x:-0}" -gt 0 ]; then
        xdotool mousemove "$ck_cancel_x" "$ck_cancel_y" click 1 2>>"$XDOTOOL_LOG" || true
    else
        xdotool mousemove $(( ck_x + ck_w / 2 )) $(( ck_y + 24 )) click 1 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    fi
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    wait_window_gone "$ck_conflict_win" 8 || true
    ck_close_ms=$WIN_CLOSED_MS
fi
sleep 2.5
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
ck_restored=$(dialog_diff "$CANCEL_KEEPS_SHOT" "$POLL")
ck_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
ck_config_after=$(activate_shortcut_config)
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-cancel-keeps.txt 2>&1 || true
ck_kga_after=$(kga_applet_summary /tmp/xinm-kga-applet-cancel-keeps.txt)
kga_monitor_start /tmp/xinm-kga-mon-cancel-keeps.log
xdotool key --clearmodifiers ctrl+alt+k 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
ck_triggers=$(kga_trigger_count /tmp/xinm-kga-mon-cancel-keeps.log)
ck_dash_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-cancel-keeps.log "show dashboard")
echo "cancel_keeps_conflict=$ck_conflict cancel_keeps_geometry=${ck_geom:-none} cancel_keeps_detect_ms=${ck_ms:-timeout}"
echo "cancel_keeps_cancel_at=${ck_cancel_x:-0},${ck_cancel_y:-0} cancel_keeps_close_wait_ms=${ck_close_ms:-timeout}"
echo "cancel_keeps_restored_pixels=${ck_restored:-0} cancel_keeps_dialog_open=$ck_dialog_open"
echo "cancel_keeps_config_after=${ck_config_after:-unknown} kglobalaccel_cancel_keeps_after=${ck_kga_after:-none}"
echo "cancel_keeps_triggers=$ck_triggers cancel_keeps_show_dashboard_triggers=$ck_dash_triggers"

# Clear + Apply returns the page to baseline.
ck_clear_pos=$(find_clear_button "$CANCEL_KEEPS_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r ck_clear_x ck_clear_y <<<"$ck_clear_pos"
echo "cancel_keeps_clear_button_at=${ck_clear_x:-0},${ck_clear_y:-0}"
ck_cleared_diff=0
if [ "${ck_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$ck_clear_x" "$ck_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$CANCEL_KEEPS_CLEARED" 2>>/tmp/xinm-import.log || true
    ck_cleared_diff=$(diff_region "$CANCEL_KEEPS_SHOT" "$CANCEL_KEEPS_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$ck_after_apply" 12 || true
    ck_clear_ms=$SHORTCUT_MS
    ck_after_clear=$SHORTCUT_VAL
fi
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
ck_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-cancel-keeps-after-clear.txt 2>&1 || true
ck_kga_after_clear=$(kga_applet_summary /tmp/xinm-kga-applet-cancel-keeps-after-clear.txt)
echo "cancel_keeps_cleared_row_changed_pixels=${ck_cleared_diff:-0} cancel_keeps_clear_wait_ms=${ck_clear_ms:-timeout}"
echo "cancel_keeps_config_after_clear=${ck_after_clear:-unknown} cancel_keeps_page_restored_pixels=${ck_page_restored:-0}"
echo "kglobalaccel_cancel_keeps_after_clear=${ck_kga_after_clear:-none}"
kga_monitor_start /tmp/xinm-kga-mon-cancel-keeps-cleared.log
xdotool key --clearmodifiers ctrl+alt+k 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
ck_cleared_triggers=$(kga_trigger_count /tmp/xinm-kga-mon-cancel-keeps-cleared.log)
echo "cancel_keeps_cleared_triggers=$ck_cleared_triggers"

# ------------------------------- Keyboard Shortcuts Shadow error dialog --
# (f) "Global Shortcut Shadowing" (shadows): with a two-chord global
# shortcut registered for this applet ("Ctrl+K, Ctrl+L"), recording the
# single chord Ctrl+K fails KGlobalAccel::isGlobalShortcutAvailable()
# (sequence shadowing), others (MatchType::Equal) is empty,
# KGlobalAccel::globalShortcutsByKey(..., Shadows) finds the applet's own
# multi-chord action, and KeySequenceValidator emits
# error("Global Shortcut Shadowing", ...) + Reject. KeySequenceItem shows it
# through KeySequenceHelper::showErrorDialog() as a KMessageDialog(Error)
# with a single OK button. Reject must not steal Ctrl+K, Ctrl+L from the
# applet itself: config, D-Bus keys and a real chord press keep working.
sh_prev=${ck_after_clear:-none}
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_shortcut_change "$sh_prev" 12 || true
sh_apply_ms=$SHORTCUT_MS
sh_after_apply=$SHORTCUT_VAL
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$SHADOW_BASE" 2>>/tmp/xinm-import.log || true
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-shadow-baseline.txt 2>&1 || true
sh_kga_baseline=$(kga_applet_summary /tmp/xinm-kga-applet-shadow-baseline.txt)
echo "shadow_apply_wait_ms=${sh_apply_ms:-timeout} shadow_config_after_apply=${sh_after_apply:-unknown}"
echo "kglobalaccel_shadow_baseline=${sh_kga_baseline:-none}"

# Record the single chord Ctrl+K while "Ctrl+K, Ctrl+L" is registered.
sh_conflict=no; sh_win=""; sh_geom=""; sh_ms=""; sh_title=""; sh_close_ms=""
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
if wait_new_window "$wins_before" 10 40; then
    sh_conflict=yes
    sh_win=$NEW_WIN
    sh_geom=$NEW_GEOM
    sh_ms=$NEW_MS
    sh_x=$NEW_X; sh_y=$NEW_Y; sh_w=$NEW_W; sh_h=$NEW_H
    sleep 1
    import -window root "$SHADOW_SHOT" 2>>/tmp/xinm-import.log || true
    crop_region "$SHADOW_SHOT" "$SHADOW_CROP" "$sh_x" "$sh_y" "$sh_w" "$sh_h"
    sh_title=$(xdotool getwindowname "$sh_win" 2>/dev/null || true)
    # The single OK button of KMessageDialog(Error) has focus: Return
    # activates it; Escape is the fallback (QDialog::rejected -> Cancel ->
    # KeySequenceHelper's finished handler emits questionDialogRejected).
    xdotool key Return 2>>"$XDOTOOL_LOG" || true
    sleep 0.5
    if ! wait_window_gone "$sh_win" 2; then
        xdotool key Escape 2>>"$XDOTOOL_LOG" || true
        wait_window_gone "$sh_win" 4 || true
    fi
    sh_close_ms=$WIN_CLOSED_MS
fi
sleep 2.5
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$SHADOW_DISMISSED" 2>>/tmp/xinm-import.log || true
sh_restored=$(dialog_diff "$SHADOW_BASE" "$SHADOW_DISMISSED")
sh_row_after_error=$(diff_region "$SHADOW_BASE" "$SHADOW_DISMISSED" \
    $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
    $(( WIDTH * 190 / 720 )) $(( HEIGHT * 38 / 540 )))
sh_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
sh_config_after=$(activate_shortcut_config)
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-shadow.txt 2>&1 || true
sh_kga_after=$(kga_applet_summary /tmp/xinm-kga-applet-shadow.txt)
echo "shadow_conflict=$sh_conflict shadow_geometry=${sh_geom:-none} shadow_detect_ms=${sh_ms:-timeout} shadow_title=${sh_title:-none}"
echo "shadow_close_wait_ms=${sh_close_ms:-timeout} shadow_restored_pixels=${sh_restored:-0} shadow_row_changed_pixels=${sh_row_after_error:-0} shadow_dialog_open=$sh_dialog_open"
echo "shadow_config_after=${sh_config_after:-unknown} kglobalaccel_shadow_after=${sh_kga_after:-none}"
kga_monitor_start /tmp/xinm-kga-mon-shadow.log
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.2 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
sh_triggers=$(kga_trigger_count /tmp/xinm-kga-mon-shadow.log)
echo "shadow_triggers=$sh_triggers"

# Clear + Apply returns the page to baseline and releases Ctrl+K, Ctrl+L.
sh_clear_pos=$(find_clear_button "$SHADOW_DISMISSED" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r sh_clear_x sh_clear_y <<<"$sh_clear_pos"
echo "shadow_clear_button_at=${sh_clear_x:-0},${sh_clear_y:-0}"
sh_cleared_diff=0
if [ "${sh_clear_x:-0}" -gt 0 ]; then
    xdotool mousemove "$sh_clear_x" "$sh_clear_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$SHADOW_CLEARED" 2>>/tmp/xinm-import.log || true
    sh_cleared_diff=$(diff_region "$SHADOW_DISMISSED" "$SHADOW_CLEARED" \
        $(( X + WIDTH * 130 / 720 )) $(( Y + HEIGHT * 62 / 540 )) \
        $(( WIDTH * 250 / 720 )) $(( HEIGHT * 38 / 540 )))
    xdotool mousemove "$apply_x" "$apply_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_shortcut_change "$sh_after_apply" 12 || true
    sh_clear_ms=$SHORTCUT_MS
    sh_after_clear=$SHORTCUT_VAL
fi
sleep 1
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
sh_page_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-shadow-after-clear.txt 2>&1 || true
sh_kga_after_clear=$(kga_applet_summary /tmp/xinm-kga-applet-shadow-after-clear.txt)
echo "shadow_cleared_row_changed_pixels=${sh_cleared_diff:-0} shadow_clear_wait_ms=${sh_clear_ms:-timeout}"
echo "shadow_config_after_clear=${sh_after_clear:-unknown} shadow_page_restored_pixels=${sh_page_restored:-0}"
echo "kglobalaccel_shadow_after_clear=${sh_kga_after_clear:-none}"
kga_monitor_start /tmp/xinm-kga-mon-shadow-cleared.log
sleep 0.5
xdotool keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl sleep 0.2 \
    keydown ctrl sleep 0.05 key l sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
sleep 1.5
kga_monitor_stop
sh_cleared_triggers=$(kga_trigger_count /tmp/xinm-kga-mon-shadow-cleared.log)
echo "shadow_cleared_triggers=$sh_cleared_triggers"

# ---------------------------- Keyboard Shortcuts Shadowed error dialog --
# (g) "Global Shortcut Shadowing" (shadowed): plasmashell's show dashboard
# action holds the single-chord global shortcut Ctrl+F12. Recording the two-chord sequence
# Ctrl+F12, Ctrl+K makes KGlobalAccel::isGlobalShortcutAvailable() fail,
# MatchType::Equal empty and MatchType::Shadowed find Show Desktop ("shadowed
# by following global actions"), so the error dialog is shown and the applet
# shortcut stays none. Pressing Ctrl+F12 while recording may also toggle
# KWindowSystem::showingDesktop() through the still-registered Show Desktop
# action; the script reads _NET_SHOWING_DESKTOP before/after and presses
# Ctrl+F12 again until the property is back at its pre-test value.
sd_before_prop=$(showing_desktop_state)
sd_before_config=$(activate_shortcut_config)
sd_conflict=no; sd_win=""; sd_geom=""; sd_ms=""; sd_title=""; sd_close_ms=""
sd_dismiss_via="none"
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 0.4
wins_before=$(plasmashell_windows)
xdotool mousemove "$keyseq_x" "$keyseq_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl sleep 0.05 key F12 sleep 0.05 keyup ctrl sleep 0.15 \
    keydown ctrl sleep 0.05 key k sleep 0.05 keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
if wait_new_window "$wins_before" 10 40; then
    sd_conflict=yes
    sd_win=$NEW_WIN
    sd_geom=$NEW_GEOM
    sd_ms=$NEW_MS
    sd_x=$NEW_X; sd_y=$NEW_Y; sd_w=$NEW_W; sd_h=$NEW_H
    sleep 1
    import -window root "$SHADOWED_SHOT" 2>>/tmp/xinm-import.log || true
    crop_region "$SHADOWED_SHOT" "$SHADOWED_CROP" "$sd_x" "$sd_y" "$sd_w" "$sd_h"
    sd_title=$(xdotool getwindowname "$sd_win" 2>/dev/null || true)
    # Dismiss the single-OK error dialog with Escape (QDialog::Escape maps to
    # KMessageDialog::Cancel -> KeySequenceValidator::reject()), the keyboard
    # path that is independent of the focused default button. Return is kept
    # only as a fallback so a failed Escape cannot wedge the rest of the run.
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 0.5
    if wait_window_gone "$sd_win" 2; then
        sd_dismiss_via=escape
    else
        sd_dismiss_via=return-fallback
        xdotool key Return 2>>"$XDOTOOL_LOG" || true
        sleep 0.5
        if ! wait_window_gone "$sd_win" 2; then
            wait_window_gone "$sd_win" 4 || true
        fi
    fi
    sd_close_ms=$WIN_CLOSED_MS
else
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
fi
sleep 2.5
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
sd_restored=$(dialog_diff "$SHORTCUTS_SHOT" "$POLL")
sd_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
sd_config_after=$(activate_shortcut_config)
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > /tmp/xinm-kga-applet-shadowed.txt 2>&1 || true
sd_kga_after=$(kga_applet_summary /tmp/xinm-kga-applet-shadowed.txt)
sd_dash_after=$(kga_action_keys /tmp/xinm-kga-applet-shadowed.txt "show dashboard")
sd_showdash_after=$(show_dashboard_config)
sd_after_prop=$(showing_desktop_state)
sd_norm_presses=0
for _ in 1 2 3; do
    [ "$sd_after_prop" = "$sd_before_prop" ] && break
    xdotool key --clearmodifiers ctrl+F12 2>>"$XDOTOOL_LOG" || true
    sleep 1.2
    sd_norm_presses=$(( sd_norm_presses + 1 ))
    sd_after_prop=$(showing_desktop_state)
done
echo "shadowed_conflict=$sd_conflict shadowed_geometry=${sd_geom:-none} shadowed_detect_ms=${sd_ms:-timeout} shadowed_title=${sd_title:-none}"
echo "shadowed_close_wait_ms=${sd_close_ms:-timeout} shadowed_dismiss_via=$sd_dismiss_via shadowed_restored_pixels=${sd_restored:-0} shadowed_dialog_open=$sd_dialog_open"
echo "shadowed_config_before=${sd_before_config:-unknown} shadowed_config_after=${sd_config_after:-unknown}"
echo "kglobalaccel_shadowed_after=${sd_kga_after:-none} kglobalaccel_show_dashboard_after_shadowed=${sd_dash_after:-none} show_dashboard_config_after_shadowed=${sd_showdash_after:-unknown}"
echo "shadowed_showing_desktop_before=${sd_before_prop:-none} shadowed_showing_desktop_after=${sd_after_prop:-none} shadowed_norm_presses=$sd_norm_presses"
# ------------------------------------------------------------- About page --
xdotool mousemove "$side_x" "$about_y" click 1 2>>"$XDOTOOL_LOG" || true
wait_page_switch "$SHORTCUTS_SHOT" 1500
about_ms=$PAGE_MS
echo "about_page_change_ms=${about_ms:-timeout}"
sleep 1
import -window root "$ABOUT_SHOT" 2>>/tmp/xinm-import.log || true
about_changed=$(dialog_diff "$SHORTCUTS_SHOT" "$ABOUT_SHOT")
echo "about_page_changed_pixels=${about_changed:-0}"
crop_dialog "$ABOUT_SHOT" "$ABOUT_CROP"
about_metrics=$(text_metrics "$ABOUT_SHOT")
read -r about_light_pixels about_text_bands <<<"$about_metrics"
echo "about_light_pixels=${about_light_pixels:-0}"
echo "about_text_bands=${about_text_bands:-0}"
# r37: the author avatar ("user") and mail ToolButton ("mail-sent") are XinM
# light icons now; both boxes had 0 bright pixels with Breeze's #232629 fill.
about_avatar_icon_light=$(icon_light_pixels "$ABOUT_SHOT" \
    $((X + 320)) $((Y + 235)) $((X + 355)) $((Y + 270)))
about_mail_icon_light=$(icon_light_pixels "$ABOUT_SHOT" \
    $((X + 440)) $((Y + 240)) $((X + 468)) $((Y + 265)))
echo "about_avatar_icon_light_pixels=${about_avatar_icon_light:-0} about_mail_icon_light_pixels=${about_mail_icon_light:-0}"

# ------------------------------------------------------- About page links --
# The About page has four interactive items that were only rendered until
# now: the website UrlButton, the author mail ToolButton, the license
# LinkButton ("GPL-2.0+", opens a Kirigami OverlaySheet parented to the
# dialog window contentItem) and the "Report a Bug..." button. The three
# external links go through Qt.openUrlExternally()/openDocument() ->
# xdg-open; run-xinm-plasma-xvfb.sh puts a logging xdg-open in front of PATH
# (the headless session has no browser) so the exact URL handed to the
# desktop is asserted.
OPEN_LOG=${XINM_OPEN_LOG:-/tmp/xinm-xdg-open.log}
about_pos=$(about_targets "$ABOUT_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT")
read -r web_x web_y lic_x lic_y bug_x bug_y mail_x mail_y <<<"$about_pos"
echo "about_targets website=${web_x:-0},${web_y:-0} license=${lic_x:-0},${lic_y:-0} bug=${bug_x:-0},${bug_y:-0} mail=${mail_x:-0},${mail_y:-0}"

# (a) website UrlButton -> https://www.kde.org/plasma-desktop
web_diff=0; web_open_request=none; web_dialog_open=no; web_light=0; web_bands=0
if [ "${web_x:-0}" -gt 0 ]; then
    : > "$OPEN_LOG" 2>/dev/null || true
    xdotool mousemove "$web_x" "$web_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.5
    import -window root "$ABOUT_LINK_SHOT" 2>>/tmp/xinm-import.log || true
    web_diff=$(dialog_diff "$ABOUT_SHOT" "$ABOUT_LINK_SHOT")
    web_open_request=$(head -2 "$OPEN_LOG" 2>/dev/null | tr '\n' ' ')
    web_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
    read -r web_light web_bands <<<"$(text_metrics "$ABOUT_LINK_SHOT")"
fi
echo "about_website_click_at=${web_x:-0},${web_y:-0} website_dialog_changed_pixels=${web_diff:-0} website_dialog_open=$web_dialog_open website_light_pixels=${web_light:-0} website_text_bands=${web_bands:-0}"
echo "about_website_open_request=${web_open_request:-none}"

# (b) "Report a Bug..." -> the applet's bugReportUrl
bug_diff=0; bug_open_request=none; bug_dialog_open=no; bug_light=0; bug_bands=0
if [ "${bug_x:-0}" -gt 0 ]; then
    : > "$OPEN_LOG" 2>/dev/null || true
    xdotool mousemove "$bug_x" "$bug_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.5
    import -window root "$ABOUT_BUG_SHOT" 2>>/tmp/xinm-import.log || true
    bug_diff=$(dialog_diff "$ABOUT_SHOT" "$ABOUT_BUG_SHOT")
    bug_open_request=$(head -2 "$OPEN_LOG" 2>/dev/null | tr '\n' ' ')
    bug_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
    read -r bug_light bug_bands <<<"$(text_metrics "$ABOUT_BUG_SHOT")"
fi
echo "about_bug_click_at=${bug_x:-0},${bug_y:-0} bug_dialog_changed_pixels=${bug_diff:-0} bug_dialog_open=$bug_dialog_open bug_light_pixels=${bug_light:-0} bug_text_bands=${bug_bands:-0}"
echo "about_bug_open_request=${bug_open_request:-none}"

# (c) author mail ToolButton -> mailto:mart@kde.org (openDocument path)
mail_diff=0; mail_open_request=none; mail_dialog_open=no; mail_light=0; mail_bands=0
if [ "${mail_x:-0}" -gt 0 ]; then
    : > "$OPEN_LOG" 2>/dev/null || true
    xdotool mousemove "$mail_x" "$mail_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.5
    import -window root "$ABOUT_MAIL_SHOT" 2>>/tmp/xinm-import.log || true
    mail_diff=$(dialog_diff "$ABOUT_SHOT" "$ABOUT_MAIL_SHOT")
    mail_open_request=$(head -2 "$OPEN_LOG" 2>/dev/null | tr '\n' ' ')
    mail_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
    read -r mail_light mail_bands <<<"$(text_metrics "$ABOUT_MAIL_SHOT")"
fi
echo "about_mail_click_at=${mail_x:-0},${mail_y:-0} mail_dialog_changed_pixels=${mail_diff:-0} mail_dialog_open=$mail_dialog_open mail_light_pixels=${mail_light:-0} mail_text_bands=${mail_bands:-0}"
echo "about_mail_open_request=${mail_open_request:-none}"

# (d) license LinkButton -> OverlaySheet inside the dialog window: the whole
# dialog dims and the sheet card is painted undimmed on top.
lic_clicked=no
if [ "${lic_x:-0}" -gt 0 ]; then
    xdotool mousemove "$lic_x" "$lic_y" click 1 2>>"$XDOTOOL_LOG" || true
    lic_clicked=yes
    sleep 1.5
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.3
    import -window root "$LICENSE_SHOT" 2>>/tmp/xinm-import.log || true
    crop_dialog "$LICENSE_SHOT" "$LICENSE_CROP"
fi
sheet_chg8=0; sheet_chg24=0; sheet_bright=0; sheet_bx0=0; sheet_by0=0; sheet_bx1=0; sheet_by1=0
sheet_purple=0; sheet_gray=0; sheet_px0=0; sheet_py0=0; sheet_px1=0; sheet_py1=0; sheet_dim=0
if [ "$lic_clicked" = yes ]; then
    read -r sheet_chg8 sheet_chg24 sheet_bright sheet_bx0 sheet_by0 sheet_bx1 sheet_by1 sheet_purple sheet_gray sheet_px0 sheet_py0 sheet_px1 sheet_py1 sheet_dim <<<"$(about_sheet_metrics "$ABOUT_SHOT" "$LICENSE_SHOT")"
fi
sheet_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
read -r sheet_light sheet_bands <<<"$(text_metrics "$LICENSE_SHOT" 2>/dev/null || echo '0 0')"
echo "about_license_click_at=${lic_x:-0},${lic_y:-0} sheet_changed_pixels_thr8=${sheet_chg8:-0} sheet_changed_pixels_thr24=${sheet_chg24:-0} sheet_bright_pixels=${sheet_bright:-0} sheet_bright_bbox=${sheet_bx0:-0},${sheet_by0:-0}..${sheet_bx1:-0},${sheet_by1:-0} sheet_light_pixels=${sheet_light:-0} sheet_text_bands=${sheet_bands:-0} sheet_dialog_open=$sheet_dialog_open"
echo "sheet_card_purple_pixels=${sheet_purple:-0} sheet_card_gray_pixels=${sheet_gray:-0} sheet_card_purple_bbox=${sheet_px0:-0},${sheet_py0:-0}..${sheet_px1:-0},${sheet_py1:-0} sheet_dim_pixels=${sheet_dim:-0}"

# The GPL-2.0+ text is much longer than the 450x486 card: the ScrollView
# inside the OverlaySheet must scroll it with the mouse wheel while the sheet
# stays open in place (same card, same dialog, text lines moved).
sheet_scroll_diff=0; sheet_scroll_dialog_open=no; sheet_scroll_bright=0; sheet_scroll_purple=0
sheet_scroll_px0=0; sheet_scroll_py0=0; sheet_scroll_px1=0; sheet_scroll_py1=0
if [ "$lic_clicked" = yes ] && [ "${sheet_bx0:-0}" -gt 0 ]; then
    card_cx=$(( (sheet_bx0 + sheet_bx1) / 2 ))
    card_cy=$(( (sheet_by0 + sheet_by1) / 2 ))
    xdotool mousemove "$card_cx" "$card_cy" 2>>"$XDOTOOL_LOG" || true
    sleep 0.3
    for _ in 1 2 3 4 5 6 7 8; do
        xdotool click 5 2>>"$XDOTOOL_LOG" || true
        sleep 0.08
    done
    sleep 0.8
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.3
    import -window root "$LICENSE_SCROLLED_SHOT" 2>>/tmp/xinm-import.log || true
    crop_dialog "$LICENSE_SCROLLED_SHOT" "$LICENSE_SCROLLED_CROP"
    sheet_scroll_diff=$(dialog_diff "$LICENSE_SHOT" "$LICENSE_SCROLLED_SHOT")
    read -r _ _ sheet_scroll_bright _ _ _ _ sheet_scroll_purple _ sheet_scroll_px0 sheet_scroll_py0 sheet_scroll_px1 sheet_scroll_py1 _ <<<"$(about_sheet_metrics "$ABOUT_SHOT" "$LICENSE_SCROLLED_SHOT")"
    sheet_scroll_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
fi
echo "sheet_scroll_changed_pixels=${sheet_scroll_diff:-0} sheet_scroll_dialog_open=$sheet_scroll_dialog_open sheet_scroll_bright_pixels=${sheet_scroll_bright:-0} sheet_scroll_purple_pixels=${sheet_scroll_purple:-0} sheet_scroll_purple_bbox=${sheet_scroll_px0:-0},${sheet_scroll_py0:-0}..${sheet_scroll_px1:-0},${sheet_scroll_py1:-0}"

# Escape must dismiss the sheet and bring the About page back.
sheet_escape_diff=999999; sheet_esc_chg8=999999; sheet_escape_dialog_open=no
if [ "$lic_clicked" = yes ]; then
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 1.2
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.3
    import -window root "$LICENSE_CLOSED_SHOT" 2>>/tmp/xinm-import.log || true
    sheet_escape_diff=$(dialog_diff "$ABOUT_SHOT" "$LICENSE_CLOSED_SHOT")
    read -r sheet_esc_chg8 _ <<<"$(about_sheet_metrics "$ABOUT_SHOT" "$LICENSE_CLOSED_SHOT")"
    sheet_escape_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
fi
echo "sheet_escape_restored_pixels=${sheet_escape_diff:-999999} sheet_escape_changed_thr8=${sheet_esc_chg8:-999999} sheet_escape_dialog_open=$sheet_escape_dialog_open"

# (e) reopen the sheet and close it with its header close button. The close
# icon is located by colour (rose Kirigami negative #DA4453 undimmed on the
# card) in the top-right corner of the purple card body; its measured bbox on
# the archived frames is 1157..1168 x 332..343, centre 1162,337, i.e. 22 px
# in from the right edge of the 450x486 card body (735..1184 x 324..808) and
# 13 px down from its top edge - the same offsets as the r15 View-gray card.
# r16a mis-aimed at 1205,315 because seven stray purple pixels widened the
# purple bbox; rows/columns now need >= 20 purple pixels, so the bbox is the
# real body and the formula and the rose locator agree (1162,337).
sheet_close_x=0; sheet_close_y=0; close_rose_px=0
sheet2_bright=0; sheet2_bx0=0; sheet2_by0=0; sheet2_bx1=0; sheet2_by1=0
sheet2_purple=0; sheet2_px0=0; sheet2_py0=0; sheet2_px1=0; sheet2_py1=0
if [ "$lic_clicked" = yes ]; then
    xdotool mousemove "$lic_x" "$lic_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1.5
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.3
    import -window root "$LICENSE_SHOT2" 2>>/tmp/xinm-import.log || true
    read -r _ _ sheet2_bright sheet2_bx0 sheet2_by0 sheet2_bx1 sheet2_by1 sheet2_purple _ sheet2_px0 sheet2_py0 sheet2_px1 sheet2_py1 _ <<<"$(about_sheet_metrics "$ABOUT_SHOT" "$LICENSE_SHOT2")"
    if [ "${sheet2_bright:-0}" -gt 0 ]; then
        if [ "${sheet2_purple:-0}" -gt 0 ]; then
            read -r sheet_close_x sheet_close_y close_rose_px <<<"$(rose_close_button "$LICENSE_SHOT2" "$sheet2_px1" "$sheet2_py0")"
        fi
        if [ "${sheet_close_x:-0}" -le 0 ] && [ "${sheet2_px1:-0}" -gt 0 ]; then
            sheet_close_x=$(( sheet2_px1 - 22 ))
            sheet_close_y=$(( sheet2_py0 + 13 ))
        fi
        if [ "${sheet_close_x:-0}" -gt 0 ]; then
            xdotool mousemove "$sheet_close_x" "$sheet_close_y" click 1 2>>"$XDOTOOL_LOG" || true
            sleep 1.2
            xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
            sleep 0.3
            import -window root "$LICENSE_CLOSED2_SHOT" 2>>/tmp/xinm-import.log || true
        fi
    fi
fi
sheet_close_diff=999999; sheet_close_dialog_open=no
if [ "${sheet_close_x:-0}" -gt 0 ]; then
    sheet_close_diff=$(dialog_diff "$ABOUT_SHOT" "$LICENSE_CLOSED2_SHOT")
    sheet_close_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
fi
echo "license_sheet_close_at=${sheet_close_x:-0},${sheet_close_y:-0} license_sheet_close_rose_pixels=${close_rose_px:-0} sheet2_bright_pixels=${sheet2_bright:-0} sheet2_bright_bbox=${sheet2_bx0:-0},${sheet2_by0:-0}..${sheet2_bx1:-0},${sheet2_by1:-0} sheet2_purple_pixels=${sheet2_purple:-0} sheet2_purple_bbox=${sheet2_px0:-0},${sheet2_py0:-0}..${sheet2_px1:-0},${sheet2_py1:-0}"
echo "sheet_close_button_restored_pixels=${sheet_close_diff:-999999} sheet_close_button_dialog_open=$sheet_close_dialog_open"

# (f) clicking the dimmed area outside the card also dismisses the sheet:
# the OverlaySheet template's full-window sheetHandler MouseArea closes the
# popup on release when the pointer did not drag, so the dialog must stay
# open and the About page come back unchanged.
sheet3_bright=0; outer_x=0; outer_y=0; sheet_outside_diff=999999; sheet_outside_dialog_open=no
if [ "$lic_clicked" = yes ]; then
    xdotool mousemove "$lic_x" "$lic_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1.5
    xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
    sleep 0.3
    import -window root "$LICENSE_SHOT3" 2>>/tmp/xinm-import.log || true
    read -r _ _ sheet3_bright _ _ _ _ _ <<<"$(about_sheet_metrics "$ABOUT_SHOT" "$LICENSE_SHOT3")"
    if [ "${sheet3_bright:-0}" -gt 0 ]; then
        outer_x=$(( X + 30 ))
        outer_y=$(( Y + 30 ))
        xdotool mousemove "$outer_x" "$outer_y" click 1 2>>"$XDOTOOL_LOG" || true
        sleep 1.2
        xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
        sleep 0.3
        import -window root "$LICENSE_CLOSED3_SHOT" 2>>/tmp/xinm-import.log || true
    fi
    if [ "${outer_x:-0}" -gt 0 ] && [ -f "$LICENSE_CLOSED3_SHOT" ]; then
        sheet_outside_diff=$(dialog_diff "$ABOUT_SHOT" "$LICENSE_CLOSED3_SHOT")
        sheet_outside_dialog_open=$([ -n "$(dialog_window)" ] && echo yes || echo no)
    fi
fi
echo "license_sheet3_bright_pixels=${sheet3_bright:-0} sheet_outside_click_at=${outer_x:-0},${outer_y:-0} sheet_outside_restored_pixels=${sheet_outside_diff:-999999} sheet_outside_dialog_open=$sheet_outside_dialog_open"

# Back to Entries: Apply/Cancel are hidden on the About page, so return to a
# page that has them before the Cancel click below.
xdotool mousemove "$entries_x" "$entries_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 2
import -window root "$POLL" 2>>/tmp/xinm-import.log || true
back_changed=$(dialog_diff "$ENTRIES_SHOT" "$POLL")
echo "back_to_entries_changed_pixels=${back_changed:-0}"

# QML must stay clean through the page switches and the Apply round trip.
binding_loop=$(grep -c "KSortFilterProxyModel: Binding loop detected" "$PLASMA_LOG" 2>/dev/null || true)
binding_loop=${binding_loop:-0}
echo "binding_loop_warnings_after_pages=$binding_loop"

# -------------------- Entries pending shortcut Cancel -> Discard test ------
# The staged shortcut must also be thrown away by Cancel. Record Ctrl+Alt+K
# on the Entries page again (row changes, Apply enables, config/kglobalaccel
# untouched), click Cancel: closing() sees Apply enabled and opens the "Apply
# Settings" Kirigami PromptDialog; click its middle Discard button (KDE order
# Apply, Discard, Cancel) and verify the dialog closes without saveConfig():
# applet config stays "8 none", kglobalaccel has no Ctrl+Alt+K and a real
# press stays silent.
cancel_discard_row_diff=0
cancel_discard_apply_diff=0
cancel_discard_config_before=unknown
cancel_discard_kga_before=none
cancel_discard_prompt_x=0
cancel_discard_prompt_y=0
cancel_discard_prompt_try=0
cancel_discard_dialog_open_before=no
cancel_discard_close_ms=""
cancel_discard_config_after=unknown
cancel_discard_kga_after=none
cancel_discard_triggers=0
import -window root "$CANCEL_DISCARD_BASE" 2>>/tmp/xinm-import.log || true
xdotool mousemove "$entries_shortcut_x" "$entries_shortcut_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
xdotool mousemove 1500 500 2>>"$XDOTOOL_LOG" || true
sleep 2.5
import -window root "$CANCEL_DISCARD_PENDING" 2>>/tmp/xinm-import.log || true
cancel_discard_row_diff=$(diff_region "$CANCEL_DISCARD_BASE" "$CANCEL_DISCARD_PENDING" \
    $(( X + WIDTH * 380 / 720 )) $(( Y + HEIGHT * 382 / 540 )) \
    $(( WIDTH * 285 / 720 )) $(( HEIGHT * 44 / 540 )))
cancel_discard_apply_diff=$(diff_region "$CANCEL_DISCARD_BASE" "$CANCEL_DISCARD_PENDING" \
    $(( X + WIDTH * 540 / 720 )) $(( Y + HEIGHT * 505 / 540 )) \
    $(( WIDTH * 90 / 720 )) $(( HEIGHT * 33 / 540 )))
cancel_discard_state=$(tray_applet_config "$entry_plugin")
cancel_discard_config_before=${cancel_discard_state#* }
cancel_discard_kga_file=/tmp/xinm-kga-applet-entries-cancel-before.txt
gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
    --method org.kde.kglobalaccel.Component.allShortcutInfos > "$cancel_discard_kga_file" 2>&1 || true
cancel_discard_kga_before=$(kga_action_summary "$cancel_discard_kga_file" "activate widget $entry_id")
cd_cancel_btn_x=$(( X + WIDTH * 652 / 720 ))
cd_cancel_btn_y=$(( Y + HEIGHT * 518 / 540 ))
xdotool mousemove "$cd_cancel_btn_x" "$cd_cancel_btn_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 1.5
cd_apply_x=0; cd_apply_y=0; cd_cancel_x=0; cd_cancel_y=0
for cancel_discard_try in 1 2 3 4; do
    cancel_discard_prompt_try=$cancel_discard_try
    import -window root "$CANCEL_DISCARD_PROMPT" 2>>/tmp/xinm-import.log || true
    read -r cd_apply_x cd_apply_y cancel_discard_prompt_x cancel_discard_prompt_y cd_cancel_x cd_cancel_y \
        <<<"$(prompt_discard_buttons "$CANCEL_DISCARD_PROMPT" "$X" "$Y" "$WIDTH" "$HEIGHT")"
    [ "${cancel_discard_prompt_x:-0}" -gt 0 ] && break
    sleep 0.8
done
crop_dialog "$CANCEL_DISCARD_PROMPT" "$CANCEL_DISCARD_CROP"
cp -f "$CANCEL_DISCARD_PROMPT" "$CANCEL_DISCARD_SHOT" 2>/dev/null || true
cancel_discard_dialog_open_before=$([ -n "$(dialog_window)" ] && echo yes || echo no)
if [ "${cancel_discard_prompt_x:-0}" -gt 0 ]; then
    xdotool mousemove "$cancel_discard_prompt_x" "$cancel_discard_prompt_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_dialog_closed 12 || true
    cancel_discard_close_ms=$DIALOG_CLOSED_MS
    sleep 1
    cancel_discard_state=$(tray_applet_config "$entry_plugin")
    cancel_discard_config_after=${cancel_discard_state#* }
    cancel_discard_kga_file_after=/tmp/xinm-kga-applet-entries-cancel-after-discard.txt
    gdbus call --session --dest org.kde.kglobalaccel --object-path /component/plasmashell \
        --method org.kde.kglobalaccel.Component.allShortcutInfos > "$cancel_discard_kga_file_after" 2>&1 || true
    cancel_discard_kga_after=$(kga_action_summary "$cancel_discard_kga_file_after" "activate widget $entry_id")
    kga_monitor_start /tmp/xinm-kga-mon-entries-cancel-discard.log
    xdotool keydown ctrl 2>>"$XDOTOOL_LOG" || true; sleep 0.15
    xdotool keydown alt 2>>"$XDOTOOL_LOG" || true; sleep 0.15
    xdotool key k 2>>"$XDOTOOL_LOG" || true; sleep 0.2
    xdotool keyup alt 2>>"$XDOTOOL_LOG" || true; sleep 0.1
    xdotool keyup ctrl 2>>"$XDOTOOL_LOG" || true
    sleep 1.5
    kga_monitor_stop
    cancel_discard_triggers=$(kga_action_trigger_count /tmp/xinm-kga-mon-entries-cancel-discard.log "activate widget $entry_id")
fi
echo "cancel_discard_row_changed_pixels=${cancel_discard_row_diff:-0} cancel_discard_apply_changed_pixels=${cancel_discard_apply_diff:-0}"
echo "cancel_discard_config_before=${cancel_discard_config_before:-unknown} kglobalaccel_cancel_discard_before=${cancel_discard_kga_before:-none}"
echo "cancel_discard_prompt_apply_at=${cd_apply_x:-0},${cd_apply_y:-0} cancel_discard_prompt_discard_at=${cancel_discard_prompt_x:-0},${cancel_discard_prompt_y:-0} cancel_discard_prompt_cancel_at=${cd_cancel_x:-0},${cd_cancel_y:-0} detect_try=${cancel_discard_prompt_try:-0}"
echo "cancel_discard_dialog_open_before=$cancel_discard_dialog_open_before cancel_discard_close_wait_ms=${cancel_discard_close_ms:-timeout}"
echo "cancel_discard_config_after=${cancel_discard_config_after:-unknown} kglobalaccel_cancel_discard_after=${cancel_discard_kga_after:-none}"
echo "cancel_discard_triggers=${cancel_discard_triggers:-0}"

# ------------------------------------------------------------ close (Cancel) --
cancel_x=$(( X + WIDTH * 652 / 720 ))
cancel_y=$(( Y + HEIGHT * 518 / 540 ))
echo "cancel_button_at=${cancel_x},${cancel_y}"
xdotool mousemove "$cancel_x" "$cancel_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 2
still=$(dialog_window)
if [ -n "$still" ]; then
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 1
    still=$(dialog_window)
fi
if [ -n "$still" ]; then
    xdotool windowclose "$still" 2>/dev/null || true
    sleep 1
    still=$(dialog_window)
fi
echo "dialog_closed=$([ -z "$still" ] && echo yes || echo no)"
import -window root "$AFTER" 2>>/tmp/xinm-import.log || true
closed_diff=$(python3 - "$BEFORE" "$AFTER" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(before, after).convert("L")
print(sum(1 for v in diff.getdata() if v > 24))
PY
)
echo "closed_changed_pixels=${closed_diff:-0}"

# --------------------------------------------------- OK button save + close --
# OK (dialog 503,519: footer button fill x=465..542 y=509..530 on the 720x540
# layout) runs acceptAction -> applyAction.trigger() (saves and clears the
# dirty flag) -> configDialog.close(); closing() only opens the "Apply
# Settings?" prompt while Apply is still enabled, so OK must both save and
# close in one click.
ok_x=$(( X + WIDTH * 503 / 720 ))
ok_y=$(( Y + HEIGHT * 519 / 540 ))
echo "ok_button_at=${ok_x},${ok_y}"

# 1) reopen the dialog, go to Entries, tick the checkbox, click OK.
reopen1_ok=no
if reopen_dialog "$REOPENED_SHOT"; then
    reopened_general=$(dialog_diff "$GENERAL_SHOT" "$REOPENED_SHOT")
    echo "reopen_menu_changed_pixels=${REOPEN_MENU_PIXELS:-0} reopen_geometry=$REOPEN_GEOM"
    echo "reopen_general_changed_pixels=${reopened_general:-0}"
    entries_x=$(( X + WIDTH * 63 / 720 ))
    entries_y=$(( Y + HEIGHT * 100 / 540 ))
    check_x=$(( X + WIDTH * 170 / 720 ))
    check_y=$(( Y + HEIGHT * 480 / 540 ))
    ok_x=$(( X + WIDTH * 503 / 720 ))
    ok_y=$(( Y + HEIGHT * 519 / 540 ))
    xdotool mousemove "$entries_x" "$entries_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_page_switch "$REOPENED_SHOT" 12000 || true
    reopen1_ms=$PAGE_MS
    echo "reopen_entries_change_ms=${reopen1_ms:-timeout}"
    sleep 1
    import -window root "$REOPENED_ENTRIES" 2>>/tmp/xinm-import.log || true
    reopened_entries=$(dialog_diff "$ENTRIES_SHOT" "$REOPENED_ENTRIES")
    echo "reopen_entries_changed_pixels=${reopened_entries:-0}"
    xdotool mousemove "$check_x" "$check_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$REOPENED_TOGGLED" 2>>/tmp/xinm-import.log || true
    ok_toggled_diff=$(dialog_diff "$REOPENED_ENTRIES" "$REOPENED_TOGGLED")
    echo "ok_toggled_changed_pixels=${ok_toggled_diff:-0}"
    xdotool mousemove "$ok_x" "$ok_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_dialog_closed 12 || true
    ok1_close_ms=$DIALOG_CLOSED_MS
    wait_showall_change unset 12 || true
    ok1_save_ms=$SHOWALL_MS
    ok1_val=$SHOWALL_VAL
    echo "ok_close_wait_ms=${ok1_close_ms:-timeout} ok_save_wait_ms=${ok1_save_ms:-timeout} config_after_ok=${ok1_val:-unknown}"
    sleep 1
    import -window root "$OK_APPLIED_SHOT" 2>>/tmp/xinm-import.log || true
    ok1_panel=$(panel_strip_diff "$BEFORE" "$OK_APPLIED_SHOT")
    read -r ok_applied_panel_pixels ok_applied_x0 ok_applied_y0 ok_applied_x1 ok_applied_y1 <<<"$ok1_panel"
    echo "ok_applied_panel_changed_pixels=${ok_applied_panel_pixels:-0} ok_applied_panel_bbox=${ok_applied_x0},${ok_applied_y0}..${ok_applied_x1},${ok_applied_y1}"
    echo "dialog_open_after_ok=$([ -n "$(dialog_window)" ] && echo yes || echo no)"
    reopen1_ok=yes
fi

# 2) reopen again (showAllItems is true now, the checkbox starts ticked),
#    untick it, click OK: config goes back and the panel returns to baseline.
reopen2_ok=no
if [ "$reopen1_ok" = yes ] && reopen_dialog "$REOPENED2_SHOT"; then
    echo "reopen2_geometry=$REOPEN_GEOM"
    entries_x=$(( X + WIDTH * 63 / 720 ))
    entries_y=$(( Y + HEIGHT * 100 / 540 ))
    check_x=$(( X + WIDTH * 170 / 720 ))
    check_y=$(( Y + HEIGHT * 480 / 540 ))
    ok_x=$(( X + WIDTH * 503 / 720 ))
    ok_y=$(( Y + HEIGHT * 519 / 540 ))
    xdotool mousemove "$entries_x" "$entries_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_page_switch "$REOPENED2_SHOT" 12000 || true
    reopen2_ms=$PAGE_MS
    echo "reopen2_entries_change_ms=${reopen2_ms:-timeout}"
    sleep 1
    import -window root "$REOPENED2_ENTRIES" 2>>/tmp/xinm-import.log || true
    xdotool mousemove "$check_x" "$check_y" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 1
    import -window root "$POLL" 2>>/tmp/xinm-import.log || true
    ok2_untick_diff=$(dialog_diff "$REOPENED2_ENTRIES" "$POLL")
    echo "ok2_untick_changed_pixels=${ok2_untick_diff:-0}"
    xdotool mousemove "$ok_x" "$ok_y" click 1 2>>"$XDOTOOL_LOG" || true
    wait_dialog_closed 12 || true
    ok2_close_ms=$DIALOG_CLOSED_MS
    wait_showall_change true 12 || true
    ok2_save_ms=$SHOWALL_MS
    ok2_val=$SHOWALL_VAL
    echo "ok2_close_wait_ms=${ok2_close_ms:-timeout} ok2_save_wait_ms=${ok2_save_ms:-timeout} config_after_ok2=${ok2_val:-unknown}"
    sleep 1
    import -window root "$OK_REVERTED_SHOT" 2>>/tmp/xinm-import.log || true
    ok2_panel=$(panel_strip_diff "$BEFORE" "$OK_REVERTED_SHOT")
    read -r ok_reverted_panel_pixels ok_reverted_x0 ok_reverted_y0 ok_reverted_x1 ok_reverted_y1 <<<"$ok2_panel"
    echo "ok_reverted_panel_changed_pixels=${ok_reverted_panel_pixels:-0} ok_reverted_panel_bbox=${ok_reverted_x0},${ok_reverted_y0}..${ok_reverted_x1},${ok_reverted_y1}"
    ok_reverted_desktop=$(python3 - "$BEFORE" "$OK_REVERTED_SHOT" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(before, after).convert("L")
print(sum(1 for v in diff.getdata() if v > 24))
PY
)
    echo "dialog_open_after_ok2=$([ -n "$(dialog_window)" ] && echo yes || echo no)"
    echo "ok_reverted_desktop_changed_pixels=${ok_reverted_desktop:-0}"
    reopen2_ok=yes
fi

# QML must stay clean through the whole dialog exercise.
binding_loop_final=$(grep -c "KSortFilterProxyModel: Binding loop detected" "$PLASMA_LOG" 2>/dev/null || true)
binding_loop_final=${binding_loop_final:-0}
echo "binding_loop_warnings_final=$binding_loop_final"

fail="$BARCODE_SAVE_PROBLEMS"
[ -z "$first_change_ms" ] && fail="$fail entries-page-timeout"
[ -z "$alive" ] && fail="$fail shell-not-responsive"
[ "${entries_changed:-0}" -lt 12000 ] && fail="$fail entries-page-not-painted"
[ "${entries_text_bands:-0}" -lt 6 ] && fail="$fail entries-list-missing"
[ "${entries_kbd_icon_light:-0}" -lt 25 ] && fail="$fail entries-keyboard-icon-low-contrast"
[ "${entries_input_icon_light:-0}" -lt 25 ] && fail="$fail entries-input-method-icon-low-contrast"
[ "$binding_loop" -ne 0 ] && fail="$fail binding-loop"
[ "${toggled_diff:-0}" -lt 300 ] && fail="$fail showall-checkbox-no-reaction"
[ "${cfg_after_apply_val:-}" != "true" ] && fail="$fail showall-not-saved"
[ -z "$apply_win" ] && fail="$fail dialog-closed-on-apply"
[ "${apply_panel_pixels:-0}" -lt 40 ] && fail="$fail panel-not-relaid-out"
if [ "${cfg_after_revert_val:-}" != "false" ] && [ "${cfg_after_revert_val:-}" != "unset" ]; then
    fail="$fail showall-not-reverted"
fi
[ "${revert_panel_pixels:-0}" -gt 20 ] && fail="$fail panel-not-restored"
[ "${entry_id:-none}" = none ] && fail="$fail entries-shortcut-applet-not-found"
[ "${entries_capture_diff:-0}" -lt 100 ] && fail="$fail entries-shortcut-capture-mode-not-entered"
[ "${entries_row_changed:-0}" -lt 100 ] && fail="$fail entries-shortcut-not-recorded"
[ "${entries_apply_changed:-0}" -lt 20 ] && fail="$fail entries-shortcut-apply-not-enabled"
case "${entries_pending_val:-}" in "$entry_id Ctrl+Alt+K") fail="$fail entries-shortcut-applied-before-apply" ;; esac
[ "${entries_pending_val:-}" != "${entry_before_val:-}" ] && fail="$fail entries-shortcut-changed-before-apply"
case "${entries_kga_before_summary:-}" in *"ctrl_alt_k=yes"*) fail="$fail entries-shortcut-kglobalaccel-registered-before-apply" ;; esac
[ "${entries_after_apply:-}" != "$entry_id Ctrl+Alt+K" ] && fail="$fail entries-shortcut-not-saved"
[ -z "$entries_apply_win" ] && fail="$fail entries-shortcut-closed-dialog"
case "${entries_kga_after_summary:-}" in *"ctrl_alt_k=yes"*) ;; *) fail="$fail entries-shortcut-not-registered-with-kglobalaccel" ;; esac
[ "${entries_entry_triggers:-0}" -lt 1 ] && fail="$fail entries-shortcut-not-triggered"
[ "${entries_containment_triggers:-0}" -ne 0 ] && fail="$fail entries-shortcut-triggered-containment"
[ "${entries_klipper_service:-no}" != yes ] && fail="$fail entries-shortcut-klipper-service-missing"
[ "${entries_clipboard_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-not-captured"
[ "${entries_clipboard_second_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-second-not-captured"
[ "${entries_popup_geometry:-none}" = none ] && fail="$fail entries-shortcut-popup-not-opened"
[ "${entries_popup_focus:-no}" != yes ] && fail="$fail entries-shortcut-popup-not-focused"
[ "${entries_popup_dismissed:-999999}" -gt 50 ] && fail="$fail entries-shortcut-popup-not-dismissed"
[ "${entries_clipboard_load_errors:-0}" -ne 0 ] && fail="$fail entries-shortcut-clipboard-applet-load-error"
[ "${entries_bands_unfiltered:-0}" -lt 2 ] && fail="$fail entries-shortcut-clipboard-unfiltered-rows-missing"
if [ "${entries_bands_filtered:-0}" -ne 1 ] || [ "${entries_filtered_top_w:-0}" -le 0 ] || [ "${entries_filtered_top_w:-0}" -ge "${entries_unfiltered_top_w:-0}" ]; then
    fail="$fail entries-shortcut-clipboard-filter-not-applied"
fi
[ "${entries_bands_nomatch:-0}" -ne 0 ] && fail="$fail entries-shortcut-clipboard-nomatch-rows-still-shown"
[ "${entries_filter_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-filter-escape-closed-popup"
[ "${entries_bands_restored:-0}" -lt 2 ] && fail="$fail entries-shortcut-clipboard-filter-not-restored"
[ "${entries_filter_restored_pixels:-999999}" -gt 200 ] && fail="$fail entries-shortcut-clipboard-filter-restored-pixels"
[ "${entries_literal_dot_bands:-99}" -ne 0 ] && fail="$fail entries-shortcut-clipboard-literal-dot-not-filtered"
[ "${entries_literal_bracket_bands:-99}" -ne 0 ] && fail="$fail entries-shortcut-clipboard-literal-bracket-not-filtered"
[ "${entries_upper_bands:-0}" -ne 1 ] && fail="$fail entries-shortcut-clipboard-uppercase-filter-not-applied"
[ "${entries_clearx_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-x-closed-popup"
[ "${entries_clearx_bands:-0}" -ne 2 ] && fail="$fail entries-shortcut-clipboard-clear-x-not-restored"
[ "${entries_clearx_pixels:-999999}" -gt 200 ] && fail="$fail entries-shortcut-clipboard-clear-x-restore-pixels"
[ "${entries_regex_errors:-99}" -ne 0 ] && fail="$fail entries-shortcut-clipboard-regex-syntax-error"
[ "${entries_tools_diff:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-tools-not-shown"
[ "${entries_barcode_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-not-opened"
[ "${entries_barcode_save_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-not-captured"
[ "${entries_barcode_save_named:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-bad-name"
[ "${entries_barcode_save_png:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-not-png"
if [ "${entries_barcode_save_bw:-0}" -lt 300 ] || [ "${entries_barcode_save_bh:-0}" -lt 250 ] || \
   [ "${entries_barcode_save_colors:-0}" -lt 2 ] || [ "${entries_barcode_save_ink:-0}" -lt 5000 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-save-empty"
fi
[ "${entries_barcode_save_toast_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-save-toast-missing"
[ "${entries_barcode_save_restored_pixels:-999999}" -gt 200 ] && fail="$fail entries-shortcut-clipboard-barcode-save-toast-not-cleared"
[ "${entries_barcode_save_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-not-cleaned"
[ "${entries_barcode_save_fallback_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-not-captured"
[ "${entries_barcode_save_fallback_named:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-bad-name"
[ "${entries_barcode_save_fallback_png:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-not-png"
if [ "${entries_barcode_save_fallback_bw:-0}" -lt 300 ] || [ "${entries_barcode_save_fallback_bh:-0}" -lt 250 ] || \
   [ "${entries_barcode_save_fallback_colors:-0}" -lt 2 ] || [ "${entries_barcode_save_fallback_ink:-0}" -lt 5000 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-save-fallback-empty"
fi
[ "${entries_barcode_save_fallback_pics_untouched:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-pictures-written"
[ "${entries_barcode_save_fallback_toast_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-toast-missing"
[ "${entries_barcode_save_fallback_restored_pixels:-999999}" -gt 200 ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-toast-not-cleared"
[ "${entries_barcode_save_fallback_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-not-cleaned"
[ "${entries_barcode_save_fallback_mode_restored:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-fallback-mode-not-restored"
[ "${entries_barcode_save_missing_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-missing-not-captured"
[ "${entries_barcode_save_missing_named:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-missing-bad-name"
[ "${entries_barcode_save_missing_png:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-missing-not-png"
if [ "${entries_barcode_save_missing_bw:-0}" -lt 300 ] || [ "${entries_barcode_save_missing_bh:-0}" -lt 250 ] || \
   [ "${entries_barcode_save_missing_colors:-0}" -lt 2 ] || [ "${entries_barcode_save_missing_ink:-0}" -lt 5000 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-save-missing-empty"
fi
[ "${entries_barcode_save_missing_dir_restored:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-missing-dir-not-restored"
[ "${entries_barcode_save_missing_toast_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-save-missing-toast-missing"
[ "${entries_barcode_save_missing_restored_pixels:-999999}" -gt 200 ] && fail="$fail entries-shortcut-clipboard-barcode-save-missing-toast-not-cleared"
[ "${entries_barcode_save_missing_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-missing-not-cleaned"
[ "${entries_barcode_save_dm_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-datamatrix-not-captured"
[ "${entries_barcode_save_dm_named:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-datamatrix-bad-name"
[ "${entries_barcode_save_dm_png:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-datamatrix-not-png"
if [ "${entries_barcode_save_dm_bw:-0}" -lt 300 ] || [ "${entries_barcode_save_dm_bh:-0}" -lt 250 ] || \
   [ "${entries_barcode_save_dm_colors:-0}" -lt 2 ] || [ "${entries_barcode_save_dm_ink:-0}" -lt 3000 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-save-datamatrix-empty"
fi
[ "${entries_barcode_save_dm_toast_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-save-datamatrix-toast-missing"
[ "${entries_barcode_save_dm_restored_pixels:-999999}" -gt 200 ] && fail="$fail entries-shortcut-clipboard-barcode-save-datamatrix-toast-not-cleared"
[ "${entries_barcode_save_dm_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-save-datamatrix-not-cleaned"
if [ "${entries_barcode_bright:-0}" -lt 50000 ] || [ "${entries_barcode_dark:-0}" -lt 20000 ] || \
   [ "${entries_barcode_bw:-0}" -lt 250 ] || [ "${entries_barcode_bh:-0}" -lt 250 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-not-rendered"
fi
[ "${entries_barcode_menu_diff:-0}" -lt 1000 ] && fail="$fail entries-shortcut-clipboard-barcode-menu-not-opened"
[ "${entries_barcode_menu_colors_diff:-0}" -lt 1000 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-menu-not-opened"
[ "${entries_barcode_inverted_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-colors-inverted-not-captured"
[ "${entries_barcode_inverted_black:-0}" -lt 50000 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-inverted-background"
[ "${entries_barcode_inverted_white:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-inverted-foreground"
[ "${entries_barcode_inverted_purple:-0}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-inverted-stale-purple"
[ "${entries_barcode_inverted_pixels:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-inverted-unchanged"
[ "${entries_barcode_inverted_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-colors-inverted-not-saved"
[ "${entries_barcode_purple_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-colors-purple-not-captured"
[ "${entries_barcode_purple_purple:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-purple-foreground"
[ "${entries_barcode_purple_white:-0}" -lt 50000 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-purple-background"
[ "${entries_barcode_purple_black:-0}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-purple-stale-black"
[ "${entries_barcode_purple_pixels:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-purple-unchanged"
[ "${entries_barcode_purple_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-colors-purple-not-saved"
[ "${entries_barcode_purple_persisted_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-purple-not-persisted"
[ "${entries_barcode_colors_classic_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-colors-classic-not-restored"
[ "${entries_barcode_colors_restored_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-colors-config-not-restored"
[ "${entries_barcode_layout_menu_diff:-0}" -lt 1000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-menu-not-opened"
[ "${entries_barcode_layout_medium_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-medium-not-captured"
[ "${entries_barcode_layout_medium_pixels:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-medium-unchanged"
[ "${entries_barcode_layout_medium_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-medium-not-saved"
[ "${entries_barcode_layout_small_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-small-not-captured"
[ "${entries_barcode_layout_small_pixels:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-small-unchanged"
[ "${entries_barcode_layout_small_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-small-not-saved"
[ "${entries_barcode_layout_compact_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-compact-not-captured"
[ "${entries_barcode_layout_compact_pixels:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-compact-unchanged"
[ "${entries_barcode_layout_compact_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-compact-not-saved"
[ "${entries_barcode_layout_wide_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-wide-not-captured"
[ "${entries_barcode_layout_wide_pixels:-0}" -lt 10000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-wide-unchanged"
[ "${entries_barcode_layout_wide_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-wide-not-saved"
[ "${entries_barcode_layout_wide_persisted_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-wide-not-persisted"
[ "${entries_barcode_layout_restored_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-not-restored"
[ "${entries_barcode_layout_restored_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-config-not-restored"
[ "${entries_barcode_custom_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-custom-not-captured"
[ "${entries_barcode_custom_overlay_pixels:-0}" -lt 5000 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-overlay-unchanged"
[ "${entries_barcode_custom_escaped_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-escape-not-closed"
[ "${entries_barcode_custom_invalid_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-invalid-error-missing"
[ "${entries_barcode_custom_invalid_baseline_pixels:-0}" -lt 50000 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-invalid-closed-editor"
[ "${entries_barcode_custom_invalid_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-custom-invalid-wrote-config"
[ "${entries_barcode_custom_swapped_pixels:-0}" -lt 1000 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-swap-unchanged"
[ "${entries_barcode_custom_applied_pixels:-0}" -lt 50000 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-apply-unchanged"
if [ "${entries_barcode_custom_indigo:-0}" -lt 20000 ] || [ "${entries_barcode_custom_indigo:-0}" -gt 50000 ] || \
   [ "${entries_barcode_custom_amber:-0}" -lt 50000 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-custom-colors-wrong"
fi
[ "${entries_barcode_custom_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-custom-not-saved"
[ "${entries_barcode_custom_persisted_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-not-persisted"
[ "${entries_barcode_custom_classic_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-custom-classic-not-restored"
[ "${entries_barcode_custom_restored_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-custom-config-not-restored"
[ "${entries_barcode_layout_custom_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-not-captured"
[ "${entries_barcode_layout_custom_escaped_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-escape-wrote-config"
[ "${entries_barcode_layout_custom_drag_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-drag-not-updated"
[ "${entries_barcode_layout_custom_drag_cfg_before:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-drag-wrote-config"
[ "${entries_barcode_layout_custom_drag_applied_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-drag-wrong-values"
[ "${entries_barcode_layout_custom_drag_applied_pixels:-0}" -lt 30000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-drag-apply-unchanged"
[ "${entries_barcode_layout_custom_drag_restored_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-drag-not-restored"
[ "${entries_barcode_layout_custom_drag_restored_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-drag-config-not-restored"
[ "${entries_barcode_layout_custom_keys_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-keys-not-updated"
[ "${entries_barcode_layout_custom_keys_cfg_before:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-keys-wrote-config"
[ "${entries_barcode_layout_custom_keys_applied_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-keys-wrong-values"
[ "${entries_barcode_layout_custom_keys_applied_pixels:-0}" -lt 30000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-keys-apply-unchanged"
[ "${entries_barcode_layout_custom_keys_restored_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-keys-not-restored"
[ "${entries_barcode_layout_custom_keys_restored_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-keys-config-not-restored"
[ "${entries_barcode_layout_custom_jumps_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-jumps-not-updated"
[ "${entries_barcode_layout_custom_jumps_cfg_before:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-jumps-wrote-config"
[ "${entries_barcode_layout_custom_jumps_applied_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-jumps-wrong-values"
[ "${entries_barcode_layout_custom_jumps_applied_pixels:-0}" -lt 30000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-jumps-apply-unchanged"
[ "${entries_barcode_layout_custom_jumps_restored_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-jumps-not-restored"
[ "${entries_barcode_layout_custom_jumps_restored_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-jumps-config-not-restored"
[ "${entries_barcode_layout_custom_escaped_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-escape-not-closed"
[ "${entries_barcode_layout_custom_cancelled_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-cancel-not-closed"
[ "${entries_barcode_layout_custom_cancelled_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-cancel-wrote-config"
[ "${entries_barcode_layout_custom_invalid_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-invalid-error-missing"
[ "${entries_barcode_layout_custom_open_preview_light:-0}" -lt 1000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-open-preview-missing"
[ "${entries_barcode_layout_custom_live_invalid_red:-0}" -lt 100 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-live-error-missing"
[ "${entries_barcode_layout_custom_invalid_red:-0}" -lt 100 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-invalid-red-missing"
[ "${entries_barcode_layout_custom_preview_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-preview-not-updated"
[ "${entries_barcode_layout_custom_preview_light:-0}" -lt 1000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-preview-not-painted"
[ "${entries_barcode_layout_custom_preview_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-preview-wrote-config"
[ "${entries_barcode_layout_custom_invalid_open_pixels:-0}" -lt 50000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-invalid-closed-editor"
[ "${entries_barcode_layout_custom_invalid_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-invalid-wrote-config"
[ "${entries_barcode_layout_custom_margin_invalid_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-margin-error-missing"
[ "${entries_barcode_layout_custom_margin_open_pixels:-0}" -lt 50000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-margin-closed-editor"
[ "${entries_barcode_layout_custom_margin_invalid_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-margin-wrote-config"
if [ "${entries_barcode_layout_custom_bright:-0}" -lt 18000 ] || [ "${entries_barcode_layout_custom_bright:-0}" -gt 30000 ] || \
   [ "${entries_barcode_layout_custom_dark:-0}" -lt 8000 ] || [ "${entries_barcode_layout_custom_dark:-0}" -gt 15000 ] || \
   [ "${entries_barcode_layout_custom_bw:-0}" -lt 170 ] || [ "${entries_barcode_layout_custom_bw:-0}" -gt 200 ] || \
   [ "${entries_barcode_layout_custom_bh:-0}" -lt 170 ] || [ "${entries_barcode_layout_custom_bh:-0}" -gt 200 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-layout-custom-wrong-size"
fi
# The live-preview card is 360x340 (vs 228 tall in r49), so after Apply its
# dark overlay has already hidden most of the dark page background; the
# measured open-card -> applied-QR diff is ~42.9k px (444 probe ~43.6k), so
# 30k still proves the card closed and the QR page repainted.
[ "${entries_barcode_layout_custom_applied_pixels:-0}" -lt 30000 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-apply-unchanged"
[ "${entries_barcode_layout_custom_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-not-saved"
[ "${entries_barcode_layout_custom_persisted_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-not-persisted"
[ "${entries_barcode_layout_custom_restored_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-layout-not-restored"
[ "${entries_barcode_layout_custom_restored_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-layout-custom-config-not-restored"
if [ "${entries_barcode_dm_bright:-0}" -lt 50000 ] || [ "${entries_barcode_dm_dark:-0}" -lt 25000 ] || \
   [ "${entries_barcode_dm_bw:-0}" -lt 250 ] || [ "${entries_barcode_dm_bh:-0}" -lt 250 ]; then
    fail="$fail entries-shortcut-clipboard-datamatrix-not-rendered"
fi
[ "${entries_barcode_dm_pixels:-0}" -lt 20000 ] && fail="$fail entries-shortcut-clipboard-datamatrix-unchanged"
[ "${entries_barcode_config_data:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-type-not-saved"
[ "${entries_barcode_escaped_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-escape-closed-popup"
[ "${entries_barcode_escaped_pixels:-999999}" -gt 30000 ] && fail="$fail entries-shortcut-clipboard-barcode-list-not-restored"
[ "${entries_barcode_persisted_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-datamatrix-not-persisted"
[ "${entries_barcode_menu_escaped_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-menu-escape-closed-popup"
[ "${entries_barcode_menu_escaped_pixels:-999999}" -gt 30000 ] && fail="$fail entries-shortcut-clipboard-barcode-menu-escape-not-returned"
[ "${entries_barcode_restored_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-qr-not-restored"
[ "${entries_barcode_restore_config_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-config-not-restored"
[ "${entries_barcode_restore_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-restore-closed-popup"
if [ "${entries_barcode_aztec_bright:-0}" -lt 40000 ] || [ "${entries_barcode_aztec_dark:-0}" -lt 30000 ] || \
   [ "${entries_barcode_aztec_bw:-0}" -lt 300 ] || [ "${entries_barcode_aztec_bh:-0}" -lt 280 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-aztec-not-rendered"
fi
[ "${entries_barcode_aztec_pixels:-0}" -lt 10000 ] && fail="$fail entries-shortcut-clipboard-barcode-aztec-unchanged"
[ "${entries_barcode_aztec_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-aztec-not-saved"
if [ "${entries_barcode_code39_bright:-0}" -lt 40000 ] || [ "${entries_barcode_code39_dark:-0}" -lt 30000 ] || \
   [ "${entries_barcode_code39_bw:-0}" -lt 300 ] || [ "${entries_barcode_code39_bh:-0}" -lt 280 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-code39-not-rendered"
fi
[ "${entries_barcode_code39_pixels:-0}" -lt 10000 ] && fail="$fail entries-shortcut-clipboard-barcode-code39-unchanged"
[ "${entries_barcode_code39_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code39-not-saved"
[ "${entries_barcode_code39_config_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code39-config-not-clean"
[ "${entries_barcode_code39_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code39-closed-popup"
if [ "${entries_barcode_code128_bright:-0}" -lt 40000 ] || [ "${entries_barcode_code128_dark:-0}" -lt 30000 ] || \
   [ "${entries_barcode_code128_bw:-0}" -lt 300 ] || [ "${entries_barcode_code128_bh:-0}" -lt 280 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-code128-not-rendered"
fi
[ "${entries_barcode_code128_pixels:-0}" -lt 10000 ] && fail="$fail entries-shortcut-clipboard-barcode-code128-unchanged"
[ "${entries_barcode_code128_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code128-not-saved"
[ "${entries_barcode_more_restored_pixels:-999999}" -gt 500 ] && fail="$fail entries-shortcut-clipboard-barcode-types-not-restored"
[ "${entries_barcode_more_config_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-types-config-not-clean"
[ "${entries_barcode_code93_short_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code93-short-not-captured"
if [ "${entries_barcode_code93_short_bright:-0}" -lt 40000 ] || [ "${entries_barcode_code93_short_dark:-0}" -lt 30000 ] || \
   [ "${entries_barcode_code93_short_bw:-0}" -lt 300 ] || [ "${entries_barcode_code93_short_bh:-0}" -lt 280 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-code93-not-rendered"
fi
[ "${entries_barcode_code93_short_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code93-not-saved"
[ "${entries_barcode_code93_short_config_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code93-config-not-clean"
[ "${entries_barcode_code93_short_popup_closed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code93-popup-stayed-open"
[ "${entries_barcode_code93_short_cleared:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-code93-not-cleared"
if [ "${entries_barcode_pdf417_bright:-0}" -lt 10000 ] || [ "${entries_barcode_pdf417_dark:-0}" -lt 10000 ] || \
   [ "${entries_barcode_pdf417_bw:-0}" -lt 300 ] || [ "${entries_barcode_pdf417_bh:-0}" -lt 70 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-pdf417-not-rendered"
fi
[ "${entries_barcode_pdf417_pixels:-0}" -lt 10000 ] && fail="$fail entries-shortcut-clipboard-barcode-pdf417-unchanged"
[ "${entries_barcode_pdf417_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-pdf417-not-saved"
[ "${entries_barcode_ean13_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-ean13-not-captured"
if [ "${entries_barcode_ean13_bright:-0}" -lt 40000 ] || [ "${entries_barcode_ean13_dark:-0}" -lt 30000 ] || \
   [ "${entries_barcode_ean13_bw:-0}" -lt 300 ] || [ "${entries_barcode_ean13_bh:-0}" -lt 280 ]; then
    fail="$fail entries-shortcut-clipboard-barcode-ean13-not-rendered"
fi
[ "${entries_barcode_ean13_pixels:-0}" -lt 10000 ] && fail="$fail entries-shortcut-clipboard-barcode-ean13-unchanged"
[ "${entries_barcode_ean13_cfg:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-ean13-not-saved"
[ "${entries_barcode_ean13_config_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-ean13-config-not-clean"
[ "${entries_barcode_ean13_popup_closed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-ean13-popup-stayed-open"
[ "${entries_barcode_ean13_cleared:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-barcode-ean13-not-cleared"
[ "${entries_edit_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-not-opened"
[ "${entries_edit_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-page-lost-popup"
[ "${entries_edit_escape_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-escape-closed-popup"
[ "${entries_edit_escape_bands:-0}" -lt 2 ] && fail="$fail entries-shortcut-clipboard-edit-escape-not-returned"
[ "${entries_edit_escape_order_kept:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-escape-changed-history"
[ "${entries_edit_save_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-save-closed-popup"
[ "${entries_edit_save_bands:-0}" -lt 2 ] && fail="$fail entries-shortcut-clipboard-edit-save-list-not-restored"
[ "${entries_edit_save_order:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-save-not-persisted"
[ "${entries_edit_save_text_ink:-0}" -lt 700 ] && fail="$fail entries-shortcut-clipboard-edit-save-row-text-hidden"
case "${entries_edit_save_contents:-}" in
    *"$entries_expected_edited"*) ;;
    *) fail="$fail entries-shortcut-clipboard-edit-save-not-copied" ;;
esac
[ "${entries_edit_cancel_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-cancel-closed-popup"
[ "${entries_edit_cancel_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-cancel-not-opened"
[ "${entries_edit_cancel_bands:-0}" -lt 2 ] && fail="$fail entries-shortcut-clipboard-edit-cancel-not-returned"
[ "${entries_edit_cancel_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-cancel-changed-history"
[ "${entries_edit_cancel_text_ink:-0}" -lt 700 ] && fail="$fail entries-shortcut-clipboard-edit-cancel-row-text-hidden"
[ "${entries_edit_empty_save_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-save-closed-popup"
[ "${entries_edit_empty_save_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-empty-save-left-edit-page"
[ "${entries_edit_empty_save_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-save-changed-history"
[ "${entries_edit_empty_return_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-return-closed-popup"
[ "${entries_edit_empty_return_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-empty-return-left-edit-page"
[ "${entries_edit_empty_return_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-return-changed-history"
[ "${entries_edit_empty_ws_save_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-ws-closed-popup"
[ "${entries_edit_empty_ws_save_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-empty-ws-left-edit-page"
[ "${entries_edit_empty_ws_save_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-ws-changed-history"
[ "${entries_edit_empty_escape_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-escape-closed-popup"
[ "${entries_edit_empty_escape_bands:-0}" -lt 2 ] && fail="$fail entries-shortcut-clipboard-edit-empty-escape-not-returned"
[ "${entries_edit_empty_escape_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-empty-escape-changed-history"
[ "${entries_row_click_order:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-row-click-not-copied"
[ -z "${entries_row_click_popup_win:-}" ] && fail="$fail entries-shortcut-clipboard-row-click-popup-not-reopened"
[ "${entries_row_click_bands:-0}" -lt 2 ] && fail="$fail entries-shortcut-clipboard-reordered-rows-missing"
[ "${entries_row_click_top_w:-0}" -lt 80 ] && fail="$fail entries-shortcut-clipboard-reordered-top-invalid"
[ "${entries_remove_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-remove-closed-popup"
[ "${entries_remove_bands:-0}" -ne 1 ] && fail="$fail entries-shortcut-clipboard-remove-row-count"
[ "${entries_remove_top_w:-0}" -le 0 ] && fail="$fail entries-shortcut-clipboard-remove-row-missing"
[ "${entries_remove_done:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-remove-not-applied"
[ "${entries_clear_dialog_geometry:-none}" = none ] && fail="$fail entries-shortcut-clipboard-clear-dialog-not-found"
[ "${entries_clear_cancel_x:-0}" -le 0 ] && fail="$fail entries-shortcut-clipboard-clear-dialog-buttons-not-found"
[ "${entries_clear_cancelled:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-cancel-not-closed"
[ "${entries_clear_cancel_kept:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-cancel-lost-history"
[ "${entries_clear_filter_bands_before:-0}" -ne 1 ] && fail="$fail entries-shortcut-clipboard-clear-filter-bands"
[ "${entries_clear_filter_ink_before:-0}" -lt 150 ] && fail="$fail entries-shortcut-clipboard-clear-filter-baseline-missing"
[ "${entries_clear_filter_ink_after:-0}" -lt 150 ] && fail="$fail entries-shortcut-clipboard-clear-cancel-dropped-filter"
[ "${entries_clear_filter_kept:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-cancel-filter-not-kept"
[ -z "${entries_clear_dialog2_win:-}" ] && fail="$fail entries-shortcut-clipboard-clear-confirm-dialog-not-found"
[ "${entries_clear2_ok_x:-0}" -le 0 ] && fail="$fail entries-shortcut-clipboard-clear-confirm-buttons-not-found"
[ "${entries_clear_confirmed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-confirm-not-cleared"
[ "${entries_clipboard_cleared:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-not-cleared"
[ "${entries_url_one_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-url-one-not-captured"
[ "${entries_url_one_geom:-none}" = none ] && fail="$fail entries-shortcut-clipboard-url-one-popup-not-opened"
[ "${entries_url_one_closed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-url-one-popup-not-closed"
[ "${entries_url_one_overflow_pixels:-999}" -gt 0 ] && fail="$fail entries-shortcut-clipboard-url-one-showed-overflow"
[ "${entries_url_many_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-url-many-not-captured"
[ "${entries_url_many_geom:-none}" = none ] && fail="$fail entries-shortcut-clipboard-url-many-popup-not-opened"
[ "${entries_url_many_overflow_pixels:-0}" -lt 8 ] && fail="$fail entries-shortcut-clipboard-url-many-missing-overflow"
[ "${entries_url_qml_errors:-99}" -ne 0 ] && fail="$fail entries-shortcut-clipboard-url-qml-errors"
[ "${entries_dna1_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-dna-not-captured"
[ "${entries_dna1_dialog_geometry:-none}" = none ] && fail="$fail entries-shortcut-clipboard-clear-dna-dialog-not-found"
[ "${entries_dna1_checked_screenshot:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-dna-checkbox-not-captured"
[ "${entries_dna1_dialog_closed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-dna-dialog-not-closed"
[ "${entries_dna1_cleared:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-dna-not-cleared"
[ "${entries_dna2_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-dna-second-not-captured"
[ "${entries_dna2_dialog_found:-no}" != no ] && fail="$fail entries-shortcut-clipboard-clear-dna-dialog-shown-again"
[ "${entries_dna2_cleared:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-dna-second-not-cleared"
[ "${entries_dna2_popup_closed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-clear-dna-popup-stayed-open"
[ "${entries_edit_merge_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-not-captured"
[ "${entries_edit_merge_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-merge-not-opened"
[ "${entries_edit_merge_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-closed-popup"
[ "${entries_edit_merge_text_ink:-0}" -lt 700 ] && fail="$fail entries-shortcut-clipboard-edit-merge-row-text-hidden"
[ "${entries_edit_merge_done:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-not-applied"
[ "${entries_edit_merge_copied:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-not-copied"
[ "${entries_edit_merge_data_file:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-data-file-missing"
[ "${entries_edit_merge_cleared:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-not-cleared"
[ "${entries_edit_merge_rev_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-not-captured"
[ "${entries_edit_merge_rev_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-not-opened"
[ "${entries_edit_merge_rev_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-closed-popup"
[ "${entries_edit_merge_rev_text_ink:-0}" -lt 700 ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-row-text-hidden"
[ "${entries_edit_merge_rev_done:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-not-applied"
[ "${entries_edit_merge_rev_copied:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-not-copied"
[ "${entries_edit_merge_rev_data_file:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-data-file-missing"
[ "${entries_edit_merge_rev_old_removed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-old-data-not-removed"
[ "${entries_edit_merge_rev_cleared:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-reverse-not-cleared"
[ "${entries_edit_merge_rb_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-not-captured"
[ "${entries_edit_merge_rb_buttons_pixels:-0}" -lt 500 ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-not-opened"
[ "${entries_edit_merge_rb_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-closed-popup"
[ "${entries_edit_merge_rb_error_pixels:-0}" -lt 300 ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-error-not-shown"
[ "${entries_edit_merge_rb_trigger_created:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-trigger-not-created"
[ "${entries_edit_merge_rb_trigger_dropped:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-trigger-not-dropped"
[ "${entries_edit_merge_rb_history_preserved:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-history-lost"
[ "${entries_edit_merge_rb_contents_unchanged:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-contents-changed"
[ "${entries_edit_merge_rb_db_count:-0}" -ne 2 ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-db-count-wrong"
[ "${entries_edit_merge_rb_data_alpha:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-data-alpha-missing"
[ "${entries_edit_merge_rb_data_beta:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-data-beta-missing"
[ "${entries_edit_merge_rb_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-not-cleaned"
[ "${entries_edit_merge_rb_retry_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-not-captured"
[ "${entries_edit_merge_rb_retry_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-closed-popup"
[ "${entries_edit_merge_rb_retry_text_ink:-0}" -lt 700 ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-row-text-hidden"
[ "${entries_edit_merge_rb_retry_done:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-not-applied"
[ "${entries_edit_merge_rb_retry_copied:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-not-copied"
[ "${entries_edit_merge_rb_retry_db_count:-0}" -ne 2 ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-db-count-wrong"
[ "${entries_edit_merge_rb_retry_data_gamma:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-data-missing"
[ "${entries_edit_merge_rb_retry_old_removed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-retry-old-data-not-removed"
[ "${entries_edit_merge_rb_retry_unchanged_captured:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-unchanged-not-captured"
[ "${entries_edit_merge_rb_retry_unchanged_popup_visible:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-unchanged-closed-popup"
[ "${entries_edit_merge_rb_retry_unchanged_error_pixels:-99}" -ne 0 ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-unchanged-error-shown"
[ "${entries_edit_merge_rb_retry_unchanged_text_ink:-0}" -lt 700 ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-unchanged-row-text-hidden"
[ "${entries_edit_merge_rb_retry_unchanged_clean:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-edit-merge-rollback-unchanged-state-changed"
[ "${entries_clip_sync_row_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-x11-row-copy"
[ "${entries_clip_sync_top_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-x11-top-row"
[ "${entries_clip_sync_unchanged_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-x11-unchanged-save"
[ "${entries_clip_sync_edited_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-x11-edit-save"
[ "${entries_clip_sync_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-x11-not-cleaned"
[ "${entries_kbd_ctrl_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-kbd-ctrl-corrupted-filter"
[ "${entries_kbd_ctrl_a_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-kbd-ctrl-a-corrupted-filter"
[ "${entries_kbd_escape_closed:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-kbd-escape-did-not-close"
[ "${entries_kbd_paste_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-kbd-paste-broken"
[ "${entries_kbd_restored_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-kbd-filter-not-restored"
[ "${entries_kbd_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-kbd-not-cleaned"
[ "${entries_mnemonic_edit_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-mnemonic-edit-failed"
[ "${entries_mnemonic_altf_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-mnemonic-altf-deleted"
[ "${entries_mnemonic_filter_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-mnemonic-filter-broken"
[ "${entries_mnemonic_reopen_ok:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-mnemonic-reopen-broken"
[ "${entries_mnemonic_closed_after_escape:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-mnemonic-escape-did-not-close"
[ "${entries_mnemonic_cleaned:-no}" != yes ] && fail="$fail entries-shortcut-clipboard-mnemonic-not-cleaned"
[ "${entries_clear_x:-0}" -le 0 ] && fail="$fail entries-shortcut-clear-button-not-found"
[ "${cancel_discard_row_diff:-0}" -lt 100 ] && fail="$fail entries-cancel-row-not-changed"
[ "${cancel_discard_apply_diff:-0}" -lt 20 ] && fail="$fail entries-cancel-apply-not-enabled"
[ "${cancel_discard_config_before:-}" != "none" ] && fail="$fail entries-cancel-saved-before-discard"
case "${cancel_discard_kga_before:-}" in *"ctrl_alt_k=yes"*) fail="$fail entries-cancel-registered-before-discard" ;; esac
[ "${cancel_discard_prompt_x:-0}" -le 0 ] && fail="$fail entries-cancel-prompt-not-found"
[ "${cancel_discard_dialog_open_before:-}" != yes ] && fail="$fail entries-cancel-dialog-closed-early"
[ -z "${cancel_discard_close_ms:-}" ] && fail="$fail entries-cancel-discard-did-not-close"
[ "${cancel_discard_config_after:-}" != "none" ] && fail="$fail entries-cancel-config-not-discarded"
case "${cancel_discard_kga_after:-}" in *"ctrl_alt_k=yes"*) fail="$fail entries-cancel-kglobalaccel-not-discarded" ;; esac
[ "${cancel_discard_triggers:-0}" -ne 0 ] && fail="$fail entries-cancel-triggered-after-discard"
[ "${entries_cleared_row_diff:-0}" -lt 100 ] && fail="$fail entries-shortcut-not-cleared"
[ "${entries_before_clear_apply_state:-}" != "$entry_id Ctrl+Alt+K" ] && fail="$fail entries-shortcut-cleared-saved-before-apply"
case "${entries_before_clear_apply_kga:-}" in *"ctrl_alt_k=yes"*) ;; *) fail="$fail entries-shortcut-clear-released-before-apply" ;; esac
[ "${entries_after_clear_state:-}" != "$entry_id none" ] && fail="$fail entries-shortcut-not-reverted"
case "${entries_after_clear_kga:-}" in *"ctrl_alt_k=yes"*) fail="$fail entries-shortcut-not-released-by-kglobalaccel" ;; esac
[ "${entries_cleared_triggers:-0}" -ne 0 ] && fail="$fail entries-shortcut-triggered-after-clear"
[ "${entries_page_restored:-0}" -gt 50 ] && fail="$fail entries-shortcut-page-not-restored"
[ -z "$shortcuts_ms" ] && fail="$fail shortcuts-page-timeout"
[ "${shortcuts_text_bands:-0}" -lt 1 ] && fail="$fail shortcuts-page-blank"
[ "${shortcuts_light_pixels:-0}" -lt 150 ] && fail="$fail shortcuts-page-blank"
[ -z "$about_ms" ] && fail="$fail about-page-timeout"
[ "${about_text_bands:-0}" -lt 3 ] && fail="$fail about-page-blank"
[ "${about_light_pixels:-0}" -lt 400 ] && fail="$fail about-page-blank"
[ "${about_avatar_icon_light:-0}" -lt 25 ] && fail="$fail about-avatar-icon-low-contrast"
[ "${about_mail_icon_light:-0}" -lt 25 ] && fail="$fail about-mail-icon-low-contrast"
if [ "${web_x:-0}" -le 0 ] || [ "${lic_x:-0}" -le 0 ] || [ "${bug_x:-0}" -le 0 ] || [ "${mail_x:-0}" -le 0 ]; then
    fail="$fail about-targets-not-found"
fi
case "${web_open_request:-}" in *"https://www.kde.org/plasma-desktop"*) ;; *) fail="$fail about-website-url-not-opened" ;; esac
[ "$web_dialog_open" != yes ] && fail="$fail about-website-closed-dialog"
[ "${web_bands:-0}" -lt 3 ] && fail="$fail about-website-blank-after-click"
[ "${web_diff:-0}" -gt 3000 ] && fail="$fail about-website-damaged-page"
case "${bug_open_request:-}" in *"https://bugs.kde.org/enter_bug.cgi?product=plasmashell&component=System%20Tray"*) ;; *) fail="$fail about-bug-url-not-opened" ;; esac
[ "$bug_dialog_open" != yes ] && fail="$fail about-bug-closed-dialog"
[ "${bug_bands:-0}" -lt 3 ] && fail="$fail about-bug-blank-after-click"
[ "${bug_diff:-0}" -gt 3000 ] && fail="$fail about-bug-damaged-page"
case "${mail_open_request:-}" in *"mailto:mart@kde.org"*) ;; *) fail="$fail about-mail-url-not-opened" ;; esac
[ "$mail_dialog_open" != yes ] && fail="$fail about-mail-closed-dialog"
[ "${mail_bands:-0}" -lt 3 ] && fail="$fail about-mail-blank-after-click"
[ "${mail_diff:-0}" -gt 3000 ] && fail="$fail about-mail-damaged-page"
[ "$lic_clicked" != yes ] && fail="$fail about-license-not-clicked"
[ "${sheet_chg8:-0}" -lt 150000 ] && fail="$fail about-license-sheet-not-shown"
[ "${sheet_chg24:-0}" -lt 30000 ] && fail="$fail about-license-sheet-not-shown"
[ "${sheet_dim:-0}" -lt 50000 ] && fail="$fail about-license-sheet-dim-missing"
[ "${sheet_bright:-0}" -lt 15000 ] && fail="$fail about-license-sheet-card-missing"
[ "$(( ${sheet_bx1:-0} - ${sheet_bx0:-0} ))" -lt 400 ] && fail="$fail about-license-sheet-card-missing"
[ "$(( ${sheet_by1:-0} - ${sheet_by0:-0} ))" -lt 400 ] && fail="$fail about-license-sheet-card-missing"
[ "${sheet_bands:-0}" -lt 8 ] && fail="$fail about-license-sheet-text-missing"
[ "${sheet_light:-0}" -lt 5000 ] && fail="$fail about-license-sheet-text-missing"
[ "$sheet_dialog_open" != yes ] && fail="$fail about-license-sheet-closed-dialog"
[ "${sheet_escape_diff:-999999}" -gt 1000 ] && fail="$fail about-license-sheet-not-dismissed-by-escape"
[ "${sheet_esc_chg8:-999999}" -gt 1000 ] && fail="$fail about-license-sheet-escape-residue"
[ "$sheet_escape_dialog_open" != yes ] && fail="$fail about-license-escape-closed-dialog"
[ "${sheet_close_x:-0}" -le 0 ] && fail="$fail about-license-sheet-not-reopened"
[ "${close_rose_px:-0}" -lt 20 ] && fail="$fail about-license-close-button-not-found"
[ "${sheet2_bright:-0}" -lt 15000 ] && fail="$fail about-license-sheet-not-reopened"
[ "${sheet_close_diff:-999999}" -gt 1000 ] && fail="$fail about-license-sheet-not-dismissed-by-button"
[ "$sheet_close_dialog_open" != yes ] && fail="$fail about-license-button-closed-dialog"
[ "${sheet_purple:-0}" -lt 100000 ] && fail="$fail about-license-card-not-purple"
[ "${sheet_gray:-0}" -gt 3000 ] && fail="$fail about-license-card-still-view-gray"
[ "${sheet_scroll_diff:-0}" -lt 1500 ] && fail="$fail about-license-text-not-scrolled"
[ "${sheet_scroll_purple:-0}" -lt 100000 ] && fail="$fail about-license-scroll-lost-card"
[ "$sheet_scroll_dialog_open" != yes ] && fail="$fail about-license-scroll-closed-dialog"
[ "${sheet2_purple:-0}" -lt 100000 ] && fail="$fail about-license-reopened-card-not-purple"
[ "${sheet3_bright:-0}" -lt 15000 ] && fail="$fail about-license-sheet-not-reopened-for-outside"
[ "${sheet_outside_diff:-999999}" -gt 1000 ] && fail="$fail about-license-sheet-not-dismissed-by-outside-click"
[ "$sheet_outside_dialog_open" != yes ] && fail="$fail about-license-outside-click-closed-dialog"
[ -n "$still" ] && fail="$fail dialog-did-not-close"
[ "${closed_diff:-0}" -gt 2000 ] && fail="$fail desktop-not-restored"
[ "$kglobalaccel_running" != yes ] && fail="$fail kglobalaccel-not-running"
[ "${capturing_diff:-0}" -lt 100 ] && fail="$fail shortcut-capture-mode-not-entered"
[ "${row_changed:-0}" -lt 100 ] && fail="$fail shortcut-not-recorded"
[ "${apply_state_changed:-0}" -lt 20 ] && fail="$fail apply-not-enabled-after-capture"
case "${shortcut_after_apply:-}" in *"Ctrl+Alt+K"*) ;; *) fail="$fail shortcut-not-saved" ;; esac
case "${kga_after_apply:-}" in *"ctrl_alt_k=yes"*) ;; *) fail="$fail shortcut-not-registered-with-kglobalaccel" ;; esac
[ "${shortcut_cleared_diff:-0}" -lt 100 ] && fail="$fail shortcut-not-cleared"
case "${shortcut_after_clear:-}" in *"Ctrl+Alt+K"*|"") fail="$fail shortcut-not-reverted" ;; esac
case "${kga_after_clear:-}" in *"ctrl_alt_k=yes"*) fail="$fail shortcut-not-released-by-kglobalaccel" ;; esac
[ "${multikey_capturing_diff:-0}" -lt 100 ] && fail="$fail multikey-capture-mode-not-entered"
[ "${multikey_row_changed:-0}" -lt 100 ] && fail="$fail multikey-not-recorded"
[ "${multikey_apply_changed:-0}" -lt 20 ] && fail="$fail multikey-apply-not-enabled"
[ "$multikey_conflict" != no ] && fail="$fail multikey-unexpected-conflict-dialog"
case "${shortcut_after_multikey_apply:-}" in *"=Ctrl+K, Ctrl+L"*) ;; *) fail="$fail multikey-not-saved" ;; esac
case "${kga_after_multikey_apply:-}" in *"ctrl_k=yes"*) ;; *) fail="$fail multikey-not-registered-with-kglobalaccel" ;; esac
[ "${multikey_first_chord_triggers:-0}" -ne 0 ] && fail="$fail multikey-first-chord-triggered"
[ "${multikey_complete_triggers:-0}" -lt 1 ] && fail="$fail multikey-not-triggered"
[ "${multikey_cleared_diff:-0}" -lt 100 ] && fail="$fail multikey-not-cleared"
case "${shortcut_after_multikey_clear:-}" in *"Ctrl+K"*|""|unset) fail="$fail multikey-not-reverted" ;; esac
case "${kga_after_multikey_clear:-}" in *"ctrl_k=yes"*) fail="$fail multikey-not-released-by-kglobalaccel" ;; esac
[ "${multikey_page_restored:-0}" -gt 50 ] && fail="$fail multikey-page-not-restored"
[ "${multikey_cleared_triggers:-0}" -ne 0 ] && fail="$fail multikey-triggered-after-clear"
[ "${modonly_capturing_diff:-0}" -lt 100 ] && fail="$fail modonly-capture-mode-not-entered"
[ "${modonly_row_changed:-0}" -lt 100 ] && fail="$fail modonly-not-recorded"
[ "${modonly_apply_changed:-0}" -lt 20 ] && fail="$fail modonly-apply-not-enabled"
[ "$modonly_conflict" != no ] && fail="$fail modonly-unexpected-conflict-dialog"
case "${shortcut_after_modonly_apply:-}" in *"=Ctrl+Alt") ;; *) fail="$fail modonly-not-saved" ;; esac
case "${kga_after_modonly_apply:-}" in *"mod_ctrl_alt=yes"*) ;; *) fail="$fail modonly-not-registered-with-kglobalaccel" ;; esac
[ "${modonly_triggers:-0}" -lt 1 ] && fail="$fail modonly-not-triggered"
[ "${modonly_cleared_diff:-0}" -lt 100 ] && fail="$fail modonly-not-cleared"
case "${shortcut_after_modonly_clear:-}" in *"Ctrl+Alt"*|""|unset) fail="$fail modonly-not-reverted" ;; esac
case "${kga_after_modonly_clear:-}" in *"mod_ctrl_alt=yes"*) fail="$fail modonly-not-released-by-kglobalaccel" ;; esac
[ "${modonly_page_restored:-0}" -gt 50 ] && fail="$fail modonly-page-not-restored"
[ "${modonly_cleared_triggers:-0}" -ne 0 ] && fail="$fail modonly-triggered-after-clear"
[ "${ms_capturing_diff:-0}" -lt 100 ] && fail="$fail multikey-std-capture-mode-not-entered"
[ "${ms_row_changed:-0}" -lt 100 ] && fail="$fail multikey-std-not-recorded"
[ "${ms_apply_changed:-0}" -lt 20 ] && fail="$fail multikey-std-apply-not-enabled"
[ "$ms_conflict" != no ] && fail="$fail multikey-std-unexpected-conflict-dialog"
case "${shortcut_after_multikey_std_apply:-}" in *"=Ctrl+K, Ctrl+C") ;; *) fail="$fail multikey-std-not-saved" ;; esac
case "${kga_after_multikey_std_apply:-}" in *"ctrl_k=yes"*) ;; *) fail="$fail multikey-std-not-registered-with-kglobalaccel" ;; esac
[ "$ms_dialog_open" != yes ] && fail="$fail multikey-std-closed-dialog"
[ "${ms_c_alone_triggers:-0}" -ne 0 ] && fail="$fail multikey-std-second-chord-alone-triggered"
[ "${ms_first_triggers:-0}" -ne 0 ] && fail="$fail multikey-std-first-chord-triggered"
[ "${ms_complete_triggers:-0}" -lt 1 ] && fail="$fail multikey-std-not-triggered"
[ "${ms_cleared_diff:-0}" -lt 100 ] && fail="$fail multikey-std-not-cleared"
case "${shortcut_after_multikey_std_clear:-}" in *"Ctrl+K"*|""|unset) fail="$fail multikey-std-not-reverted" ;; esac
[ "${ms_page_restored:-0}" -gt 50 ] && fail="$fail multikey-std-page-not-restored"
case "${kga_after_multikey_std_clear:-}" in *"ctrl_k=yes"*) fail="$fail multikey-std-not-released-by-kglobalaccel" ;; esac
[ "${ms_cleared_triggers:-0}" -ne 0 ] && fail="$fail multikey-std-triggered-after-clear"
[ "${t3_capturing_diff:-0}" -lt 100 ] && fail="$fail triple-capture-mode-not-entered"
[ "${t3_row_changed:-0}" -lt 100 ] && fail="$fail triple-not-recorded"
[ "${t3_apply_changed:-0}" -lt 20 ] && fail="$fail triple-apply-not-enabled"
[ "$t3_conflict" != no ] && fail="$fail triple-unexpected-conflict-dialog"
case "${shortcut_after_triple_apply:-}" in *"=Ctrl+K, Ctrl+L, Ctrl+J") ;; *) fail="$fail triple-not-saved" ;; esac
case "${kga_after_triple_apply:-}" in *"ctrl_k=yes"*) ;; *) fail="$fail triple-not-registered-with-kglobalaccel" ;; esac
[ "$t3_dialog_open" != yes ] && fail="$fail triple-closed-dialog"
[ "${t3_first_triggers:-0}" -ne 0 ] && fail="$fail triple-first-chord-triggered"
[ "${t3_two_triggers:-0}" -ne 0 ] && fail="$fail triple-two-chords-triggered"
[ "${t3_complete_triggers:-0}" -lt 1 ] && fail="$fail triple-not-triggered"
[ "${t3_cleared_diff:-0}" -lt 100 ] && fail="$fail triple-not-cleared"
case "${shortcut_after_triple_clear:-}" in *"Ctrl+K"*|""|unset) fail="$fail triple-not-reverted" ;; esac
[ "${t3_page_restored:-0}" -gt 50 ] && fail="$fail triple-page-not-restored"
case "${kga_after_triple_clear:-}" in *"ctrl_k=yes"*) fail="$fail triple-not-released-by-kglobalaccel" ;; esac
[ "${t3_cleared_triggers:-0}" -ne 0 ] && fail="$fail triple-triggered-after-clear"
[ "${t4_capturing_diff:-0}" -lt 100 ] && fail="$fail quad-capture-mode-not-entered"
[ "${t4_row_changed:-0}" -lt 100 ] && fail="$fail quad-not-recorded"
[ "${t4_apply_changed:-0}" -lt 20 ] && fail="$fail quad-apply-not-enabled"
[ "$t4_conflict" != no ] && fail="$fail quad-unexpected-conflict-dialog"
[ "${t4_fifth_diff:-0}" -gt 20 ] && fail="$fail quad-fifth-chord-recorded"
case "${shortcut_after_quad_apply:-}" in *"=Ctrl+K, Ctrl+L, Ctrl+J, Ctrl+H") ;; *) fail="$fail quad-not-saved" ;; esac
case "${kga_after_quad_apply:-}" in *"ctrl_k=yes"*) ;; *) fail="$fail quad-not-registered-with-kglobalaccel" ;; esac
[ "$t4_dialog_open" != yes ] && fail="$fail quad-closed-dialog"
[ "${t4_first_triggers:-0}" -ne 0 ] && fail="$fail quad-first-chord-triggered"
[ "${t4_two_triggers:-0}" -ne 0 ] && fail="$fail quad-two-chords-triggered"
[ "${t4_three_triggers:-0}" -ne 0 ] && fail="$fail quad-three-chords-triggered"
[ "${t4_complete_triggers:-0}" -lt 1 ] && fail="$fail quad-not-triggered"
[ "${t4_fifth_triggers:-0}" -gt "${t4_complete_triggers:-0}" ] && fail="$fail quad-fifth-chord-triggered"
[ "${t4_cleared_diff:-0}" -lt 100 ] && fail="$fail quad-not-cleared"
case "${shortcut_after_quad_clear:-}" in *"Ctrl+K"*|""|unset) fail="$fail quad-not-reverted" ;; esac
[ "${t4_page_restored:-0}" -gt 50 ] && fail="$fail quad-page-not-restored"
case "${kga_after_quad_clear:-}" in *"ctrl_k=yes"*) fail="$fail quad-not-released-by-kglobalaccel" ;; esac
[ "${t4_cleared_triggers:-0}" -ne 0 ] && fail="$fail quad-triggered-after-clear"
[ "$std_conflict" != yes ] && fail="$fail std-conflict-dialog-missing"
[ "${std_cancel_btn_x:-0}" -le 0 ] && fail="$fail std-conflict-buttons-not-found"
[ -z "${std_conflict_close_ms:-}" ] && fail="$fail std-conflict-dialog-not-dismissed"
[ "${std_conflict_reject_restored:-0}" -gt 50 ] && fail="$fail std-conflict-reject-not-restored"
case "${config_after_conflict_cancel:-}" in unset|*=none) ;; *) fail="$fail std-conflict-reject-changed-config" ;; esac
[ "$std_accept_conflict" != yes ] && fail="$fail std-conflict-not-shown-again"
[ "${std_accept_continue_x:-0}" -le 0 ] && fail="$fail std-conflict-continue-not-found"
[ -z "${std_accept_close_ms:-}" ] && fail="$fail std-conflict-not-accepted"
[ "${conflict_accepted_row:-0}" -lt 100 ] && fail="$fail conflict-accepted-not-recorded"
[ "${conflict_accepted_apply:-0}" -lt 20 ] && fail="$fail apply-not-enabled-after-conflict-accept"
case "${config_after_conflict_accepted:-}" in unset|*=none) ;; *) fail="$fail conflict-accepted-saved-before-apply" ;; esac
case "${shortcut_after_conflict_apply:-}" in *"Ctrl+C"*) ;; *) fail="$fail conflict-shortcut-not-saved" ;; esac
case "${kga_after_conflict_apply:-}" in *"ctrl_c=yes"*) ;; *) fail="$fail conflict-shortcut-not-registered" ;; esac
[ "${conflict_cleared_diff:-0}" -lt 100 ] && fail="$fail conflict-shortcut-not-cleared"
case "${shortcut_after_conflict_clear:-}" in *"Ctrl+C"*|""|unset) fail="$fail conflict-shortcut-not-reverted" ;; esac
case "${kga_after_conflict_clear:-}" in *"ctrl_c=yes"*) fail="$fail conflict-shortcut-not-released" ;; esac
[ "${conflict_page_restored:-0}" -gt 50 ] && fail="$fail conflict-page-not-restored"
[ "$global_conflict" != yes ] && fail="$fail global-conflict-dialog-missing"
[ "${global_cancel_x:-0}" -le 0 ] && fail="$fail global-conflict-buttons-not-found"
[ -z "${global_conflict_close_ms:-}" ] && fail="$fail global-conflict-dialog-not-dismissed"
[ "${global_conflict_restored:-0}" -gt 50 ] && fail="$fail global-conflict-reject-not-restored"
case "${config_after_global_cancel:-}" in unset|*=none) ;; *) fail="$fail global-conflict-reject-changed-config" ;; esac
case "${kga_after_global_cancel:-}" in *"ctrl_alt_k=yes"*|*"ctrl_c=yes"*) fail="$fail global-conflict-reject-changed-kglobalaccel" ;; esac
[ "$global_accept" != yes ] && fail="$fail global-accept-dialog-missing"
[ "${ga_continue_x:-0}" -le 0 ] && fail="$fail global-accept-continue-not-found"
[ -z "${ga_close_ms:-}" ] && fail="$fail global-accept-not-accepted"
[ "${global_accept_row:-0}" -lt 100 ] && fail="$fail global-accept-not-recorded"
[ "${global_accept_apply:-0}" -lt 20 ] && fail="$fail global-accept-apply-not-enabled"
case "${config_after_global_accept:-}" in unset|*=none) ;; *) fail="$fail global-accept-saved-before-apply" ;; esac
case "${show_dash_after_accept:-}" in "show dashboard=none"|unset) ;; *) fail="$fail global-accept-steal-not-saved" ;; esac
case "${ga_dash_preapply:-}" in *"has_ctrl_f12=no"*) ;; *) fail="$fail global-accept-steal-not-live" ;; esac
case "${shortcut_after_global_accept:-}" in *"=Ctrl+F12"*) ;; *) fail="$fail global-accept-shortcut-not-saved" ;; esac
case "${ga_kga_after:-}" in *"ctrl_f12=yes"*) ;; *) fail="$fail global-accept-shortcut-not-registered" ;; esac
case "${ga_dash_after_apply:-}" in *"has_ctrl_f12=no"*) ;; *) fail="$fail global-accept-show-dashboard-still-active" ;; esac
[ "${ga_triggers:-0}" -lt 1 ] && fail="$fail global-accept-not-triggered"
[ "${ga_dash_triggers:-0}" -ne 0 ] && fail="$fail global-accept-show-dashboard-also-triggered"
[ "${ga_cleared_diff:-0}" -lt 100 ] && fail="$fail global-accept-shortcut-not-cleared"
case "${shortcut_after_global_accept_clear:-}" in *"Ctrl+F12"*|""|unset) fail="$fail global-accept-not-reverted" ;; esac
case "${ga_kga_after_clear:-}" in *"ctrl_f12=yes"*) fail="$fail global-accept-not-released" ;; esac
[ "${ga_page_restored:-0}" -gt 50 ] && fail="$fail global-accept-page-not-restored"
[ "${ga_cleared_triggers:-0}" -ne 0 ] && fail="$fail global-accept-triggered-after-clear"
[ "${ga_cleared_dash_triggers:-0}" -ne 0 ] && fail="$fail global-accept-show-dashboard-triggered-after-clear"
case "${show_dash_after_restore:-}" in *"=Ctrl+F12"*) ;; *) fail="$fail global-accept-restore-not-saved" ;; esac
case "${ga_kga_dash_after_restore:-}" in *"has_ctrl_f12=yes"*) ;; *) fail="$fail global-accept-restore-not-registered" ;; esac
case "${ga_kga_applet_after_restore:-}" in *"ctrl_f12=no"*) ;; *) fail="$fail global-accept-restore-applet-still-has-key" ;; esac
[ "${ga_restore_dash_triggers:-0}" -lt 2 ] && fail="$fail global-accept-restore-not-triggered"
[ "${ga_restore_applet_triggers:-0}" -ne 0 ] && fail="$fail global-accept-restore-applet-triggered"
[ "$ck_conflict" != yes ] && fail="$fail cancel-keeps-conflict-missing"
[ "${ck_cancel_x:-0}" -le 0 ] && fail="$fail cancel-keeps-cancel-not-found"
[ -z "${ck_close_ms:-}" ] && fail="$fail cancel-keeps-not-rejected"
[ "${ck_restored:-999999}" -gt 50 ] && fail="$fail cancel-keeps-ui-changed"
[ "$ck_dialog_open" != yes ] && fail="$fail cancel-keeps-closed-dialog"
case "${ck_config_after:-}" in *"=Ctrl+Alt+K") ;; *) fail="$fail cancel-keeps-config-lost" ;; esac
case "${ck_kga_after:-}" in *"ctrl_alt_k=yes"*) ;; *) fail="$fail cancel-keeps-kglobalaccel-lost" ;; esac
[ "${ck_triggers:-0}" -lt 1 ] && fail="$fail cancel-keeps-not-triggered"
[ "${ck_dash_triggers:-0}" -ne 0 ] && fail="$fail cancel-keeps-show-dashboard-triggered"
[ "${ck_cleared_diff:-0}" -lt 100 ] && fail="$fail cancel-keeps-not-cleared"
case "${ck_after_clear:-}" in *"Ctrl+Alt+K"*|""|unset) fail="$fail cancel-keeps-clear-not-reverted" ;; esac
[ "${ck_page_restored:-0}" -gt 50 ] && fail="$fail cancel-keeps-page-not-restored"
case "${ck_kga_after_clear:-}" in *"ctrl_alt_k=yes"*) fail="$fail cancel-keeps-not-released" ;; esac
[ "${ck_cleared_triggers:-0}" -ne 0 ] && fail="$fail cancel-keeps-triggered-after-clear"
[ "$sh_conflict" != yes ] && fail="$fail shadow-dialog-missing"
[ -z "${sh_close_ms:-}" ] && fail="$fail shadow-not-dismissed"
[ "${sh_restored:-999999}" -gt 50 ] && fail="$fail shadow-ui-changed"
[ "$sh_dialog_open" != yes ] && fail="$fail shadow-closed-dialog"
case "${sh_config_after:-}" in *"=Ctrl+K, Ctrl+L") ;; *) fail="$fail shadow-config-lost" ;; esac
case "${sh_kga_after:-}" in *"ctrl_k=yes"*) ;; *) fail="$fail shadow-kglobalaccel-lost" ;; esac
[ "${sh_triggers:-0}" -lt 1 ] && fail="$fail shadow-not-triggered"
[ "${sh_cleared_diff:-0}" -lt 100 ] && fail="$fail shadow-not-cleared"
case "${sh_after_clear:-}" in *"Ctrl+K"*|""|unset) fail="$fail shadow-clear-not-reverted" ;; esac
[ "${sh_page_restored:-0}" -gt 50 ] && fail="$fail shadow-page-not-restored"
case "${sh_kga_after_clear:-}" in *"ctrl_k=yes"*) fail="$fail shadow-not-released" ;; esac
[ "${sh_cleared_triggers:-0}" -ne 0 ] && fail="$fail shadow-triggered-after-clear"
[ "$sd_conflict" != yes ] && fail="$fail shadowed-dialog-missing"
[ -z "${sd_close_ms:-}" ] && fail="$fail shadowed-not-dismissed"
[ "${sd_dismiss_via:-none}" != escape ] && fail="$fail shadowed-escape-did-not-close"
[ "${sd_restored:-999999}" -gt 50 ] && fail="$fail shadowed-ui-changed"
[ "$sd_dialog_open" != yes ] && fail="$fail shadowed-closed-dialog"
case "${sd_config_after:-}" in *"Ctrl+K"*) fail="$fail shadowed-changed-applet-config" ;; esac
case "${sd_config_after:-}" in *"=none"|unset) ;; *) fail="$fail shadowed-changed-applet-config" ;; esac
case "${sd_showdash_after:-}" in *"=Ctrl+F12") ;; *) fail="$fail shadowed-changed-show-dashboard" ;; esac
case "${sd_dash_after:-}" in *"has_ctrl_f12=yes"*) ;; *) fail="$fail shadowed-show-dashboard-unregistered" ;; esac
case "${sd_kga_after:-}" in *"ctrl_k=yes"*|*"ctrl_f12=yes"*) fail="$fail shadowed-registered-applet-key" ;; esac
[ "${sd_after_prop:-x}" != "${sd_before_prop:-y}" ] && fail="$fail shadowed-showing-desktop-changed"
[ "$reopen1_ok" != yes ] && fail="$fail ok-reopen-failed"
[ "${reopened_general:-0}" -gt 3000 ] && fail="$fail reopen-general-mismatch"
[ -z "${reopen1_ms:-}" ] && [ "$reopen1_ok" = yes ] && fail="$fail reopen-entries-page-timeout"
[ "${ok_toggled_diff:-0}" -lt 300 ] && fail="$fail ok-checkbox-no-reaction"
[ -z "${ok1_close_ms:-}" ] && fail="$fail dialog-not-closed-by-ok"
[ "${ok1_val:-}" != "true" ] && fail="$fail ok-not-saved"
[ "${ok_applied_panel_pixels:-0}" -lt 40 ] && fail="$fail ok-panel-not-relaid-out"
[ "$reopen2_ok" != yes ] && fail="$fail ok2-reopen-failed"
[ -z "${reopen2_ms:-}" ] && [ "$reopen2_ok" = yes ] && fail="$fail reopen2-entries-page-timeout"
[ "${ok2_untick_diff:-0}" -lt 300 ] && fail="$fail ok2-untick-no-reaction"
[ -z "${ok2_close_ms:-}" ] && fail="$fail dialog-not-closed-by-ok2"
if [ "${ok2_val:-}" != "false" ] && [ "${ok2_val:-}" != "unset" ]; then
    fail="$fail ok2-not-reverted"
fi
[ "${ok_reverted_panel_pixels:-0}" -gt 20 ] && fail="$fail ok2-panel-not-restored"
[ "${ok_reverted_desktop:-0}" -gt 2000 ] && fail="$fail ok2-desktop-not-restored"
[ "$binding_loop_final" -ne 0 ] && fail="$fail binding-loop-after-ok"

if [ -n "$fail" ]; then
    echo "status=failed reason=${fail# }"
    exit 1
fi
echo "status=settings-dialog-ok"
exit 0