# Pinto, the Girthy Dragon

Pinto is a World of Warcraft: Forever addon for The Girthy Dragons, an EU PVE guild. It's kind of like a Tamagotchi of our mascot Pinto who we all take care of together!
His wellbeing shows through him getting fatter when guildies play together, and his hoard grows with the guild's wealth. Each character gets four quests a week that ask them to play with guildies, and finished quests feed him. There are no leaderboards or personal scores.

<!-- whats-new: tools/build.py release writes this part, from CHANGELOG.md -->
## What's new in 0.1.3

- Trades count now. Pinto missed most of what you gave in a trade, so no Pinto quest with a trade in it ever finished: gifts you made, dishes, potions, materials, recipes, bags. The quests you have this week can still finish: trade again after updating.
- A quest with several parts shows how far each part is, like "traded 2/3 · grouped 0/3". The potion quest shows how many of your party have theirs.
- The X closes Pinto's windows in combat too.
- Quests name guildies around your own level: within 5 levels for playing together, and within 10 when there's something to trade.
- Quest texts say "WoW quest" when they mean the game's own quests.
- Pinto knows the last boss of every dungeon, the nine new ones too, whatever language your game is in.
- The dance and cheering quests now say "outside dungeons": the game hides emotes from Pinto in there.
- Pinto forgot the gear, gold and professions of every character you weren't playing. That left him thinner and his hoard poorer than they should be, and he often couldn't find a crafter to name in a quest. Log in once on each of your characters to bring theirs back.
- Setting up camp counts with the Iron Oven and with either side's Faction Banner. Leather and metal bars you made count as materials. Someone you invited counts when they join while you're in a dungeon. Putting something in the guild bank counts when the bank takes a few seconds.
- Pinto keeps a short record of your last 20 trades, without names, to help fix trade tracking. It stays on your computer and is never shared.
- The reworded quests and the closer levels come with the weekly quests from the next Monday on.

Every release's changes are in [CHANGELOG.md](CHANGELOG.md).
<!-- /whats-new -->

## For anyone checking the code

The addon is plain, readable Lua in `src/PintoTGD/`. The build ships it as is, apart from the version in the `.toc` and two files it writes, `Core/Build.lua` and `Quests/PackData.lua`.

- **Pinto is completely in-game.** Guildies' copies of Pinto share data only through the game's addon messages, on the guild channel and in whispers (`Sync/`).
- **What it records** (`Track/`): who from the guild you group with, dungeon runs and boss kills, trades with guildies that help a quest, the days and rough hours you play, and your characters' levels, gear item levels, professions and gold bracket. It does this ONLY to the ends of feeding Pinto. Pinto does not read the combat log. To find out how the game reports things, it also keeps a short trace of who's where inside dungeons and of your last 20 trades (`Track/Trace.lua`), which stays on your computer and is never shared.
- **Saved data** in `PintoTGD_DB` is compactly encoded (`Data/`). The code itself is left unobfuscated for transparency.
- **Signed updates.** Quest packs and release notices are signed, and addons check them with Ed25519 in plain Lua (`Sync/Crypto.lua`) against the public key in `Core/Build.lua`.
- **Built in the open.** GitHub builds each release's zip from its tagged source (`.github/workflows/release.yml`). Only the signatures come from the maintainer's PC (`tools/signatures.json`), and they check out against the public key in `tools/release.json`.
- **It leaves the game's UI alone.** Pinto draws in its own frames and adds nothing to the game but its `/pinto` command and Escape-to-close entries for its windows. An offline test checks this.

## More

`docs/dev.md` describes the code's rules. `lua tools/sim/run.lua` runs the offline tests against a simulated game client.
