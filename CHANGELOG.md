# Changelog

## Unreleased

### Changed
- Settings: the open page's icon in the menu is as bright as its name.
- Settings: the menu lists pages only. The sections of the open page are no longer repeated under its name.

## 2.9.0

### Changed
- The settings menu has a new layout, with page icons and each section in a box.
- Timers: your cooldowns are now at the top of the page.
- Look: pick the reminder's icon by clicking its picture.

### Fixed
- Menu rows no longer flicker under the mouse.

## 2.8.4

### Changed
- The reminder's animation (shine sweep, pulse, glow or bounce) stops once you click to transmute or craft, and stays off while it casts. It comes back if you cancel or close the profession window.

## 2.8.3

### Fixed
- Dropping a profession now clears its timers within a few seconds, so your other characters stop getting reminders for it. Before, they stayed until that character opened another profession window. Timers left over from a profession you dropped earlier are cleared too.

## 2.8.2

### Added
- What a cooldown is worth now shows without hovering: under each cooldown's name in the settings (Timers > Your cooldowns), after each recipe when you scan a profession window, and after each timer that /tmr lists in chat. It needs an auction addon, as before.

## 2.8.1

### Added
- What a cooldown is worth now also works with Auctioneer, TradeSkillMaster, auxForever and Auction House DataBase (AHDB), not only Auctionator. If you have more than one, Auctionator is asked first and the others fill in prices it doesn't have.

## 2.8.0

### Added
- What a cooldown is worth, if you use Auctionator: hover the reminder, the countdown panel or a cooldown's name in the settings. It takes the last scanned price after the auction house's 5% cut and subtracts the materials. If another transmute on the same cooldown makes more, it says which. The Shift-right-click recipe menu shows the profit of each.
- Who has the materials: the same tooltips list which of your characters have each one. With Syndicator that includes bank and mail, and characters TransmuteReminder hasn't seen.
- Choose how characters are named: first name, last name, or both (the default). Settings > Characters > Character names.

### Fixed
- Two characters with the same first name no longer share one record. Each now has its own cooldowns and its own line under Saved characters. Cooldowns saved earlier move over by themselves when you log in on the character with that profession.
- The Mail button for missing reagents now fills in the first and last name, which the mailbox needs.
- Reset page in the settings no longer gives an error.

## 2.7.0

### Changed
- The settings menu and windows have a new look, in the style of the game's own: metal frame, worn brown panels, red buttons, and your other addons from this family as tabs down the right side. Prefer the old look? Click Menu look at the bottom of any settings page. It changes all of them at once.
- Left click on the minimap button now opens the settings menu, and right click scans and lists your timers. To turn that around: Settings > Clicks and more > Swap the minimap button's clicks.

## 2.6.5

### Fixed
- More cooldowns that are already ready the first time they are seen now remind you, like Mooncloth in 2.6.4: the shared Arcanite transmute timer, a leatherworker's Salt Shaker, and cooldowns you added yourself.
- Opening a profession window no longer drops the timers of cooldowns you added yourself.

## 2.6.4

### Fixed
- Mooncloth now reminds you even if it was already ready the first time you opened Tailoring. Before, only a Mooncloth that was on cooldown was noticed, so a ready one stayed silent until you had made one. Open your Tailoring window once and the reminder appears.

## 2.6.3

### Fixed
- The other addons' icons at the foot of the settings menu no longer run past its edge when you have many of them: they wrap into rows, with the version on its own line.

## 2.6.2

### Fixed
- The addon switcher at the bottom of the settings window shows PermaPet as "PET" again, so it no longer looks like PanicProtocol's "PP".

## 2.6.1

### Fixed
- The reminder no longer names the same cooldown twice ("Check Mooncloth, Also ready: Mooncloth"). This happened when Mooncloth (or another long cooldown) was used before its profession window was opened once. The extra copy is cleaned up on its own.
- An alt's reminder that already names the cooldown in its title now just says whose it is.
- Guild cooldowns no longer list the same cooldown twice for one player.
- "1 recipes", "1 cooldowns" and "seen 1 days ago" now read correctly.

## 2.6.0

