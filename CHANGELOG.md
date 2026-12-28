# Changelog

## 3.7.0
- Trait research: your own research marks in FCO ItemSaver now decide. Any weapon, armor or jewelry you mark is researched at the station and used before every other item with that trait, even when its trait is off, its quality is below your limit, it is a set piece the options leave out, or it is on the permanent junk list. The trait lists only choose what Ultra Assistant marks by itself.
- Marked but not researched yet? The chat now says why and until when: which item waits, and in how many hours a research slot or its item type is free. When a slot is free and a kept item is ready, it says so after logging in and as soon as a research is done.
- With few research slots, items you marked yourself also go before kept items of other types, and then lower quality goes before higher.
- The trait lists now apply to set items and other items alike by default. "Never use set items" and "Use uncollected set pieces too" are still there; choices you already have stay as they are.
- With the research key of FCO ItemSaver, a junk item with a trait you need is taken out of the junk, and the chat says at once whether the item will be researched, or why it cannot be (trait known already, locked ...).

## 3.6.2
- Trait research: taking the research mark off in FCO ItemSaver now sticks. Before, the add-on set it again at the next change in your bags.
- Works together with the keys and menus of FCO ItemSaver: a research mark you set there yourself is no longer removed, and one you replace with another mark is not added again. Two marks on an item made its keys for the next / previous mark do nothing.
- The key "Mark with research icon" of FCO ItemSaver now always takes the mark off. It ignored items that it cannot mark itself (not gear, retraited, reconstructed), even when they had the mark. It also says that the mark can only be set on weapons, armor and jewelry. Marks set with it stay.
- New key (Controls > Ultra Assistant): use / do not use the item under the mouse for trait research. It also takes off a mark that another character has set.
- "Do not use for trait research" also covers identical items, which share one mark.
- Items no longer show up with a research mark nobody asked for: FCO ItemSaver keeps a mark for every later copy of the same item, on all characters. Marks that Ultra Assistant set on another character are now removed when such a copy turns up in your backpack and is not needed, or when its type and trait are switched off. Before, only the character that had set the mark removed it.

## 3.6.1
- Auto-steal also works while you are invisible (Shadow Cloak, Shadowy Disguise, invisibility potions), not only while crouched and hidden. It stops when the invisibility ends before everything is taken.

## 3.6.0
- Trait research: new option "Use uncollected set pieces too". Before, an item with a chosen type and trait was silently left out (and could be deconstructed) when it was a set piece missing in your collection. **It starts on** if you let set items be used and have uncollected pieces deconstructed; otherwise off.
- When a station opens, the chat says why an item with a chosen type and trait is not researched (locked, FCO ItemSaver mark, quality, set ...), once per item and session.
- /ua research names items the game itself refuses, such as retraited ones.

## 3.5.0
- Stolen items: raw materials (ore, rough wood, raw cloth and leather, jewelry dust, raw style materials) have their own line: keep, launder, sell at the fence or destroy. "Crafting materials" is now "Refined materials". Raw materials start with the action you had chosen for both.

## 3.4.0
- Trait research: the quality is now "this quality or above" (e.g. Fine or above, Epic or above) instead of a maximum. When several items fit, the one with the lowest quality is still used first. **Check it after updating:** it starts as "Normal or above", so purple and gold items can be used too; an old "Off" stays off.
- Bought items without a set are researched like any other item. Before, green or better ones could end up only marked.
- Removed the option "Bought items above the limits". Bought set items that are left out (uncollected, or "Never use set items" is on) are still marked and kept; right-click one to use it for research.
- The game no longer alerts "No usable items found" when the add-on starts a research.

## 3.3.2
New:
- **Trait research** has its own settings: keeps one item per trait you still need, never junks or deconstructs it, and marks it with the research icon of FCO ItemSaver. Choose the traits for every weapon type, armor weight, shields, rings and necklaces, plus the armor pieces and a quality limit.
- Research starts at the station once refining and deconstructing are done, or at once when there is nothing to deconstruct. Crafting writs do not hold it back.
- Bought items (merchants and mail) above your limits are marked and kept, and researched only if you choose so. Right-click an item to use it for research or to exclude it.
- **Check marks for known traits** in the backpack, banks, house storage, at merchants and in guild stores. Green: researched. Orange: being researched.
- `/ua research` lists what is kept for research and why the rest is not.

Fixed:
- Companion items can be marked as junk: the game has no junk mark for them, so Ultra Assistant keeps its own, shows them on the Junk tab and sells them.
- Stolen items set to Destroy are destroyed even when they are on the permanent junk list or marked as junk already. This includes stolen junk in your backpack when you log in.
- Switching between guild banks no longer saves the amounts of one guild for the other.
- The fence limit counts single items, not stacks.
- An item that is both a shopping preset and on the shopping list is bought only once.
- Known recipes that you bought or received by mail are no longer marked as junk.
- Food and experience scrolls used at the same time no longer mix up their buffs.
- One blocked item no longer holds up the learning queue.

