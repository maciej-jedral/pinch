# 0006. Chef at the Meal

- **Status:** Implemented
- **Date:** 2026-12-18
- **Implemented in:** [pinch-backend#14](https://github.com/maciej-jedral/pinch-backend/pull/14),
  [pinch-frontend#14](https://github.com/maciej-jedral/pinch-frontend/pull/14)

## Problem

The chef (spec [0005](0005-ask-the-chef.md)) only finds Meals. Once a Meal is open, questions about it,
such as "how do I know the onion is done?" or "what can I use instead of cream?", have nowhere to go. Pinch
is meant to be voice-driven, and a cook with busy hands is the case where talking beats typing.

## Goals

- On a Meal's page, tap the hat and ask about this Meal by voice; the chef answers out loud and in text.
- Short back-and-forth: the chef remembers the last few exchanges, so "and how long for that?" works.
- The conversation stays with the Meal for the day: leaving and coming back keeps it; a × clears it.
- Same entry point, limits and providers as spec 0005; spoken answers cost nothing (the browser speaks).

## Non-goals

- Typing to the chef on a Meal's page: voice only.
- Changing the Meal or recalculating nutrition for a substitution: the chef answers in words only.
- Questions about anything other than this Meal (the chef declines in character).
- Paid or server-side voices (text-to-speech by Groq, OpenAI, ElevenLabs …).
- Final placement and look of the chef on the Meal page: a simple version now, polished later.
- Conversations stored on the server, or across devices.
- Raising the limits: Meal questions share spec 0005's 10 a minute / 20 a day per Caller.
- Spoken replies or a conversation in the search field on the homepage.

## Requirements

**Backend**

- **R1.** `POST /api/chef` also accepts an optional `mealId` and an optional `history`: a list of earlier
  exchanges `{ "heard": string, "message": string }`, oldest first. In JSON they are fields beside `text`;
  in `multipart/form-data` they are fields beside `audio`, `history` as a JSON string. A history of more
  than 20 exchanges, or a `heard` or `message` over 1000 characters, returns `400`. A `mealId` that names
  no Meal returns `404`.
- **R2.** The Chef Reply gains `language`: `"pl"`, `"en"` or `null`. Without `mealId` the endpoint behaves
  exactly as in spec 0005 (`message` and `language` are `null`).
- **R3.** With `mealId`, the reply is `{ "heard": …, "actions": [], "message": string, "language": "pl" |
  "en" }`. `message` answers the question in the language it was asked in, in 1–3 sentences of plain
  spoken text (no lists, markdown or tables), light and a little funny, at most one joke. The chef answers
  from the Meal's name, servings, Ingredients with quantities, Preparation steps and nutrition per
  serving; amounts not in the Meal are said to be estimates. A question not about this Meal gets a short,
  friendly refusal in the same shape.
- **R4.** The chef sees only the last N exchanges of `history`; N is one backend setting
  (`chef.history_exchanges`, default 3).
- **R5.** Audio with no speech gives `heard: ""`, `message: null`, `language: null`, without calling the
  chef (as spec 0005 R5).
- **R6.** Limits and errors are those of spec 0005 (R6, R7): `429` and `503` with `{ "error": "…" }`.

**Frontend**

- **R7.** Below the tab panel on a Meal's page sits a line with the hat and the text *Tap the hat and ask
  about this meal*. There is no text field.
- **R8.** The hat works as in search: tap to listen (the hat turns violet, the dots replace the line's
  text), tap again, click elsewhere or 15 seconds to send, Esc to cancel; the thinking state while the
  chef works. Tapping the hat while the chef is speaking stops the speech and starts listening.
- **R9.** An answer shows what the chef heard (quiet) and its message, and the browser reads the message
  aloud with a voice for its `language`. With no such voice, or no speech synthesis, the text alone shows.
- **R10.** Only the latest exchange shows. With earlier ones, a quiet *Earlier (N)* above it expands them
  above, oldest first; *Hide* collapses them.
- **R11.** The conversation belongs to the Meal: kept in this browser (`localStorage`, per Meal), it
  survives going to another Meal, coming back and reloading. It is dropped 12 hours after its last
  exchange. A small × clears it (and stops any speech). The whole conversation is sent as `history`; the
  backend chooses how much the chef sees (R4), up to the R1 ceiling (the browser sends the last 20).
- **R12.** Failures show on the line and are not added to the conversation: empty `heard` → *I didn't
  catch that*; `429` → *The chef is resting, try again later*; `503`, network → *The chef is off today*;
  microphone refused → *Microphone access is off*.
- **R13.** Leaving the Meal's page stops the speech.

## Design

### Backend (`pinch-backend`, context `Assistant`)

- **Domain:** `ChefReply` gains `?language`. New `Exchange` (heard, message): one question and answer of
  a Conversation.
- **Application:**
  - `MealCatalog` gains `recipe(MealId): ?MealRecipe` (name, servings, Ingredients as text lines with
    quantities, steps, nutrition per serving as Nutrient name + amount + unit).
  - `Chef` gains `answer(string $words, MealRecipe, list<Exchange>): ChefReply`.
  - New use case `AskChefAboutMeal`: transcribe if audio → empty transcript returns at once (R5) → load
    the recipe (none → `MealNotFound` → `404`) → keep the last `chef.history_exchanges` exchanges → `Chef::answer`.
- **Infrastructure:**
  - `GroqChef::answer`: the same chat model, a system prompt with the recipe, the personality and the
    rules of R3, the kept exchanges as earlier user/assistant turns, `tool_choice: required` and one tool
    `answer(message: string, language: "pl" | "en")`, so the shape is checked as for search.
  - `NutritionMealCatalog::recipe` calls the Nutrition use case that already serves `GET /api/meals/{id}`.
- **UI:** `ChefController` parses `mealId` and `history` (R1) and routes to `AskChefAboutMeal` or
  `AskChef`. The usage policy is checked before either.
- **Config:** `chef.history_exchanges: 3` as a container parameter.

### Frontend (`pinch-frontend`)

- `src/lib/chef.ts`: `askChef` takes optional `mealId` and `history`; the reply type gains `language`.
- `src/components/cookbook/MealChef.tsx`: the line, the hat (reusing `ChefHat`, `useRecorder`,
  `VoiceDots`), the latest exchange, *Earlier (N)*, the ×. Rendered in `MealDetail.tsx` under the panel.
- `src/components/cookbook/useMealConversation.ts`: the conversation for one Meal in `localStorage`
  (`pinch.chef.meal.<id>`: exchanges + time of the last one), dropping it after 12 hours.
- `src/components/cookbook/useSpeech.ts`: `speechSynthesis`; picks a voice whose `lang` starts with the
  reply's `language`, preferring local voices; `speak`, `stop`, `speaking`; cancels on unmount (R13).
- The look follows `docs/design.md` (when merged): the same thin line, the hat at 36 px, no new colours.

### Privacy

Questions go to Groq as in spec 0005; the conversation stays in the browser for up to 12 hours.

## Decisions

- **One endpoint, a `mealId` selects the mode** — every ability goes through the same gate, limits and
  error mapping (spec 0005). Rejected: `POST /api/meals/{id}/chef` (a second gate to keep in step).
- **The backend loads the Meal** — the browser sends only the id, so it cannot hand the chef another
  recipe, and the prompt uses the backend's own data. Rejected: the browser sending the recipe.
- **The browser keeps the conversation, the backend decides how much is used** — no server state, no
  accounts needed; widening the memory is one setting. The 20-exchange ceiling keeps requests bounded.
- **The history is trusted only as far as the prompt** (review on backend #14) — the browser sends the
  earlier answers, so a caller can forge "chef" turns to steer it off-topic. Known limit: the prompt says
  its rules win over earlier turns, and the per-IP limits and length caps bound the cost. Rejected for now:
  signing the answers or keeping the Conversation on the server (needs storage or a key per answer).
- **Browser speech synthesis for the voice** — free, offline, no new provider; Polish and English voices
  exist on the common systems. Quality varies (natural on Apple and Android, plainer on some desktop
  Chrome/Linux). Rejected for now: paid TTS.
- **`language` in the reply** — the browser needs it to pick a voice; guessing from text is unreliable.
- **A tool call for the answer, not free text** — the same structured-output path as search, so the
  shape and language are checked.
- **Voice only on the Meal page** — the user's choice: talking is the point while cooking.
- **12 hours, not the browser session** — survives a reload and a closed tab while cooking, yet is gone
  by the next day. Rejected: `sessionStorage` (lost on closing the tab), keeping it forever.

## Verification

- Backend: unit tests for `AskChefAboutMeal` with fake ports (audio and text, empty transcript, unknown
  Meal, history cut to N); `GroqChef::answer` against `MockHttpClient` (request holds the recipe and the
  last N turns, tool call → Chef Reply, missing key, 429/5xx); `WebTestCase` for R1 (ceilings, `404`),
  R2 (search unchanged) and R3's shape with fakes. `composer test`, `stan`, `deptrac`, `cs-check` pass.
- Manual with the real key: "co mogę dać zamiast śmietany?", "how long do I fry the onion?", a follow-up
  that needs the history, an off-topic question; check tone and language.
- Frontend: Vitest for `chef.ts` (fields sent), `useMealConversation` (store, reload, 12-hour expiry,
  clear), `MealChef` (latest only, Earlier/Hide, failures not stored), `useSpeech` voice choice with a
  fake `speechSynthesis`. Recording and real speech checked by hand. Lint, typecheck, format, test pass.
- Manual on the Vercel preview: Chrome, Safari, Firefox at 375 px and 1280 px; Polish and English
  answers spoken in a matching voice; interrupt by tapping the hat; leave and come back; ×.

## Tasks

- [x] T1. Domain model: Conversation and Exchange in the Assistant section; the Ask glossary entry loses
  "There is no conversation"; the Chef sees a Meal's recipe when asked about it
  (`pinch: docs/domain/domain-model.md`).
- [x] T2. Backend, test-first: `Exchange`, `ChefReply::language`, `MealCatalog::recipe`, `Chef::answer`,
  `AskChefAboutMeal`, `GroqChef::answer`, `ChefController` routing, `chef.history_exchanges`
  (`pinch-backend: src/Assistant/`, `tests/Assistant/`, `config/services.yaml`).
- [x] T3. Smoke test locally with the real key; tune the prompt with the user on tone.
- [x] T4. Update `backend/AGENTS.md`; open the backend PR; user merges; check production.
- [x] T5. Frontend: `chef.ts`, `useSpeech`, `useMealConversation`, `MealChef`, `MealDetail` and tests
  (`pinch-frontend: src/lib/`, `src/components/cookbook/`).
- [x] T6. Walk the manual verification on the preview with the user; fix what breaks.
- [x] T7. Update `frontend/AGENTS.md` (and `docs/design.md` if PR #11 has merged), the meta `AGENTS.md`;
  open the frontend PR; user merges; bump both submodules in `pinch`; spec → Implemented.
