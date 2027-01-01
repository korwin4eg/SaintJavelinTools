# Saint Javelin Tools

## Unreleased

- Recipes: the profession tabs fill the whole width, lined up with the fold button and the list's scroll bar.
- Recipes: the profession scan buttons show again. They follow their place in the window all the time now (before, a button placed while the window was still being built never got a place), and they sit above everything in the window (they were drawn dim, under its background).

## 0.6.18

- Raid check: all nine WoW Forever flasks show in the flask column, the four new Natural flasks (Accuracy, Aggression, Precision, Swiftness) too. A flask is also known by its English buff name, and every flask or elixir seen (by this client or in another player's report) is remembered, so clients in other languages know it as well. Flasks and elixirs from the guild's Alchemy recipes are looked up again when the game had not loaded an item yet.
- Loot rolls: the window opens for raid members as soon as the leader or master looter opens the loot, also on later bosses. The item list goes first in the message queue and is sent again a few times (a message sent while the game held messages back, or one reaching someone still in a fight, was lost), and carries the item being rolled for. A closed window is not reopened by these repeats. "Ще раз" on the same item now starts fresh rolls for everyone.
- Auto-invite: whoever writes the keyword ("+++" by default) to you in a whisper or in guild chat is invited to your party or raid, when you are not in a group or lead or assist it; a full party becomes a raid. Settings: on/off and the keyword.
- The addon window closes in combat again: its secure buttons (scan a profession, ask to join) now sit on a layer of their own that follows the window, so the window itself is no longer protected. Those buttons are hidden while in combat.

## 0.6.17

- Events calendar: the gold frame around today is whole again (its sides could vanish at some UI scales).
- Events: a history — the events of this month and the one before are kept and synced (December's are dropped in February, January's in March); past ones are found by their day in the calendar.
- Loot rolls: the hint in the empty window wraps inside the item list instead of running past the window.
- Raid check: after a ready check everyone who answered "ready" keeps the green tick; before, the game had already cleared the answers when the check ended, so all showed a red cross.

## 0.6.16

- Loot rolls: when the raid leader or the master looter opens a boss's loot, a window with its Epic and better items opens for everyone in the group with the addon (movable, its place is kept). The leader or master looter clicks "Roll": the item is linked in raid chat with a call to roll — main spec /roll (1-100), off spec /roll 99 (1-99). Everyone else gets MS and OS buttons by the item being rolled for. Every copy shows the rolls in two lists, main spec and off spec, highest first; main spec wins over off spec. The window grows to show every roll of a full raid, as far as the screen allows. By the winner the leader or master looter gets a button: give the item (master loot) or announce the winner; a right click on any other roller opens a menu with their name and "Give". After an item is given the next one can be rolled for, and its rolls count anew. A setting turns the window off; /sjt loot opens it.
- Raid check: a window listing everyone in the raid with their flask, elixirs and food buff and how long each has left (red under 5 minutes), with counts and a button to post who is missing a flask or food to the raid chat. The raid leader gets a "Рейд-чек" button at the top of the screen (Shift+drag to move, can be turned off in Settings); anyone can open it with Ctrl+click on the minimap button or /sjt raid. Flasks and elixirs are recognised by their buff, including every Alchemy recipe in the guild catalog; when the game hides another player's buffs, players with the addon report their own.
- Raid check also shows the class buffs that run out: Power Word / Prayer of Fortitude, Divine Spirit, Shadow Protection, Mark / Gift of the Wild, Arcane Intellect / Brilliance and the paladin blessings of Forever — Might, Wisdom and Kings (normal or greater), each in its own column with its time left; a missing buff is red when someone in the raid can cast it, grey when nobody can.
- Raid check: a weapon column shows the oil or stone on the main-hand weapon (all WoW Forever ranks of Mana Oil and Wizard Oil, Shadow and Frost Oil, sharpening stones, weightstones) with its time left — your own from the game, other players' from their addons ("?" when a player has no addon).
- Raid check: "Ready Check" starts the game's ready check and shows each answer next to the name (kept for a minute after it ends); "Pull" 10 / 15 / 30 / 60 starts the pull countdown (the game's own, which boss mods show too).
- Raid check window shows up to 40 players: its height fits the raid (at least 10 rows, as far as the screen allows, the rest scrolls); header icons and cells are centred in their columns.
- Recipes: the "Зілля" and "Фласки" tabs are one "Alchemy" tab now, with groups for Flasks, Elixirs (they were not shown before), Potions, Transmutes and Oils; the freed place holds a new "First Aid" tab.
- Recipes: nothing is decided by a name in the client's language any more, and the search finds Cyrillic names whatever the letter case.