The old "Research traits automatically" setting moved to Trait research and is taken over.

## 2.9.9
- Reserve withdrawals by the player and Lazy Writ Crafter against automatic deposits only during active crafting quests. The existing pause option still blocks all deposits during writs by default.
- Resume deposits after the last crafting quest ends, including with the bank open. Recheck current quantities and fill only missing amounts. After crafting quests end, excess backpack items can be destroyed only when the item rule and global excess cleanup are both enabled.

## 2.9.8
- Preserve manual withdrawals when a banker does not report the usual interaction or when an automatic deposit of the same item is still being confirmed.
- Keep the withdrawn quantity across visits and protect the exact copy of non-stackable gear. Applies to automatic deposits and excess cleanup.

## 2.9.7
- Use the configured quality rows and destruction limits for newly stolen gear before laundering, including green gear. Eligible pieces are marked as junk before destruction. Sets and traited equipment remain excluded.
- Right-click an eligible stolen piece already in the backpack and choose Ultra Assistant > Mark as junk and destroy to apply the rule to that piece.

## 2.9.6
- Check newly stolen normal gear against the Junk grid and destruction limits before laundering, including manual theft while standing. Turn this off under Stolen items & fence.
- Inspect backpack item facts and the rule result with `/ua junkstatus ID`.

## 2.9.5
- Stolen civilian clothing matching the Junk armor grid now uses the enabled stolen destruction limits or falls back to regular junk destruction limits. This takes priority over general armor actions such as Launder. Disable this under Stolen items & fence.
- Protective armor, jewelry, sets, traited equipment and disguises are excluded from the clothing exception.

## 2.9.4
- Apply stolen-item rules to items added to existing stolen stacks, including manual theft while standing. Automatic theft still requires concealment.
- Destroy applies to the entire stack. Cheap stolen junk uses the total stack value and configured quality limit.

## 2.9.3
- The existing Destroy key now requests destruction of the full stack under the cursor in the open personal bank, subscriber bank and home storage. Quality and lock protections still apply. Equipped items and guild banks are excluded.
- Includes permanent junk support for equipped Soul Shriven starter clothing from 2.9.2.

## 2.9.2
- Add or remove equipped starter clothing such as Soul Shriven pieces from permanent junk. Each piece is opt-in by item ID. Equipped gear stays untouched.
- Listed armor is checked on entering the game and when moved to the backpack, including swaps that do not report a new item.

## 2.9.1
- Automatic theft now waits 60 ms before the first request and 25 ms between requests, down from 200 and 80 ms. Concealment is checked before each request.
- Skip stolen clothing and disguises by default, including civilian fingerless gloves. Quest items, protective armor and jewelry keep their usual rules. Change this under Loot.

## 2.9.0
- Filtered automatic theft defaults to on while crouched and HIDDEN, including the partly open eye. Turn off Allow the partly open eye to require a closed eye.
- Ultra Assistant checks again after 200 ms and between thefts. Losing concealment or closing the loot window cancels pending thefts. Other add-ons and delayed detection can still expose you.
- Native Auto Loot Stolen Items is disabled while using this feature and never re-enabled automatically.

## 2.8.9
- Removed automatic theft and its settings. Auto loot leaves stolen items, quest items marked as stolen and currency containing stolen funds for manual collection, even when hidden.
- Detection warnings remain available. Ultra Assistant no longer changes the game's Auto Loot Stolen Items setting.

## 2.8.8
- Auto-steal is now on by default, including after updating. Open a container while crouched and HIDDEN to take stolen items according to your loot filters. The partly open eye is allowed by default and can be disabled under Loot.
- Detection warnings appear above the reticle. They report the current stealth state and cannot predict the outcome of an attack.
- Ultra Assistant switches off the game's Auto Loot Stolen Items setting while managing theft. Use only one auto-steal add-on at a time.

## 2.8.7
- Right-click menu: *Keep this food's buff up* / *Stop keeping this buff up* is now the first entry of the Ultra
  Assistant submenu, so it stays visible when the menu opens near the bottom of the screen.
- Safety: Crown Store and crown crate items are never marked as junk or destroyed by Ultra Assistant (any rule,
  the permanent list, cheap junk, banking).

## 2.8.6
- Also check backpack excess after loot, store and mailbox closure, full inventory refreshes, combat and revival. Existing protections still apply.

## 2.8.5
- Check backpack excess 100 ms after inventory changes, bank closure or leaving a crafting station. The 15-second scan remains a fallback.
- On first activation, clear old material protection for unlocked deconstruction materials with an enabled positive destruction target already met in the personal bank. Preserve recorded withdrawals. Old saves cannot distinguish untracked withdrawals, purchases or mail from stale protection.

