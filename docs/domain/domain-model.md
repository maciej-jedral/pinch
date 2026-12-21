# Domain model

Pinch records what a person eats and adds up its nutrition. This file defines the ubiquitous language:
every entity, API field, UI label and calculation uses these terms.

**Scope.** A Portion records what was eaten, not a plan. There are no meal slots (breakfast, lunch, …).
The model has no User: ownership is outside the domain. It has two bounded contexts:

- **Nutrition** (`backend/src/Nutrition/`) — Foods, Meals, Portions and their nutrition: everything from
  [Model](#model) to [Glossary](#glossary). When and where to split it:
  [backend ADR 0007](../../backend/docs/adr/0007-layers-inside-bounded-contexts.md) → Consequences.
- **Assistant** (`backend/src/Assistant/`) — the Chef, who answers what a person asks for: see
  [Assistant](#assistant). It reads Meals from Nutrition and never changes them; Nutrition does not know it
  exists ([backend ADR 0008](../../backend/docs/adr/0008-assistant-context.md)).

## Model

```mermaid
classDiagram
    direction TB

    class Portion {
        date
        quantity : servings, g/ml or a Measure
        nutrition()
    }

    class Meal {
        name
        yield : N servings
        preparation : ordered steps
        nutritionPerServing()
        diet()
    }

    class Ingredient {
        position : order in the Meal
        quantity : g/ml or a Measure
    }

    class Food {
        name
        unit : g or ml
        categories : Plant, Dairy, Egg, Honey, Fish, Meat
    }

    class Measure {
        <<entity inside Food>>
        name : egg, clove, tbsp
        amount : in the Food's unit
    }

    class NutrientAmount {
        <<value object>>
        amount : per 100 of the Food's unit
    }

    class Nutrient {
        name
        unit : kcal, g, mg, µg
    }

    Portion --> Meal : of a
    Portion --> Food : or of a
    Meal "1" *-- "1..*" Ingredient : made of
    Ingredient --> Food : of
    Food "1" *-- "0..*" Measure : counted in
    Food "1" *-- "6..*" NutrientAmount : nutrition
    NutrientAmount --> Nutrient : of
```

## Invariants

Enforced by the aggregate on every change.

- **Food** reports all six Standard Nutrients: Energy (kcal), Protein, Carbohydrate, Sugar, Fat, Fibre (g).
  Any other Nutrient (Salt, Vitamin D, …) is present only when known.
- **Food** reports each Nutrient at most once.
- **Food** has at least one Food Category, each at most once.
- **Food** has no two Measures whose names differ only in case, and no Measure named `g` or `ml`
  ("3 g" would be ambiguous).
- **Meal** has at least one Ingredient, a yield of at least one serving and a Preparation of at least one
  step.
- **Meal** keeps its Ingredients in order, and an Ingredient given in a Measure uses one of its own
  Food's Measures.
- **Portion** is of exactly one thing: a Meal or a Food.

Catalog rules, checked across Foods rather than by one aggregate:

- Food names are unique, ignoring case.
- Food names are singular English: *Garlic*, not *garlic cloves* or *czosnek*.

## Nutrition rules

- Nutrient Amounts are entered once, on the Food, per 100 g or 100 ml as printed on the label. Ingredient,
  Meal and Portion never store nutrition; they scale and sum per Nutrient.
- Nutrient Amounts come from Pinch, never from the person adding a Food: a Food added through the app has
  them estimated by the Chef, who also refuses things that are not food.
- A quantity given in a Measure is converted to the Food's unit before scaling (3 egg × 50 g = 150 g).
- A missing Nutrient Amount means unknown, not zero. Totals of a non-standard Nutrient are a lower bound and
  state their coverage ("Salt 2.25 g, from 1 of 3 Portions"). Standard Nutrient totals are always complete.
- Energy is stored as labelled, never derived from the macronutrients.

## Diet rules

- Food Categories come from Pinch, never from the person adding a Food, like Nutrient Amounts: the seed
  data sets them, and a Food added through the app has them set by the Chef.
- A Meal's Diet is derived from its Ingredients' Foods and never stored:
  - **vegan** when every Food has only Plant;
  - otherwise **vegetarian** when no Food has Meat or Fish;
  - otherwise none.
- A Food Category says what a Food is in the everyday sense: Parmesan is Dairy, Curry paste (with shrimp
  paste) is Plant and Fish. Finer points such as rennet or gelatine are not modelled.

**Derived views**, not concepts: the calendar is Portions grouped by date; daily totals are the
per-Nutrient sum of a date's Portions; how often a Meal is eaten is the count of its Portions.

## Example

Stored data only, using the model's field names. Protein only; the other standard Nutrient Amounts are
omitted. Values are illustrative.

```mermaid
flowchart TB
    P1["<b>Portion</b><br/>date: 2026-12-15<br/>quantity: 1.5 servings"]
    P2["<b>Portion</b><br/>date: 2026-12-15<br/>quantity: 1 egg"]

    M["<b>Meal</b><br/>name: Spaghetti carbonara<br/>yield: 2 servings"]

    I1["<b>Ingredient</b><br/>quantity: 200 g"]
    I2["<b>Ingredient</b><br/>quantity: 100 g"]
    I3["<b>Ingredient</b><br/>quantity: 3 egg"]
    I4["<b>Ingredient</b><br/>quantity: 10 tbsp"]

    F1["<b>Food</b><br/>name: Spaghetti<br/>unit: g"]
    F2["<b>Food</b><br/>name: Guanciale<br/>unit: g"]
    F3["<b>Food</b><br/>name: Egg<br/>unit: g"]
    F4["<b>Food</b><br/>name: Pecorino<br/>unit: g"]

    MS3["<b>Measure</b><br/>name: egg<br/>amount: 50"]
    MS4["<b>Measure</b><br/>name: tbsp<br/>amount: 5"]

    NA1["<b>NutrientAmount</b><br/>amount: 13"]
    NA2["<b>NutrientAmount</b><br/>amount: 9"]
    NA3["<b>NutrientAmount</b><br/>amount: 13"]
    NA4["<b>NutrientAmount</b><br/>amount: 26"]

    N["<b>Nutrient</b><br/>name: Protein<br/>unit: g"]

    P1 -- of a --> M
    P2 -- or of a --> F3
    M -- made of --> I1 & I2 & I3 & I4
    I1 -- of --> F1
    I2 -- of --> F2
    I3 -- of --> F3
    I4 -- of --> F4
    F3 -- counted in --> MS3
    F4 -- counted in --> MS4
    F1 -- nutrition --> NA1
    F2 -- nutrition --> NA2
    F3 -- nutrition --> NA3
    F4 -- nutrition --> NA4
    NA1 & NA2 & NA3 & NA4 -- of --> N
```

Derived values (computed, never stored):

| | Calculation | Protein |
|---|---|---|
| Ingredient 200 g Spaghetti | 200/100 × 13 | 26.0 g |
| Ingredient 100 g Guanciale | 100/100 × 9 | 9.0 g |
| Ingredient 3 egg | 3 × 50 = 150 g → 150/100 × 13 | 19.5 g |
| Ingredient 10 tbsp Pecorino | 10 × 5 = 50 g → 50/100 × 26 | 13.0 g |
| Meal, per serving | 67.5 / 2 | 33.75 g |
| Portion 1.5 servings | 1.5 × 33.75 | 50.6 g |
| Portion 1 egg | 50/100 × 13 | 6.5 g |
| Daily total 2026-12-15 | 50.6 + 6.5 | 57.1 g |

Diet: Spaghetti is Plant, Guanciale Meat, Egg Egg and Pecorino Dairy. Guanciale is Meat, so Spaghetti
carbonara's Diet is none.

## Glossary

**Meal** — a named, reusable thing you eat: "spaghetti carbonara". Made of Ingredients and makes a yield
of N servings; its nutrition is derived. What people call a recipe is a Meal with its Ingredients.
_Avoid_: recipe, dish, template (except the ways in to adding one, which say "recipe": "+ Add a recipe",
"+ Add your own recipe", the form's heading "Add a recipe", the chef line's "Paste a recipe…")

**Ingredient** — a Food in a quantity, as part of a Meal. Not a thing on its own: the same egg is a Food in
the catalog and an Ingredient in an omelette.
_Avoid_: component, food

**Food** — a catalog item with nutrition per 100 g or 100 ml: egg, pasta, olive oil. Its unit (g or ml) is
fixed. Eaten on its own (a Portion of egg) or inside a Meal (as an Ingredient).
_Avoid_: ingredient, product, item, grocery

**Measure** — a household way of counting a Food, defined in its unit: "1 egg = 50 g", "1 clove = 5 g".
A Food can have several, each with its own identity inside the Food, so an Ingredient or a Portion keeps
pointing to it when it is renamed. Ingredients and Portions can be given in Measures.
_Avoid_: piece, household unit, serving size

**Portion** — a quantity of a Meal or a Food eaten on a date. The thing on the calendar.
_Avoid_: meal, entry, intake, log, serving

**Serving** — the unit a Meal is measured in, not a concept of its own. A Meal yields N servings; a Portion
of a Meal is, for example, 1.5 servings.

**Preparation** — the how-to on a Meal: one or more steps of free text, in order (oven temperature goes in
a step). Every Meal has one. Steps are numbered by their order; nutrition does not depend on it.
_Avoid_: recipe, instructions, method

**Nutrient** — a kind of value reported about a Food, with a unit: Protein (g), Vitamin D (µg).
_Avoid_: macro, nutrition, vitamin

**Standard Nutrient** — one of the six Nutrients every Food must report. Defined by the Food invariant, not
by a flag on Nutrient.
_Avoid_: mandatory nutrient, core nutrient, macro

**Nutrient Amount** — how much of one Nutrient a Food has per 100 of its unit.
_Avoid_: nutrition value, nutrition fact

**Food Category** — what a Food is made of, in the everyday sense: Plant, Dairy, Egg, Honey, Fish
(seafood included) or Meat. A mixture like Pesto has several (Plant and Dairy).
_Avoid_: type, group, tag, label

**Diet** — what a Meal suits, vegan or vegetarian, worked out from its Foods' Categories. A Meal may have
none.
_Avoid_: dietary label, badge

## Assistant

A person Asks the Chef, by voice or in writing; the Chef answers with a Chef Reply that says what it heard
and what to do. An Ask is either about finding Meals, where the Chef sees each Meal's name, its Diet and the
names of its Ingredients' Foods and nothing else, or about one Meal, where the Chef sees that Meal's recipe
(name, servings, Diet, Ingredients with quantities, Preparation, nutrition per serving) and the
Conversation so far, and answers in words. An Ask may also fill or change a Meal Draft, where the Chef sees the draft and the
words, never the Food catalog.

```mermaid
classDiagram
    direction LR

    class Ask {
        words : spoken or typed
    }

    class ChefReply {
        <<value object>>
        heard : the words as understood
        message : the answer in words, or none
        language : of the message
    }

    class Conversation {
        about : one Meal
    }

    class Exchange {
        <<value object>>
        heard
        message
    }

    class Action {
        <<interface>>
    }

    class SearchMeals {
        <<value object>>
        mealIds : best first
    }

    Ask --> ChefReply : answered by
    ChefReply "1" *-- "0..*" Action : asks to
    Action <|.. SearchMeals
    class MealDraft {
        <<value object>>
        name : or blank
        servings : or blank
        ingredients : Food name, quantity or blanks
        steps
    }

    Conversation "1" *-- "0..*" Exchange : oldest first
    Ask --> Conversation : may continue
    Ask --> MealDraft : may fill or change
```

Rules:

- A Chef Reply names only Meals that exist; anything else the Chef names is dropped.
- The Chef takes a Meal's Diet from Pinch and does not work it out again from Food names: a vegan Ask gets
  only vegan Meals, a vegetarian Ask vegan or vegetarian ones.
- A request that is not about food gets a Chef Reply with no Actions.
- An Ask with no words (silence) gets an empty `heard` and no Actions; the Chef is not asked.
- An Ask about a Meal gets a `message` in the language it was asked in, and no Actions. The Chef answers
  about that Meal only and does not change it.
- The Chef sees only the latest Exchanges of a Conversation; how many is a setting.
- A Caller may Ask only as often as the usage policy allows.
- An Ask about a Meal Draft gets the whole draft back with a `message` saying what changed. The Chef
  changes only what was asked and leaves blank what the words don't say; it never saves the Meal. Its
  Ingredients are matched to Foods by name (ignoring case) in Pinch, not by the Chef; the Chef reads Food
  names from Nutrition and never changes Foods.

**Chef** — the one who answers an Ask: understands Polish or English, spoken or typed, and turns it into
Actions. Today an AI model; which one is not part of the model.
_Avoid_: assistant, bot, AI, agent

**Ask** — one request to the Chef: what a person said or typed, as one piece. An Ask for Meals stands
alone; an Ask about a Meal may continue a Conversation.
_Avoid_: query, prompt, message, command

**Chef Reply** — the Chef's answer to one Ask: `heard` (the words as understood: the transcript, or the
typed text), its Actions in order, and a `message`: the answer in words, with its `language` (`pl` or
`en`), given only for an Ask about a Meal.
_Avoid_: response, answer, result

**Action** — one thing a Chef Reply asks the app to do. Each kind has its own fields; a client acts on the
kinds it knows and ignores the rest. The only kind today is **Search Meals**: show these Meals, best match
first (possibly none).
_Avoid_: command, intent, tool call

**Conversation** — the Asks about one Meal and their answers, as a list of Exchanges, oldest first. Kept by
the client, not by Pinch: each Ask carries the Conversation so far.
_Avoid_: chat, thread, session

**Exchange** — one Ask about a Meal and the Chef's answer: what was heard and the `message`.
_Avoid_: turn, message pair

**Meal Draft** — a Meal being written: it may have blanks and Ingredients whose Food is only a name, not
yet in the catalog. Held by the client, never stored by Pinch; the Chef fills or changes it on request,
and the person saves it as a Meal.
_Avoid_: form, recipe draft, template

**Caller** — who is Asking, as far as limits are concerned. Today the client's IP address; later a person
with an account. Opaque to everything except the usage policy, which decides how often a Caller may Ask.
_Avoid_: user, client, requester
