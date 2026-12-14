# Ultra Assistant

An add-on for The Elder Scrolls Online that takes care of repairs, junk and loot for you.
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
- **Rules for new items:** trash, treasures, and weapons / armor / jewelry up to a quality, plus ornate items.
- **Exceptions:** keep set items, items with a trait you can still research, and set pieces you have not collected yet.
  Crafted items, locked items and items protected by FCO ItemSaver are never touched.
  Items taken from the bank, the mail or a guild store, and items you buy, are left alone.
- **Stolen items:** stolen trash and stolen treasures.
- **Companion items:** keep, mark as junk, or destroy new companion items up to a quality.
- **Permanent junk:** a list of items that are always junk. Point at an item and press the key from *Controls > Ultra Assistant*.
- **Sell:** junk at merchants, and stolen junk at fences within their daily limit.
- **Destroy:** optionally destroys junk that sells for 0 gold.

### Loot
- **Notifications:** unknown recipes and furnishing plans, motifs, scribing scripts and grimoires, researchable traits, and set pieces you have not collected yet.
- **Auto loot with a price filter (Tamriel Trade Centre):** takes the loot for you, but leaves recipes / furnishing plans, scribing scripts / grimoires and furnishings behind when TTC suggests less than your minimum price. Unknown ones and items without a price can always be taken. Quest items and currencies are always taken. Stolen items are only taken when you allow it.

### General
- Settings per account and server, or per character (by character ID, so a rename keeps them).
- Import / export of all settings as text.
- Silent mode (no chat messages).

## Requirements
- [LibAddonMenu-2.0](https://www.esoui.com/downloads/info7-LibAddonMenu.html)
- Optional: [Tamriel Trade Centre](https://www.esoui.com/downloads/info1245-TamrielTradeCentre.html) for the loot price filter,
  [FCO ItemSaver](https://www.esoui.com/downloads/info630-FCOItemSaver.html) for item protection.

## Chat commands
- `/ua`: open the settings
- `/ua junk`: show the permanent junk list
- `/ua help`: list the commands

## Installation
Copy the `UltraAssistant` folder into `Documents/Elder Scrolls Online/live/AddOns/`.
If you used an older Ultra Assistant (1.x), delete its folder first. Version 2 is a new add-on with new settings.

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
