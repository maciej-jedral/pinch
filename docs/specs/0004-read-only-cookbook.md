# 0004. Read-only cookbook

- **Status:** Draft
- **Date:** 2026-12-17
- **Implemented in:** —

## Problem

Pinch's homepage is still the "hello" check. The Meals presentation prototype
(`frontend/docs/specs/0001-meals-presentation-prototype.md`, local branch `prototype/cookbook`) settled
how Meals should look and behave: layout B with tabs, the pot logo, 29 seed Meals, and seven rounds of
changes recorded in its **Outcome**. Its data is hard-coded in the frontend and its nutrition is
calculated there. The real app needs Meals stored in the backend, the domain-model calculations in the
domain, and the prototype's UI built properly on top of an API.

This is the first domain slice. It replaces the earlier plan to start with Food alone: a Food on its own
has nothing to show, while a Meal exercises Food, Measure, Nutrient Amount and Ingredient together.

## Goals

- Store Foods (with Measures and Nutrient Amounts) and Meals (with Ingredients) in the backend, following
  `docs/domain/domain-model.md`.
- Calculate a Meal's nutrition per serving, and each Ingredient's share of it, in the backend domain,
  test-first.
- Serve Meals read-only over `GET /api/meals` and `GET /api/meals/{id}`.
- Fill the database from a seed file with a console command, locally and once in production.
- Make the cookbook the frontend's homepage, carrying over the prototype's final design.

## Non-goals

- Adding, editing or deleting Foods or Meals, in any form (later: AI-assisted).
- Voice control, or any placeholder for it.
- Portions, logging, history, calendar, daily totals.
- User accounts, authentication, ownership (Phase 2, undecided).
- Non-standard Nutrients (Salt, vitamins): only the six Standard Nutrients are stored and shown.
- Scaling a Meal to N servings, tags, photos, categories, favourites, sorting controls, dark mode.
- Pretty URLs (slugs).
- Removing `GET /api/hello` or `GET /api/health` from the backend.
- Publishing the prototype: `prototype/cookbook` stays a local branch and is never pushed.

## Requirements

**Backend**

- **R1.** `GET /api/meals` returns every Meal as `{ "id", "name" }`, sorted by name (case-insensitive).
- **R2.** `GET /api/meals/{id}` returns one Meal in the shape under **Design → API**; an unknown or
  malformed id returns `404` with a JSON body.
- **R3.** Nutrition follows the domain-model rules: a quantity in a Measure is converted to the Food's
  unit, each Nutrient Amount (per 100 g/ml) is scaled by the Ingredient's quantity, the Ingredients are
  summed and divided by the yield. Spaghetti carbonara gives Protein 33.75 g per serving.
- **R4.** The breakdown gives, per Ingredient, its quantity per serving in the Food's unit and its share of
  each Standard Nutrient per serving; the shares sum to the Meal's nutrition per serving.
- **R5.** `bin/console app:import-meals <file>` loads Foods and Meals from the seed file. Running it again
  changes nothing (Foods and Meals are matched by name). It refuses a file that breaks a domain rule
  (a Food missing a Standard Nutrient, an Ingredient with an unknown Food or Measure, a yield below 1,
  a Meal without Ingredients) and imports nothing from it.

**Frontend**

- **R6.** `/` is the cookbook: the "Pinch" wordmark with the pot logo, a search field and the Meal names.
  From `md` up the details of the first Meal show beside the list; below `md` the list shows alone.
  The hello card is gone.
- **R7.** `/meals/{id}` shows that Meal's details: from `md` up beside the list with that Meal marked,
  below `md` alone with "← Meals". The browser back button returns to the list; an unknown id shows
  Next's not-found page.
- **R8.** Everything in the prototype's final state (its spec's **Outcome**, rounds 1–8) behaves the same:
  search with "No meals match" and "Clear search", tabs Ingredients · Preparation · Nutrition with the tab
  kept across Meals, numbered steps, the plate mark with the yield, the breakdown opening to the right
  with "→"/"←" without moving anything, pinned search and pinned Meal header on phones, the fade,
  the keyboard (`/`, ↑ ↓, Enter, Esc), the type scale, the pointer cursor, safe-area padding, the icons
  and the web manifest (`start_url: "/"`).
- **R9.** When the backend can't be reached, `/` shows one line, "Meals are unavailable right now", in the
  same visual language, instead of an error page.
- **R10.** Every screen works at 375 px and 1280 px wide without the page scrolling sideways.

## Design

### Backend (`pinch-backend`, context `Nutrition`, layers per ADR 0007)

