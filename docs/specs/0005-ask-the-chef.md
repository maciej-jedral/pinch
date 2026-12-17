# 0005. Ask the chef

- **Status:** Implemented
- **Date:** 2026-12-17
- **Implemented in:** [pinch-backend#13](https://github.com/maciej-jedral/pinch-backend/pull/13),
  [pinch-frontend#12](https://github.com/maciej-jedral/pinch-frontend/pull/12)

## Problem

The cookbook's search field matches Meal names letter by letter. It cannot handle Polish ("makaron" never
matches "Pesto pasta"), synonyms or vague requests ("something light with chicken"), and it cannot be
spoken to. Pinch is meant to become voice-driven, with an AI chef that later also recommends and advises.
This first slice gives the chef one ability, searching Meals, and lays down the parts every later ability
goes through.

## Goals

- A chef's-hat button in the existing search field: tap it and say what you would like to eat, in Polish
  or English, and the list shows the matching Meals.
- The same request typed: Enter in the search field, or the "Ask the chef" row, sends the text to the chef.
- One entry point, `POST /api/chef`, that returns a **Chef Reply**: what the chef heard and a list of
  **Actions**. Searching Meals is the only Action today; later abilities are new Action types.
- Run on Groq's free tier, with the providers behind ports so moving to a paid one (Claude, OpenAI,
  Deepgram) means writing one adapter.
- Keep the free key safe on the public site: limits per **Caller** in one swappable policy.

## Non-goals

- Spoken replies, chat messages written by the AI, and conversation memory. The Chef Reply has a
  `message` field for them; it is always `null` in this slice.
- A large chef in the middle of the homepage for open conversation (parked for later).
- Any Action other than searching Meals (recommendations, nutrition advice, adding Meals or Foods).
- Live, streaming speech (Realtime / Live APIs), and transcription while speaking.
- User accounts and per-user quotas: the policy is shaped for them, only the per-IP version is built.
- Changing what plain typing does: it still filters names instantly, without the chef.
- Keeping the chef's result in the URL or across reloads.
- Semantic search with embeddings (pgvector).

## Requirements

**Backend**

- **R1.** `POST /api/chef` accepts either `multipart/form-data` with an `audio` file (WebM or MP4, at most
  1 MB) or JSON `{ "text": "…" }` (1–200 characters after trimming). Anything else returns `400`; an
  audio file over 1 MB returns `413`.
- **R2.** It returns `200` with a Chef Reply:
  `{ "heard": string, "actions": [{ "type": "searchMeals", "mealIds": string[] }], "message": null }`.
  `heard` is the transcript (audio) or the trimmed text. Audio in Polish or English is transcribed
  without being told the language.
- **R3.** For a request about food, the reply holds one `searchMeals` Action whose `mealIds` are existing
  Meals the chef judged to match, best first, possibly none. The chef judges by each Meal's name and the
  names of its Ingredients' Foods, so "chcę spaghetti" finds Spaghetti carbonara and "coś z jajkiem"
  ("something with egg") finds Meals made with Egg. Ids the chef invents are dropped.
- **R4.** For a request that is not about food ("what's the weather?"), `actions` is empty.
- **R5.** Audio with no speech gives `heard: ""` and no Actions, without calling the chef.
- **R6.** A Caller (today: the client IP) gets at most 10 requests a minute and 20 a day; beyond that the
  endpoint returns `429` without calling Groq. Which Caller is asking and what it may use is decided in
  one place, `ChefUsagePolicy`.
- **R7.** When Groq refuses for its own rate limit, the endpoint returns `429`. When the key is missing or
  Groq fails otherwise, it returns `503`. Errors are JSON `{ "error": "…" }`; no provider detail or key
  leaks into the response.

**Frontend**

- **R8.** The search field's placeholder reads *Search or ask the chef…*; a chef's-hat button sits at its
  right end, named "Ask the chef" for screen readers. `/`, ↑ ↓ and Esc work as today. When the field is
  focused and empty, a small card under the hat, its arrow pointing at it, reads *Tap the hat and tell the
  chef what you're in the mood for.*, until this browser has asked the chef once.
