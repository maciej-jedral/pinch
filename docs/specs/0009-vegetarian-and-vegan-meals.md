# 0009. Vegetarian and vegan Meals

- **Status:** Implemented
- **Date:** 2026-12-21
- **Implemented in:** https://github.com/maciej-jedral/pinch-backend/pull/17, https://github.com/maciej-jedral/pinch-frontend/pull/20

## Problem

Nothing in Pinch says whether a Meal is vegetarian or vegan. A person has to read the Ingredients and
judge each Food themselves, and a Food's name doesn't always tell ("Curry paste" usually has shrimp in it).
Pinch already holds every Meal's Foods, so it can work this out and show it.

## Goals

- Each Food says what it is made of, in **Food Categories**: Plant, Dairy, Egg, Honey, Fish, Meat.
- A Meal's **Diet** (vegan, vegetarian or neither) is worked out from its Foods' Categories on read and
  never stored, like its nutrition.
- A vegan Meal shows a sprout and a vegetarian Meal shows a leaf, in leaf green, in the Meal list and on
  the Meal's page. A Meal shows only one of them, the stricter it earns.
- Food Categories come from Pinch, never from the person adding a Food: the seed data sets them, and the
  chef sets them for a Food added through the app.
- The chef knows each Meal's Diet: searching for "something vegetarian" or "coś wegańskiego" finds Meals
  by their Diet, not by guessing from Food names (spec 0005), and on a Meal's page "is this vegan?" is
  answered from it (spec 0006).

## Non-goals

- Filtering or sorting the list by Diet.
- The chef seeing Food Categories, or using Diet while filling a Meal Draft (spec 0008).
- Search by Diet without the chef (a filter in code). The chef still decides which Meals match an Ask.
- Other diets (dairy-free, pescatarian, gluten-free, …) and allergens.
- Showing Food Categories anywhere in the UI, e.g. beside Ingredients or in the Food picker.
- A Diet preview in the add-a-Meal form (spec 0007) or the Meal Draft (spec 0008).
- Rennet, gelatine, bone-char sugar, wine fining and similar finer points. A Category says what a Food is
  in the everyday sense: Parmesan is Dairy.
- Changing a Food's Categories by hand, or editing Foods at all.

## Requirements

**Backend**

- **R1.** Every Food has a non-empty set of Food Categories from `plant`, `dairy`, `egg`, `honey`, `fish`
  (seafood included), `meat`, with each at most once. A Food that breaks this is refused by the domain.
- **R2.** A Meal's Diet is:
  - `vegan` when every Ingredient's Food has only `plant`;
  - otherwise `vegetarian` when no Ingredient's Food has `meat` or `fish`;
  - otherwise none.
- **R3.** `GET /api/meals` gives each Meal `"diet": "vegan" | "vegetarian" | null`. `GET /api/meals/{id}`
  gives the same field.
- **R4.** `GET /api/foods` and `POST /api/foods` give each Food `"categories": [...]` in the R1 order
  (plant, dairy, egg, honey, fish, meat). A Meal's detail is unchanged apart from `diet`: its Ingredients
  name their Food and nothing more.
- **R5.** `POST /api/foods`: the chef's estimate also gives the new Food's Categories. An estimate with no
  Categories, or with an unknown one, is not stored and gets `503`, like a failed nutrition check (spec
  0007 R3). A request that sends Categories has them ignored.
- **R6.** `data/meals.json` gives each Food `"categories": [...]`. `app:import-meals` refuses a Food
  without valid Categories, naming it.
- **R7.** After the migration, every Food in the database has its Categories. The 68 seed Foods get the
  values in **Seed Categories** below. If the database holds a Food outside that list, the migration
  stops with an error that names it, and nothing changes.

**Chef**

- **R8.** For an Ask for Meals, the chef sees each Meal's Diet beside its name and Foods. Asked for vegan
  Meals, it names only Meals whose Diet is vegan. Asked for vegetarian Meals, it names only Meals whose Diet
  is vegan or vegetarian. In both cases it finds every such Meal that fits the rest of the Ask.
