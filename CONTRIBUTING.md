# Contributing

Notes for working on TransmuteReminder. Bug reports and pull requests are welcome.

## Layout

```
TransmuteReminder.toc   addon metadata and load order
Locale.lua              translations (reminder, tooltip, panel, chat); English is the key
Core.lua                saved data, defaults, small helpers, events
Track.lua               cooldown tracking, grouping, item cooldowns, professions, scans
Alerts.lua              alerts, snooze, preview, summaries, deciding what shows
Craft.lua               click-to-craft, recipe picks, reagent checks, right-click menu
Look.lua                choice lists, presets, which icon and font a cooldown uses
Popup.lua               reminder window and its tooltip
Minimap.lua             minimap button, broker text, AddOn Compartment entry
Reagents.lua            reagents across characters, mail to an alt
Panel.lua               optional always-on countdown panel
Worth.lua               what a cooldown is worth (auction addons, through the kit) and who has the materials (Syndicator)
Options.lua             slim Options > AddOns entry that opens the settings window
Settings.lua            the settings window (pages, controls)
Welcome.lua             first-login card (this character's professions, Open buttons)
Guild.lua               guild sync: guildmates' cooldowns through hidden addon messages (off by default)
Commands.lua            the /tmr slash commands
media/icon.tga          in-game icon (addon list, minimap, compartment), 64x64 32-bit TGA
media/ready.tga         optional reminder icon (flask with sparkle)
media/fade.tga          soft fade for the shine
Libs/ForeverKit/                    the shared window kit (settings window, controls). Never edit it here:
                                    change it in setalias/ForeverKit and run its tools/sync-to.sh
Libs/LibStub/                       the library version stub the kit loads through
media/banner.tga                    settings window banner (source: media/banner.png, not packaged)
tests/                  WoW API mock and test suite
tools/forever-api/      Forever API allowlist and lint (dev only, see THIRD_PARTY_NOTICES.md)
```

- **Run the tests:** `lua5.1 tests/run.lua` from the repo root. It loads the addon against a mock of the WoW API.
- **Lint:** `luacheck Locale.lua Locales tools Core.lua Track.lua Alerts.lua Craft.lua Look.lua Popup.lua Minimap.lua Reagents.lua Panel.lua Worth.lua Options.lua Settings.lua Welcome.lua Guild.lua Commands.lua` (config in `.luacheckrc`).
- **Translations:** `lua5.1 tools/check-locales.lua` checks that every `L["..."]` text has a German, French and Spanish line in `Locales/` with the same placeholders. Write new player-facing text as `L["English text"]` and add it to the three files; `--missing deDE` lists what is untranslated.
- **Forever API check:** `node tools/forever-api/api-lint.js .` checks every `C_X.Function` and event name against Forever's API. Functions Forever has but leaves out of its docs go in `tools/forever-api/extra-api.json` with the reason.
- **Kit check:** `tools/check-kit.sh` checks that `Libs/ForeverKit` is an exact copy of the ForeverKit commit named in `Libs/ForeverKit/SOURCE`.
- **CI:** GitHub Actions runs all four on every push and pull request.
- **Local testing in game:** copy the TOC, the `.lua` files and the `media` folder (except `logo.png`, `logo.svg` and `banner.png`) into `World of Warcraft\_forever_\Interface\AddOns\TransmuteReminder\`, then restart the game. After that, changes to existing files only need `/reload`; new files need a restart.

## Releasing

Pushing a version tag runs the tests, then builds the addon with the BigWigs packager and uploads it to CurseForge. `@project-version@` in the TOC is replaced with the tag.

One-time setup:

1. The CurseForge project ID (1822226) is set in `TransmuteReminder.toc` as `## X-Curse-Project-ID`.
2. Add a `CF_API_KEY` secret under the repo's Settings > Secrets and variables > Actions.

Each release:

1. Add a section for the new version at the top of `CHANGELOG.md`.
2. On GitHub, draft a new release with a new tag such as `v1.0.1`, titled `TransmuteReminder v1.0.1`, and publish it. Creating the tag starts the workflow. Pushing a tag from the command line works too.
3. Check the Release run's log for the CurseForge upload.

## Commit authorship

Every commit is authored and committed as Sandy Lee, with the GitHub noreply email that the existing commits in this repository use (`git log -1 --format='%an <%ae>'`). Set it before committing:

```
git config user.name "Sandy Lee"
git config user.email "$(git log -1 --format=%ae)"
```

Claude never appears as a commit author or committer. When Claude helped, it is credited only with a trailer at the end of the commit message:

```
Co-Authored-By: Claude <noreply@anthropic.com>
```
