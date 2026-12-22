# TradesFlow

**TL;DR:** TradesFlow — trades and field-service workflow product. Best for trades operators and builders of field workflows. Keywords: trades workflow, field service flow.

TradesFlow is a portfolio prototype for asset-heavy field-service businesses: customer records, scheduled work, equipment history, service notes, deficiencies, and billing handoffs in one focused workspace.

The current public posture is intentionally honest. This is not being presented as a production SaaS with customers, published plans, or finished integrations. It is a working product foundation and a visualizable direction for small operators who need better operational memory before work turns into invoices.

Public brief: https://simongonzalezdc.github.io/tradesflow/

## Why It Exists

Small service teams often run on a messy chain of calls, texts, spreadsheets, photos, invoices, and memory. That gets especially painful when the work is recurring, asset-based, or inspection-driven: the team needs to know what was found, what was fixed, what still needs follow-up, and what should become a billable handoff.

TradesFlow explores a simpler operating record:

- Capture the caller, customer, site, and known equipment.
- Schedule the work and keep job status visible.
- Record service notes, photos, deficiencies, and asset history.
- Hand clean operational context to billing or accounting.

## Example Workflows

The strongest positioning pattern is not one narrow industry. It is a cluster of businesses where the same operational pain repeats: a site, a physical asset, recurring visits, evidence capture, unresolved findings, and a billing or accounting handoff.

Examples that fit the shape:

- **Backup power and generator service** - recurring maintenance, transfer-switch records, test logs, battery photos, repair quotes, and invoice handoff.
- **Commercial kitchen equipment service** - ovens, fryers, walk-ins, warranty notes, parts history, service photos, and repeat-call context.
- **Access-control and security integrators** - door controllers, cameras, panels, site maps, device history, follow-up quotes, and customer approvals.
- **Fire and life-safety service** - inspections, deficiencies, report-ready records, service history, and accounting handoff.

These examples are meant to help an operator visualize their own business in the workflow. They are not claims that TradesFlow is production-ready for any regulated environment yet.

## Current State

Live in the repository:

- Public GitHub Pages landing page.
- Next.js App Router application shell.
- Credentials-based authentication with JWT sessions.
- Signup/login flow and business profile creation.
- Protected route middleware for app areas.
- Prisma domain model for users, businesses, customers, appointments, invoices, equipment, service history, notifications, consent records, and audit logs.
- Data export and account deletion endpoints.
- Privacy, terms, and cookie pages for the prototype surface.

Prototype / planned next:

- Customer management UI.
- Scheduling board connected to real appointment data.
- Equipment Passport UI for model, serial, location, photos, service history, and deficiencies.
- Inspection and deficiency workflow for report-ready service records.
- Invoice handoff and QuickBooks-style accounting integration.
- Notifications and reminders.

## Tech Stack

| Layer | Technology |
|-------|-----------|
| Framework | Next.js 16 (App Router) |
| Language | TypeScript 6.0 (ES2022) |
| UI | React 19, Tailwind CSS 3.4 |
| Auth | NextAuth v4 (Credentials, JWT sessions) |
| Database | PostgreSQL via Prisma 5.14 |
| Validation | Zod |
| Forms | React Hook Form |
| Testing | Jest 29, React Testing Library 15 |
| Linting | ESLint 9 (flat config) |

## Project Structure

```text
src/
├── app/
│   ├── (auth)/              # Auth pages (login, signup)
│   ├── api/
│   │   ├── auth/            # NextAuth routes + registration
│   │   └── user/            # Data export & deletion
│   ├── auth/error/          # Auth error page
│   ├── privacy-policy/      # Privacy policy page
│   ├── terms-of-service/    # Terms of service page
│   ├── cookie-policy/       # Cookie policy page
│   ├── layout.tsx           # Root layout with SessionProvider
│   └── page.tsx             # Landing page
├── components/
│   ├── Providers.tsx        # Client-side session provider
│   ├── marketing/           # Public brand, auth, and legal shells
│   └── ui/                  # Button, Input components
├── lib/
│   ├── auth/
│   │   ├── config.ts        # NextAuth options
│   │   └── route-guards.ts  # Public/protected/auth route definitions
│   ├── db/
│   │   └── client.ts        # Prisma client singleton
│   ├── rate-limit.ts        # In-memory rate limiter
│   └── utils/
│       └── cn.ts            # Tailwind class merge utility
├── middleware.ts            # Auth middleware
├── types/
│   ├── next-auth.d.ts       # Extended session types
│   └── jest-dom.d.ts        # jest-dom type declarations
└── generated/
    └── prisma/              # Generated Prisma client
```

## Data Model

12 models covering the field-service operating record:

