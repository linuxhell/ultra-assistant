# Ultra Assistant

An add-on for The Elder Scrolls Online that takes care of junk, stolen items, banking, loot, repairs, shopping,
crafting stations and consumables for you. Every part can be switched on or off, and every option sits in its own
category of the settings (**Settings > Add-Ons > Ultra Assistant**, or `/ua`).

## Features

### Repair
- **At merchants:** repairs damaged equipped items with gold (optionally the backpack too), below a condition you choose.
- **Repair kits:** repairs equipped items with a kit when they get too damaged, but only out of combat and alive. Normal kits are used before crown kits, and group kits are never used.
- **Soul gems:** recharges equipped weapons with filled soul gems, normal ones before crown ones.
- Warns you when kits or soul gems run low.

### Shopping
- Keeps a chosen amount of Repair Kits, Bridge and Milegate Repair Kits, filled and empty soul gems and lockpicks in your backpack.
- **Any other item** (siege weapons, food, potions, ...): right-click it > *Ultra Assistant* > *Keep in stock...* and type the amount. Every merchant that sells it fills it up.
- Gold only, or also Alliance Points (siege merchants in Cyrodiil), as you choose. `/ua shop` shows the list.

### Junk
- **Quality × trait grid** for weapons, armor and jewelry: for every quality (normal to legendary) choose *Keep*, *Without trait*, *With trait* or *With or without trait*, plus a **maximum value** slider.
- Trash, treasures, fishing bait, items the game marks as "sell to a merchant", glyphs by quality, ornate and intricate items.
- **Exceptions:** set items, items with a trait you can still research, set pieces you have not collected yet.
  Crafted items, locked items and items protected by FCO ItemSaver are never touched.
  Items taken from the bank, the mail or a guild store, and items you buy, are left alone.
- **Quest protections:** items wanted by Nibbles and Bits, Morsels and Pecks, A Matter of Leisure / Respect / Tributes, The Covetous Countess and the New Life Festival fishing quest are never marked, sold or destroyed. The Wabbajack and Nowhere keys are never touched.
- **Companion items:** keep, mark as junk, or destroy new companion items up to a quality. The game has no junk mark for them, so Ultra Assistant keeps its own; they appear on the Junk tab and are sold with the other junk.
- **Permanent junk:** a list of items that are always junk (right-click menu or key binding). Right-click each equipped Soul Shriven starter piece and select Ultra Assistant > Add to permanent junk. The rule follows the item ID across characters using the same settings. Equipped pieces stay equipped until you take them off.
- **Sell** junk at merchants; **destroy** junk up to a value and quality instead of marking it.
- **Keys** (*Controls > Ultra Assistant*): mark / unmark junk, permanent junk, use / do not use for trait research, destroy the entire stack under the mouse in your backpack, open personal bank or open home storage (with a quality limit). Guild storage and equipped items are excluded.

### Stolen items & fence
- **Junk limits for stolen gear** defaults to on. Newly acquired stolen equipment without sets or traits selected in the regular Junk grid can be destroyed before laundering. Stolen destruction limits take priority when enabled. Explicit Keep and the separate civilian clothes switch are preserved. For eligible items already in the backpack, right-click the piece and choose **Ultra Assistant > Mark as junk and destroy**.
- Use `/ua junkstatus 43542` to inspect a backpack item by ID without modifying it.
- **Apply junk limits to stolen civilian clothes** is enabled by default. Newly acquired civilian pieces without armor protection, traits or sets that match the regular Junk armor grid use the stolen destruction limits when enabled, otherwise the regular destruction limits. This takes priority over Keep and Launder within the limits. Disable the option to use the usual armor action.
- The same rules apply to manual theft while standing and automatic theft while hidden, including gains in existing stolen stacks. Destroy applies to the whole stack. The cheap stolen junk limit uses the total stack value.
- **An action for each of 30 kinds** of stolen items: keep, launder, sell at the fence, or destroy. Raw materials (ore, rough wood, raw cloth, jewelry dust) and refined ones have separate lines. Wondrous Nowhere Keys are laundered by default and are never sold or destroyed.
- Stolen weapons, armor and jewelry have their **own quality × trait grid** and value slider; stolen ornate / intricate items and glyphs too.
- **At the fence:** shows the sales and launders left today, sells stolen junk and launders what you chose — within the daily limits and the gold you have. Pirharri the Smuggler only if you allow it.
- The junk exceptions and the quest protections apply to stolen items as well.