### Changed
- Settings window: the header now runs across the whole window with the banner at its left, each page's title sits over its settings, and the open page and the checkboxes are gold.
- The other addons in the family (BagsNasty, PackYerBags, FullSend, GoFish, PermanentPet, PanicProtocol) now share this window's look and colors.

## 2.5.4

- While a transmute or craft casts, the reminder's title says what is being made ("Transmuting: Gold Bar", "Crafting: Refined Deeprock Salt") instead of "Check transmutes". This works however you start it: from the reminder, the profession window or a bag item like the Salt Shaker.
- After the first click opens the recipe, the reminder's title says "Click again to transmute" (or "Click again to craft"), with what it makes in gold underneath.
- New command: /tmr show brings back reminders you dismissed or snoozed.

## 2.5.3

- Fixed: after a transmute, a cooldown could show as about 50 days away (for example "Arcanite ready in 50d 0h") when it really had hours left. The game sometimes reports a cooldown's start time wrapped around, and TransmuteReminder now corrects it.
- The addon no longer prints chat lines on its own. Starting a transmute no longer prints "next ... ready in", and clicking a reminder you lack reagents for no longer repeats "missing reagents" in chat: the reminder already shows what is missing in red. Chat only answers commands you type, like /tmr scan.

## 2.5.2

- New icon: painted art (a flask and an hourglass) replaces the lettered badge on the minimap button, in the AddOns list and in the settings menu.

## 2.5.1

- A thin gold bar along the bottom of the reminder fills while a transmute or craft you started from it is casting, so you can see it has begun.
- New icon: a dark round badge with the addon's initials in gold (BN, PYB, PP, TR). It is the minimap button, the AddOns list and compartment icon, and the button for each addon at the foot of the settings menu, so you can tell them apart without hovering.

## 2.5.0

- Settings: a search box finds any setting on any page, a long page lists its sections in the menu, and the scroll thumb can be dragged. Your other Forever addons' settings are one click away at the foot of the menu.
- Settings: "Reset page" at the bottom of the window puts the settings on the open page back to their defaults. The button then reads "Undo" until you leave the page.
- Guild sync double-checks what other players' addons send: broken names, impossible times and endless lists are dropped, and names are cleaned before they are shown.
- Now in German, French and Spanish. Every reminder, tooltip, chat line and settings page follows your game language. English stays the fallback.
- Fixed: while a craft you started from the reminder is casting, the reminder says "Transmuting: Gold Bar". It used to go back to "Click to transmute".
- License: from this version on, the addon is all rights reserved. Earlier versions keep their MIT license.

## 2.4.2

- Left-click now crafts, no Shift needed. The first click opens the profession to the recipe and the reminder turns gold: "Click again to start the transmute". The second click crafts. One click when the window is already open. The game only lets addons craft while the window is open, so two clicks is as short as it gets.

## 2.4.1

- Guild sync, off by default: guildmates who run TransmuteReminder see each other's cooldowns on the Characters page and with /tmr guild. Small hidden messages, never sent in combat or instances. Guildmates' cooldowns never pop the reminder.
- Snoozing a reminder for another character's cooldown keeps it quiet on all your other characters, and brings it back when you log into the character that can craft it. Snoozing your own cooldown is still timed, and only on that character.
- Your own cooldowns: add spell or item IDs on the Timers page. Several IDs separated by commas share one timer.
- More cooldowns: Mage's Study, the Snowmaster 9000 and any spell or bag item with a cooldown of 20 hours or more, picked up the first time you use it. Timers > Other long cooldowns turns it off.
- Custom sound: pick "Custom sound" and type a game sound file ID or the path of your own .ogg or .mp3 file (Notifications > Sound).
- Shift-click tries to craft right away even when the profession window was closed. If the game isn't ready yet, a second shift-click still crafts.
- Removed the snooze and close buttons that faded in above the reminder. Right-click still snoozes and middle-click dismisses.
- Timers page: "What to track" is now at the top, with Track Dedicated Study first.
- A small "what's new" card shows once per account after an update with news. /tmr notes shows it again.

## 2.4.0