- **R9.** Typing filters names instantly, as today. While the field holds text, the list ends with a row
  *Ask the chef: "…"* (with the hat and ↵); when no name matches, it is the only row. Enter in the field,
  or choosing the row, sends the text to the chef. ↑ ↓ reach the row like a Meal.
- **R10.** Tapping the hat asks for the microphone and starts recording; the hat turns violet and, in
  place of the field's text, a row of dots rises and falls with the voice (screen readers hear
  *Listening…*). Tapping the hat again, a click anywhere else, or 15 seconds stops it and sends the audio;
  that click does nothing else. Esc stops it and sends nothing. While the chef works, the hat shows a
  quiet thinking state.
- **R11.** A reply with a `searchMeals` Action shows only those Meals, in the chef's order, ignoring ids
  the page does not know. Above the list one line reads *"heard" · N meals* (*1 meal*, *no meals*) with a
  × that clears it; Esc clears it too. From md up, the detail pane at `/` shows the first match.
- **R12.** Other outcomes show on the same line, with the full list unchanged: no Actions →
  *"heard" · I can only search meals for now*; empty `heard` → *I didn't catch that*; `429` → *The chef
  is resting, try again later*; `503` or no network → *The chef is off today*; microphone refused →
  *Microphone access is off*. Unknown Action types are ignored.
- **R13.** The chef's result lives in page state only: a reload or new typing clears it.

## Design

### Request flow

```
browser ──(audio | text)──▶ POST https://api.pinchapp.fyi/api/chef
  ChefController ─▶ ChefUsagePolicy.allow(Caller) ──no──▶ 429
                 ─▶ AskChef: SpeechToText (audio only) ─▶ MealCatalog ─▶ Chef ─▶ Chef Reply
```

The browser calls the API directly (CORS), not through Vercel, so the backend sees the real client IP
(TLS ends in the app container, backend ADR 0004). This is the first browser-side call to the API.

### Backend (`pinch-backend`, new context `Assistant`, layers per ADR 0007, new ADR 0008)

- **Domain** (`src/Assistant/Domain/`): `ChefReply` (heard, list of `Action`, `?message`), `Action`
  interface, `SearchMeals` (ordered Meal ids). Plain PHP, no library.
- **Application** (`src/Assistant/Application/`)
  - Ports: `SpeechToText::transcribe(Audio): string`; `Chef::ask(string $words, list<MealOutline>):
    ChefReply`; `MealCatalog::outlines(): list<MealOutline>` (`MealOutline`: id, name, Food names);
    `ChefUsagePolicy::allow(Caller): bool` (`Caller`: an opaque key, the IP today).
  - Use case `AskChef`: transcribe if audio → empty transcript returns at once (R5) → load the outlines →
    `Chef::ask` → drop ids not in the catalogue (R3). Exceptions `ChefUnavailable` and `ChefBusy` map to
    `503` and `429`.
- **Infrastructure** (`src/Assistant/Infrastructure/`)
  - `GroqSpeechToText`: `POST /openai/v1/audio/transcriptions`, model from `GROQ_TRANSCRIPTION_MODEL`
    (default `whisper-large-v3-turbo`), no `language` parameter. `verbose_json`, dropping segments Whisper
    marks as likely no speech (`no_speech_prob` ≥ 0.6), because Whisper invents words for silence (R5).
  - `GroqChef`: `POST /openai/v1/chat/completions`, model from `GROQ_CHAT_MODEL`, a system prompt
    holding the outlines, `tool_choice: required`, two tools: `search_meals(meal_ids: string[])` and
    `not_about_food()`. The prompt names Meals by short keys (`M1`, `M2`, …) that `GroqChef` maps back to
    ids, since models copy UUIDs badly. The tool call becomes the Chef Reply. Each Action the chef learns later is one more
    tool here and one more `Action` class.
  - `NutritionMealCatalog`: implements `MealCatalog` by calling a new Nutrition use case (below). It is
    the only place Assistant touches Nutrition.
  - `IpRateLimitPolicy`: `symfony/rate-limiter`, two limiters (10/minute sliding window, 50/day fixed
    window) keyed by `Caller`, on the app cache (counters reset on deploy; fine at this scale). Limits in
    `config/packages/rate_limiter.yaml`. A later `PerUserQuotaPolicy` replaces it with one service
    binding.
  - `symfony/http-client` for both Groq adapters. No `GROQ_API_KEY` → the adapters throw
    `ChefUnavailable` (R7), so the app runs without a key.