### Banking
- **Manual and Lazy Writ Crafter withdrawals** stay out of automatic deposits while any crafting quest is active. After the last quest ends, deposits resume according to your rules, even if the bank is still open. Without a crafting quest, reopening the bank refills only the amount missing from each item target.
- **Item rules from the right-click menu:** right-click an item > *Ultra Assistant* > *Banking rule*. Choose where to keep it — bank (the default), house storage (any chest) or one chest by its name, the furnishing vault (furnishings, ESO Plus), or one of your guild banks — how many, and tick *Destroy backpack items above this amount* if you want.
- **Categories:** 32 categories (crafting materials of every craft, style materials, trait stones, known / unknown recipes, motifs, style pages and scribing items, master and holiday writs, glyphs, potions, food, treasure maps, survey reports, fragments, intricate, ornate, furnishings, siege, soul gems, tools, fishing bait). For each one: *bank deposit / withdraw*, *house storage deposit / withdraw*, or *guild bank deposit* into the guild you choose; furnishings also *furnishing vault deposit / withdraw*.
- Existing stacks are filled first; junk, stolen items and items protected by FCO ItemSaver stay in the backpack; bound items never go to a guild bank. The bank and the backpack are stacked afterwards.
- **Destroy above the amount:** the backpack is watched all the time; whatever is above a rule's amount (counted in your backpack, bank and the rule's storage) is destroyed — loot, deconstruction and refining results alike. Withdrawals are protected during crafting quests only. Bought, mailed or crafted items are kept until used; nothing is taken out of a bank; locked and protected items are kept.
- **Pause during writs** pauses all item deposits by default. If disabled, only withdrawals are reserved for crafting quests. Use `/ua bankstatus` to check active reservations.
- **Currencies:** keeps your gold, Alliance Points, Tel Var Stones and writ vouchers between a minimum and a maximum.

### Loot
- **Notifications:** unknown recipes, furnishing plans, motifs, style pages, scribing scripts and grimoires, researchable traits, and set pieces you have not collected yet.
- **Learn automatically** (each kind on its own) as soon as you are out of combat and no menu is open; the motif book is closed for you.
- **Mark known ones as junk** — but not while another of your characters still needs them (with LibCharacterKnowledge).
- **Bind** set pieces you have not collected, **fillet** common fish, **combine** fragments.
- **Backpack warnings** when it is almost full.
- **Icons** in the inventory, bank, house storage, guild bank and craft bag: unknown / known, uncollected set pieces, companion items.
- **Auto loot with a price filter (Tamriel Trade Centre):** leaves recipes / furnishing plans, scribing scripts / grimoires and furnishings behind when TTC suggests less than your minimum price. Unknown ones and items without a price can always be taken. Legal quest items and currencies are always taken with Auto loot on.
- **Auto-steal while hidden or invisible** is on by default, independently of ordinary Auto loot. Interact while crouched and HIDDEN, or while invisible (Shadow Cloak, Shadowy Disguise, invisibility potions). The partly open eye is allowed by default. The same price and knowledge filters apply. Detection cancels the remaining thefts for that window. Native Auto Loot Stolen Items is turned off and stays off. Disable competing automatic theft in other add-ons.
- **Skip stolen clothing and disguises** defaults to on. Civilian clothes, costumes and disguises stay in the container. Quest items, jewelry and armor with protection follow the existing rules.
- **Detection warnings** above the reticle show when to wait, when someone might see you, and when you are detected. They use the player’s current stealth state. They cannot identify individual witnesses or guarantee that a Blade of Woe kill will go unnoticed.

