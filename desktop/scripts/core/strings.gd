class_name Strings
## Player-facing copy (port of js/strings.js). Short and direct: .claude/rules/ui-copy.md.

const LOADING := "Loading…"
const LOAD_FAILED := "Could not load game data."

## Loading screen steps (web 1.9.7), in display order.
const LOAD_STEPS := [
	["code", "Game code"],
	["cards", "Card collections"],
	["tutorial", "Tutorial"],
	["news", "News"],
	["goods", "Accessories"],
	["save", "Save"],
]

const RIVAL_NAMES := ["Northside Games", "Blue Harbor Cards", "Pixel Hobby", "Corner Collectibles",
	"Red Oak Hobbies", "Card Castle", "Meteor Games", "Silver Sleeve", "Top Deck Corner", "Fox & Dice",
	"Harbor Light Toys", "Paper Dragon", "Old Town Cards", "Rainy Day Games", "Little Vault",
	"Comet Collectibles", "Maple Street Toys", "Cozy Corner Cards",
	"Golden Deck", "Starlight Toys", "Mint Condition", "Lucky Pull"]

const TABS := {
	"shop": "Shop", "binder": "Binder", "showcase": "Showcase", "market": "Market", "storage": "Storage",
	"properties": "Properties", "staff": "Staff", "marketing": "Marketing", "upgrades": "Upgrades",
	"finances": "Finances", "settings": "Settings",
	"grading": "Send", "boxes": "Boxes", "slabs": "Slab case", "registry": "Registry",
}
const TAB_TIPS := {
	"shop": "Buy, open and price boosters. Open and close the shop.",
	"binder": "Your card collection, one page per set.",
	"showcase": "Cards for sale and what customers think.",
	"market": "Today's card and booster prices.",
	"storage": "Sealed goods for sale on the shelf.",
	"properties": "Warehouses for extra stock.",
	"staff": "Hire employees, give them jobs and routines.",
	"marketing": "Campaigns that bring more customers.",
	"upgrades": "Make the shop bigger and busier.",
	"finances": "Income and costs per market day.",
	"settings": "Display, sound, tutorial and saves.",
	"grading": "Send cards to grading and open the boxes that come back.",
	"boxes": "Where each box is and the time left.",
	"slabs": "Your slabs and the slab case collectors buy from.",
	"registry": "Your best slab of each card, per collection.",
}
## Places (desktop 2.5.0): the shop floor is the menu. Each place holds one
## or more tabs; the places bar and the floor's hotspots lead to them.
const PLACES := [
	{"id": "shop", "name": "Shop", "tabs": ["shop"]},
	{"id": "counter", "name": "Counter", "tabs": ["showcase"]},
	{"id": "binder", "name": "Binder", "tabs": ["binder"]},
	{"id": "grading", "name": "Grading", "tabs": ["grading", "boxes", "slabs", "registry"]},
	{"id": "phone", "name": "Phone", "tabs": ["market"]},
	{"id": "backroom", "name": "Back room", "tabs": ["storage", "properties"]},
	{"id": "staffroom", "name": "Staff room", "tabs": ["staff"]},
	{"id": "office", "name": "Office", "tabs": ["finances", "upgrades", "marketing"]},
	{"id": "settings", "name": "Settings", "tabs": ["settings"]},
]
## Booster opening hints during the guided intro (2.7.1).
const OPEN_HINT_PACK := "click the pack to open it"
const SEARCH_ALL := "Search across all collections"
const OPEN_HINT_CARD := "click for the next card"
## KPI strip above the floor (desktop 2.6.0).
const KPI_TIPS := {
	"today": "Income today.",
	"sealed": "Sealed boosters in stock.",
	"spares": "Copies beyond the ones you keep.",
	"onsale": "Cards in the showcase / room.",
	"staff": "Employees.",
}
const PLACE_TIPS := {
	"shop": "Buy, open and put cards on sale.",
	"counter": "Cards for sale and what customers think.",
	"binder": "Your card collection, one page per set.",
	"grading": "Grading, slabs and the registry.",
	"phone": "Today's card and booster prices.",
	"backroom": "Sealed goods, shelf and warehouses.",
	"staffroom": "Hire employees, give them jobs and routines.",
	"office": "Money, upgrades and marketing.",
	"settings": "Display, sound, tutorial and saves.",
}
## The "?" button: what the screen is for, two short lines at most.
const HELP := {
	"shop": "The four steps of the shop: buy sealed boosters, open them, put the spare cards on sale, sell them at the counter. The count at the bottom of each step is its staff. Pending lists what waits on you.",
	"showcase": "Every card on sale, its tag and today's market price. Customers react to each tag: cheap, fair or pricey. Recall a card to take it back.",
	"binder": "Every card you own, one page per set. Grey cards are not found yet. Search looks in every set. ★ a full set, ☆ every card up to the set's number. Click a card to see it, and the big card for full size.",
	"market": "Pick a collection: buy or sell its boosters with rival shops, buy booster boxes from the distributor, and see its card prices. Prices drift a little each market day.",
	"storage": "Sealed boosters, boxes and accessories you own, by collection. Put them on the shelf and customers buy them sealed.",
	"properties": "Warehouses hold stock the shop has no room for and ship it in when the shop runs low. Each one has a daily fee.",
	"staff": "Employees repeat a job for you and get faster with practice. Tick several to give them work or training at once. A routine is a list of steps several employees can share.",
	"marketing": "A campaign brings more customers for a few market days. One at a time.",
	"upgrades": "Permanent improvements to the shop. Each level costs more than the last.",
	"finances": "Where the money came from and where it went, per market day.",
	"settings": "Display, sound, saves and the tutorial.",
	"grading": "Pack binder cards in a box, pick a service and send it. The grade is a surprise; the box comes back as slabs after that many market days. Faster services cost more per card. Slabs are worth today's card price times their grade's multiplier.",
	"boxes": "Every box you sent: on its way to the grader, being graded, on its way back, or back. Time left counts while the shop is open. Open a box that is back to see its grades.",
	"slabs": "Slabs you own and the slab case. Collectors come for the case on their own and judge tags like other customers. Its upgrades are here too.",
	"registry": "Put your best slab of each card here. Grades add up per collection; each tier raises what customers pay for that collection. A better slab swaps the old one back to your slabs.",
}
const TAB_ORDER := ["shop", "binder", "showcase", "market", "storage", "properties", "staff", "marketing", "upgrades", "finances", "settings", "grading", "boxes", "slabs", "registry"]

