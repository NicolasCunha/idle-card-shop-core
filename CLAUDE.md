# IdleCardShop — agent guide

A calm, menu-based (Cookie Clicker style) idle desktop game about running a trading card shop, in Godot 4 (`desktop/`). Its download page lives in the `idle-card-shop` repo (GitHub Pages). The design source of truth is [docs/GDD.md](docs/GDD.md).

## Current phase

**Repo split (2026-11-29).** This repo, `idle-card-shop-core`, holds only the desktop game (`desktop/`); it was `idle-card-shop` until 2026-11-29. The download page moved to the `idle-card-shop` repo (renamed from `Idle-card-shop-v2`, GitHub Pages there), and the Pokémon collections (JSONs, images, pack releases) to `idle-card-shop-pokemon-cdn`. Since 3.0.0 the game ships without collections: players pick and download packs from the CDN repos ([docs/sdd/collection-packs.md](docs/sdd/collection-packs.md)). The collection JSONs and images still at this repo's root only feed the tests and running from the editor; the CDN repos are the source of truth for collections. A Magic CDN (`idle-card-shop-magic-the-gathering-cdn`) holds a placeholder test set. The web game code was removed on 2026-11-29.

**v1 built (2026-11-26) and live on GitHub Pages.** Nicolas told us to build the game with the GDD as written, using the GDD's proposed answers to the open questions as assumptions. Implementation notes, assumptions and open balancing items: [docs/sdd/v1-implementation.md](docs/sdd/v1-implementation.md). For new features, use the `develop-feature` skill. Booster supply, the release calendar and News: [docs/sdd/booster-supply.md](docs/sdd/booster-supply.md). 10-minute market days, Fame and new-set customers: [docs/sdd/fast-days-fame.md](docs/sdd/fast-days-fame.md). Shop floor scene and sprite format: [docs/sdd/shop-floor.md](docs/sdd/shop-floor.md). Debug menu (code-locked, Settings): [docs/sdd/debug-menu.md](docs/sdd/debug-menu.md). Salaries, seed per save, Storage, Finances, achievements and themes (save v5, game 1.7.0): [docs/sdd/economy-v5.md](docs/sdd/economy-v5.md). Staff jobs, storage space, warehouses and marketing (save v6, game 1.9.0): [docs/sdd/properties-v6.md](docs/sdd/properties-v6.md).  Staff routines (desktop 2.2.0, save v7): [docs/sdd/staff-routines.md](docs/sdd/staff-routines.md). Release pause offline, tutorial bonus, window scaling, folding lists (desktop 2.3.0, save v8): [docs/sdd/desktop-2.3.md](docs/sdd/desktop-2.3.md). Hand-holding tutorial, open and closed shop (desktop 2.4.0, save v9): [docs/sdd/desktop-2.4.md](docs/sdd/desktop-2.4.md). Shop floor as the menu, flow cards and market ticker (desktop 2.5.0): [docs/sdd/desktop-2.5.md](docs/sdd/desktop-2.5.md). Bento layout, list + detail Back room and Phone, Binder search and stars, Staff room team table (desktop 2.6.0): [docs/sdd/desktop-2.6.md](docs/sdd/desktop-2.6.md). Polish: centred column, two-column Counter, stars on owned cards (desktop 2.7.0): [docs/sdd/desktop-2.7.md](docs/sdd/desktop-2.7.md). Search, bulk single cards, warehouse rows, tab reuse (desktop 2.8.0): [docs/sdd/desktop-2.8.md](docs/sdd/desktop-2.8.md). Collection packs (zips installed in the user folder, foil per rarity): [docs/sdd/collection-packs.md](docs/sdd/collection-packs.md). Collection picker grouped by game, scrolling lists (desktop 3.1.0): [docs/sdd/set-picker.md](docs/sdd/set-picker.md). Main menu (Esc), shop names and several saves (desktop 3.2.0, save v10): [docs/sdd/start-menu.md](docs/sdd/start-menu.md). Faster offline catch-up, 5 s catch-up ticks (desktop 3.2.1): [docs/sdd/fast-catch-up.md](docs/sdd/fast-catch-up.md). Card grading, slab case, registry and grading routine steps (desktop 3.3.0, save v11; Boxes tab 3.4.0): [docs/sdd/grading.md](docs/sdd/grading.md). Logic log (why staff, routines and every system did what they did; desktop 3.5.0): [docs/sdd/logic-log.md](docs/sdd/logic-log.md). Grade queue journal (desktop 3.6.0; its estimated catch-up was removed in 3.9.2): [docs/sdd/estimated-catch-up.md](docs/sdd/estimated-catch-up.md). Full catch-up again, offline naps, catch-up profile in perf.log (desktop 3.9.2): [docs/sdd/fast-catch-up.md](docs/sdd/fast-catch-up.md). Staff Now column, Open box and Upgrade registry steps, Open all, maximised window remembered (desktop 3.7.0): see the grading SDD and desktop/RELEASE_NOTES.md. Routines as a conveyor (each step works on the previous step's output), grading upgrades to 10,000 / half fee / half time (desktop 3.8.0): [docs/sdd/staff-routines.md](docs/sdd/staff-routines.md), [docs/sdd/grading.md](docs/sdd/grading.md).

