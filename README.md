# CraftQueue

A crafting window for WoW Forever with a queue. Line up different things to
make and craft them one after another, see what you still need to buy, and
find out where to get the recipes you don't know yet.

## Installing

1. Unzip the download. It contains one folder, `CraftQueue`.
2. Move that folder into your WoW Forever AddOns folder, so you end up with
   `World of Warcraft/_forever_/Interface/AddOns/CraftQueue/CraftQueue.toc`.
3. Start the game, or restart it if it's running. Make sure CraftQueue is
   ticked in the AddOns list on the character select screen.

It doesn't need any other addon.

## What it does

- **A queue.** Pick a recipe, choose how many, and add it. Add as many different recipes as you like, then press Craft. When one is done, press Craft next, or the key you've set for it. The queue is saved for each character.
- **What you still need.** The materials the whole queue takes, less what's in your bags, with what they cost and what's waiting in your bank. If you can make a missing material yourself, one click queues it.
- **Every recipe you don't know yet**, and where to get it: trainer, vendor, quest, dungeon, enemy or world drop, with the place on your map. Filter by where they come from, or show only those your skill is high enough for.
- **Costs and profit.** What a recipe's materials cost, what it sells for after the auction house's cut, and what a skill-up costs with it. Sort by profit or by the cheapest skill-ups, or press Best crafts for what pays the most.
- **A recipe route.** Collect the recipes you want to fetch. CraftQueue puts them in order, nearest first, and RestedXP can guide you there, with flights, boats and quests on the way.
- **Search** by recipe or by material.
- **Three looks:** WoW Forever's own style, Modern, and EllesmereUI's if you use it. Click Look at the top of the window.

## Getting started

Open a profession. CraftQueue opens in place of the game's window. To get the game's own window back, click Blizzard's window at the top right, and to return, click the CraftQueue button above it.

Drag the window by its top to move it, and use - and + to change its size. To craft without clicking the button, set a key under Key Bindings > AddOns > CraftQueue.

## Other addons it works with

You don't need any of these. CraftQueue uses them if they're on.

- **Prices** come from AuctionMaster, TradeSkillMaster, Auctionator or Materialist. With more than one, it asks them in that order. With none, it knows what vendors charge for common materials and what they pay for what you make, but no auction house prices.
- **RestedXP** takes your recipe route as a guide.
- **Auctionator** takes the list of what you still need as a shopping list. You can also copy the list for aux or TradeSkillMaster.
- **EllesmereUI** lends its colours and font. With its Blizzard Skins+ on, it draws the window.

Skillet opens a window of its own for the same job. With both on, CraftQueue offers to turn Skillet off.

## Commands

- `/cq` or `/craftqueue`: a short reminder of these
- `/cq reset`: puts the window's place and size back
- `/cq forever`, `/cq modern` or `/cq ellesmere`: changes the look

## Known limits

- The game wants a click or a key press for each recipe in the queue, so it can't run through the whole list by itself. All the copies of one recipe are made on one click.
- Enchanting an item needs you to pick the item each time, so enchants can't be queued. A button opens the recipe in the game's own window. Things an enchanter makes, such as oils, wands and rods, can be queued.
- Materials have to be in your bags. CraftQueue shows what's in your bank, but the game won't craft from it.
- Where recipes come from is in English. For recipes and quests new to WoW Forever the list still has gaps, and some places have no arrow yet.
- A profession you open from someone else's link, or from a guild member, stays in the game's own window.

## For addon authors

Other addons can read what the queue still needs. See [API.md](API.md).

## Licence and thanks

CraftQueue is under the [MIT licence](LICENSE.txt). Where to get each recipe
comes from [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) and
[pfQuest](https://github.com/shagu/pfQuest), both also MIT: see
[LICENSE-DATA.txt](LICENSE-DATA.txt).