## Finances tab categories (Game._earn / _spend).
const LEDGER_CATS := {
	"cards": "Card sales", "bulk": "Bulk sales", "sealed": "Storage sales", "market": "Market",
	"boosters": "Distributor", "goods": "Boxes and accessories", "upgrades": "Upgrades",
	"hires": "Hiring", "training": "Training", "salaries": "Salaries",
	"properties": "Properties", "marketing": "Marketing", "bonus": "Bonus",
	"slabs": "Slab sales", "grading": "Grading",
}

const CAMPAIGN_TEXT := {
	"flyers": {"name": "Flyers", "effect": "+25% customers"},
	"radio": {"name": "Radio ad", "effect": "+50% customers, +10% budgets"},
	"tv": {"name": "TV ad", "effect": "+100% customers, +25% budgets"},
}

const THEMES := [
	["system", "System"], ["light", "Light"], ["dark", "Dark"], ["forest", "Forest"], ["ocean", "Ocean"],
	["lavender", "Lavender"], ["rose", "Rose"], ["sepia", "Sepia"], ["midnight", "Midnight"], ["mint", "Mint"], ["ember", "Ember"],
	["violet", "Violet"], ["holo", "Holo"], ["sage", "Sage"],
]
const DARK_THEMES := ["dark", "forest", "midnight", "ember", "holo", "sage"]

const SKILL_NAMES := {"buy": "Buy", "open": "Open", "price": "Price", "list": "List"}