- **UI**: `src/Assistant/UI/Http/ChefController` (plain controller, backend ADR 0001): parses the
  request (R1), builds the `Caller` from the client IP, calls the policy and `AskChef`, maps exceptions to
  status codes, serialises the reply.
- **Nutrition**: a new use case `ListMealOutlines` → `list<{id, name, foods: list<string>}>`, reading
  through `MealRepository` (29 Meals; no new query needed).
- **deptrac**: new `Assistant*` layers; `AssistantInfrastructure` may use `NutritionApplication`; nothing
  else crosses contexts; `Nutrition` never uses `Assistant`. New library layers for HttpClient and
  RateLimiter are allowed in Infrastructure only.
- **Configuration and secrets**: `GROQ_API_KEY` (secret), `GROQ_CHAT_MODEL`, `GROQ_TRANSCRIPTION_MODEL`.
  Locally in `backend/.env.local` (git-ignored); empty in `.env`. In production a new GitHub secret
  `GROQ_API_KEY`, written into the box's `.env` by `deploy.yml` beside `APP_SECRET`. The chat model is
  chosen at T5 from Groq's current production models with tool use (`GET /openai/v1/models`) and
  recorded in `backend/AGENTS.md`.
- **CORS**: `CORS_ALLOW_ORIGIN` in `deploy.yml` also admits the frontend's Vercel preview domains
  (exact pattern read from a preview deployment at T5), so previews can ask the chef.

### Frontend (`pinch-frontend`)

- `NEXT_PUBLIC_API_URL`: `http://localhost:8000` locally (compose), `https://api.pinchapp.fyi` on Vercel
  (production and preview; the user sets it).
- `src/lib/chef.ts`: `askChef(text | Blob)` → a typed result: `reply`, `resting` (429), `off` (503 or
  network). Types mirror the Chef Reply; unknown Action types are kept out.
- `src/components/cookbook/ChefHat.tsx`: the hat, drawn like `Logo` (32×32, 1.5 stroke,
  `currentColor`), with rest, listening and thinking states; final drawing from the T1 prototype (below).
- `src/components/cookbook/useRecorder.ts`: `MediaRecorder`, WebM where supported, else MP4 (Safari);
  stops at 15 s; also gives the voice level for the dots (`AnalyserNode` on the same stream).
- `src/components/cookbook/VoiceDots.tsx`: the dots shown in the field while listening.

**Chosen in the T1 prototype** (local branch `prototype/chef-hat` in `frontend/`, commit `ba14bb3`; the
user picked from four hats on 2026-12-17):

- **The hat is "one line"**: the toque drawn as one continuous outline with a band line, no separate band
  box. Chosen over a classic three-puff toque, a tall pleated hat and a toque in a ring: it is the
  calmest and closest to the logo's single line. 36 px in the field (a finger-sized button), `neutral-400`
  at rest, darker on hover.
- **Listening**: the hat turns brand violet and stays still; the motion is in the field, where the
  placeholder was: seven 6 px violet dots that rise up to 7 px with the microphone level, the middle dots
  following low voice frequencies and the outer ones higher, so the row moves from the centre out. Without
  a level (not granted yet) they run a slow wave. Chosen over a moving hat because one thing moves at a
  time, and the dots following the voice show the microphone really hears you. Typed text is hidden
  while listening and comes back after.
- **Thinking**: the outline fades to 30 % and a short stroke travels slowly round it (2.4 s a lap).
- **A click outside sends** rather than cancels: someone who spoke and taps away is done, and losing
  what they said is worse than an early send. It listens for a click, not a touch, so scrolling the list
  while talking sends nothing, and the click is swallowed (it does not open a Meal). Esc cancels.
- **The first-use hint** is a white card with a thin border and a soft shadow, under the hat with a small
  arrow pointing up at it, floating over the list. Under the hat because to its right is the screen edge
  on phones and the Meal title on desktop, and above it is the logo. Shown on focus while the field is
  empty, until the chef has been asked once (`localStorage`). English only for now; translations later.
