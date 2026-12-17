# 0004. Read-only cookbook

- **Status:** Implemented
- **Date:** 2026-12-17
- **Implemented in:** [pinch-backend#12](https://github.com/maciej-jedral/pinch-backend/pull/12),
  [pinch-frontend#10](https://github.com/maciej-jedral/pinch-frontend/pull/10)

## Problem

Pinch's homepage is still the "hello" check. The Meals presentation prototype
(`frontend/docs/specs/0001-meals-presentation-prototype.md`, local branch `prototype/cookbook`) settled
how Meals should look and behave: layout B with tabs, the pot logo, 29 seed Meals, and eight rounds of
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
- Design the database schema for where the domain is heading (editing, a shared Food catalog, Portions),
  not for the prototype's data shape.
- Fill the database once from a fixture file, locally and in production, so the API returns real data.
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

- **R1.** `GET /api/meals` returns every Meal as `{ "id", "name" }`, sorted by name (case-insensitive), then by id.
- **R2.** `GET /api/meals/{id}` returns one Meal in the shape under **Design → API**; an unknown or
  malformed id returns `404` with a JSON body (`{ "error": "Meal not found" }`).
- **R3.** Nutrition follows the domain-model rules: a quantity in a Measure is converted to the Food's
  unit, each Nutrient Amount (per 100 g/ml) is scaled by the Ingredient's quantity, the Ingredients are
  summed and divided by the yield. Spaghetti carbonara gives Protein 33.75 g per serving.
- **R4.** The breakdown gives, per Ingredient, its quantity per serving in the Food's unit and its share of
  each Standard Nutrient per serving; the shares sum to the Meal's nutrition per serving.
- **R5.** `bin/console app:import-meals <file>` loads Foods and Meals from the fixture file into a
  database with no Foods or Meals, and refuses to run otherwise. A file that breaks a domain rule (a Food
  missing a Standard Nutrient, two Foods with one name, two Measures with one name on a Food, a Measure
  named `g` or `ml`, an Ingredient with an unknown Food or Measure, a yield below 1, a Meal without
  Ingredients or without Preparation steps) imports nothing.
- **R6.** The database enforces the constraints listed under **Design → Schema**.

**Frontend**

- **R7.** `/` is the cookbook: the "Pinch" wordmark with the pot logo, a search field and the Meal names.
  From `md` up the details of the first Meal show beside the list; below `md` the list shows alone.
  The hello card is gone.
- **R8.** `/meals/{id}` shows that Meal's details: from `md` up beside the list with that Meal marked,
  below `md` alone with "← Meals". The browser back button returns to the list; an unknown id shows
  Next's not-found page.
- **R9.** Everything in the prototype's final state (its spec's **Outcome**, rounds 1–8) behaves the same:
  search with "No meals match" and "Clear search", tabs Ingredients · Preparation · Nutrition with the tab
  kept across Meals, numbered steps, the plate mark with the yield, the breakdown opening to the right
  with "→"/"←" without moving anything, pinned search and pinned Meal header on phones, the fade,
  the keyboard (`/`, ↑ ↓, Enter, Esc), the type scale, the pointer cursor, safe-area padding, the icons
  and the web manifest (`start_url: "/"`).
- **R10.** When the backend can't be reached and there is no good page to serve, `/` and `/meals/{id}`
  show one line, "Meals are unavailable right now", in the same visual language, instead of an error page.
- **R11.** Every screen works at 375 px and 1280 px wide without the page scrolling sideways.

## Design

### Backend (`pinch-backend`, context `Nutrition`, layers per ADR 0007)

- **Domain**
  - **Ids** are UUID v7 strings, passed in by the caller (`new Food($id, …)`,
    `$food->addMeasure($id, …)`): the Domain generates none, so it needs no library and tests use fixed
    ids. `IdGenerator` is an
    Application interface, implemented in Infrastructure with `symfony/uid`. *(Built in `Platform`, beside
    a `Transaction` port for the import, as generic technical pieces per ADR 0007; a `NutrientRepository`
    gives the import the stored Nutrients.)* ADR 0007 and `deptrac.yaml`
    stay as they are.
  - `Domain/Food/`: `Food` (id, name, `Unit` enum g|ml, Measures, Nutrient Amounts); `Measure` (id,
    name, amount in the Food's unit), part of the `Food` aggregate with an id so Ingredients (and later
    Portions) can point to it; `NutrientAmount` (Food, Nutrient, amount per 100). `Food` refuses two
    Measures whose names differ only in case, and a Measure named `g` or `ml` ("3 g" would be ambiguous).
  - `Domain/Nutrient/`: `Nutrient` (code, name, unit, position). The six Standard Nutrients are a fixed
    list of codes in the domain (no flag on `Nutrient`); the migration inserts the same six. `Food`
    enforces that all six are present, each at most once.
  - `Domain/Meal/`: `Meal` (id, name — not unique, yield, `Preparation`), `Ingredient` (Meal, position,
    Food, amount, optional Measure). `Preparation` is a value object: a non-empty list of non-empty steps,
    in order; step numbers are never stored. `Meal` refuses an Ingredient whose Measure belongs to
    another Food.
  - `Nutrition` value object (amount per Nutrient) with `scale()` and `add()`; `Ingredient::nutrition()`,
    `Meal::nutritionPerServing()`, `Meal::breakdownPerServing()`. Written test-first.
  - Repository interfaces: `FoodRepository`, `MealRepository`.
- **Application**: `ListMeals` → list of `{id, name}`; `GetMeal` → a read model with the calculated
  nutrition and breakdown, or a not-found exception. `GetMeal` treats an id that isn't a UUID (a plain
  regex, no library) as unknown and throws the same exception, so it never reaches the `uuid` column.