- **R9.** For an Ask about a Meal, the chef sees the Meal's Diet with its recipe and answers questions like
  "is this vegetarian?" or "czy to jest wegańskie?" from it. When a Meal has no Diet, or is vegetarian but
  not vegan, it can say which Ingredients are the reason.

**Frontend**

- **R10.** In the Meal list, a vegan Meal's row ends with a sprout and a vegetarian Meal's row with a leaf,
  at the right edge. A Meal with no Diet shows nothing there. The mark has the accessible name and tooltip
  "Vegan" or "Vegetarian".
- **R11.** On a Meal's page the same mark is followed by the word "Vegan" or "Vegetarian", on the line
  with "Serves N". A Meal with no Diet shows neither.
- **R12.** Both marks follow `docs/design.md` Icons (thin line, `currentColor`) and use a new green colour
  token `--diet`, separate from `--added`. Their colour and shape don't change on hover.

## Seed Categories

Every seed Food not listed here is `plant`.

| Food | Categories |
|---|---|
| Bacon, Beef mince, Chicken breast, Chorizo, Guanciale | meat |
| Prawns, Salmon, Tuna | fish |
| Curry paste | plant, fish |
| Butter, Cheddar, Cream, Feta, Greek yogurt, Milk, Mozzarella, Parmesan, Pecorino | dairy |
| Pesto | plant, dairy |
| Egg | egg |
| Egg noodles, Mayonnaise | plant, egg |
| Honey | honey |

This gives the 29 seed Meals:

- **vegan (2):** Tomato & garlic pasta; Peanut butter & banana toast.
- **vegetarian (15):** Overnight oats; Banana oat pancakes; Avocado toast with a fried egg; Greek yogurt
  with honey & blueberries; Apple cinnamon porridge; Classic pancakes; Shakshuka; Greek salad; Caprese
  salad; Pesto pasta with cherry tomatoes; Mushroom risotto; Vegetable fried rice; Crispy tofu, broccoli &
  peanut noodle stir-fry; Quinoa, sweet potato & black bean bowl with lime yogurt; Minestrone.
- **neither (12):** the rest.

## Design

### Domain model (`pinch: docs/domain/domain-model.md`)

- `Food` gains `categories : Plant, Dairy, Egg, Honey, Fish, Meat`, and `Meal` gains `diet()`.
- Assistant: an Ask for Meals sees each Meal's name, Diet and the names of its Ingredients' Foods. An Ask
  about a Meal sees its Diet with the recipe.
- Invariant: a Food has at least one Food Category, each at most once.
- New rule beside the Nutrition rules: Food Categories come from Pinch, like Nutrient Amounts. Diet is
  derived and never stored.
- Glossary: **Food Category**: what a Food is made of, in the everyday sense; a mixture like Pesto has
  several. _Avoid_: type, group, tag, label. **Diet**: what a Meal suits, vegan or vegetarian, worked out
  from its Foods' Categories; a Meal may have none. _Avoid_: dietary label, badge.
- Example: Spaghetti carbonara's Foods are Plant, Meat, Egg and Dairy, so its Diet is none.

### Backend (`pinch-backend`)

- **Domain:** enum `FoodCategory` (`plant`, `dairy`, `egg`, `honey`, `fish`, `meat`, in that order).
  `Food` takes `list<FoodCategory>` in its constructor, enforces R1 and stores the codes in a
  `categories` JSON column. It exposes `categories()`, in enum order. Enum `Diet` (`vegan`,
  `vegetarian`). `Meal::diet(): ?Diet` applies R2 to its Ingredients' Foods.
- **Migration:** adds `food.categories` (JSON, nullable). It sets the R7 values by name, ignoring case,
  then checks that no row is left without Categories (otherwise it throws and the transaction rolls back),
  then makes the column `NOT NULL`.
- **Application:** `ListMeals`, `GetMeal` and `FoodView` carry `diet` / `categories`. `FoodEstimate` gains
  `categories: list<string>`, which `AddFood` checks and maps to the enum before `new Food`. A failed check
  is an `EstimateRejected`, as today. `ImportMeals` reads `categories`.