## 2.8.4
- Detect an open personal bank even after a missing or early opening event. Retry a completely failed visit once while the same bank stays open.
- Use /ua bankstatus to see the loaded version, personal bank detection, rules, writ pause, failed transfers and item counts even in silent mode.

## 2.8.3
- Faster banking: count only carried rule items in one pass per bag, check each move every 25 ms and continue merging stacks when storage has no empty slots.
- Bulk deconstruction: inventory updates no longer restart an active excess queue. Pending destruction requests are tracked per item and rechecked after 15 seconds if the stack remains.
- Pause excess removal during combat, death and resurrection. Ignore invalid destruction limits and suppress repeated backpack-full warnings.

## 2.8.2
- Personal bank rules now deposit up to the target even for items previously marked safe from destruction. New bank withdrawals are tracked separately to prevent deposit loops.
- Using the last withdrawn item frees later loot for deposit. Rules saved at an open personal bank take effect immediately. Failed deposit slots no longer block other rules.

## 2.8.1
- Banking rules now account for other deposits made during a visit. An empty amount no longer saves as zero.
- Splitting excess no longer consumes protected withdrawals. The backpack is checked again after the split so a changed limit applies before destruction.

## 2.8.0
- **Destroy above a rule's amount, rebuilt:** the backpack is now watched all the time instead of reacting to single
  inventory messages. A moment after every change, and every 15 seconds, everything above a rule's amount is
  destroyed — however it came (loot, deconstructing, refining, items stacking up). Nothing is done while a bank,
  store, mail or crafting station is open; it happens right after.
- Items you did not loot are kept until they are used: taken out of a bank (by you or Lazy Writ Crafter), bought,
  from the mail or crafted (e.g. for writs). This list is now saved per character, so a /reloadui keeps it.
  Deconstruction and refining results are not kept: they count like loot.

## 2.7.1
- Crafting stations: while a crafting writ is active, or Lazy Writ Crafter (LibLazyCrafting) is crafting, Ultra
  Assistant no longer refines or deconstructs there, so it does not get in the way of the writ add-on. Research still
  works; universal deconstruction always works.

## 2.7.0
- Fixed: a loop with **Lazy Writ Crafter** (and similar add-ons): items it took out of the bank for writs were put
  back by banking rules or categories. Items taken out of a bank — by you or by another add-on — now stay in the
  backpack until they are used (forgotten when you log out).
- New, on by default: **While crafting writs: only take out, never deposit.** While a crafting writ is in your quest
  journal, nothing is deposited (withdrawals and currencies still work); a note in the chat says so.

## 2.6.6
- Banking rules, destroy above the amount: when many stacks have to be split at once (e.g. after deconstructing a
  lot), each split now goes to its own empty backpack slot, so none of them can get in each other's way.

## 2.6.5
- Fixed: trait stones and materials from deconstructing above a banking rule's amount were still not destroyed.
  Ultra Assistant no longer relies on the game's inventory messages during crafting: it counts the backpack when a
  crafting station (also universal deconstruction) opens and again when it closes, and destroys the part gained
  there that is above the amount.

## 2.6.4
- Fixed (again): trait stones and materials from deconstructing above a banking rule's amount were not destroyed.
  The game does not reliably allow moving or destroying items while a crafting station is in use, so what you get
  there is now collected and the part above the amount is destroyed right after you leave the station.

## 2.6.3
- Fixed: banking rules with *Destroy backpack items above this amount* did nothing for items you got at a crafting
  station (trait stones, materials, style materials, runes from deconstructing or refining, also by Ultra Assistant's
  own deconstruction), so the rule had to be saved again each time. These now count like loot. Items you craft
  (e.g. for writs) are still never destroyed.

## 2.6.2
- Fixed: *Destroy cheap junk* only worked for brand-new items marked by the junk rules. Now every junk item in the
  backpack worth at most the chosen gold (whole stack, as the inventory shows it) is destroyed — also permanent junk,
  junk marked by hand or by another add-on, stacks that grew, and junk that was already there (checked after logging
  in and when the setting changes). More valuable junk stays for selling. Never while a store, bank or mail is open;
  locked, protected and quest items are kept.

## 2.6.1
- **Fishing bait:** new banking category (bank / house storage / guild bank) and a junk option to mark all bait as
  junk (off by default). Stolen bait already had its own line in *Stolen items & fence*.