- **Infrastructure**: Doctrine repositories; ids mapped with Doctrine's `guid` type (a Postgres `uuid`
  column, a string in PHP); `Preparation` mapped as `json` (a `jsonb` array of strings). Amounts are
  `numeric(10,3)` (Doctrine `decimal` with precision 10, scale 3, a string in PHP), converted to `float`
  at the domain boundary; calculation tests compare with a small tolerance.
- **Migrations are the only source of the schema.** One hand-written migration creates the schema below
  and inserts the six Nutrients, because Doctrine can't express the functional unique index, the checks
  or the composite foreign key. `composer test` runs `doctrine:migrations:migrate --env=test` after
  creating the test database, so the constraint tests run against the real schema. `doctrine:schema:create`
  and `migrations:diff` are not used; the differences `doctrine:schema:validate` reports are expected.
- **UI**
  - `UI/Http/MealsController`: the two routes, under the class-level `#[Route('/api')]`.
  - `UI/Cli/ImportMealsCommand`: reads the fixture file and goes through an Application use case
    `ImportMeals`, in one transaction. Building the aggregates through the domain validates each one;
    `ImportMeals` checks what no single aggregate can see: Food names unique (case-insensitive) and every
    Ingredient's Food and Measure known. The database constraints back both up.
- **Fixture file**: `backend/data/meals.json`, the prototype's `seed.ts` data (29 Meals, their Foods with
  Measures and the six Nutrient Amounts per 100) as `{ "foods": [{ name, unit, per100: { energy, … },
  measures: [{ name, amount }] }], "meals": [{ name, yield, preparation: [..steps], ingredients: [{ food,
  amount, unit }] }] }`, where an Ingredient's `unit` is a Measure name or the Food's unit. Shipped in the
  image. Throwaway data: it will be deleted once Foods and Meals can be added in the app.
- **Production**: the deploy already runs the migrations; after it, the import runs once by hand over SSH
  (`docker compose exec backend bin/console app:import-meals data/meals.json` in `/opt/pinch`). The user
  may run it; Claude hands over the exact command. The deploy workflow is unchanged.

### Schema

| Table | Columns | Constraints |
|---|---|---|
| `nutrient` | `code` PK (`energy`, `protein`, …), `name`, `unit` (kcal, g, mg, µg), `position` smallint | unit checked |
| `food` | `id` uuid PK, `name`, `unit` (g, ml) | unique `lower(name)`; unit checked |
| `measure` | `id` uuid PK, `food_id` → `food`, `name`, `amount` | `amount > 0`; unique (`food_id`, `lower(name)`); unique (`id`, `food_id`) for the composite key below; deleted with its Food |
| `nutrient_amount` | `food_id` → `food`, `nutrient_code` → `nutrient`, `amount` | PK (`food_id`, `nutrient_code`); `amount >= 0`; deleted with its Food; a Nutrient in use can't be deleted |
| `meal` | `id` uuid PK, `name`, `yield` integer, `preparation` jsonb | `yield >= 1`; `preparation` a non-empty array (`jsonb_typeof = 'array'`, `jsonb_array_length >= 1`); name not unique |
| `ingredient` | `id` uuid PK, `meal_id` → `meal`, `position` integer, `food_id` → `food`, `measure_id` (null), `amount` | `amount > 0`; unique (`meal_id`, `position`) `DEFERRABLE INITIALLY DEFERRED`, so a later reorder needs no migration; (`measure_id`, `food_id`) → `measure (id, food_id)`, so the Measure belongs to the Ingredient's Food; deleted with its Meal; a Food or Measure in use can't be deleted |

