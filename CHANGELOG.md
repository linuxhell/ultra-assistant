# Changelog

## 2.1.0
- **Junk, much more detailed:** separate rules for stolen and not stolen items; weapons, armor and jewelry each with
  one quality limit for items **with** a trait and one for items **without** a trait; intricate items; glyphs by quality.
- **Stolen items** (own section): trash, treasures, gear, glyphs and 16 other kinds of stolen items (materials,
  improvement materials, runes, glyphs, ingredients, potions, food, recipes, motifs, furnishings, soul gems, lockpicks,
  tools, trophies, containers, bait); fence selling and destroying in the same section.
- **Destroy instead of marking:** by maximum value and quality, separately for stolen junk.
- **New keys:** mark / unmark junk and destroy the item under the mouse cursor (only up to a chosen quality).
- **Banking (new):** banking rules for single items from the item's right-click menu (needs LibCustomMenu): where to
  keep it (bank, house storage or a guild bank), how many, and whether looted items above that amount are destroyed.
  Only the looted part above the amount is destroyed; items taken from a bank, the mail or a store never are.
- **Banking deposits** at the bank, house storage chests and guild banks; existing stacks are filled first; junk and
  items protected by FCO ItemSaver stay in the backpack.
- **Currencies:** gold, Alliance Points, Tel Var Stones and writ vouchers kept between a minimum and a maximum.
- `/ua bank` lists the banking rules.
- Settings of 2.0.0 are taken over.
- New: [PARITY.md](PARITY.md) compares every feature with Personal Assistant.

## 2.0.0
A new add-on, written from scratch. It contains no code from version 1.x or from any other add-on, and its
settings are new: delete the old `UltraAssistant` folder before installing, and set up your options again.

- **Repair:** repair with gold at merchants (below a chosen condition, optionally the backpack too); buy Repair Kits
  and Bridge and Milegate Repair Kits up to a chosen amount; repair equipped items with repair kits (alive and out of
  combat only, normal kits before crown kits, never group kits); recharge equipped weapons with soul gems; warnings
  when kits or soul gems run low.
- **Junk:** rules for new items (trash, treasures, weapons / armor / jewelry up to a quality, ornate items); exceptions
  for set items, researchable traits and uncollected set pieces; stolen trash and treasures; companion items (keep,
  mark as junk or destroy up to a quality); permanent junk list with a key binding; selling at merchants and at fences
  (within the daily limit); optional destroying of junk worth 0 gold.
- **Loot:** notifications for unknown recipes / plans, motifs, scribing scripts / grimoires, researchable traits and
  uncollected set pieces; auto loot with a Tamriel Trade Centre price filter for recipes / furnishing plans, scribing
  scripts / grimoires and furnishings.
- **General:** settings per account and server, or per character (by character ID); import / export of all settings;
  silent mode; `/ua` chat command.
- Every option sits in its own category of the settings menu.
- FCO ItemSaver protection uses its per-panel API (sell, fence, destroy).
- No hooks or changes to game code or other add-ons; inventory events use event filters; one global table.
- Manifest in the `.txt` format of the ESOUI wiki; minimum versions only for required libraries.