- **The reply line's ×** is a drawn 16 px ×, in the same thin line, centred under the hat.
- **Sizes around it**: the logo goes from 32 to 40 px (the wordmark from `text-base` to `text-lg`) so it
  stays above the hat in weight.
- **The servings plate goes** (decided in T9 review, 2026-12-17): the Meal's heading is its name alone,
  and the Ingredients tab ends with a quiet line *Serves 2*. Nutrition keeps *Per serving*, the domain
  term, which *Serves 2* explains. `PlateIcon` is deleted, so the hat and the logo are the only drawn
  icons.
- **The thinking stroke is violet**, the faded outline grey (T9 review).
- No motion under `prefers-reduced-motion`: the dots stand still, the hat only changes colour.
- `MealList.tsx`: the hat in the field, the hint card, the "Ask the chef" row, the reply line, and the chef's result
  replacing the name filter while present. `searchMeals` (the name filter) is unchanged.
- `Cookbook.tsx`: the first shown Meal at `/` follows the chef's result on md+ (R11).

### Privacy

Audio and typed requests are sent to Groq for transcription and for the chef. Nothing is stored by Pinch.
No notice in the UI in this slice.

## Decisions

- **The chef picks from the whole Meal list** — 29 Meal names with their Food names fit in one prompt
  (~2k tokens), and the model handles Polish, synonyms and vague requests. Rejected: keyword or Postgres
  full-text search (fails on Polish and vague requests); embeddings (not needed at this size).
- **Groq free tier for both speech and chef** — one key, no card, Whisper quality in every browser.
  Rejected: the browser's Web Speech API (no Firefox, uneven quality, audio to Google anyway); Gemini's
  free tier (free-tier data may train Google's models); paid providers for now (Claude Haiku 5.5 ~$0.0003
  a request is the planned upgrade).
- **Providers behind Application ports** — `SpeechToText` and `Chef` are separate so each can move
  independently (e.g. Deepgram for speech, Claude for the chef).
- **One endpoint, Chef Reply with typed Actions** — every future ability goes through the same gate;
  the frontend handles Action types it knows and ignores others, so the backend can ship an Action first.
  `message` is in the shape now so spoken or written replies are additive. Rejected: one endpoint per
  ability.
- **Assistant is its own bounded context** — it talks about requests, replies and callers, not Foods and
  Meals, and it will grow its own concepts (conversation, quotas). It reads Meals only through
  `MealCatalog` and one Nutrition use case. Recorded in backend ADR 0008, which also adds the
  context-to-context rule ADR 0007 does not have.
- **Chat model `openai/gpt-oss-120b`** (T5, 2026-12-17) — of Groq's three chat models with tool use,
  it gave the best picks on the smoke-test requests and was the only one that never failed to call a tool
  ("makaron" made `gpt-oss-20b` and `qwen3.8-27b` answer `400 tool_use_failed`); ~0.6–1.8 s an Ask.
- **20 Asks a day per IP, not 50** (T5, 2026-12-17) — Groq's free tier allows each model 100 requests a
  day and 8,000 tokens a minute for the whole account, about 100 Asks a day and 4–5 a minute for the
  site; at 50 a day two visitors could use the day up. Beyond Groq's limit the page says the chef is
  resting. Raising it means Groq's paid tier; nothing in the code changes.
- **Limits as a policy port (Strategy)** — a single place to change who is limited and how; per-IP now,
  per-user later. Rejected: limiter attributes on the controller (scattered, IP-bound).
- **Browser calls the API directly** — the rate limit needs the real client IP; a Vercel route in
  between would show Vercel's. Rejected: a Next.js proxy route.
- **Typing stays instant; the chef is explicit** — a Spotlight-style row teaches that Enter does more,
  and the hat always means "speak". Rejected: sending every keystroke to the chef; a dual-purpose hat.
- **The reply line is built by the frontend** — calm, and nothing for the AI to make up. Rejected: an
  AI-written sentence in this slice.
- **Missing key degrades instead of failing** — the field works without the chef, so local development
  and a backend merged before the secret exists stay usable.