### Crafting stations
- **Research** the items kept by Trait research (see below), after refining and deconstructing.
- **Refine** raw materials from the backpack and the craft bag.
- **Deconstruct** weapons, armor and jewelry with their own quality × trait grid and value slider, glyphs by quality, ornate and intricate items; keep sets, researchable, uncollected and crafted items.
- Leave the station when done, if you want.

### Trait research
- Keeps one item for every trait you still have to research (the lowest quality), so it is never junked or deconstructed, and marks it with the research icon of FCO ItemSaver.
- **Your own marks come first:** any weapon, armor or jewelry you mark with the research icon of FCO ItemSaver is researched at the station, whatever the trait lists, quality and set options say. Take the mark off and it is not used.
- **Traits per item type:** every weapon type, light / medium / heavy armor, shields, rings and necklaces have their own list of traits. Armor pieces can be chosen too.
- **At the station** it waits for refining and deconstructing, then starts the research while slots are free. Research uses up the item.
- **Quality:** choose the lowest quality to use, e.g. *Fine or above* or *Epic or above*. When several items fit, the one with the lowest quality is used.
- **Use uncollected set pieces too** decides whether set pieces that are not in your collection may be used up. The station says why an item with a chosen trait is left out.
- **Bought set items** that the set options leave out are only marked and kept. Right-click an item > *Ultra Assistant* to use it for research or to exclude it.
- **Check marks** show traits you already know (green) or are researching (orange) in the backpack, banks, house storage, at merchants and in guild stores.

### Food, potions & poisons
- **Food / drink and experience scrolls:** right-click the item > *Ultra Assistant* > *Keep this buff up*. Ultra Assistant renews the buff when it is about to run out (out of combat). Each character has its own choice.
- **Potions:** a quickslot whose potions ran out during a fight is refilled after it (same potion, or another one).
- **Poisons:** put back on your weapons after a fight.
- The game does not let add-ons drink potions or use items during combat.

### Rules window
- `/ua rules` (or a key) opens a window with three tabs: **banking rules**, **permanent junk** and the **shopping list**.
- Each entry shows the item (with its tooltip) and what is set. **Edit** changes a banking rule (place, amount, destroy above it) or a shopping amount; **Remove** deletes any entry.

### General
- Settings per account and server, or per character (by character ID, so a rename keeps them).
- Import / export of all settings as text.
- Silent mode, welcome message, travel to your primary house (`/ua home` or a key).

## Requirements
- [LibAddonMenu-2.0](https://www.esoui.com/downloads/info7-LibAddonMenu.html)
- [LibCustomMenu](https://www.esoui.com/downloads/info1146-LibCustomMenu.html)
- Optional: [Tamriel Trade Centre](https://www.esoui.com/downloads/info1245-TamrielTradeCentre.html) (loot price filter),
  [FCO ItemSaver](https://www.esoui.com/downloads/info630-FCOItemSaver.html) (item protection),
  LibCharacterKnowledge from [Character Knowledge](https://www.esoui.com/downloads/info2938-CharacterKnowledgeScribingMotifRecipeandFurnishingPlanTracker.html) (what your other characters still need).

## Chat commands
- `/ua`: open the settings
- `/ua rules`: open the rules window (banking rules, permanent junk, shopping list: edit or remove each entry)
- `/ua bank`, `/ua junk`, `/ua shop`: open the rules window on that tab
- `/ua bankstatus`: show the version, personal bank availability, settings and backpack items matching personal bank rules, including deposit restrictions
- `/ua research`: show the research slots, what is kept for trait research, and why other items are not
- `/ua home`: travel to your primary house
- `/ua help`: list the commands

## Installation
Copy the `UltraAssistant` folder into `Documents/Elder Scrolls Online/live/AddOns/`.
If you used an older Ultra Assistant (1.x), delete its folder first. Version 2 is a new add-on with new settings.

## Compared with Personal Assistant
[PARITY.md](PARITY.md) lists every Personal Assistant feature next to Ultra Assistant's.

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