Foreign keys that keep something in use from being deleted use the default `NO ACTION`: `RESTRICT`
behaves the same here but raises SQLSTATE 23001, which DBAL doesn't map to a foreign-key violation.
Every column is `NOT NULL` except `ingredient.measure_id`. Amounts are `numeric(10,3)`. `µ` is U+00B5
(micro sign). Left out on purpose: owners/users, Portions, timestamps.

### API

`GET /api/meals/{id}`; numbers are unrounded, the frontend formats them:

```json
{
  "id": "0193…",
  "name": "Spaghetti carbonara",
  "yield": 2,
  "preparation": ["Crisp the guanciale in a dry pan.", "Boil the spaghetti in salted water.", "…"],
  "ingredients": [
    { "food": "Spaghetti", "amount": 200, "unit": "g" },
    { "food": "Egg", "amount": 3, "unit": "egg" }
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

An Ingredient's quantity is sent as given: `unit` is the Measure's name when the quantity is in a
Measure, otherwise the Food's unit. The amount in the Food's unit appears only in `breakdown`, per
serving, where `unit` is always the Food's unit.
Nutrients come in the standard order: Energy, Protein, Carbohydrate, Sugar, Fat, Fibre. `preparation` is
the steps in order; the frontend numbers them.

Errors: `404` `{ "error": "Meal not found" }` for an unknown or malformed id.

### Frontend (`pinch-frontend`)

- **Routes**: `src/app/(cookbook)/layout.tsx` fetches the list on the server and renders the list column
  and the detail pane; `(cookbook)/page.tsx` shows the first Meal's details (desktop; fetched on phones
  too and hidden, accepted) and `(cookbook)/meals/[id]/page.tsx` the chosen one, rendered on demand, with
  `notFound()` for a `404` (the root not-found page). A client component in the layout reads the route's
  `id` (`useParams`) to mark the chosen Meal and to hide the list below `md` when a Meal is open; it also
  holds the chosen tab, so the tab stays across Meals. Read the Next 16 docs on layouts, route groups,
  `useParams`, `notFound` and data fetching/caching first.
- **Data**: `src/lib/meals.ts` — typed fetches to `BACKEND_INTERNAL_URL` (server side only), cached with a
  revalidation of one hour: the data only changes when someone runs the import. A `404` calls
  `notFound()`; a network error or a 5xx throws and is never cached: Next keeps serving the last good page
  and tries again on the next request. The unavailable line (R10) is a root `src/app/error.tsx` (an
  `error.tsx` beside `(cookbook)/layout.tsx` can't catch that layout's errors), shown only when there is
  no good page to serve and not cached either. A Vercel build that can't reach the backend fails, and the
  previous deployment stays live. Confirm each of these behaviours in the Next 16 docs before building.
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
- **A one-off fixture import, run by hand once in production** — the data exists only so the API returns
  something real while features are built; it will be deleted once Foods and Meals can be added in the
  app. So the import only fills an empty database: no matching, updating or deleting. Rejected: seeding in
  a migration (data in schema history); running it in every deploy.
- **The schema is designed for the domain, not the fixture** — it is the part that outlasts this slice.
  The database enforces every rule it can express (uniqueness, positive amounts, a Measure belonging to
  its Food, nothing in use deleted, a non-empty Preparation); the domain enforces the rest (all six
  Standard Nutrients, at least one Ingredient).
- **Migrations are the only source of the schema** — the functional unique indexes, checks and the
  composite foreign key are the point of the schema, and Doctrine can't express them; the test database
  is built by the same migration as production, so the constraint tests prove the real thing. Rejected:
  keeping only what Doctrine can map (drops R6's guarantees); a `schema_filter` to quiet
  `schema:validate` (config to keep in sync with the migration).
- **Ids are strings passed into the Domain** — ADR 0007 lets the Domain use only plain PHP and Doctrine
  mapping attributes; an Application `IdGenerator` keeps `symfony/uid` in Infrastructure and lets tests
  use fixed ids. Rejected: allowing `symfony/uid` in the Domain (a new ADR and the first library there);
  an `Id` value object with a custom Doctrine type in `Platform` (the most code for this slice).
- **Each rule is checked where it can be seen** — `Food` checks its own Measure names; `Meal` checks a
  Measure belongs to the Ingredient's Food; `ImportMeals` (later the add-Food use case, through
  `FoodRepository`) checks Food names across the catalog and resolves names in the file; the database
  backs up both.
- **Preparation is required, as ordered steps in `jsonb`** — every Meal has a how-to, and a step list is
  its real shape; steps have no identity and nothing points to them, so they are a value object in one
  column, not rows. The order numbers them; numbers are never stored. Rejected: a `preparation_step` table
  (an entity for something nothing references; worth it only if steps gain data such as timers);
  newline-separated text (a hidden format the database can't check); optional Preparation (an empty
  state with no Meal to need it).
- **`numeric(10,3)` for every amount** — one rule; holds 0.25 lemon, 2.5 g tsp and µg-level Nutrients,
  each stored in its own unit. Rejected: Doctrine's default `decimal` (`numeric(10,0)` rounds 0.25 to 0);
  per-column precisions (more to decide, nothing gained).
- **Malformed ids are unknown ids** — `GetMeal` checks the format and throws the same not-found
  exception, so the controller has one path and the `404` body is the same. Rejected: a route requirement
  (Symfony's HTML error page unless a JSON error handler is added).
- **R10 in a root `error.tsx`** — errors in `(cookbook)/layout.tsx` reach only the parent's boundary; a
  boundary is never cached, so the hour-long cache keeps only good pages. Rejected: catching in the
  layout (the line would be cached as a good page for an hour); rendering only on request (every deploy
  pays a cold start).
- **Only the six Standard Nutrients** — the domain allows more, but nothing in the slice shows them.
- **`Nutrient` is a table keyed by a code** — it will gain non-standard members (Salt, vitamins); the
  code (`protein`) is readable in data and stable for the domain's list; `position` gives the display
  order.
- **`Measure` is a table, referenced by id** — an Ingredient (and later a Portion) points to its Measure,
  so renaming one is safe and one in use can't be deleted. Rejected: JSON on `Food` referenced by name
  (a rename silently breaks Ingredients). The domain model's Measure gets an identity inside the Food
  aggregate.
- **UUID v7 ids in URLs** — no new domain term. Rejected: slugs (a new field with its own uniqueness
  rules; can come later).
- **Real routes instead of `?meal=`** — a layout with the list and a page per Meal is the natural Next
  shape for layout B, and the back button works without history bookkeeping.
- **Search stays client-side** — 29 names; a server query would add latency for nothing.
- **Hour-long revalidation, failures never cached** — Neon's free compute scales to zero; caching spares
  cold starts on most visits. A failure (backend down, cold start timing out during a build) must not be
  cached for the hour, so the last good page wins. Rejected: no caching (every visit after idle pays the
  cold start); a short revalidation (loses most of the saving).
- **Ingredient quantity as given** — `{ amount: 3, unit: "egg" }` is what the Ingredients tab prints; the
  amount in grams lives in the breakdown. Rejected: a separate `measure` field beside the Food's unit
  (reads as "3 g of egg").
- **Nutrient Amounts in their own table** — the database guarantees a real Nutrient, at most once per
  Food, and later totals can sum in SQL. Rejected: JSON on `Food`.
- **Food names unique, Meal names not** — Foods are one shared catalog; Meals may later belong to
  different people who use the same name.
- **The Measure check is in the domain too** — `Meal` refuses an Ingredient in another Food's Measure,
  whoever adds it; the composite key backs it up in the database.
- **Light only, and the visual language gets an ADR** — the prototype's verdict (typography, scale,
  hairlines, logo, tabs, motion) outlasts this change and every screen depends on it:
  `frontend/docs/adr/0004-visual-language.md`.
- **The prototype stays local** — the user doesn't want it on Vercel; its spec moves to `main` with
  status `Implemented` and a note that the code lives on the unpushed branch.

## Verification

- Backend: Domain unit tests for every calculation rule and invariant (including another Food's
  Measure), with the carbonara example (Protein 33.75 g per serving, Egg 75 g per serving);
  Infrastructure tests, against the migrated test database, for the repositories, the schema constraints
  (R6: a duplicate Food name, a duplicate Measure name on a Food, another Food's Measure, an empty
  Preparation, deleting a Food in use are refused) and the import (fills an empty database, refuses a
  non-empty one, all-or-nothing on a bad file); `WebTestCase` tests for both routes and the `404` (unknown
  and malformed id).
  `composer test`, `stan`, `deptrac`, `cs-check` pass.
- Frontend: Vitest tests above; `npm run lint`, `typecheck`, `format:check`, `test` pass. Routing (R8)
  and the unavailable state (R10) are checked by hand only.
- Manual, locally and on the Vercel preview with the production API after the import: walk R7–R11 at
  375 px and 1280 px (Claude in Chrome or by hand), including the backend stopped for R10.
- Production after merge: `https://api.pinchapp.fyi/api/meals` lists 29 Meals; `https://pinchapp.fyi`
  shows the cookbook.

