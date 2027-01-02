# CraftQueue

A crafting window for WoW Forever that lets you queue up different recipes and
craft them one after another. It also shows what you still need to buy, and
where to get the recipes you haven't learned.

## Installing

1. Unzip the download. It contains one folder, `CraftQueue`.
2. Move that folder into your WoW Forever AddOns folder, so you end up with
   `World of Warcraft/_forever_/Interface/AddOns/CraftQueue/CraftQueue.toc`.
3. Start the game, or restart it if it's running. Check that CraftQueue is
   ticked in the AddOns list on the character select screen.

## What it does

CraftQueue opens in place of the game's profession window. Pick a recipe, choose how many you want and add it to the queue, then add as many other recipes as you like and press Craft. When one is finished, press Craft next or the key you've set for it. Each character has its own queue, and it's still there after you log out.

The window also lists the materials you're short of, with what they cost and how many are sitting in your bank. If you can make one of them yourself, press Queue it to add it.

You can also browse the recipes you haven't learned. Nearly all of them say where they come from, whether that's a trainer, a vendor, a quest or something that drops them, and most have a place you can mark on your map. You can filter them by source, or hide the ones your skill is too low for.

Add the recipes you want to your route and CraftQueue sorts them so the nearest comes first. If you have RestedXP, it can take the route as a guide with an arrow, including the flights, boats and quests on the way.

With a price addon on, recipes show what their materials cost and what you'd make on them after the auction house's cut. You can sort by profit or by the cheapest skill-ups. Best crafts shows what pays the most.

The search box finds recipes by name or by material. Click Look at the top of the window to switch between WoW Forever's own style, Modern and EllesmereUI's colours.

## Getting started

Open a profession and CraftQueue comes up. If you want the game's own window, click Blizzard's window at the top right. A CraftQueue button above it brings you back.

Click Link in chat, beside the profession's name, to link the recipe you've picked or the whole profession. If the chat box isn't open, press Enter and the link goes in.

On Forever the link to a whole profession often doesn't open for other players, so a single recipe is the safer one to send. The whole-profession link holds no recipes: the game has to fetch them when someone clicks it, and often doesn't. That happens without addons as well.

Drag the top of the window to move it, and use - and + to change its size. If you'd rather press a key than click Craft, set one under Key Bindings > AddOns > CraftQueue.

## Other addons

CraftQueue works without any other addon, and uses these if you have them:

- AuctionMaster, TradeSkillMaster, Auctionator or Materialist for prices. If you have more than one, it asks them in that order. Without any of them it still knows what vendors charge for common materials and what they pay for what you make, but it has no auction house prices.
- RestedXP for following your recipe route.
- Auctionator, aux or TradeSkillMaster for shopping. Auctionator gets your shopping list by itself when you open the auction house. For the other two, click Shopping list above what you still need and paste the text into their search box. You can copy the list as plain text there too.
- EllesmereUI for its colours and font. If its Blizzard Skins+ is on, it draws the window too.

Skillet replaces the same window, so only one of them should be on. If you have both, CraftQueue offers to turn Skillet off.

## Commands

- `/cq` or `/craftqueue` prints a short reminder of the commands
- `/cq reset` puts the window back to its first place and size
- `/cq forever`, `/cq modern` or `/cq ellesmere` changes the look

## Known limits

- The game wants a click or a key press for each recipe in the queue, so CraftQueue can't run through the whole list by itself. One click does make every copy of the same recipe.
- You have to pick the item each time you enchant something, so enchants can't be queued. Click Enchant an item and choose from the list of what you're wearing and carrying. To enchant someone else's, have them put it in the bottom slot of the trade window first. Oils, wands, rods and other things an enchanter makes can be queued.
- Your materials have to be in your bags. CraftQueue shows what's in your bank, but the game won't craft from it.
- The places recipes come from are in English only.
- The list has gaps for recipes and quests that are new to WoW Forever, and about 20 recipes have no arrow. Most of those are random world drops or belong to the other faction.
- If you open a profession from someone's link or from a guild member, it stays in the game's own window.

## For addon authors

Other addons can read what the queue still needs. See [API.md](API.md).

## Licence and credits

CraftQueue is under the [MIT licence](LICENSE.txt). The list of where recipes
come from is built from [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings)
and [pfQuest](https://github.com/shagu/pfQuest), which are MIT too. Their
licences are in [LICENSE-DATA.txt](LICENSE-DATA.txt).