## 2.6.0
- **Faster banking:** after each move the bags are checked every 50 ms and the next move starts as soon as the item
  has left its slot (before: waited for the game's update event plus 100 ms, up to 2 s). A move that does not happen
  within 3 s is skipped and reported.
- **Chat:** every item moved is shown with its icon ("Deposited 20x [item] into Bank.", "Withdrew ... from ..."),
  then "All items have been transferred." at the end (or how many could not be). Bank, house storage, furnishing
  vault and guild banks.

## 2.5.0
- **Stolen Wondrous Nowhere Keys** are laundered at fences (new kind in *Stolen items & fence*, on by default).
  They can only be kept or laundered: never marked as junk, sold or destroyed. The other Nowhere key and the
  Wabbajack stay untouched.

## 2.4.3
- Fixed: items taken out of a bank (by you, or by Lazy Writ Crafter for crafting writs) were destroyed when the total
  was above a rule's amount. Now only what you loot above the amount is destroyed (and everything above it once, when
  you save the rule); no more checks after leaving a bank or logging in.

## 2.4.2
- Banking rules with *Destroy backpack items above this amount*: no more question. Whatever you have above the amount
  is destroyed from your backpack automatically — when you save the rule, whenever you get more, after leaving a bank
  and after logging in. Counted in your backpack, your bank and the rule's storage; nothing is taken out of a bank;
  locked and FCO ItemSaver protected items are kept.

## 2.4.1
- Banking rules: when you save a rule with *Destroy looted items above this amount* and you already have more than
  the amount (e.g. the bank holds it all), you are asked whether to destroy the part in your backpack now. Locked and
  FCO ItemSaver protected items are never destroyed; of a stack only the part above the amount is.

## 2.4.0
- **Every storage place for banking rules** (right-click > Banking rule; the bank stays the default):
  bank, house storage (any chest), **one house storage chest** of your own (shown by its name), the
  **furnishing vault** (furnishings only), and each of your guild banks.
- **Furnishing vault:** rules and the *Furnishings* category (deposit / withdraw). Putting items in needs ESO Plus;
  furnishings from crown crates that can be turned into gems stay out, as in the game.
- Fixed: opening the furnishing vault was handled like a house storage chest.
- Bags with gaps in their slot numbers (guild bank, craft bag, furnishing vault) are read with the game's own iterator.

## 2.3.0
- **Rules window** (`/ua rules` or a key): tabs for banking rules, permanent junk and the shopping list, with the item's
  icon and tooltip. **Edit** a banking rule (place, amount, destroy above it) or a shopping amount, or **remove** any
  entry. `/ua bank`, `/ua junk` and `/ua shop` open their tab; the "Open the list" buttons in the settings too.
- Removed: the old chat lists of rules, permanent junk and shopping (replaced by the window).

## 2.2.2
- Settings: shorter names for the inventory icon options (they were cut off); the full list is in their tooltips.

## 2.2.1
- Fixed: Lua error when loading (Consume.lua:157). The potion quickslots are now read from the quickslot wheel's own slots.

## 2.2.0
Everything Personal Assistant does is now in Ultra Assistant (see [PARITY.md](PARITY.md)), plus more.

- **Junk, rebuilt around a quality × trait grid:** for weapons, armor and jewelry, every quality (normal to legendary)
  has its own choice: *Keep*, *Without trait*, *With trait* or *With or without trait*; plus a maximum value slider.
  Also items the game marks as "sell to a merchant".
- **Quest protections:** Nibbles and Bits, Morsels and Pecks, A Matter of Leisure / Respect / Tributes, The Covetous
  Countess, New Life Festival rare fish. The Wabbajack and Nowhere keys are never touched.
- **Stolen items & fence (own section):** keep / launder / sell / destroy for each of 28 kinds of stolen items; stolen
  weapons, armor and jewelry with their own grid; laundering at fences within the daily limit and your gold; fence
  limits shown; Pirharri the Smuggler optional.
- **Shopping (own section):** soul gems, lockpicks, repair kits, and **any item** with a right-click > *Keep in stock*;
  Alliance Points optional (siege merchants). `/ua shop`.
- **Banking by category:** 32 categories, each with bank deposit / withdraw, house storage deposit / withdraw or guild
  bank deposit (guild of your choice). Stolen items are never deposited, bound items never go to a guild bank; bank and
  backpack are stacked afterwards.
- **Loot:** learn recipes, plans, motifs, style pages, scripts and grimoires automatically; mark known ones as junk
  (not while another character still needs them, with LibCharacterKnowledge); bind uncollected set pieces; fillet
  fish; combine fragments; backpack space warnings; icons in the inventory lists; style page notifications.
- **Crafting stations (new):** research, refine (also from the craft bag), deconstruct with the quality × trait grid,
  leave the station when done.
- **Food, potions & poisons (new):** keep the food / drink and experience scroll buffs up (chosen with a right-click,
  per character); refill empty potion quickslots and reapply poisons after combat.
- **General:** welcome message; travel to your primary house (`/ua home` and a key).
- Fixed: unknown recipes left in a loot window could be left behind by the price filter.
- Settings of 2.0 and 2.1 are taken over (quality limits become grids).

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
