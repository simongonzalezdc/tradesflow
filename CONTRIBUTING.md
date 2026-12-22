# Contributing to TradesFlow

TradesFlow is a Next.js App Router application with Prisma 5.14 on PostgreSQL, NextAuth v4 (credentials, JWT
sessions), Jest 29 and Tailwind 3.4. See [README.md](README.md) for what the product is and for the one-line
install that a user runs.

This file is for contributors. If you only want to run TradesFlow, the installer in the README does everything:
it asks where Postgres is, creates the schema, writes `.env` with a generated secret, and starts the app.

## Requirements

- Node.js 20+ and npm
- PostgreSQL 14+ (or Docker with Compose, for the local database the installer can start)
- A `DATABASE_URL`, a `NEXTAUTH_SECRET` and a `NEXTAUTH_URL`

## Manual setup

```bash
npm install
cp .env.example .env
npm run db:generate
npm run db:push
npm run dev
```

Then edit `.env`:

- `DATABASE_URL` — your PostgreSQL connection string.
- `NEXTAUTH_SECRET` — a random value you generate yourself (for example `openssl rand -base64 32`).
- `NEXTAUTH_URL` — the app URL, `http://localhost:3000` in development.

`db:push` applies `prisma/schema.prisma` to the database in your `DATABASE_URL`. The repository ships no
migrations folder, so `prisma db push` is the right command here; `npm run db:migrate` is for a local migration
you are authoring.

## npm scripts

| Command | What it does |
|---------|-------------|
| `npm run dev` | Start dev server |
| `npm run build` | Production build |
| `npm run start` | Start production server |
| `npm run lint` | Run ESLint |
| `npm test` | Run test suite |
| `npm run test:watch` | Run tests in watch mode |
| `npm run test:coverage` | Run tests with coverage report |
| `npm run db:generate` | Regenerate Prisma client |
| `npm run db:push` | Push schema changes to DB |
| `npm run db:migrate` | Create and run migrations |
| `npm run db:studio` | Open Prisma Studio |

## The local database

`compose.yaml` in this repository starts one PostgreSQL 16 container for development. It reads the password and
the host port from an env file, so pass the one `install.sh` wrote:

```bash
docker compose --env-file ~/.local/share/tradesflow/db.env up -d db
docker compose --env-file ~/.local/share/tradesflow/db.env down -v   # removes the data volume too
```

The env file holds `POSTGRES_PASSWORD` and `TRADESFLOW_DB_PORT` (mode 0600). To drive the container without the
installer, write your own env file with those two keys and pass it with `--env-file`.

`install.sh` uses the same file. It keeps the generated database password and the host port in
`~/.local/share/tradesflow/db.env` (mode 0600) and writes the application values to `.env` (mode 0600).
Neither file is committed, and neither belongs in a pull request.

## The installer

`install.sh` at the repository root is the supported one-line setup:

```bash
curl -fsSL https://raw.githubusercontent.com/simongonzalezdc/tradesflow/main/install.sh | bash
```

It asks one question — `Where is Postgres? [default: a local one this installer starts]` — and then creates the
schema and the secret itself. Options: a `POSTGRES_URL` argument (skips the question), `--port N` for the app
port, `--ref GIT_REF` in the piped form, `--help`.

## Tests

```bash
npm test                      # Jest
bash tests/install_test.sh    # the installer's own offline tests
```

`tests/install_test.sh` needs only bash and Node; it does not need Docker, a network or a database.