const UPGRADE_TEXT := {
	"storage": {"name": "Bigger storage", "effect": "More sealed boosters"},
	"showcase": {"name": "Bigger showcase", "effect": "+20 showcase slots"},
	"marketing": {"name": "Marketing", "effect": "+25% customers"},
	"reputation": {"name": "Reputation", "effect": "+6% sale price"},
	"staffRoom": {"name": "Staff room", "effect": "+1 staff slot"},
	"fame": {"name": "Fame", "effect": "Richer customers, +3% customers"},
	"slabCase": {"name": "Bigger slab case", "effect": "+3 slab slots"},
	"slabLights": {"name": "Case lights", "effect": "+20% collectors"},
	"gradingSlots": {"name": "Grading account", "effect": "Cards out"},
	"gradingFee": {"name": "Grading deal", "effect": "-%d%% grading fees"},
	"gradingSpeed": {"name": "Grading speed", "effect": "+%d%% grading speed"},
}

## Grading (3.3.0, docs/sdd/grading.md).
const GRADE_WORDS := {10: "Gem mint", 9: "Mint", 8: "Near mint", 7: "Excellent", 6: "Very good", 5: "Good"}
const SERVICE_NAMES := {"economy": "Economy", "standard": "Standard", "express": "Express"}
const OP_NAMES := {"any": "any", "none": "not in", "lt": "<", "le": "<=", "eq": "=", "ge": ">=", "gt": ">"}

## Staff routines (Routines, docs/sdd/staff-routines.md).
## Collection "game" ids (3.1.0, set picker). Unknown ids show capitalised.
const GAME_NAMES := {"pokemon": "Pokémon", "magic": "Magic"}
const STEP_NAMES := {"buy": "Buy", "open": "Open", "price": "Price", "bulk": "Bulk", "grade": "Grade", "slabopen": "Open grade box", "slabreg": "Upgrade registry", "slabsell": "Sell slab", "slabbulk": "Sell slab as bulk",
	"if": "If", "else": "Else", "end": "End"}
## What an employee is doing now (Staff > Now, 3.7.0).
const DOING_NAMES := {"buy": "Buying", "open": "Opening", "price": "Pricing", "bulk": "Bulk selling", "grade": "Grading",
	"slabopen": "Opening grade boxes", "slabreg": "Upgrade registry", "slabsell": "Listing slabs", "slabbulk": "Bulk selling slabs"}
## Tooltips on a routine step's action (3.7.0).
const STEP_TIPS := {
	"slabopen": "Opens one grade box that is back. Its slabs go to your slabs and on to the next step.",
	"slabbulk": "Sells a slab to the bulk buyer at 30% of its value.",
	"buy": "Any buys the cheapest booster the distributor has today.",
	"slabreg": "Puts a slab in the registry when its grade beats the one there. The lower slab comes back to you. Looks in your slabs and the slab case.",
}
const PICKER_NAMES := {"@same": "Same set", "@least": "Least complete", "@next": "Next incomplete", "@reg": "Registry incomplete", "@newest": "Newest", "@any": "Any"}
const PICKER_TIPS := {
	"@same": "The collection the step above used.",
	"@least": "The released collection with the smallest share of its cards in the binder. Spreads work over every set.",
	"@next": "The first released collection, in release order, that is not complete. Finishes one set before the next.",
	"@reg": "The first released collection, in release order, whose registry is not all grade 10.",
	"@newest": "The latest released collection.",
	"@any": "Every collection.",
}
const COND_NAMES := {"incomplete": "Incomplete", "complete": "Complete", "packs": "Has packs", "nopacks": "No packs", "room": "Showcase room", "money": "Money over",
	"slabs": "Has slabs", "gradeRoom": "Grading room", "caseRoom": "Slab case room"}
const REPEAT_NAMES := {1: "x1", 5: "x5", 0: "All"}

const QUIT_ASK := "Quit this shop? It is saved."