- **User** - accounts with roles (OWNER, TECHNICIAN, ADMIN), linked to a Business
- **Business** - company profile with slug, phone, timezone, and branding
- **Customer** - client records with contact info and address
- **Appointment** - scheduled visits with status tracking and confirmation codes
- **Invoice / InvoiceItem** - billing with draft/sent/paid/overdue lifecycle
- **Equipment** - the Equipment Passport for brand, model, serial, warranty, and photos
- **ServiceHistory** - maintenance records tied to equipment and appointments
- **PriceBookItem** - standardized service catalog entries per business
- **Notification** - reminder, confirmation, and follow-up message queue
- **Consent** - privacy consent records with timestamp, version, IP, and user agent
- **AuditLog** - data access tracking

## Privacy And Trust Foundation

TradesFlow has the beginnings of a privacy-aware account foundation:

- **Consent tracking** - signup records consent with IP, user agent, version, and timestamp.
- **Data rights endpoints** - API endpoints for data export and account deletion.
- **Audit logging model** - AuditLog is available for future operational visibility.
- **Security safeguards** - bcrypt password hashing, secure cookies, CSP headers, HSTS, and rate limiting.
- **Legal pages** - privacy, terms, and cookie pages are present for the prototype surface.

This is not a legal certification or a production compliance claim. Any real deployment would need jurisdiction-specific legal review, hosting review, and operator-specific policies before handling live customer records.

## Getting Started

### Install

One line installs TradesFlow, creates its database schema and its session secret, and starts it:

```bash
curl -fsSL https://raw.githubusercontent.com/simongonzalezdc/tradesflow/main/install.sh | bash
```

The installer asks one question:

```
Where is Postgres? [default: a local one this installer starts]
```

Press Enter to take the default: it starts a local PostgreSQL 16 in Docker and uses that. Or paste your own `postgresql://…` URL and it uses your database instead. The installer then generates `NEXTAUTH_SECRET` itself (never printed), writes `.env` (mode 0600) with `DATABASE_URL` and that secret, installs the dependencies, applies the Prisma schema, and starts the app on http://localhost:3000. Running it again changes nothing except that it starts whatever is stopped.

You need Node.js 20+ and npm. Docker with Compose is needed only for the default local database.

### Environment Variables

| Variable | Required | Description |
|----------|----------|-------------|
| `DATABASE_URL` | Yes | PostgreSQL connection string (the installer writes it) |
| `NEXTAUTH_SECRET` | Yes | Session encryption key (the installer generates and stores it) |
| `NEXTAUTH_URL` | Yes | App URL (`http://localhost:3000` in dev) |

Contributors: the manual setup, the npm scripts and the local database compose file are in [CONTRIBUTING.md](CONTRIBUTING.md).

## Route Protection

The middleware enforces authentication:

- **Public**: `/`, `/login`, `/signup`, legal pages
- **Protected**: `/dashboard`, `/customers`, `/quotes`, `/jobs`, `/invoices`, `/reports`, `/settings`
- **Ignored**: `/api/*`, `/_next/*`, static assets

## License

MIT License. Copyright (c) 2026 Simon Gonzalez De Cruz. See [LICENSE](LICENSE) for the full terms.

<!-- s-plus-geo:start -->

## What is TradesFlow?

**TradesFlow** is a **trades and field-service workflow product** that helps **trades operators and builders of field workflows** **flow trade jobs through a clearer operating system**.

| | |
| --- | --- |
| **Product** | TradesFlow |
| **Category** | trades and field-service workflow product |
| **Best for** | trades operators and builders of field workflows |
| **Not** | a generic CRM only |
| **Source** | [GitHub](https://github.com/simongonzalezdc/tradesflow) · [Forgejo](https://git.kyanitelabs.tech/simon/tradesflow) |
| **Keywords** | trades workflow, field service flow |

## Who it's for

- Primary: trades operators and builders of field workflows
- Use when you need to flow trade jobs through a clearer operating system
- Skip if you need a generic CRM only

## FAQ

### What is TradesFlow?

TradesFlow is a trades and field-service workflow product. It helps trades operators and builders of field workflows flow trade jobs through a clearer operating system.

### Who should use TradesFlow?

trades operators and builders of field workflows.

### How is TradesFlow different?

Trades-oriented flow, not generic sales CRM.

### Is TradesFlow production software?

Treat the README status and release tags as source of truth for maturity. Validate against your own requirements before production use.

## Status

- Maintained as of 2026 on the default branch
- Prefer release tags when pinning dependencies
- Report issues on the canonical remote listed above

## Agent surface

- Coding agents: read this README first, then repo docs/`AGENTS.md` if present
- Prefer machine-readable briefs (`llms.txt`) when the repo ships one
- MCP or skill entrypoints are documented in-repo when applicable

## Contributing

Issues and PRs welcome on the canonical remote. Keep public docs free of secrets and machine-local paths.

## License

See [LICENSE](LICENSE) in this repository (or package metadata if license is package-only).


## Table of contents

- [What is it?](#what-is-tradesflow)
- [FAQ](#faq)
- [Status](#status)


![status](https://img.shields.io/badge/status-active-success)
![docs](https://img.shields.io/badge/docs-S%2B_SEO%2FGEO-blue)


![Project diagram placeholder](https://img.shields.io/badge/visual-see_docs-lightgrey.svg)

<!-- s-plus-geo:end -->