## 0.6.15
- Recipes on game clients in other languages: enchant slots and stats are taken from the recipe's English name, Cooking groups and buff/enchant sizes are worked out by English clients and sent with the recipe, and item groups (Cloth, Leather, Potion, Elixir...) come from the item's class number instead of its translated name. Such clients ask the guild once for what they can't read themselves, so recipes no longer pile up under "Other".

## 0.6.14
- New first tab "Головна" (the window opens on it): the guild emblem, members and who is online, level 60 numbers and the last five members who reached 60, the guild announcement, the next events (click one to open it) and guild polls.
- Guild announcement: the addon's own, seen only by members with the addon; officers write and change it with "Редагувати" on the dashboard. It syncs to everyone.
- Guild polls: officers ask a question with 2 to 5 answers for 1 to 14 days; every member votes once (a second click takes the vote back), sees the counts and, on hover, who chose what. Polls sync across the guild; ended ones stay visible for three days.
- Guild chat tab: "Копіювати нік" in the player menu works again.
- Weekly donation tooltips (the bank button and the line in the roster) now say the donation is voluntary, with a thank-you.
- The donation line at the top of the roster is calm now: no orange highlight, "Цього тижня можна підтримати гільдію внеском"; only the button at the guild bank still glows.
- Events: the guild master chooses which guild ranks may create, edit, delete and announce events — a checkbox per rank in Settings ("Хто може створювати події"). Until he does, it stays as before: the officer ranks. The choice syncs to the whole guild.
- Settings: hints wrap within the left column instead of running under the rank list.

## 0.6.13
- Recipes: no more "SetShown() blocked" in combat — the column with the secure scan buttons is shown or hidden only when that changes, and out of combat.
- Recipes: a profession scan no longer saves another profession's recipes. Right after switching from one profession window to another the game could still report the old profession, so Blacksmithing recipes ended up under Enchanting ("Other"), Alchemy under Tailoring and Cooking, and so on. Each recipe is now checked against its own profession; such old lists are ignored, and recipes saved under the wrong profession are corrected once.
- Recipes: names always come from your own client (English); names saved or sent by clients in another language are dropped, so enchants no longer land in "Other" with a foreign name and sort into their slot again.

## 0.6.12
- Weekly donation button: works once a week, only while this week's donation is not made (it gives what is left of the weekly amount); after that it is greyed out until Monday, and more gold goes through Deposit. No double deposits from fast clicks.
- The button now shows with bag addons that hide or replace the guild bank window (Baganator, EllesmereUI Bags and others): under the window when it is there, otherwise at its own place on the screen (Shift+drag to move it).

