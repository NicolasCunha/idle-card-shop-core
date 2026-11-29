# Desktop 2.7.0: polish of the Bento layout

Nicolas tested 2.6.0 on 2026-11-29 (the launcher auto-update worked) and asked for these fixes. No save change; tutorial rev 17 → 18.

- Column at most 720 logical px (`CenterMax.max_w`), so a maximised 1080p window (960 logical) keeps margins on both sides, as in the mock. At 1920x1080 fullscreen (640 logical) it fills the width.
- KPI strip: taller, each KPI a centred label over its value, in equal shares.
- Shop cards: one action button per row (stacked), the collection picker clips long names so the cards stay the same width, Pending 150 px wide.
- Buttons and tabs: the pixel font has 2 px of descent under the caps, so one pixel of padding moves from the bottom to the top (`Palette._button`); Small buttons grew by one pixel.
- Binder stars count cards in the binder (count > 0), not cards seen: selling a card removes the star. The star is a yellow icon on the collection picker items (`Palette.star_icon`), and next to the name only when there is one collection. Stars are memoised on `_binderVer`.
- Routine editor: never wider than the window; the staff list became "N staff" with the names in the tooltip.
- Phone and Back room: the collection list is inside its own box titled Collections.
- Counter: two columns. Left, the showcase grouped by card and price with collection and number; a group that sells out fades with "Sold" and disappears after 3 s (also across rebuilds). Right, customers: card, collection and number, tag, feeling, bought or passed.
- News: Market tab removed (the ticker covers it); clicking the ticker opens the Phone.
- `TabPanel.live_text` fills its label at once, so a rebuild never shows empty values until the next refresh.

## 2.7.1 (2026-11-29)

Nicolas's tutorial and star feedback. No save change; tutorial rev 18 → 19.

- `Palette.star_icon(filled)`: a 9x9 pixel star from `STAR_MASK` (gold fill with a dark rim, or a gold outline), replacing the font glyph; blank 9x9 icon keeps names aligned.
- Next stuck after an overlay (News, card view): `_update_tutorial_body` now clears `_tip_id` when there is no step or an overlay shows, so the step is set up again when it closes. `--tutorial-shots` opens and closes News on every info step and prints `TUTORIAL STUCK` if Next fails.
- Spotlight clips the target rect to the scroll area, so scrolling never puts it on the wrong place.
- Opening scene during the guided intro: "click the pack to open it", then "click for the next card" and the rarity letters.
- Tutorial text: `shop-steps` says what is bought, opened and put on sale; `binder-cards` mentions the full-size view; new core step `rarity-letters`.
