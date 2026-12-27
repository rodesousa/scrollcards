# scrollcards

An MVP of an "Instagram, but with content you chose" feed — a vertical scroll where everything
you see was either picked by you (an RSS feed, a link, a PDF) or generated for you (articles
and Q/A flashcards on a topic you ask for). No infinite suggestions, no micro-learning paywall.

**Status: rough MVP, fully vibe-coded.** The product intent is written down (see `docs/SPEC.md`),
but the architecture has not been validated. Expect shortcuts, a big single LiveView module,
and code that works before it is pretty. Treat it as an experiment, not a reference.

## What it is

Three things live in one vertical feed:

- **Follow an RSS feed** — point it at any feed URL, it pulls the articles and shows them in full.
- **Create content** — give it a prompt (optionally plus one file or one link) and it writes a set
  of articles on that topic.
- **Learn something** — same material, but it plans Q/A flashcards and schedules them with FSRS
  (spaced repetition, Anki-style). Swipe right/left to rate.

If you ask for something with no material at all (e.g. "the latest news about X"), it searches the
web (Tavily), reads the top pages and uses them as sources. Every article and flashcard keeps a
link back to the page it came from.

Each "pastille" (the round icon in the top bar = one source) can have SVG diagrams generated for
its contents, and the app installs on a phone as a PWA.

## Stack

- Elixir / Phoenix LiveView (the front is server-rendered; no separate JS app)
- Postgres + Ecto, Oban for background jobs (LLM calls, extraction, figures)
- ReqLLM for LLM calls (OpenAI-compatible endpoint), FSRS for flashcard scheduling
- Docker only runs Postgres in dev (`docker-compose.yaml`); the app itself runs with `mix`

## Requirements to run in dev

- **Elixir 1.20 / OTP 29** — pinned in `mise.toml` (`mise install`), or install them yourself.
- **PostgreSQL 17** — provided by `docker-compose.yaml` (database `scrollcards_dev`, user/password/port
  from `DATABASE_USERNAME`, `DATABASE_PASSWORD`, `DATABASE_PORT` in `.env`). A local Postgres works too:
  either match those three variables in `.env`, or use the defaults baked into `config/dev.exs`
  (`rdesousa`, no password, port 5432).
- **An LLM API key** — the default is an OpenAI-compatible endpoint (Nous), read from
  `NOUS_API_KEY`, otherwise from `~/.hermes/auth.json` (`providers.nous.agent_key` + `inference_base_url`).
  Model: `config :scrollcards, :generation_model` (default `deepseek/deepseek-v4.1-flash-1214`).
- **A Tavily API key** — needed only when you ask for something with no material (web search).
  Free tier: 1 000 credits/month. Read from `TAVILY_API_KEY` (or the repo's `.env`).
- Optional: `pdftotext` on the PATH for PDF material extraction.
- Node is not needed: Tailwind and esbuild come from the Phoenix installers.

## Setup (dev)

```bash
git clone <repo> && cd scrollcards
cp .env.example .env         # fill in DB + API keys
docker compose up -d         # Postgres 17 on 127.0.0.1:5432
mise install                 # Elixir + OTP from mise.toml (or use your own install)
mix deps.get
set -a; source .env; set +a  # export the variables (Phoenix does not read .env itself)
mix ecto.setup               # creates the DB, runs migrations, seeds the demo user
mix phx.server               # http://localhost:4000
```

`.env` (gitignored) needs at least:

```
DATABASE_USERNAME=scrollcards
DATABASE_PASSWORD=scrollcards
DATABASE_PORT=5432
TAVILY_API_KEY=...
NOUS_API_KEY=...             # optional if ~/.hermes/auth.json is present
```

The seed creates a single demo account; there is no sign-up screen — accounts are created from
the console (`Scrollcards.Accounts.create_user/1`).

## Tests

```bash
mix precommit                # format, compile with warnings-as-errors, test suite
```

The test suite uses `Scrollcards.Generation.Stub` (no network calls).

## Deploying (unvalidated)

See `docs/SPEC.md` and `.env.example`. In short: a Postgres database, the env vars from
`.env.example`, `MIX_ENV=prod mix assets.deploy`, `mix ecto.migrate`, then `mix phx.server`
(or a release) behind HTTPS. A PWA needs HTTPS to be installable on a phone.

## Documentation

- `docs/SPEC.md` — the product spec and every decision taken so far (D1..D41), still being written.
- `AGENTS.md` — conventions for coding agents working on this repo.