## Tasks

- [x] T1. Close the prototype: in `frontend/`, switch from `prototype/cookbook` to `main`; on a docs
  branch, set spec 0001 to `Implemented` (code on the local branch `prototype/cookbook`, never pushed)
  and open a PR with only that file (`pinch-frontend: docs/specs/0001-…`).
- [x] T2. Visual-language ADR (`pinch-frontend: docs/adr/0004-visual-language.md`).
- [x] T3. Domain model update: Measure has an identity inside Food; Measure names unique per Food, never
  `g` or `ml` (a Food invariant); Food names unique (a catalog rule, not a Food invariant); Ingredient
  keeps its order; Preparation required, as ordered steps. Nutrient code and position stay out: they are
  storage and display details (`pinch: docs/domain/domain-model.md`).
- [x] T4. Domain, test-first: `Nutrient`, `Food` + `Measure` + `NutrientAmount`, `Meal` + `Ingredient`,
  `Nutrition` and the calculations (`pinch-backend: src/Nutrition/Domain/`, `tests/Nutrition/Domain/`).
- [x] T5. Doctrine mapping, hand-written migration with the schema and the six Nutrients, `composer test`
  migrating the test database, `IdGenerator` with `symfony/uid`, repositories, tests for them and the
  constraints (`pinch-backend: composer.json`, `src/Nutrition/Infrastructure/`, `migrations/`,
  `tests/Nutrition/Infrastructure/`).