- Fixed: the reminder's border keeps your Border color. It used to turn green or red whenever a recipe was picked, so the setting looked broken. The colored line under the title still says what a click crafts or what is missing.
- Fixed: the tooltip now says what a left-click really does. For the Salt Shaker, Dedicated Study and alts' cooldowns it says dismiss instead of promising to open a recipe.
- Small snooze and close buttons fade in above the reminder while the mouse is over it (Clicks and more > Buttons on hover).
- First login shows a small card with this character's professions and an Open button for each, instead of chat lines. /tmr welcome shows it again.
- Ready cooldowns on the notification panel can be clicked: click opens the recipe, Shift-click crafts, same as the reminder.
- Look page: the preview sits in a strip at the top of the page instead of over the settings. "Show in place" puts it where the reminder really appears.
- Minimap button: left-click now scans the open profession window and lists your timers; right-click opens the settings. To get the old clicks back, tick "Swap the minimap button's clicks" under Clicks and more.
- Settings regrouped: what to track is on Timers, alt options are on Characters, snooze length is with the clicks.
- Options that depend on another one grey out their whole row, on every kind of control.

## 2.3.1

- Left-click the reminder to open your profession window with the recipe selected; Shift-left-click crafts. Left-click no longer crafts by accident, and the reminder stays up after opening so you can craft from it.
- Fixed: a cooldown named in the title (like "Check Mooncloth") was also listed again under it.

## 2.3.0

- A snooze lasts through a reload or relog instead of the reminder popping straight back up.
- Your own reminder text from the Look page now replaces every title, not just "Check transmutes". Leave it empty for automatic titles like "Check Mooncloth".
- Give any cooldown its own reminder text: click its name on the Timers page, type, and press Enter. Empty goes back to the default.
- Tidier settings: Alerts is now Notifications and holds the old Panel page as a "Notification panel" section (five pages instead of six). All chat messages are grouped together, Look has fewer sections (presets with preview, layout with position), and the Timers page drops the What's next button (/tmr whatsnext still works).
- Options that depend on another (like Include alts under the panel) unlock as soon as you tick it, instead of after reopening the page, and their labels dim while locked.
- Each row on the Timers page has a small Test button that shows the reminder for just that cooldown, with its icon and text.

## 2.2.0

- Every profession with cooldowns is supported, not just Alchemy. The Timers page lists this character's professions (Alchemy, Tailoring, Leatherworking), when each window was last read, and an Open button for any that hasn't been read yet.
- The scan button names the window that is open ("Scan Tailoring window"), and works for any profession.
- Leatherworking shows that the Salt Shaker is read from your bags, so there's no window to open.
- Hints and messages say which windows to open instead of always "Alchemy".
- A profession window opens on top of the settings window instead of behind it.

## 2.1.2

- Settings banner shows more clearly: its background starts at 70% on the left.

## 2.1.1

- The reminder and the countdown panel show on top of the settings window while it is open (Test, Center, Reset), instead of behind it.

## 2.1.0

- Transmutes show a new leaning vial with a clear background, so it looks clean on any frame color. Other cooldowns keep the game's icon.
- Five painted icons to pick from under Look > Icon: flask, cloth, salt shaker, book and hourglass.
- Look > Icon shows each icon's picture next to its name.
- Give any cooldown its own icon: click its icon on the Timers page and pick one, or "Result item" for the icon of what it makes. "Use default" goes back to the Look page setting. Shows on the reminder, the countdown panel and the Timers page.
- Every choice list on the Look page, and the alert sound, has < and > buttons to step through the options one click at a time and see (or hear) each straight away.
- "Zoom in" only crops the game's own icons.

## 2.0.1

- Settings window: new hourglass banner at the top of the left column, the page title in the header on the right, and smaller, tidier text.

## 2.0.0

