# Ultra Assistant

An add-on for The Elder Scrolls Online that takes care of repairs, junk, banking and loot for you.
Every part can be switched on or off, and every option sits in its own category of the settings
(**Settings > Add-Ons > Ultra Assistant**, or `/ua`).

## Features

### Repair
- **At merchants:** repairs damaged equipped items with gold (optionally the backpack too), below a condition you choose.
- **Buy at merchants:** keeps a chosen amount of Repair Kits, and of Bridge and Milegate Repair Kits (Cyrodiil), in your backpack.
- **Repair kits:** repairs equipped items with a kit when they get too damaged, but only out of combat and alive. Normal kits are used before crown kits, and group kits are never used.
- **Soul gems:** recharges equipped weapons with filled soul gems, normal ones before crown ones.
- Warns you when kits or soul gems run low.

### Junk
- **Rules for new items, separately for stolen and not stolen items:** trash, treasures, glyphs, and weapons / armor / jewelry up to a quality, with one limit for items **with** a trait and another for items **without** a trait; ornate and intricate items.
- **Other stolen items:** materials, improvement materials, runes, glyphs, ingredients, potions, food, recipes, motifs, furnishings, soul gems, lockpicks, tools, trophies, containers, bait.
- **Exceptions:** keep set items, items with a trait you can still research, and set pieces you have not collected yet.
  Crafted items, locked items and items protected by FCO ItemSaver are never touched.
  Items taken from the bank, the mail or a guild store, and items you buy, are left alone.
- **Companion items:** keep, mark as junk, or destroy new companion items up to a quality.
- **Permanent junk:** a list of items that are always junk (right-click menu or key binding).
- **Sell:** junk at merchants, and stolen junk at fences within their daily limit.
- **Destroy instead of marking:** junk up to a value and quality, separately for stolen items.
- **Keys** (*Controls > Ultra Assistant*): mark / unmark junk, permanent junk, destroy the item under the mouse (with a quality limit).

### Banking
- **Item rules from the right-click menu:** right-click an item > *Ultra Assistant* > *Banking rule*. Choose where to keep it (bank, house storage or one of your guild banks), how many, and tick *Destroy looted items above this amount* if you want.
- **Deposits** happen when you open the bank, a house storage chest or the guild bank: existing stacks are filled first, junk and items protected by FCO ItemSaver stay in the backpack.
- **Destroy above the amount:** when looting gets you above a rule's amount (counted in your backpack, bank and the rule's storage), only the looted part above it is destroyed right away. Items you take from a bank, the mail or a store are never destroyed.
- **Currencies:** keeps your gold, Alliance Points, Tel Var Stones and writ vouchers between a minimum and a maximum.

### Loot
- **Notifications:** unknown recipes and furnishing plans, motifs, scribing scripts and grimoires, researchable traits, and set pieces you have not collected yet.
- **Auto loot with a price filter (Tamriel Trade Centre):** takes the loot for you, but leaves recipes / furnishing plans, scribing scripts / grimoires and furnishings behind when TTC suggests less than your minimum price. Unknown ones and items without a price can always be taken. Quest items and currencies are always taken. Stolen items are only taken when you allow it.

### General
- Settings per account and server, or per character (by character ID, so a rename keeps them).
- Import / export of all settings as text.
- Silent mode (no chat messages).

## Requirements
- [LibAddonMenu-2.0](https://www.esoui.com/downloads/info7-LibAddonMenu.html)
- [LibCustomMenu](https://www.esoui.com/downloads/info1146-LibCustomMenu.html)
- Optional: [Tamriel Trade Centre](https://www.esoui.com/downloads/info1245-TamrielTradeCentre.html) for the loot price filter,
  [FCO ItemSaver](https://www.esoui.com/downloads/info630-FCOItemSaver.html) for item protection.

## Chat commands
- `/ua`: open the settings
- `/ua junk`: show the permanent junk list
- `/ua bank`: show the banking rules
- `/ua help`: list the commands

## Installation
Copy the `UltraAssistant` folder into `Documents/Elder Scrolls Online/live/AddOns/`.
If you used an older Ultra Assistant (1.x), delete its folder first. Version 2 is a new add-on with new settings.

## Compared with Personal Assistant
[PARITY.md](PARITY.md) lists every Personal Assistant feature and whether Ultra Assistant has it already or in which version it is planned.

## Development
The tests run the add-on in Lua 5.1 (the Lua version of the game) against a simulated game API:

```
pip install lupa
python3 tests/run.py
```

## About this add-on
Version 2 was written from scratch; it contains no code from other add-ons. It was written with the help of an
AI coding assistant (Claude by Anthropic) and checks every game function it uses against the official
[ESOUI source code](https://github.com/esoui/esoui) and the [ESOUI wiki](https://wiki.esoui.com).

## License
MIT, see [LICENSE](LICENSE).