## 0.6.11
- Weekly donations to the guild bank: a "Тижневий внесок" button in the guild bank window deposits the weekly amount in one click (it glows while this week's donation is not made); any gold deposited counts. The week starts on Monday. The guild master sets the amount in Settings (default 10 gold); everyone sees it.
- Guild roster: officers and the guild master see a "Внесок" column (paid this week, part of it, or nothing), with a tooltip: this week, the last donation and when, the total, weeks in a row. Everyone sees a highlighted line at the top while their own donation for this week is not made.
- Donations are recorded by the donor's addon and, when an officer opens the guild bank, read from the bank's money log (for deposits made without the addon); they sync across the guild.
- Fixed "attempt to perform string conversion on a secret string value": values the game hides in combat and instances (a member's class, a level, addon messages) are no longer put into text; names and class colours fall back to plain text instead.

## 0.6.10
- Guild roster: "Запросити в групу" stays in the right-click menu for members who are offline, greyed out, so it no longer seems to disappear; it is not shown for yourself.
- Guild chat tab: a right click on a player's name opens the addon's own menu (whisper, invite to group, copy the name) instead of the game's player menu, whose "Copy name" the game forbids when an addon opens it; a left click whispers, Shift+click types the name into the chat.
- Map: guild members' pins no longer make the game block "SetPassThroughButtons" when the world map opens (it happened with a gamepad connected).
- New command /sjt status: shows whether the addon sees you as a guild member, how many messages it sent and received, and what the game answered to the last one, to find out why a member does not sync.

## 0.6.9
- Joining the guild: the request goes to the guild master first when /who shows him online, and only when he is not there (or the whisper does not arrive) to the officers online. Answers from every member asked are collected for a few seconds instead of taking the first one, members refresh the roster before answering, and the result shows how many guild members are online and how many addons answered. Each attempt is logged in the saved variables for troubleshooting.
- Recipes: the Cooking tab groups dishes by the stat of their "Well Fed" buff (Healing Power, Spell Power, Attack Power, Hit, Crit, Mana Regen, Strength, Agility, Intellect, Spirit, Stamina and so on; a buff with several stats is named by all of them), read from the item's Use: text, the biggest buff first within each group. Food without a buff goes under Food, Drink or Food & Drink, anything else under Special.
- Recipes: within each enchant category (Weapon, Boots and so on) enchants are sorted by the stat they give, then the biggest bonus first (from the spell's description), then by name.
- Joining the guild: the game blocks the /who search when an addon sends it, even on a click, so "Хочу вступити до гільдії" is now a secure button that runs it as a macro, like typing /who yourself; the addon reads the answer from the who list or the chat lines. When the game still does not answer, the request goes straight to the guild master.

## 0.6.8
- Events: a player can only sign up in a role their class has (warlocks, mages, rogues and hunters only as DPS; priests and shamans as healer or DPS; warriors as tank or DPS; paladins and druids as anything). The other role buttons are greyed out, the officer menu offers only those roles, and older signups in an impossible role show under DPS.
- Recipes: in recipe details the crafted item's name and every reagent are shown in their item quality colour.
- Recipes: the BiS tab and its class choice are gone (not everybody has FojjiCore; the "BiS для" line in recipe details stays). Eight tabs in two rows instead: Blacksmithing, Leatherworking, Tailoring, Engineering, Енчанти, Зілля, Фласки, Cooking. Profession tabs group recipes into folding categories as in the profession window: Epic and Rare gear first, then gear by slot, then other items by type. Folding is kept per tab, the last tab is remembered.
- Events: descriptions up to 600 bytes (about 300 Ukrainian letters) instead of 100, typed in a box of several lines with a length counter; commas and semicolons are kept. The event message still carries the first 100 bytes for older addons, and the rest follows in extra parts. Event details show two lines of the description, the whole text on hover, and no longer run under the officer buttons.

## 0.6.7
- Recipes: a "Запит" button next to every crafter opens a whisper with a ready request ("Привіт! Можеш скрафтити [item] x5?" or "Привіт! Можеш зробити енчант [enchant] 3 рази?"), using the amount from "Скільки зробити"; it is active only while that player is online.
- "Хочу вступити до гільдії" now writes to the guild master and the officers who are online. The addon finds the guild's online members with /who and asks their addon (hidden whisper) which officers are online; when nobody is, the player is told to try again later.
- A "Discord" button in the title bar next to "Оновити" shows the guild's Discord invite link ready to copy; it is there for players outside the guild too, and the join panel mentions it.
- Recipes: a "Шукати сам предмет" button searches the auction house for the crafted item (an Auctionator shopping list when Auctionator is there). When the item costs less than its reagents, the button is highlighted and a line under the prices says by how much.
- Recipes: reagent lists follow recipe changes. A scan from the profession window now replaces an outdated recipe in the guild book and sends the new one to the guild, and a newer scan wins over an older one. FojjiCore data only fills in recipes nobody has scanned, read from the installed FojjiCore rather than an old stored copy.
- Recipes: prices from Auctionator in the recipe details: the cost of each reagent for the amount needed (vendor prices marked "в."), the reagents in all and what is still to buy, and the crafted item's auction price per piece. The reagent tooltip shows the price per item.
- Recipes: enchants are grouped by category as in the profession window (Weapon, 2H Weapon, Shield, Chest, Bracer, Gloves, Boots, Cloak, Other). Click a category to fold or unfold it, or fold and unfold them all with one button; the folding is kept between sessions, and a search shows every match.
- A player accepted into the guild while already in game gets the guild's events, recipes and specs right away and shows up in the SJ column; before, that needed a relog or the refresh button, because the start-up sync ran while the addon was still off for them.

## 0.6.6
- Recipes: each person is listed once per recipe. When a player comes from several sources, our own scan wins over a manual entry, which wins over the FojjiCore import; the counts in the recipe list follow the same rule.
- Recipes: scanning works in WoW Forever's modern professions window (C_TradeSkillUI). Until now the scan read only the old window API, which returns nothing there, so no scans reached the guild book. Linked, guild and NPC profession views are not stored as your own.
- Map: no more "ADDON_ACTION_BLOCKED ... SetPassThroughButtons()" when the world map opens in combat; guild member pins skip the click pass-through set-up.

## 0.6.5
- Narrow buttons (close "X", "-", "+", "Inv") center their text without side insets, so it is no longer cut to ".." at some window scales.
- Tooltips of roster rows, event signups and recipe crafters open next to the mouse pointer instead of past the right edge of the window.
- Roster: the SJ column shows a small blue badge with yellow "SJ" letters instead of the tiny round emblem (grey when the player is not online with the addon).
- Recipes: a "Сканувати" row with a button for each learned crafting profession; it opens the profession window, updates your recipes in the guild book and closes the window. Learning a new recipe brings a chat notice and highlights the buttons until the next scan.
- Window scale slider ("Масштаб") in the title bar next to "Оновити": 70–150% in 5% steps for all the addon's windows, kept between sessions; mouse wheel steps it, right click resets to 100%, and /sjt reset resets it too.
- Recipes: a one-time chat reminder for each learned crafting profession whose window has not been opened yet, so its recipes reach the guild; the recipes footer lists those professions too.
- Recipes: the empty BiS tab now says that BiS lists start working once FojjiCore (with its FojjiCore_BiS module) is installed; the other tabs work without it.
- Fixed "Blizzard_MapCanvas.lua:309: assertion failed" when guild members are shown on the world map: the pin template no longer sets its own OnEnter/OnLeave scripts, which the map canvas adds itself.

## 0.6.4
- The addon works only for members of the Saint Javelin guild. Everyone else sees a single "join the guild" button that whispers Korwin Dru; data exchange, chat history and reminders are off for them.
- Events: officers get an "Оголошення" button that posts the event name, date and time in guild chat.
- Events: an "Inv" button at the right edge of every signup in the role columns invites that player to the group; tentative, bench and declined signups get "Запросити в групу" in their right-click menu. A full party turns into a raid first when you lead it; offline players and players already in your group cannot be invited.
- Fixed the "Couldn't find inherited node: MapCanvasPinTemplate" warnings at load: the map pin template no longer inherits from a template of the map code, which loads later.

## 0.6.3
- Roster: new SJ column showing who has the addon (bright: online with it now, dim: had it before), with the addon version in the tooltip.
- Copies of the addon announce themselves and their version in the guild addon channel; a notice appears when a guild member has a newer version.
- Guild chat uses one font (Fira Sans, SIL Open Font License) for Latin and Cyrillic, so Ukrainian and English lines look the same.

## 0.6.2
- New emblem: the letters SJ on a blue disc with a yellow rim.
- Removed everything related to the game's own calendar.
- Removed rank changes from the roster menu; ranks are changed in the game's guild window.