- New settings window with its own look: Timers, Alerts, Look, Panel, Characters, and Clicks and more pages, clean checkboxes, sliders with value boxes and dropdowns. Drag it by the header (it fades into the game on the left) and resize it from the corner; it remembers where you left it. Escape closes it. New TransmuteReminder wordmark in the header.
- The Timers page lists every cooldown on every character with time left, and a checkbox to turn each one's reminders on or off.
- The Look page keeps the reminder on screen while you change it, and can preview several cooldowns or alts at once.
- Style presets: Arcane, Classic Gold, Minimal and Glass, one click each.
- New look options: text size, outline and shadow; flat or classic frame with background and border colors; icon size, position (left, right, above) and zoom; Shine sweep and Bounce animations, animation speed and "stop animating after"; dim when idle; compact layout with details on hover; grow up or down; snap to grid and a Center button.
- Left-click the minimap button, use /tmr options or the AddOn Compartment to open it. Options > AddOns has a button that opens it too.
- Shift-right-click menu: Snooze 1 hour, and "Stop reminding about" each cooldown that's showing.
- Heads-up before ready (15 minutes to 2 hours) and a summary at login, both off by default.
- Always-on countdown panel, off by default (Panel page). Broker bars show "2 ready, next 3h 10m".
- Characters page: who is short of reagents and who has spares, with a Mail button at the mailbox; saved characters with when each was last seen, a Forget button, and optional forgetting after 90 days; cleanup for recipes of dropped professions (also automatic when you open a profession).
- The reminder is dimmer and still when only alts are ready.
- Tracks Dedicated Study (23 hours) the first time you use it.
- Ignore cooldowns by name (Alerts page).
- The reminder, tooltip, panel and chat lines are translated into German, French, Spanish, Portuguese and Russian.
- /tmr summary prints what's ready and what's next.
- The minimap button works with minimap button collectors and broker bars (Naowh, ElvUI, Titan Panel and others) when one is installed.

## 1.1.1

- The reminder tooltip no longer lists the transmutes you know.
- The reminder stays compact with many alts or cooldowns: alts show a count each (for example "Rated (2)"), and long lists end with "and N more". Hover for the full list.

## 1.0.1

- Click to craft: left-click the reminder to craft. If the profession window is closed, the first click opens it to the recipe and the second crafts, then the window closes again.
- Shift-right-click menu to choose which recipe each cooldown crafts (for example Arcanite or Earth to Water), with result item icons. Your choice is remembered per character.
- The reminder turns green and shows the result item when a click will craft, or red with the missing reagents.
- Right-click snoozes, now for 20 minutes by default. The menu also has Snooze, Dismiss and Open profession. Middle-click or Ctrl-click dismisses.
- Hovering over the reminder lists what each click does.
- Right-click the minimap button or AddOn Compartment entry to list your timers in chat. Preview the reminder from the options with Show reminder.
- New option to turn click-to-craft off and keep the old open-the-recipe behavior.
- Dismissing a reminder now dismisses it on every character, not just the one you're on.
- The alert sound plays once per cooldown. It no longer plays again after a /reload or on another character.
- Salt Shaker cooldowns are tracked while the Salt Shaker is in your bags.
- New TransmuteReminder icon in the addon list, minimap button and AddOn Compartment. It and a flask-with-sparkle icon are also choices for the reminder icon.
- A short welcome message on first install explains how to start.
- Recipe scanning has a backup way to list recipes, in case the game's usual one is missing.

## 0.1.0

First release for WoW: Forever.

- Shows a reminder when a transmute or other profession cooldown is ready. No countdown bars.
- Groups recipes that share a cooldown, so the Arcanite group, Iron to Gold and Mithril to Truesilver each get their own reminder.
- Reads cooldowns from the Alchemy window, including ones started before install, and re-reads them after each cast.
- Uses the last cooldown length seen when the game reports none, then a manual setting (default 36 hours).
- Never scans someone else's profession (link or guild crafter).
- Saves cooldowns account-wide, so any character, including ones without Alchemy, reminds you when an alt's cooldown is ready.
- Left-click opens the recipe, right-click snoozes, middle-click dismisses.
- Options panel: reminder text, color, font, size, icon, background, border, animation, sound, repeat, snooze, chat message, hiding in combat, instances or groups, and a checklist of cooldowns to track.
- Minimap button and AddOn Compartment entry.
- `/tmr whatsnext` shows the next cooldown to finish, falling back to your alts on characters with none.
- Commands: `/tmr`, `options`, `test`, `scan`, `whatsnext`, `alts`, `forget`, `clear`, `reset`, `lock`, `unlock`, `minimap`, `message`, `scale`, `hours`, `debug`.