- **Domain**
  - `Domain/Food/`: `Food` (UUID v7 id, name, `Unit` enum g|ml, Measures, Nutrient Amounts);
    `Measure` value object (name, amount in the Food's unit), stored on `Food` as a JSON column;
    `NutrientAmount` (Food, Nutrient, amount per 100).
  - `Domain/Nutrient/`: `Nutrient` (id, name, unit). The six Standard Nutrients are inserted by the
    migration; `Food` enforces that all six are present.
  - `Domain/Meal/`: `Meal` (UUID v7 id, name, yield, preparation: nullable text, one step per line),
    `Ingredient` (Meal, Food, amount, optional Measure name).
  - `Nutrition` value object (amount per Nutrient) with `scale()` and `add()`; `Ingredient::nutrition()`,
    `Meal::nutritionPerServing()`, `Meal::breakdownPerServing()`. Written test-first.
  - Repository interfaces: `FoodRepository`, `MealRepository`.
- **Application**: `ListMeals` → list of `{id, name}`; `GetMeal` → a read model with the calculated
  nutrition and breakdown, or a not-found exception.
- **Infrastructure**: Doctrine repositories; one migration for the tables and the six Nutrients.
- **UI**
  - `UI/Http/MealsController`: the two routes, under the class-level `#[Route('/api')]`.
  - `UI/Cli/ImportMealsCommand`: reads the seed file and goes through an Application use case
    `ImportMeals`, in one transaction.
- **Seed file**: `backend/data/meals.json`, converted from the prototype's `seed.ts` (29 Meals, their
  Foods with Measures and the six Nutrient Amounts per 100), shipped in the image.
- **Production**: after the deploy, run the import once by hand over SSH; the backend README's
  *Operations* gets the command. The deploy workflow is unchanged.

### API

`GET /api/meals/{id}`; numbers are unrounded, the frontend formats them:

```json
{
  "id": "0193…",
  "name": "Spaghetti carbonara",
  "yield": 2,
  "preparation": "Crisp the guanciale in a dry pan.\nBoil the spaghetti in salted water.\n…",
  "ingredients": [
    { "food": "Spaghetti", "amount": 200, "unit": "g", "measure": null },
    { "food": "Egg", "amount": 3, "unit": "g", "measure": "egg" }
  ],
  "nutritionPerServing": [
    { "nutrient": "Energy", "unit": "kcal", "amount": 890.5 },
    { "nutrient": "Protein", "unit": "g", "amount": 33.75 }
  ],
  "breakdown": [
    {
      "food": "Egg",
      "amountPerServing": 75,
      "unit": "g",
      "nutrition": [{ "nutrient": "Energy", "unit": "kcal", "amount": 107.25 }]
    }
  ]
}
```

`measure` is the Measure's name when the quantity is given in one; `unit` is always the Food's unit.
Nutrients come in the standard order: Energy, Protein, Carbohydrate, Sugar, Fat, Fibre.

### Frontend (`pinch-frontend`)

- **Routes**: `src/app/(cookbook)/layout.tsx` fetches the list on the server and renders the list column
  and the detail pane; `(cookbook)/page.tsx` shows the first Meal's details (desktop) and
  `(cookbook)/meals/[id]/page.tsx` the chosen one, with `notFound()` for a `404`. A client component in the
  layout reads the selected segment to hide the list below `md` when a Meal is open. Read the Next 16 docs
  on layouts, route groups, `useSelectedLayoutSegment`, `notFound` and data fetching/caching first.
- **Data**: `src/lib/meals.ts` — typed fetches to `BACKEND_INTERNAL_URL` (server side only), cached with a
  revalidation of one hour: the data only changes when someone runs the import.
- **Components** under `src/components/cookbook/`, ported from the prototype and cleaned up: `MealList`
  (search, keyboard), `MealDetail` (header, tabs, panels), `NutritionTable`, `Wordmark`/`Logo`,
  `PlateIcon`. Formatting (`3 egg`, `75 g`, `891 kcal`, `33.8 g`) in `src/lib/format.ts`.
- **App-wide**: icons and `apple-icon` at the app root, `src/app/manifest.ts` with `start_url: "/"`,
  `viewport` with `viewportFit: "cover"` and the theme colour. `globals.css` becomes light only (no dark
  `prefers-color-scheme` block) with Geist as the body font; the fade keyframes move there.
- **Removed**: `src/components/HelloCard*`, `src/lib/hello*` and their tests.
- **Tests** (Vitest + Testing Library): search filtering and "Clear search", tabs and the kept tab,
  the breakdown toggle, the keyboard, formatting.

## Decisions

- **One spec, both repos** — the slice is only useful end to end; it ships as one backend PR and one
  frontend PR, backend first. Rejected: separate backend and frontend specs (the API shape would be agreed
  in two places).
- **Nutrition is calculated in the backend domain** — the domain model owns the rules, and Portions and
  daily totals will reuse them. The API returns the results; the frontend only formats. Rejected:
  calculating in the frontend (the prototype's shortcut).
- **One `Nutrition` context stays** — ADR 0007's triggers to split (a term meaning two things, parts
  changing for different reasons, a part needing only IDs of another) don't appear in this slice.
