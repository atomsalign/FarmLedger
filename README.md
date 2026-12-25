# FarmLedger

FarmLedger shows what a farming session earns you in gold per hour, after repairs. Built for the 1.12.1 client.

![FarmLedger display and tooltip](images/farmledger.png)

## What it does

- Starts on your first fight inside an instance, or when you click the dot.
- Counts looted coins, party coin shares and items.
- Subtracts repair costs and shows them.
- Pauses on flight paths, while AFK and in cities.
- Stops after 10 minutes without loot, or 5 minutes after you leave the instance.
- Tracks your 5 instances per hour and warns you at 4.
- Keeps your last 30 sessions with item lists, and your best gold per hour per location.

## The display

- Green dot: farming. Yellow: paused. Grey: stopped.
- Click the dot to start or stop.
- Hover for the full breakdown and top items.
- Right-click for the menu.
- Drag to move.

## Item values

FarmLedger values items low on purpose. Your number stays honest.

- Gear counts at vendor price. Epics too.
- Other items count at the AH price from 20g and up. FarmLedger takes the lower of the aux Today and Value prices.
- Items on your sell list always count at the AH price. Major Healing Potions, Major Mana Potions and Traveler's Backpacks start on the list.
- Items without a vendor price get counted, not valued. Examples: Righteous Orbs and Scourgestones.
- Herbs get listed, not valued. You keep most of them for alchemy.
- Quest items get ignored.
- Drops worth 50g or more raise an alert.

AH prices come from aux. Vendor prices come from ShaguTweaks, aux or pfUI.

## Commands

| Command | What it does |
|---|---|
| `/fl` | Start or stop |
| `/fl help` | List all commands |
| `/fl report <party\|guild\|say>` | Post the report |
| `/fl report whisper <name>` | Whisper the report to a player |
| `/fl copy` | Open the report, ready for Ctrl+C |
| `/fl history` | Recent sessions and best locations |
| `/fl log` | Item list of the last session. `/fl log 3` shows the third most recent |
| `/fl sell <item link>` | Add an item to the sell list, or remove it |
| `/fl threshold <gold>` | AH price an item needs to count at AH price, default 20 |
| `/fl alert <gold>` | Drop alert, default 50 |
| `/fl sound` | Alert sound on or off |
| `/fl show`, `hide`, `lock`, `unlock` or `reset` | The display |
| `/fl debug` | Log every counted value and gold change. `/fl debug show` opens the log |

## Good to know

- `/farm` works too, unless another addon already uses it. FarmLedger tells you at login when it does.
- Set keys for start/stop and copy under Key Bindings, FarmLedger.

## 1.14.2 support is experimental

The addon loads on the 1.14.2 client. The author has not tested it in game there yet, so expect bugs. Type `/console scriptErrors 1` to show errors. Report them on GitHub or Discord with the error text or a screenshot.