const TIPS := {
	"manual": "Nobody works on this step. Do it by hand or assign staff.",
	"assign": "Assign staff in the Staff room.",
	"crew": "Staff on this step.",
	"flow": "Leads to the next step.",
	"pending": "Things waiting on you.",
	"spares": "Binder copies beyond the ones you keep.",
	"counter": "Go to the Counter.",
	"help": "About this screen",
	"ticker": "Today's biggest card price moves. Click for the Phone.",
	"board": "News board",
	"routine": "Steps run top to bottom, then start again. A step that can't run is skipped.",
	"routinePick": "Jobs, or a routine for this employee.",
	"routineStaff": "Employees running this routine.",
	"stepSet": "Collection for this step.",
	"nextSet": "A new collection every 12 market days. The countdown waits while the shop or the game is closed.",
	"openShop": "Open the doors. Customers come and market days pass.",
	"closeShop": "Close the doors. Customers and market days wait; staff keep working.",
	"awards": "Goals you reached and the ones left.",
	"news": "New collections, reprints, rival shops and game updates.",
	"buyN": "Buy this many boosters from the distributor.",
	"openN": "Open this many sealed boosters. Cards go to the binder.",
	"open1": "Open one booster and see each card.",
	"priceQty": "How many binder copies to tag.",
	"sealed": "Sealed boosters and goods in the shop, out of the room you have.",
	"binderBar": "Share of this collection you have found.",
	"showcaseCount": "Cards for sale, out of the showcase slots.",
	"tutorialNext": "Next tip.",
	"restartTutorial": "Play the tutorial again from the start.",
	"saveNow": "The game also saves every 10 seconds.",
	"export": "Write the save to a file you can keep or move.",
	"import": "Load a save file as a new shop.",
	"saveFolder": "Folder with the saves, their backups and settings.",
	"logLevel": "What the logic log writes: every decision (Debug), actions and changes (Info), problems only (Warn).",
	"openLogs": "Folder with logic.log (why things happened) and perf.log (timings).",
	"collections": "Pick the card collections to download. Removing one deletes its cards from every save that has them.",
	"shopName": "Shown at the top left. Empty: IdleCardShop.",
	"randomName": "Pick a random name.",
	"mainMenu": "Save and open the menu. Esc does the same.",
	"addSource": "A GitHub repo whose latest release has a catalog.json, like NicolasCunha/idle-card-shop-pokemon-cdn.",
	"reset": "Start this shop over. This game is lost.",
	"quit": "Save, then go to the menu or close the game.",
	"accessory": "Bought at cost into storage, to sell on the shelf.",
	"recallShelf": "Back to storage.",
	"whNew": "A new warehouse: 100K space, $250 per market day.",
	"whUpgrade": "+100K space, +$250 per market day.",
	"whUpgradeMax": "Upgrade as many levels as your cash allows.",
	"editRoutine": "Change the steps or the name.",
	"stepUp": "Move up.",
	"stepDown": "Move down.",
	"stepRemove": "Remove this step.",
	"listMax": "Every copy you can list.",
	"hire": "Hiring fee now, then a salary every market day.",
	"train": "Raise this skill one level. Costs money and takes a while.",
	"stepRep": "All: repeat while it works, then go on. Buy All fills storage past the stock target.",
	"stepKeep": "Copies of each card kept in the binder; only extra copies are used. Empty: shop rule.",
	"stepBelow": "Sells only cards worth less. Empty: shop rule. 0: any card.",
	"stepAdd": "Add a step below.",
	"stepSvc": "Grading service: slower is cheaper.",
	"stepReg": "Tests the grade of this card's slab in the registry, not the grade it will get. No slab there counts as 0, so < 10 takes those too. not in: only cards with no slab there.",
	"stepGrade": "Only slabs whose grade passes this test.",
	"stepMax": "Copies of one card out for grading at the same time.",
	"stepMin": "Only cards worth at least this much ungraded.",
	"service": "Fee per card and market days until the box is back.",
	"sendBox": "Cards leave the binder now and come back as slabs.",
	"gradeOut": "Cards out for grading, out of your grading account.",
	"openBack": "See the grades.",
	"openAll": "Open every grade box that is back.",
	"toCase": "Put this box's slabs you still have in the slab case, best first, while it has room.",
	"boxStage": "To the grader, grading, then on the way back.",
	"boxLeft": "Time until the box is back. Market days stop while the shop is closed.",
	"gradeAdd": "Add one copy to the box.",
	"slabSell": "Put one in the slab case at today's slab value.",
	"slabSellAll": "Put every copy in the slab case.",
	"slabReg": "Put it in the registry. A slab it replaces comes back to you.",
	"slabValue": "Today's card price times the grade multiplier: 10 x6, 9 x2.5, 8 x1.4, 7 x1, 6 x0.8, 5 x0.6.",
	"caseCount": "Slabs for sale, out of the case slots.",
	"collectors": "Collectors visit the slab case on their own. More with Case lights and Fame.",
	"recallCase": "Back to your slabs.",
	"regTier": "Bronze 25%, Silver 50%, Gold 75%, Platinum 90% of the top score. +2%, +4%, +6%, +10% sale price for this collection.",
	"regOut": "Take it out of the registry.",
	"viewSlab": "View slab.",
	"gradeMin": "Hide cheaper cards.",
	"buy": "Sealed boosters from the distributor. Less supply left, higher price.",
	"buyAll": "As many as your cash and storage allow.",
	"skip": "Show every card at once. Esc also skips.",
	"skipOpening": "Open 1 shows the cards at once, without the animation.",
	"supply": "Boosters left at the distributor, out of all ever printed. Rival shops buy every day; reprints add more.",
	"boosterMarket": "Second-hand value. Follows supply more than the distributor and swings day to day.",
	"marketBuy": "Buy a sealed booster from rival shops at 110% of market value.",
	"marketSell": "Sell a sealed booster to rival shops at 90% of market value.",
	"search": "Name, number or collection.",
	"open": "Opened cards go to your binder.",
	"price": "Tags binder copies, priciest first, and puts them in the showcase.",
	"priceKeep": "Copies of each card that stay in the binder.",
	"priceLevel": "Tag price against today's market.",
	"bulk": "Sells binder copies worth less than the bulk threshold at 30% of market.",
	"recall": "Brings showcase cards back to the binder.",
	"single": "Buy one copy for your binder at 110% of market.",
	"bulkCard": "Sell one copy to the bulk buyer at 30% of market.",
	"bulkCardAll": "Sell every copy to the bulk buyer at 30% of market.",
	"list": "Put copies in the showcase at your price.",
	"locked": "Not out yet.",
	"stockTarget": "Buyer stops at this many sealed boosters in the shop, then fills your warehouses down to the cash reserve.",
	"cashReserve": "Buyer never spends below this.",
	"bulkBelow": "Copies worth less go to the bulk buyer at 30%.",
	"keepCopies": "The pricer leaves this many copies of each card in the binder.",
	"skillSpeed": "Each level is 22% faster. Practice gives XP; training costs money and time.",
	"feelings": "What customers think of the tags they looked at.",
	"customers": "Each customer has a budget. At market price 9 in 10 buy; 20% below always sells, 30% above sells less than half the time, 60% above never. Rich customers pay a bit more.",
	"milestone": "Discovery bonus on sale price for this collection.",
	"day": "A new market day every 10 minutes while the shop is open. Prices change each day.",
	"fire": "Severance: one day of salary per 6 market days at the shop, at least one day.",
	"salary": "Per market day: $2 per skill level, +1% per day at the shop (up to +50%). Unpaid staff wait for cash.",
	"goodPrice": "Price tag. Customers react to it like card tags.",
	"box": "36 boosters. 10% off the distributor price.",
	"openBox": "Needs room for 36 boosters.",
	"listGood": "Put on the shelf at the price above.",
	"toPhone": "Boosters and boxes are bought by phone.",
	"rarityFilter": "Show one rarity.",
	"staffFilter": "Show staff by work.",
	"selectAll": "Select all shown.",
	"bulkWork": "Main job for everyone selected.",
	"bulkTrain": "Train everyone selected who can.",
	"binderSearch": "Name, collection or number, in every collection.",
	"baseSet": "Base set: every card up to the set's printed number.",
	"masterSet": "Master set: every card, secrets included.",
	"fullSize": "Full size",
	"shelf": "Goods for sale. Room grows with Bigger showcase.",
	"space": "Boosters and accessories take 1 space, booster boxes 10.",
	"jobMain": "What this employee does first.",
	"jobBackup": "Done while the main job has nothing to do.",
	"jobSet": "Any: the shop rules collection for Buy and Open, every collection for Price.",
	"whFee": "$250 per warehouse level each market day. Unpaid, shipments wait.",
	"whTarget": "Shipments keep this many in the shop.",
	"whBuy": "Buy straight into the warehouses at distributor price.",
	"whStore": "Move everything from the shop into the warehouses.",
	"whShip": "Send to the shop: 1 day up to 1K space, 2 days up to 10K, 3 days above.",
}