- [x] T6. Fixture file from the prototype's `seed.ts`; `ImportMeals` use case and `app:import-meals`
  command with tests (`pinch-backend: data/meals.json`, `src/Nutrition/{Application,UI/Cli}/`).
- [x] T7. `ListMeals`, `GetMeal` and `MealsController` with `WebTestCase` tests
  (`pinch-backend: src/Nutrition/{Application,UI/Http}/`, `tests/Nutrition/UI/Http/`).
- [x] T8. Update `backend/AGENTS.md` (Nutrition is no longer empty; routes; `UI/Cli`; migrations are the
  only source of the schema, `schema:validate` differences expected; ids passed into the Domain) and the
  README's *Operations* (running the import in production); open the backend PR.
- [x] T9. User merges the backend PR; run the import in production; check `GET /api/meals`.
- [x] T10. Frontend data layer and formatting with tests (`pinch-frontend: src/lib/meals.ts`,
  `src/lib/format.ts`).
- [x] T11. Route group, layout, pages, not-found and the unavailable state (`pinch-frontend:
  src/app/(cookbook)/`).
- [x] T12. Port the components from the prototype, with tests (`pinch-frontend: src/components/cookbook/`).
- [x] T13. App-wide: icons, manifest, viewport, light-only `globals.css`; remove the hello card
  (`pinch-frontend: src/app/`, `src/components/`, `src/lib/`).
- [x] T14. Walk the manual verification on the Vercel preview; fix what breaks.
- [x] T15. Update `frontend/AGENTS.md`, the meta `AGENTS.md` ("That is the entire app") and the domain model if
  anything else in it changed; open the frontend PR; user merges; bump both submodules in `pinch`.