- **Infrastructure:** in `GroqNutrientEstimator` the `estimate` tool gains `categories`: an array of the
  six codes, required when `isFood`. The prompt says what each means and that a Food may be several (a
  mixture like pesto is plant + dairy, curry paste with shrimp paste is plant + fish).
- **Data:** `data/meals.json` gets `categories` on every Food (Seed Categories above).
- `backend/AGENTS.md` and the API notes describe the new fields.

### Assistant (`pinch-backend: src/Assistant/`)

- `ListMealOutlines` (Nutrition) gives each outline `diet: 'vegan' | 'vegetarian' | null`. `MealOutline`
  gains `?string $diet`. `NutritionMealCatalog` passes it through. The Assistant gets Diet as a value from
  Nutrition and does not work it out itself (ADR 0008 holds).
- `GroqChef::PROMPT`: the Meal lines become `key | name | Diet | Foods`, with `-` for none. The rule
  "nothing with meat for a vegetarian" is replaced by: vegan asks get only Meals marked vegan; vegetarian
  asks get Meals marked vegan or vegetarian; Diet decides, not the Food names.
- `MealRecipe` gains `?string $diet`. `GroqChef::recipe()` adds a line `Diet: vegan`,
  `Diet: vegetarian (not vegan)` or `Diet: neither vegetarian nor vegan`. `MEAL_PROMPT` says that Diet
  is Pinch's own judgement and the chef answers diet questions from it.

### Frontend (`pinch-frontend`)

- `src/lib/meals.ts` (and `foods.ts`): `diet` on the Meal types, `categories` on Food. Categories are
  typed and passed through, not shown.
- `src/components/cookbook/DietMark.tsx`: `LeafIcon` (one leaf with a midrib) and `SproutIcon` (two leaves
  on a short stem), 32 × 32 viewBox, stroke 1.5, `aria-hidden`. The wrapper `<span role="img"
  aria-label title>` carries the name. Size: 16 px in the list, and 16 px with the word on the Meal's page.
- `MealList.tsx`: the mark at the row's right edge, `ml-auto`, `shrink-0`. Long names wrap as before; the mark sits beside their first line.
- `MealDetail.tsx`: the mark and word after "Serves N", separated like the existing secondary text.
- `src/app/globals.css`: `--diet: #3f9a55` mapped to `--color-diet`. `docs/design.md`: a Colour row "A
  Meal's Diet mark", and the icon list gains the leaf and sprout.

## Decisions

- **Categories on Food, Diet derived for the Meal**: vegan and vegetarian describe a whole Meal, not one
  Food, so they follow from what its Foods are made of, like nutrition follows from Nutrient Amounts.
  Rejected: a `vegetarian` flag on Food (can't give vegan); a stored flag on Meal (goes stale when a Food
  changes); guessing from Food names.
- **A set, not one Category**: Pesto, Mayonnaise, Egg noodles and Curry paste are mixtures. With one
  Category Pesto would be wrong for vegan or for any later dairy-free.
- **Egg and Honey are their own Categories**: Egg isn't Dairy. Honey is the common vegetarian-but-not-vegan
  Food. Fish covers seafood.
- **Everyday sense, no finer points**: Parmesan is Dairy and so vegetarian. The Categories can't express
  rennet, and adding that would be a different model.
- **Curry paste is plant + fish**: a typical Thai paste has shrimp paste. It is better for a leaf to be
  missing from a vegetarian Meal than shown on one with shrimp in it.
- **Pinch sets Categories, the chef for new Foods**: the same rule as Nutrient Amounts. The estimate call
  already exists, so this adds a field, not a call.
- **The migration backfills by name and refuses unknowns**: production holds exactly the 68 seed Foods
  today (checked 2026-12-21). A Food added before deploy would stop the migration rather than get a guess.
- **One mark per Meal, two shapes**: vegan is a stricter vegetarian, so showing both would repeat itself.
  A different shape reads better at 16 px than outline vs filled. The word on the Meal's page leaves no
  doubt.
- **The chef reads Diet, it doesn't work it out**: Pinch has already decided each Meal's Diet. Letting
  the model guess again from Food names would disagree with the leaf ("Curry paste" sounds vegetarian).
  Diet goes into the prompt as a column, so search still understands everything else in the Ask.
  Rejected: filtering Meals in code before the chef (it would need to parse diet words out of the Ask
  first).
