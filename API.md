# CraftQueue for other addons

## The shopping list

Add `## OptionalDeps: CraftQueue` to your `.toc` and check that it's there: `if CraftQueue and CraftQueue.Needs then ... end`.
Functions are only added, never changed or removed.

- `CraftQueue.Needs()` returns what this character's queue still needs beyond the bags:
  `{ { id = itemID, n = how many, name = item name or nil, vendor = copper for one or nil }, ... }`, a new table each time.
  `vendor` is set when a vendor is the cheaper place to buy it. `{}` means nothing is needed. `nil` means the game can't
  say yet, so don't take it for "nothing". Things in the bank or the mail aren't counted.
  Second return value, since 2.3.1: `{ [itemID] = how many of those in the bags the queue will use }`, for every material
  the queue takes, so you don't sell them. `nil` when the list is `nil`.
- `CraftQueue.OnNeedsChanged(listener)` calls `listener(needs, held)` when either changes: at once when the queue
  changes, about 0.3 seconds later when the bags do. It isn't called at the start. Returns `true` once added.
- `CraftQueue.NeedsText("list")` returns lines like `20 Silk Cloth`. `CraftQueue.NeedsText("search")` returns
  `Silk Cloth/exact;Wool Cloth/exact`, without what a vendor sells for less. Both return `nil` and a reason if there's nothing.
- `CraftQueue.SendToAuctionator()` makes or replaces Auctionator's shopping list called "CraftQueue".

## A list of crafts worth making

CraftQueue's Best crafts button works out its own list from a price addon. An addon that knows better can hand it one, in a
global that's there by the time a profession is opened:

    WowAhFeedBargains = { crafts = { at = 1798409733, list = { { recipeId = 18401, prof = 197, char = "First Surname",
      cost = 2100, postAt = 2680, profit = 446, sellThrough = 70, perDay = 11333, units = 20, note = "Optional" } } } }

`recipeId` is the game's recipe ID, `prof` its profession's, `at` when the prices were read. Money is in copper: `cost` and
`profit` are for one craft, after the auction house's cut, and `postAt` is for one item. `recipeId` and `profit` are a must;
leave out what you can't tell. `char` keeps an entry to that character. The list's own order is kept.