- **Seed through an idempotent console command, run by hand in production** — there is no editing UI and
  there won't be one in this slice. Rejected: seeding in a migration (data in schema history, hard to
  change); running the import in every deploy (it would fight real edits later).
- **Only the six Standard Nutrients** — the domain allows more, but nothing in the slice shows them.
- **`Nutrient` is a table, `Measure` is JSON on `Food`** — Nutrient is an entity in the domain model and
  will gain non-standard members; a Measure is a value object owned by its Food.
- **UUID v7 ids in URLs** — no new domain term. Rejected: slugs (a new field with its own uniqueness
  rules; can come later).
- **Real routes instead of `?meal=`** — a layout with the list and a page per Meal is the natural Next
  shape for layout B, and the back button works without history bookkeeping.
- **Search stays client-side** — 29 names; a server query would add latency for nothing.
- **Hour-long revalidation** — Neon's free compute scales to zero; caching spares cold starts on most
  visits.
- **Light only, and the visual language gets an ADR** — the prototype's verdict (typography, scale,
  hairlines, logo, tabs, motion) outlasts this change and every screen depends on it:
  `frontend/docs/adr/0004-visual-language.md`.
- **The prototype stays local** — the user doesn't want it on Vercel; its spec moves to `main` with
  status `Implemented` and a note that the code lives on the unpushed branch.

## Verification

- Backend: Domain unit tests for every calculation rule and invariant, with the carbonara example
  (Protein 33.75 g per serving, Egg 75 g per serving); Infrastructure tests for the repositories and the
  import (idempotent, all-or-nothing on a bad file); `WebTestCase` tests for both routes and the `404`.
  `composer test`, `stan`, `deptrac`, `cs-check` pass.
- Frontend: Vitest tests above; `npm run lint`, `typecheck`, `format:check`, `test` pass.
- Manual, locally and on the Vercel preview with the production API after the import: walk R6–R10 at
  375 px and 1280 px (Claude in Chrome or by hand), including the backend stopped for R9.
- Production after merge: `https://api.pinchapp.fyi/api/meals` lists 29 Meals; `https://pinchapp.fyi`
  shows the cookbook.

## Tasks

- [ ] T1. Close the prototype: in `frontend/`, switch from `prototype/cookbook` to `main`; on a docs
  branch, set spec 0001 to `Implemented` (code on the local branch `prototype/cookbook`, never pushed)
  and open a PR with only that file (`pinch-frontend: docs/specs/0001-…`).
- [ ] T2. Visual-language ADR (`pinch-frontend: docs/adr/0004-visual-language.md`).
- [ ] T3. Domain, test-first: `Nutrient`, `Food` + `Measure` + `NutrientAmount`, `Meal` + `Ingredient`,
  `Nutrition` and the calculations (`pinch-backend: src/Nutrition/Domain/`, `tests/Nutrition/Domain/`).
- [ ] T4. Doctrine mapping, migration with the six Nutrients, repositories and their tests
  (`pinch-backend: src/Nutrition/Infrastructure/`, `migrations/`, `tests/Nutrition/Infrastructure/`).
- [ ] T5. Seed file from the prototype's `seed.ts`; `ImportMeals` use case and `app:import-meals`
  command with tests (`pinch-backend: data/meals.json`, `src/Nutrition/{Application,UI/Cli}/`).
- [ ] T6. `ListMeals`, `GetMeal` and `MealsController` with `WebTestCase` tests
  (`pinch-backend: src/Nutrition/{Application,UI/Http}/`, `tests/Nutrition/UI/Http/`).
- [ ] T7. Update `backend/AGENTS.md` (Nutrition is no longer empty; routes; `UI/Cli`) and the README's
  *Operations* (running the import in production); open the backend PR.
- [ ] T8. User merges the backend PR; run the import in production; check `GET /api/meals`.
- [ ] T9. Frontend data layer and formatting with tests (`pinch-frontend: src/lib/meals.ts`,
  `src/lib/format.ts`).
- [ ] T10. Route group, layout, pages, not-found and the unavailable state (`pinch-frontend:
  src/app/(cookbook)/`).
- [ ] T11. Port the components from the prototype, with tests (`pinch-frontend: src/components/cookbook/`).
- [ ] T12. App-wide: icons, manifest, viewport, light-only `globals.css`; remove the hello card
  (`pinch-frontend: src/app/`, `src/components/`, `src/lib/`).
- [ ] T13. Walk the manual verification on the Vercel preview; fix what breaks.
- [ ] T14. Update `frontend/AGENTS.md`, the meta `AGENTS.md` ("That is the entire app") and the domain model
  if anything in it changed; open the frontend PR; user merges; bump both submodules in `pinch`.