const FEELING_TEXT := {"cheap": "cheap", "fair": "fair", "pricey": "pricey", "steep": "too pricey"}
## Feeling as a word plus a symbol, never colour alone.
const FEEL_ICON := {"cheap": "▼", "fair": "●", "pricey": "▲", "steep": "▲▲"}

const TOASTS := {"showcaseFull": "Showcase full", "shelfFull": "Shelf full", "badCode": "Wrong code", "tutorialBonus": "Tutorial bonus +$100"}
const SKIP_TUTORIAL := "Skip the tutorial and get the $100 bonus now?"
const WELCOME_TITLE := "Welcome to %s"
## New game with no collection installed (3.2.0): the built-in test set.
const PLACEHOLDER_ONLY := "Test set only: 1 card per rarity."
const WELCOME := "You just took over a small trading card shop.\n\nBuy sealed boosters, open them, and sell the cards to your customers. Grow the shop, hire staff to run it, and complete every collection.\n\nNo rush: the shop runs at your pace, and nothing is lost while you are away."
const TUTORIAL_GO := "Go to %s."

const OFFLINE := {"title": "While you were away", "simulating": "Catching up"}

## Shop floor speech (scene.js).
const BOUGHT := {"cheap": "Good price!", "fair": "Fair price.", "pricey": "Pricey, but ok.", "steep": "Steep... I want it."}
const PASSED := {"cheap": "Maybe later.", "fair": "Maybe later.", "pricey": "Bit pricey...", "steep": "Too pricey!"}
const FLOOR_EMPTY := "Nothing here..."

