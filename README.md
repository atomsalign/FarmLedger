# FarmLedger

A farming tracker for the 1.12.1 client. It shows what a farming session earns you, after repairs, in gold per hour.

![FarmLedger display and tooltip](images/farmledger.png)

The small display at the top left stays on screen. Hover it for the full breakdown.

## 1.14.2 support is experimental

This addon now loads on the 1.14.2 client. The author has not tested it in game on that client yet. Expect bugs. Report them on GitHub or Discord, with the error text or a screenshot. Type `/console scriptErrors 1` to show errors.

## What it does

- Starts on your first fight inside an instance, or when you click the dot.
- Counts looted coins and items. Party coin shares count too.
- Subtracts repair costs and shows them.
- Pauses on flight paths, while AFK, and in cities.
- Stops after 10 minutes without loot, or 5 minutes after you leave the instance.
- Counts instance runs and tracks your 5 instances per hour. It warns you at 4.
- Keeps the last 30 sessions with their item lists, and your best gold per hour per location.

## Item values

FarmLedger values items low on purpose. Your number stays honest.

- Gear counts at vendor price. Epics too.
- Other items count at the AH price once it reaches 20g. FarmLedger takes the lower of the aux Today and Value prices.
- Items on your sell list always count at the AH price. Major Healing Potions, Major Mana Potions and Traveler's Backpacks start on the list.
- Items without a vendor price get counted, not valued. Righteous Orbs and Scourgestones land here.
- Herbs get listed, not valued. You keep most of them for alchemy, and both vendor and AH price misstate them.
- Quest items get ignored.

Drops worth 50g or more raise an alert.

Vendor prices come from ShaguTweaks, aux or pfUI data. AH prices come from aux.

## The display

- Green dot: farming. Yellow: paused. Grey: stopped.
- Click the dot to start or stop.
- Hover for the full breakdown and top items.
- Right-click for the menu.
- Drag to move.

## Commands

/farm works too, unless another addon already uses it. FarmLedger tells you at login when it does.

- /fl: start or stop
- /fl report party, guild, say or whisper name: post the report
- /fl copy: opens the report, ready for Ctrl+C
- /fl help: every command
- /fl history: recent sessions and best locations
- /fl log: item list of the last session. /fl log 3 shows the third most recent.
- /fl sell item link: add or remove an item from the sell list
- /fl threshold gold: change the 20g AH threshold
- /fl alert gold: change the 50g alert
- /fl sound: alert sound on or off
- /fl show, hide, lock, unlock, reset: the display

/fl debug turns on a debug log. It records every value FarmLedger counts, every vendor sale and every gold change. /fl debug show opens the log with a summary of where your real gold and the counted net differ.

Key bindings for start/stop and copy sit under FarmLedger in the key bindings menu.
