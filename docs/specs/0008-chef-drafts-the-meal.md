# 0008. The chef drafts the Meal

- **Status:** Implemented
- **Date:** 2026-12-18
- **Implemented in:** [pinch-backend#16](https://github.com/maciej-jedral/pinch-backend/pull/16),
  [pinch-frontend#18](https://github.com/maciej-jedral/pinch-frontend/pull/18)

## Problem

Adding a Meal (spec [0007](0007-add-a-meal.md)) means typing every field and picking every Food by hand. A
person who has a recipe in their head or on another page should be able to say or paste it and get the
form filled, then ask for corrections ("you forgot the apple") until it is right, and save it themselves.

## Goals

- On `/meals/new` the chef fills the form from speech, typing or a pasted recipe.
- Later requests change only what was asked and keep everything else, hand edits included.
- The chef never sees the Food catalog: the backend matches Ingredients to Foods by name, so the prompt
  does not grow with the catalog.
- What the recipe doesn't say stays blank for the person to fill.
- The form survives a reload or leaving the page until it is saved or started over.

## Non-goals

- Saving by voice: Save stays a button.
- Adding new Foods without a tap: an unmatched Ingredient waits for the person.
- Fetching recipes from a URL.
- Fuzzy name matching (`pg_trgm`) — exact, case-insensitive match only.
- Languages other than English in the draft; translations stay with issue #1.
- Spoken replies on this page.
- Editing or deleting saved Meals.
- Raising the chef's limits (spec 0005: 10 a minute, 20 a day per Caller).
- Settling the look of the chef line; it will be iterated later.

## Requirements

**Backend**

- **R1.** `POST /api/chef/meal-draft` takes an Ask and the current Meal Draft: JSON `{ "text", "draft" }`
  or `multipart/form-data` with `audio` and `draft` as a JSON string. Audio follows spec 0005's rules
  (1 MB, the same types).
- **R2.** A Meal Draft is `{ "name": string | null, "servings": int | null, "ingredients": [{ "food":
  string, "amount": number | null, "unit": string | null }], "steps": [string] }`, where `unit` is `g`,
  `ml` or a Measure's name. It may be empty. The 0007 caps apply (name ≤ 120 characters, servings 1–100,
  ≤ 40 Ingredients, ≤ 30 steps of ≤ 1000 characters, amount > 0 and ≤ 100 000), and `food` has 1–80
  characters (a Food name's cap), `unit` ≤ 40; blank steps are dropped; `text` is 1–4000
  characters for an empty draft and 1–300 otherwise. A request that breaks them returns `400 { "error" }`.
- **R3.** The reply is `{ "heard": string, "message": string | null, "draft": … }`. Its `draft` has the R2
  shape, except that each Ingredient is `{ "food": string, "foodId": string | null, "amount": number |
  null, "unit": string | null, "measureId": string | null, "metric": { "amount": number, "unit": "g" |
  "ml" } | null }`.
- **R4.** The chef writes the draft in English, from Polish or English input: name, steps and
  Ingredient names (singular English, as Food names). It fills only what the Ask says; a quantity,
  servings or a name that isn't said stays `null`. It does not invent steps.
- **R5.** With a non-empty draft the chef changes only what the Ask asks for; every other field comes
  back as it was sent. `message` is one short English sentence saying what changed ("Added an apple.").
- **R6.** Each returned Ingredient is matched to a Food whose name equals `food`, ignoring case and
  surrounding spaces:
  - matched: `foodId` and `food` are the Food's; a `unit` equal to the Food's unit keeps `amount`; a
    `unit` equal to one of its Measures' names (ignoring case) gives `measureId`; any other unit (or none) uses
    `metric` when its unit is the Food's unit, else `amount` becomes `null`; `unit` is then the Food's
    unit. `metric` is then `null`.
  - unmatched: `foodId` and `measureId` are `null`; `food`, `amount`, `unit` and `metric` are as the chef
    gave them, for the browser to resolve once the Food is added.
- **R7.** Silence returns `heard: ""`, `message: null` and the draft unchanged, without asking the chef.
  An Ask that isn't about this Meal returns the draft unchanged and a short refusal in `message`.
- **R8.** Limits and errors are those of `POST /api/chef`: the same usage policy (one Ask counts once),
  `429` and `503` with `{ "error" }`.

**Frontend**

- **R9.** At the top of `/meals/new`, one line: the hat and a text field that grows with its content.
  Empty form: placeholder *Tell the chef the recipe, or paste it*, up to 4000 characters. Once anything is
  filled: *Tell the chef what to change*, up to 300 characters; a longer paste shows *Start over to paste
  another recipe* and isn't sent. Enter sends; the hat records as in search, for up to 60 seconds here.
- **R10.** While the chef works, the form and the line are locked and the hat thinks as in search, and a pot
  with a spoon stirring covers the whole screen, for at least two seconds however fast the reply.
- **R11.** A reply replaces the whole form. Its `message` shows on the line, quietly, with *Undo*, which
  puts back the form as it was before that reply (one step).
- **R12.** A matched Ingredient fills its row: the Food, the amount and the unit (`g`/`ml` or the
  Measure). An unmatched one shows its name in the Food picker with *Add "…" as a new food* ready as one
  tap (spec 0007 R10); once added, the row takes the unit as R6 would (a Measure of the new Food with that
  name, the Food's unit, or `metric`), else the amount stays blank.
- **R13.** Blank fields stay blank; the 0007 save check (R12 there) points to the first one.
- **R14.** The form (draft, picked Foods, pending names) is kept in `localStorage` until it is saved or a
  quiet *Start over* clears it; a reload or leaving the page keeps it. This applies to forms filled by
  hand too.
- **R15.** Failures show on the line and leave the form as it was: empty `heard` → *I didn't catch
  that*; `429` → *The chef is resting, try again later*; `503`, network → *The chef is off today*;
  microphone refused → *Microphone access is off*.

## Design

### Backend (`pinch-backend`)

- **Nutrition, Application:** use case `FindFoods(list<string> names)`: the Foods whose names equal the
  given ones, ignoring case, as `FoodView` (id, name, unit, Measures). Uses `FoodRepository::byName`.
- **Assistant, Domain:** `MealDraft` (name, servings, `DraftIngredient` list, steps) with the R2 caps;
  `DraftIngredient` (food, amount, unit, foodId, measureId, metric). Value objects; never stored.
- **Assistant, Application:**
  - Port `FoodCatalog::find(list<string> names): array<string, FoodMatch>` (id, name, unit, Measures).
  - `Chef` gains `draft(string $words, MealDraft $draft): DraftReply` (message, draft as named by the
    chef, unmatched).
  - Use case `DraftMeal`: transcribe if audio → empty → return the draft (R7) → `Chef::draft` →
    `FoodCatalog::find` for the Ingredient names → match and resolve units (R6) → reply.
- **Assistant, Infrastructure:**
  - `GroqChef::draft`: the same chat model, `tool_choice: required`, one tool `draft(message, changed,
    name, servings, ingredients[{ name, quantity, unit, metricAmount, metricUnit }], steps)`. The prompt
    carries the current draft as JSON in the tool's own fields and the rules of R4, R5, R7. `changed:
    false` → the sent draft is returned as it was. What the model returns over a cap is left blank, cut
    short or left out rather than failing the Ask.
  - `NutritionFoodCatalog` calls `FindFoods` (ADR 0008: Assistant Infrastructure → Nutrition Application).
- **Assistant, UI:** `ChefController` gets the `meal-draft` route; parsing of `draft` and the caps in one
  place; the usage policy before the use case.

### Frontend (`pinch-frontend`)

- `src/lib/chef.ts`: `draftMeal(ask, draft)` with result kinds `drafted`, `nothingHeard`, `tooMany`,
  `off`.
- `src/components/cookbook/MealForm.tsx`: its state becomes one draft object (so Undo and storage handle
  it whole), locked while the chef works; *Start over*.
- `src/components/cookbook/DraftChef.tsx`: the line (R9–R11, R15), reusing `ChefHat`, `useRecorder` (a
  `maxMs` option, 60 s here), `VoiceDots`.
- `src/components/cookbook/PotSpinner.tsx`: the pot and stirring spoon, CSS animation, respecting
  `prefers-reduced-motion`.
- `src/components/cookbook/useMealDraft.ts`: `localStorage` (`pinch.meal.draft`), cleared on save.
- `src/lib/units.ts`: R6's unit resolution for an Ingredient whose Food was just added (R12).
- `FoodPicker.tsx`: takes a starting text with the new-food option ready.

### Domain model

Assistant section: **Meal Draft** — a Meal being written: may have blanks and unmatched Ingredient names;
held by the client, never stored by Pinch; the Chef fills or changes it on request. Rules: the Chef
changes only what was asked; it never saves; the Chef reads Food names from Nutrition and never changes
Foods.

### Privacy

Recipes and speech go to Groq as in spec 0005; the draft stays in the browser.

## Decisions

- **The chef never sees the catalog; the backend matches names** — the prompt stays the same size with
  1,000 Foods (about 12k tokens, over Groq's free 8k a minute, if sent). Rejected: the catalog in the
  prompt; a shortlist then a second chef call, or a search tool (two or more Groq calls per Ask). Near
  misses come back unmatched; adding them finds the existing Food through 0007's match on the English
  name, at the cost of one estimate.
- **Unmatched Foods wait for a tap** — a pasted recipe would otherwise spend the day's 10 estimates and
  the account's 100 Groq calls at once.
- **A new endpoint in Assistant, not an Action** — a whole form is not something the app does; the
  Assistant still only reads Nutrition (ADR 0008 holds, no new ADR).
- **Whole draft in, whole draft out, with Undo** — the chef sees hand edits, so they survive; Undo covers
  a model that changes too much. Rejected: field-by-field merging.
- **Blanks over guesses** — the person fills what the recipe doesn't say; the save check finds it.
- **Paste once, then short follow-ups** — a second recipe on top of the first would be merged, not
  replaced; *Start over* is the way to begin again. Typing stays for follow-ups.
- **English only** — Food names are English already; Meal names and steps follow until translations.
- **60-second recordings here** — reading out a recipe takes longer than a search's 15 s; at Opus bitrates
  it stays well under the 1 MB cap.
- **No URL fetching** — the server would fetch arbitrary addresses; pasting the text does the same job.

## Verification

- Backend, test-first: `DraftMeal` with fake ports (silence, refusal, matched by name and case, Measure
  by name, metric used or dropped, unmatched kept); `MealDraft` caps; `GroqChef::draft` against
  `MockHttpClient` (request shape with the draft as text, tool call → draft, `changed: false`, 429/5xx);
  `WebTestCase` for R1, R2 (`400`s), R3 shape, R8. `composer test`, `stan`, `deptrac`, `cs-check` pass.
- Manual with the real key: a pasted English recipe, a Polish one, a spoken one; "you forgot the apple"
  after a hand edit (the edit stays); "what's the weather" (refusal, form unchanged).
- Frontend: Vitest for `draftMeal` (request and result kinds), `units.ts`, `useMealDraft` (kept, cleared
  on save and Start over), `DraftChef` (placeholders, 300-character rule, lock, Undo, failures),
  `MealForm` filled from a reply including an unmatched row. Lint, typecheck, format, test pass.
- Manual on the Vercel preview: Chrome, Safari, Firefox at 375 px and 1280 px; paste, speak, correct,
  undo, add an unmatched Food, reload mid-draft, save.

## Tasks

- [x] T1. Domain model: Meal Draft in the Assistant section (`pinch: docs/domain/domain-model.md`).
- [x] T2. Backend, test-first: `FindFoods` (`pinch-backend: src/Nutrition/Application/`, tests).
- [x] T3. Backend, test-first: `MealDraft`, `DraftIngredient`, `FoodCatalog`, `NutritionFoodCatalog`
  (`src/Assistant/`, tests).
- [x] T4. Backend, test-first: `GroqChef::draft` and its prompt (`src/Assistant/Infrastructure/Groq/`,
  tests).
- [x] T5. Backend, test-first: `DraftMeal`, `POST /api/chef/meal-draft` (`src/Assistant/`, tests).
- [x] T6. Smoke test locally with the real key; tune the prompt with the user.
- [x] T7. Update `backend/AGENTS.md`; open the backend PR; review fixes and replies; user merges; check
  production.
- [x] T8. Frontend: `chef.ts` `draftMeal`, `units.ts`, `useMealDraft`, `useRecorder` `maxMs`,
  `PotSpinner`, `DraftChef`, `MealForm` refactor and lock, `FoodPicker` starting text, tests
  (`pinch-frontend: src/lib/`, `src/components/cookbook/`).
- [x] T9. Walk the manual verification on the preview with the user; fix what breaks.
- [x] T10. Update `frontend/AGENTS.md`, `docs/design.md`, the meta `AGENTS.md`; open the frontend PR;
  review fixes and replies; user merges; bump both submodules in `pinch`; spec → Implemented.
