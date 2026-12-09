# TransmuteReminder

A WoW: Forever addon that pops up a "Check transmutes" reminder when a transmute or other profession cooldown is ready, on whichever character you are playing. Click it to open the recipe, Shift-click to craft.

## Features

- **Reminder only when ready.** A small frame appears when a cooldown ends and lists what is ready.
- **Knows which transmutes share a cooldown.** On Forever the Arcanite group (Arcanite and the elemental transmutes) is one timer, while Iron to Gold and Mithril to Truesilver each have their own. Each gets its own reminder.
- **Works for cooldowns started before install.** Open each profession window once (Alchemy, Tailoring) and the addon reads every cooldown from the game.
- **Every profession with cooldowns.** Alchemy transmutes, Tailoring cloth like Mooncloth, and the Leatherworking Salt Shaker (read from your bags, no window needed). The Timers page lists this character's professions, when each window was last read, and an Open button for any it still needs.
- **Alts.** Cooldowns are saved account-wide, so any character, even one without Alchemy, reminds you when an alchemist alt has something ready. Dismiss a reminder once and it's gone on every character.
- **Click to open, Shift-click to craft.** When a cooldown is ready the reminder shows what it will craft, with the result item's icon. Left-click opens your profession window with that recipe selected. Shift-left-click crafts it; if the window is closed, the first Shift-click opens it and the second crafts, then the window closes again.
- **Pick your transmute.** Shift-right-click to choose which recipe to craft for each cooldown, for example Arcanite or Earth to Water. Your choice is remembered. The menu also has Snooze, Snooze 1 hour, Dismiss, Stop reminding about a cooldown, and Open profession.
- **Reagent check.** If you're short on reagents the reminder turns red and lists what's missing, so you don't waste a click.
- **Shortcuts.** Right-click snoozes (20 minutes by default), middle-click or Ctrl-click dismisses. Hover to see what each click does. Drag to move.
- **Customizable.** Style presets (Arcane, Classic Gold, Minimal, Glass), reminder text, font, text size, outline and shadow, colors, flat or classic frame, icon size, position and zoom, pulse, glow, shine or bounce animations, dim when idle, compact layout and grow direction.
- **Alerts.** Optional sound (a built-in one, any game sound file ID or your own file), repeat reminder, snooze length and chat message. The sound plays once per cooldown, not again after a reload.
- **Optional extras.** A heads-up before a cooldown is ready, a summary line at login, an always-on notification panel, and broker text like "2 ready, next 3h 10m" for Titan Panel or ElvUI. The ones that add messages or panels are off until you turn them on.
- **Reagents across characters.** Each character remembers its reagents, so the settings show who is short and who has spares, with a Mail button at the mailbox.
- **Dedicated Study.** The 23 hour legacy perk is tracked like any other cooldown.
- **Other long cooldowns.** The Snowmaster 9000, Mage's Study and any spell or bag item with a cooldown of 20 hours or more, picked up when you use it.
- **Your own cooldowns.** Add any spell or item ID on the Timers page; several IDs can share one timer.
- **Guild sync.** Optional: see which guildmates running the addon have a transmute or Mooncloth ready. Off until you turn it on.
- **Tidy.** Ignore cooldowns by name, forget characters you deleted, and recipes from dropped professions clean themselves up.
- **Translations.** The reminder, tooltip and chat lines in German, French, Spanish, Portuguese and Russian.
- **Stays out of the way.** Never reads or shows anything in combat. Optional hiding in instances or groups.
- **Choose what to track.** The Timers page in the settings lists every cooldown with a checkbox to turn it off, for example Iron to Gold if you only care about Arcanite. Click a cooldown's icon there to give it its own.
- Minimap button (works with minimap button collectors like Naowh and ElvUI) and AddOn Compartment entry: left-click scans the open profession window and lists your timers, right-click opens the settings window (with a Test button to preview the reminder). A setting swaps the two.

## Getting started

1. Install the addon and log in.
2. Open each profession window with cooldowns (Alchemy, Tailoring) once on each character. This records the current cooldowns. The Timers page in the settings shows which ones are still unread.
3. Play as normal on any character. The reminder appears when a cooldown ends, whichever character you're on.

Settings have their own window: right-click the minimap button or type `/tmr options`.

## Commands

| Command | What it does |
| --- | --- |
| `/tmr` | Show every tracked cooldown, including your other characters |
| `/tmr options` | Open the settings window |
| `/tmr test` | Preview the reminder for 10 seconds |
| `/tmr scan` | Scan the open profession window and list each cooldown recipe with its time left |
| `/tmr summary` | One line: what is ready and what is next, on every character |
| `/tmr whatsnext` | Show the next cooldown to finish (your alts' if this character has none) |
| `/tmr alts` | List cooldowns on your other characters |
| `/tmr guild` | List your guildmates' cooldowns (with guild sync on) |
| `/tmr forget <name>` | Remove a character you no longer play |
| `/tmr clear` | Clear this character's stored cooldowns |
| `/tmr reset` | Reset the reminder position |
| `/tmr lock`, `/tmr unlock` | Lock or unlock dragging |
| `/tmr minimap` | Show or hide the minimap button |
| `/tmr message <text>` | Set the reminder text, or `/tmr message default` |
| `/tmr scale <n>` | Set the size from 0.5 to 3, or `/tmr scale default` |
| `/tmr hours <n>` | Set the manual cooldown, used when the game reports none |
| `/tmr debug [on\|off]` | Diagnostic info; `on` also prints recipe IDs and raw values |

## FAQ

**Do I need the addon installed when I cast the transmute?**
No. Open that profession's window and it picks up any cooldown already running.

**Why does Arcanite show as one reminder when I know several transmutes?**
On Forever many transmutes share one cooldown. The addon groups them so you get one reminder per timer, not one per recipe.

**Will I get reminders on characters that aren't alchemists?**
Yes. Cooldowns are shared across your account, so any character shows the reminder when an alchemist alt is ready. You can turn this off on the Notifications page of the settings.

**Why does the first Shift-click open my profession window?**
WoW only lets addons craft while that profession's window is open. The first Shift-click opens it to the right recipe, the second crafts, and the addon closes the window afterwards. If the window is already open, one Shift-click crafts.

**Will viewing a guildmate's profession mess up my timers?**
No. Other players' professions are never read.

**What is the manual cooldown setting?**
A backup for the rare case the game doesn't report a cooldown. You shouldn't need to change it.

**Found a bug or have an idea?**
Open an issue on [GitHub](https://github.com/setalias/TransmuteReminder/issues).

## License

MIT. See [LICENSE](LICENSE).
