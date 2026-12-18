# 0007. Add a Meal

- **Status:** Implemented
- **Date:** 2026-12-18
- **Implemented in:** [pinch-backend#15](https://github.com/maciej-jedral/pinch-backend/pull/15),
  [pinch-frontend#17](https://github.com/maciej-jedral/pinch-frontend/pull/17)

## Problem

Pinch shows only the Meals imported once from `data/meals.json` (spec [0004](0004-read-only-cookbook.md)).
Nobody can add their own, so the cookbook is a fixed demo. Adding is also the base for the chef drafting a
Meal from speech or a pasted recipe (spec 0008, next): that needs a form to fill and an endpoint to save.

## Goals

- Anyone visiting Pinch can add a Meal: name, servings, Ingredients and Preparation, then see its
  nutrition per serving, calculated by the backend.
- Ingredients come from the Food catalog, so Foods are not duplicated; a Food that is missing can be added.
- The nutrition of every Food comes from Pinch, never from the person adding it: a new Food's Nutrient
  Amounts are estimated by the chef on the server, and the chef refuses things that are not food.
- A quiet + on the homepage and at the end of the Meal list leads to the form.

## Non-goals

- The chef filling or correcting the form from speech, typing or a pasted recipe: spec 0008.
- Editing or deleting a Meal or a Food.
- Accounts, ownership or a passcode: adding is open to anyone (Pinch is a portfolio piece people click
  through). Per-IP limits only.
- Changing a Food's Nutrient Amounts by hand, or a "reviewed" mark on Foods.
- Translations: Food names stay English; Meal names and steps are stored as written.
- A live nutrition preview in the form.
- Keeping a half-filled form after leaving the page.
- Raising the chef's limits (spec 0005's 10 a minute / 20 a day per Caller stay as they are).

## Requirements

**Backend**

- **R1.** `GET /api/foods` lists the catalog by name: `[{ "id", "name", "unit": "g" | "ml", "measures":
  [{ "id", "name", "amount" }] }]`.
- **R2.** `POST /api/foods` with `{ "name": string }` (1–80 characters) adds a Food or finds it:
  - A Food whose name equals `name`, ignoring case and surrounding spaces, is returned with `200`; the chef
    is not asked.
  - Otherwise the chef judges `name`. If it is not a food: `422 { "error": "notFood" }`. If it is: the
    chef gives a singular English name, the unit (`g` or `ml`), the six Standard Nutrient Amounts per 100
    of that unit and up to three Measures. If a Food with that name exists, it is returned with `200` and
    the estimate is discarded; otherwise the Food is stored and returned with `201`.
  - The response body is the R1 shape plus `per100: { energy, protein, carbohydrate, sugar, fat, fibre }`.
  - The request carries no Nutrient Amounts; any sent are ignored.
  - A name that is missing, blank or over 80 characters: `422 { "error": "…" }`.
- **R3.** An estimate is checked before it is stored: every amount is a number ≥ 0, energy ≤ 900 kcal,
  sugar ≤ carbohydrate, protein + carbohydrate + fat + fibre ≤ 100 g. An estimate that fails is not
  stored: `503 { "error": "…" }`. Measures are extras: one the Food refuses (named `g` or `ml`, blank,
  twice, amount not > 0) is left out and the Food is stored with the rest, up to three.
- **R4.** `POST /api/meals` with `{ "name", "servings", "ingredients": [{ "foodId", "amount", "measureId":
  string | null }], "steps": [string] }` stores a Meal and returns `201 { "id" }`. Caps: name 1–120
  characters, servings 1–100, 1–40 Ingredients, 1–30 steps of 1–1000 characters each, amount > 0 and ≤ 100 000 (the stored `numeric(10,3)` holds less
  than ten million). A broken
  rule (the caps, the Meal invariants, an unknown Food, a Measure not of that Food) returns
  `422 { "error": "…" }` with a message a person can read, and nothing is stored.
- **R5.** Per IP: 10 Meals a day, 10 Food estimates a day (only requests that reach the chef count). Over
  the limit: `429 { "error": "…" }`. Chef failures follow spec 0005: no key or Groq down → `503`, Groq's
  own rate limit → `429`.
- **R6.** Meals added through R4 show in `GET /api/meals` and `GET /api/meals/{id}` like imported ones,
  with nutrition per serving derived as before.

**Frontend**

- **R7.** On the homepage pane, under *Not sure what to cook? Tap the hat and tell the chef.*, a third
  quiet line *+ Add your own meal* links to `/meals/new`. At the end of the Meal list a last row in the
  list's thin style, *+ Add a meal*, links there too (on phones it is the only way in).
- **R8.** `/meals/new` shows the form in the detail pane (full screen on phones), the list staying on the
  left: **Name**, **Servings** (typed, or counted with − and + from 1 to 100), **Ingredients**,
  **Preparation**, **Save**.
- **R9.** An Ingredient row: a Food picker, a quantity and a unit (the Food's `g`/`ml` and its Measures),
  and a ×. The picker filters the catalog as you type; its last option is *Add "…" as a new food* unless
  the text matches a Food exactly. *+ Add ingredient* adds a row.
- **R10.** Choosing *Add "…" as a new food* calls R2 and the row shows:
  - while waiting: *The chef is weighing it…*;
  - on success: the Food as the chef named it, and one quiet green line *New food added, nutrition
    estimated* with a *Details* toggle that shows the six Nutrient Amounts per 100 of its unit followed
    by *estimated by the chef* (read-only). A Food that already existed is simply picked;
  - not a food: *The chef doesn't think that's a food.*;
  - `429`: the backend's own sentence, so the day limit reads *You have added enough new foods for today.
    Try again tomorrow.* and Groq's limit *Too many requests to the chef. Try again later.*;
  - `503`, network: *The chef is off — pick a food from the list.*
- **R11.** Preparation: numbered steps, *+ Add step*, a × on each. Steps and Ingredients are reordered by
  dragging a faint ⋮⋮ handle at their left (mouse and touch), or from the keyboard: focus the handle,
  Space, ↑/↓, Space; moves are announced to screen readers.
- **R12.** Before sending, the form checks the R4 rules and shows one short message next to the first
  field that breaks one. A `422` from the backend shows its `error` at the top of the form; `429` shows
  *You've added enough for today, try tomorrow*; `503`/network *Couldn't save, try again*. Nothing typed is
  lost on a failure.
- **R13.** After a successful save, the browser shows the new Meal's page and the list includes it.

## Design

### Backend (`pinch-backend`)

- **Platform:** `GroqApi` moves from `Assistant/Infrastructure/Groq` to `Platform/Infrastructure/Groq` and
  throws its own `GroqUnavailable` / `GroqBusy`; the Assistant's Groq adapters map them to `ChefUnavailable`
  / `ChefBusy` as today, so the Assistant's behaviour does not change.
- **Nutrition, Domain:** `Food` keeps its invariants; Measures can be passed to its constructor (as the
  import does). `FoodRepository` gains `all()` and `byName()` (case-insensitive). `Meal` keeps its
  invariants and gets the R4 caps that are domain rules (yield ≥ 1, ≥ 1 Ingredient, ≥ 1 step).
- **Nutrition, Application:**
  - Port `NutrientEstimator::estimate(string $name): ?FoodEstimate` (null = not a food; `FoodEstimate` =
    name, unit, per-100 amounts by Standard Nutrient code, Measures), throwing `EstimatorUnavailable` /
    `EstimatorBusy`.
  - Port `AddingPolicy` with `allowMeal(Caller)` and `allowFoodEstimate(Caller)` (IP inside, as in the
    Assistant).
  - Use cases `ListFoods`, `AddFood` (find by name → policy → estimate → R3 check → find by estimated name
    → store; the last two in one transaction, so no database transaction stays open during the chef's call) and `AddMeal` (caps → load Foods and Measures → `new Meal` → policy →
    store, so only a valid Meal counts).
- **Nutrition, Infrastructure:** `GroqNutrientEstimator`: the same chat model, `tool_choice: required`,
  one tool `estimate(isFood, name, unit, per100{…six}, measures[{name, amount}])`; the prompt asks for
  typical values per 100 g/ml of the raw or as-sold Food. `IpAddingPolicy` with two `fixed_window`
  limiters, `meal_add_per_day: 10` and `food_estimate_per_day: 10`, in `config/packages/rate_limiter.yaml`.
- **Nutrition, UI:** `FoodsController` (`GET`, `POST /api/foods`); `MealsController` gains
  `POST /api/meals`. Errors map as in R2–R5; messages from Groq never reach a client.
- **Architecture:** backend ADR 0009 records that Nutrition depends on an AI estimate for new Foods and
  shares the Groq client through Platform. The Assistant still never changes Nutrition (ADR 0008 holds).

### Frontend (`pinch-frontend`)

- `src/lib/foods.ts`: `listFoods`, `addFood` (result kinds: `food`, `notFood`, `off`).
- `src/lib/meals.ts`: `addMeal` (result kinds: `added`, `invalid` with the message, `tooMany`, `failed`).
- `src/app/(cookbook)/meals/new/page.tsx`: loads the catalog on the server, renders `MealForm`.
- `src/components/cookbook/MealForm.tsx`: fields, client-side checks (R12), save, redirect and refresh of
  the list (R13).
- `src/components/cookbook/FoodPicker.tsx`: the combobox (R9, R10), ARIA combobox pattern.
- `src/components/cookbook/SortableList.tsx`: `@dnd-kit/core` + `@dnd-kit/sortable` with the handle,
  mouse and touch sensors (R11); used for both lists. The keyboard (Space, ↑/↓, Space) is handled on the
  handle itself with an `aria-live` line, since dnd-kit's keyboard sensor moves by measured positions
  that tests can't check.
- `src/lib/revalidate.ts`: a server action that expires the Meal list's cache tag after a save (R13).
- `ChefWelcome.tsx` and `MealList.tsx`: the + lines (R7).
- The look follows `docs/design.md`: the thin lines and neutral greys already in use, no new colours.

### Domain model

The Nutrition rules say where Nutrient Amounts come from: from Pinch, never from the person adding a
Food; a Food added through the app has them estimated by the Chef. Food names are singular English.

## Decisions

- **Open to anyone** — Pinch is a portfolio piece for people to click through; per-IP day limits keep a
  script from flooding the database. Rejected: an owner passcode (friction for visitors), waiting for
  accounts.
- **Nutrition only from Pinch, estimated by the chef on the server** — Foods are a shared catalog reused
  across Meals, so nobody's typing should set their numbers. Rejected: hand-entered or editable amounts.
- **A new Food is stored at once, the Meal refers to it by id** — the browser never carries Nutrient
  Amounts, so they cannot be forged. Cost: a form left unsaved leaves its new Foods in the catalog; they
  are real foods, so that is acceptable. Rejected: creating Foods on save (the estimate would round-trip
  through the browser, or stay unseen until then).
- **Match by name before and after the chef** — the exact match saves a chef call; the match on the
  chef's English name catches "garlic cloves" or "czosnek" → *Garlic*.
- **No "estimated" flag on Food** — all catalog nutrition is Pinch's, the imported Foods included. A
  review step, if ever wanted, gets its own spec.
- **The estimator is Nutrition's port, not the Assistant's** — keeps ADR 0008: the Assistant only reads
  Nutrition. Rejected: the Assistant creating Foods.
- **Sanity checks on the estimate** — a model can return nonsense numbers; R3's bounds are physical facts
  per 100 g, cheap to check.
- **English Food names now, translations later** — Ingredients point to Food ids, so names in other
  languages can be added beside the English one without touching Meals.
- **`@dnd-kit` for reordering** — native HTML drag-and-drop does not work on touch; dnd-kit is small and
  has keyboard and screen-reader support.

## Verification

- Backend, test-first: unit tests for `AddFood` (exact match skips the chef, not a food, estimate fails
  R3, estimated name exists, stored) and `AddMeal` (caps, unknown Food, foreign Measure, policy refused)
  with fake ports; `GroqNutrientEstimator` against `MockHttpClient` (request shape, tool call → estimate,
  not a food, missing key, 429/5xx); `WebTestCase` for R1, R2, R4, R5 status codes and shapes, R6 (an added
  Meal shows in the list with nutrition). Assistant tests still pass after the `GroqApi` move. `composer
  test`, `stan`, `deptrac`, `cs-check` pass.
- Manual with the real key: "Apple", "garlic cloves", "czosnek", "olive oil" (ml), "my keyboard",
  "pierogi"; check names, units, Measures and numbers against a label.
- Frontend: Vitest for `foods.ts` and `meals.ts` (requests and result kinds), `FoodPicker` (filtering,
  exact match hides the new-food option, the four R10 states), `MealForm` (R12 checks, failures keep the
  input), `SortableList` keyboard reordering. Lint, typecheck, format, test pass.
- Manual on the Vercel preview: Chrome, Safari, Firefox at 375 px and 1280 px; add a Meal with an existing
  Food, a Measure and a new Food; drag steps with mouse and touch; reorder by keyboard; land on the new
  Meal with nutrition.

## Tasks

- [x] T1. Domain model: where Nutrient Amounts come from, English Food names
  (`pinch: docs/domain/domain-model.md`).
- [x] T2. Backend ADR 0009 (`pinch-backend: docs/adr/0009-…`).
- [x] T3. Backend: move `GroqApi` to Platform with its own exceptions; Assistant adapters map them
  (`pinch-backend: src/Platform/`, `src/Assistant/Infrastructure/Groq/`, tests).
- [x] T4. Backend, test-first: `ListFoods`, `GET /api/foods` (`src/Nutrition/`, `tests/Nutrition/`).
- [x] T5. Backend, test-first: `NutrientEstimator`, `GroqNutrientEstimator`, `AddingPolicy`, `AddFood`,
  `POST /api/foods`, limiters (`src/Nutrition/`, `config/packages/rate_limiter.yaml`, tests).
- [x] T6. Backend, test-first: `AddMeal`, `POST /api/meals` (`src/Nutrition/`, tests).
- [x] T7. Smoke test locally with the real key; tune the estimate prompt with the user.
- [x] T8. Update `backend/AGENTS.md`; open the backend PR; review fixes and replies; user merges; check
  production.
- [x] T9. Frontend: `foods.ts`, `meals.ts` `addMeal`, `SortableList`, `FoodPicker`, `MealForm`,
  `/meals/new`, the + lines, tests (`pinch-frontend: src/lib/`, `src/components/cookbook/`, `src/app/`).
- [x] T10. Walk the manual verification on the preview with the user; fix what breaks.
- [x] T11. Update `frontend/AGENTS.md`, `docs/design.md`, the meta `AGENTS.md`; open the frontend PR;
  review fixes and replies; user merges; bump both submodules in `pinch`; spec → Implemented.