## Owner

Nicolas owns the design and all card content. He writes in Portuguese; reply to him in Portuguese. Everything in the project is in English: the game, the code and every document, the GDD included (Nicolas, 2026-11-28).

## Directives (always apply)

Read these before any change. Each one is short.

- @.claude/rules/language.md — the game is fully in English
- @.claude/rules/ui-copy.md — short, direct UI copy, no self-explaining text
- @.claude/rules/tutorial.md — every mechanic change updates the tutorial
- @.claude/rules/save-schema.md — versioned save JSON; ask Nicolas before any schema change
- @.claude/rules/card-content.md — one JSON per collection at the repo root; data and images come from Nicolas only
- @.claude/rules/design-pillars.md — calm, no punishment, deterministic market

## Skills (reusable processes)

- `.claude/skills/add-card-collection/` — add a new card set from data Nicolas supplies
- `.claude/skills/pkmn-crawler/` — crawl a pkmncards.com set with Nicolas's crawler (`tools/pkmn-crawler/`), only when he asks for those sets
- `.claude/skills/develop-feature/` — take a feature from GDD/SDD to a finished, tested change
- `.claude/skills/change-save-schema/` — change the save format safely, with a migration

## GDD questions

Nicolas answered all of them on 2026-11-27/28 (GDD section 12). Code still built on the old provisional answer is marked `ASSUMPTION [GDD Q#]` until the decided version ships; details still being settled are listed in GDD section 12. Do not settle those yourself.

1. Base Set booster layout: 7 common, 3 uncommon, 1 rare slot (33% holo). Done.
2. Staff salaries: **yes**, growing with skill levels and tenure. Done (1.7.0).
3. Market seed: **per save** (UUID at save start; old saves keep the global seed). Done (1.7.0).
4. Customers buy sealed boosters, boxes and accessories, with a Storage tab. Done (1.7.0).
5. Collection milestones: approved as proposed. Done.
6. Prestige: not now.
7. Document language: everything in English. Done.

## Tech stack

- Godot 4.7 + GDScript, project in `desktop/` (open `desktop/project.godot`, F5). See [desktop/README.md](desktop/README.md).
- Tests: `godot --headless --path desktop --script res://tests/run_tests.gd` (all checks must pass).
- Native core (desktop 3.10.0): the whole simulation tick runs in C++ (`native/src/world*.cpp`, GDExtension class `IcsCore` via `Game.native`; godot-cpp cloned at build time, libraries in `desktop/bin/`). There is no GDScript twin: the game needs the library, and the launcher downloads it. Rule changes go in C++; the test hash `NATIVE_HOUR` changes only on purpose. [docs/sdd/native-core.md](docs/sdd/native-core.md).
- Player actions, unlocks and achievements live in `desktop/scripts/core/game.gd`; the tick itself is native and the same live and offline. Market in `market.gd`, supply and releases in `supply.gd`, saves in `save.gd`, player-facing copy in `strings.gd` and `data/tutorial-desktop.json`, UI in `desktop/scripts/ui/`.
- Builds and releases: `.github/workflows/desktop.yml` (push to `main`; manual run with a version publishes `desktop-v<version>`).
- Launcher update address: `desktop/scripts/boot.gd` (`API`, `RELEASES`), the latest release of `idle-card-shop-core`. It is built into the executable, so a repo rename strands installed copies.
- The web game (vanilla JS, `js/`) was removed on 2026-11-29; it is in git history before that date. `desktop/tests/ref/*.json` were made by it and are frozen references.