## Verification

- Backend: unit tests for `AskChef` with fake ports (audio and text, empty transcript, invented ids
  dropped, unavailable and busy); unit tests for `GroqChef` and `GroqSpeechToText` against
  `MockHttpClient` (request shape, tool calls → Chef Reply, 429 and 5xx mapping, missing key);
  `IpRateLimitPolicy` with an in-memory store; `ListMealOutlines` against the test database;
  `WebTestCase` for R1, R2, R6, R7 with fakes bound in the test container. No test calls Groq.
  `composer test`, `stan`, `deptrac`, `cs-check` pass.
- Manual smoke test with a real key, locally: "chcę spaghetti", "something light with chicken",
  "coś z jajkiem", "what's the weather" (text and voice).
- Frontend: Vitest for `chef.ts` (each status → result), the row and Enter (R9), the reply line and
  filtering (R11, R12), unknown ids and Action types ignored. Recording (R10) is checked by hand.
  `npm run lint`, `typecheck`, `format:check`, `test` pass.
- Manual on the Vercel preview against production: R8–R13 at 375 px and 1280 px, in Chrome, Safari and
  Firefox, microphone allowed and refused.

## Tasks

- [x] T1. Chef's-hat prototype: 3–4 hat designs at real size in the search field, at rest, listening and
  thinking, plus the "Ask the chef" row, switchable by `?variant=` on `/`. The user's brief: the hat is
  the heart of the product, yet simple and classy like the rest of the page (calm, light, few details). Local branch
  `prototype/chef-hat`, never pushed. The user picks; record the choice and why in this spec (`Design →
  Frontend`).
- [x] T2. Backend ADR 0008, Assistant as a bounded context and the context-to-context rule
  (`pinch-backend: docs/adr/0008-assistant-context.md`).
- [x] T3. Domain model: an **Assistant** section defining Chef, Ask, Chef Reply, Action, Caller, and the
  scope note that the model now has two contexts (`pinch: docs/domain/domain-model.md`).
- [x] T4. `ListMealOutlines` with a test (`pinch-backend: src/Nutrition/Application/ListMealOutlines/`).
- [x] T5. Assistant context, test-first: Domain, ports, `AskChef`, Groq adapters, `NutritionMealCatalog`,
  `IpRateLimitPolicy`, `ChefController`; `symfony/http-client` and `symfony/rate-limiter`; deptrac
  layers; env vars; choose the chat model; `deploy.yml` writes `GROQ_API_KEY` and widens CORS to previews
  (`pinch-backend: src/Assistant/`, `tests/Assistant/`, `config/`, `deptrac.yaml`, `.env`,
  `.github/workflows/deploy.yml`).
- [x] T6. Smoke test locally with the user's Groq key (user creates it; Claude gives numbered steps).
  Typed requests done 2026-12-17 (key in `backend/.env.dev.local`); spoken ones with the real hat in T9,
  checked by the user the same day.
- [x] T7. Update `backend/AGENTS.md` and the README's *Operations* (the key, the model, limits); open the
  backend PR.
- [x] T8. User adds the `GROQ_API_KEY` secret and merges the backend PR; check `POST /api/chef` in
  production.
- [x] T9. Frontend: `chef.ts`, `ChefHat`, `useRecorder`, `MealList` and `Cookbook` changes, tests
  (`pinch-frontend: src/lib/`, `src/components/cookbook/`). PR
  [pinch-frontend#12](https://github.com/maciej-jedral/pinch-frontend/pull/12).
- [x] T10. User sets `NEXT_PUBLIC_API_URL` in Vercel (production and preview) and redeploys; Claude gives
  numbered steps. Walk the manual verification on the preview; fix what breaks. Done 2026-12-17: the
  user checked the browsers; the reply line's count, a recorder that fails to start and a fetch timeout
  were fixed on the way.
- [x] T11. Update `frontend/AGENTS.md` (and `docs/design.md` if PR #11 has merged) and the meta
  `AGENTS.md` (the app is no longer read-only); open the frontend PR; user merges; bump both submodules
  in `pinch`. `docs/design.md` (still in open PR #11) was updated on its branch.