const FOOT := "Free fan game. Not affiliated with any card game publisher."


## Random shop names (3.2.0, New game and Settings > Shop): adjective + noun,
## like GitHub's suggested repo names. Calm words, no brands or card names.
const NAME_ADJECTIVES := [
	"Amber", "Bright", "Brave", "Breezy", "Cheerful", "Clever", "Cozy", "Curious", "Dapper", "Dusty",
	"Faithful", "Fancy", "Fuzzy", "Gentle", "Gilded", "Golden", "Grand", "Happy", "Hidden", "Humble",
	"Jolly", "Kind", "Lazy", "Little", "Lucky", "Mellow", "Merry", "Misty", "Modest", "Nimble",
	"Noble", "Patient", "Peaceful", "Plucky", "Polished", "Quiet", "Rosy", "Rusty", "Silver", "Shiny",
	"Sleepy", "Snug", "Steady", "Sunny", "Sweet", "Swift", "Tidy", "Tiny", "Velvet", "Wandering",
	"Warm", "Whimsical", "Wise", "Witty", "Woolly", "Young", "Zesty", "Crimson", "Sturdy", "Starry",
]
const NAME_NOUNS := [
	"Acorn", "Badger", "Biscuit", "Bramble", "Button", "Candle", "Comet", "Compass", "Cricket", "Dragonfly",
	"Ember", "Falcon", "Fern", "Firefly", "Fox", "Garden", "Gecko", "Harbor", "Hedgehog", "Heron",
	"Kettle", "Lantern", "Lark", "Maple", "Marmot", "Meadow", "Moth", "Muffin", "Nutmeg", "Otter",
	"Owl", "Parcel", "Pebble", "Pelican", "Pinecone", "Puffin", "Quill", "Raccoon", "Raven", "Robin",
	"Satchel", "Sparrow", "Squirrel", "Teapot", "Thistle", "Toad", "Trinket", "Tortoise", "Walrus", "Willow",
	"Wombat", "Wren", "Teacup", "Lighthouse", "Mitten", "Pudding", "Beacon", "Bluebell", "Clover", "Pumpkin",
]


static func random_shop_name() -> String:
	return "%s %s" % [NAME_ADJECTIVES.pick_random(), NAME_NOUNS.pick_random()]