- **Its own green**: `--added` means "the chef just added this Food". The Diet mark needs its own token, a
  clear leaf green beside grey text (the first, quieter sage was hard to see).

## Verification

- Backend, test-first: unit tests for `Food` (R1: empty, duplicate, order), `Meal::diet()` (vegan,
  vegetarian with each of dairy/egg/honey, fish, meat, a mixture Food), `AddFood` (Categories missing or
  unknown → rejected; stored with Categories), `ImportMeals` (missing Categories refused).
  `GroqNutrientEstimator` against `MockHttpClient` (tool schema, Categories parsed). `WebTestCase` for R3
  and R4 shapes. The migration runs on a database loaded from `meals.json` without Categories and gives
  the Seed Categories table, and it fails on an extra Food. Then `composer test`, `stan`, `deptrac`,
  `cs-check`.
- Assistant: `GroqChef` against `MockHttpClient`: the search prompt carries the Diet column (`vegan`,
  `vegetarian`, `-`), and the Meal prompt carries the Diet line for each of the three cases.
  `ListMealOutlines` and `NutritionMealCatalog` tests give `diet`.
- Manual chef asks with the real key: "something vegan" (exactly the 2 vegan Meals), "vegetarian dinner",
  "coś wegetariańskiego z jajkiem", "lentil soup for a vegetarian" (none, because of the curry paste); on
  Shakshuka "is this vegan?" (no, egg and Feta); on Tomato & garlic pasta "czy to jest wegańskie?" (tak).
- Manual with the real key: add "tofu" (plant), "halloumi" (dairy), "anchovy" (fish).
- After deploy: `GET /api/meals` on production gives the 2 / 15 / 12 split above.
- Frontend: Vitest for `DietMark` (name and tooltip per Diet, nothing for null), `MealList` and
  `MealDetail` (mark present or absent). Lint, typecheck, format, test pass.
- Manual on the Vercel preview at 375 px and 1280 px: the marks line up at the row's edge, a long name
  wraps with the mark beside its first line, and the green reads clearly beside the greys.

## Tasks

- [x] T1. Domain model: Food Categories, Diet, the invariant, the rule, glossary and example
  (`pinch: docs/domain/domain-model.md`).
- [x] T2. Backend, test-first: `FoodCategory`, `Food` categories, `Diet`, `Meal::diet()`
  (`pinch-backend: src/Nutrition/Domain/`, `tests/`).
- [x] T3. Backend: migration with the Seed Categories backfill and the unknown-Food check; `meals.json`
  categories; `ImportMeals` (`migrations/`, `data/meals.json`, `src/Nutrition/Application/ImportMeals/`,
  tests).
- [x] T4. Backend, test-first: `diet` and `categories` in `ListMeals`, `GetMeal`, `FoodView` and the
  controllers (`src/Nutrition/Application/`, `src/Nutrition/UI/`, tests).
- [x] T5. Backend, test-first: Categories in `FoodEstimate`, `AddFood`, `GroqNutrientEstimator`
  (`src/Nutrition/`, tests).
- [x] T6. Backend, test-first: Diet in `ListMealOutlines`, `MealOutline`, `MealRecipe`,
  `NutritionMealCatalog` and both `GroqChef` prompts (`src/Nutrition/Application/ListMealOutlines/`,
  `src/Assistant/`, tests).
- [x] T7. Smoke test locally with the real key (the Foods and the chef asks in Verification); tune the
  prompts with the user.
- [x] T8. Update `backend/AGENTS.md`; open the backend PR; review fixes and replies; user merges; check
  production (2 / 15 / 12).
- [x] T9. Frontend: types, `DietMark`, `MealList`, `MealDetail`, `--diet`, `docs/design.md`, tests
  (`pinch-frontend: src/`, `docs/design.md`).
- [x] T10. Update `frontend/AGENTS.md`; open the frontend PR; review fixes and replies; user merges; check
  pinchapp.fyi.
- [x] T11. Spec `Implemented`; bump submodules in `pinch`.
