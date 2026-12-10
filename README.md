<h1 align="center">U Market 🛒</h1>
<p align="center">
  <b>The campus marketplace of UPSA</b> · Santa Cruz de la Sierra, Bolivia<br/>
  <i>"El mercado que ya existe en el campus, con un lugar donde vivir."</i>
</p>
<p align="center">
  <img src="https://img.shields.io/badge/status-open%20beta-22c55e?style=flat-square" alt="Open beta">
  <img src="https://img.shields.io/badge/Flutter_Web-PWA-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter Web PWA">
  <img src="https://img.shields.io/badge/Supabase-Postgres-3ECF8E?style=flat-square&logo=supabase&logoColor=white" alt="Supabase">
  <img src="https://img.shields.io/badge/Netlify-CI%2FCD-00C7B7?style=flat-square&logo=netlify&logoColor=white" alt="Netlify">
  <img src="https://img.shields.io/badge/built%20by-Codice%20Labs-111827?style=flat-square" alt="Codice Labs">
</p>

> This repository is a **showcase**: it explains what U Market is and how it is built.
> The source code is kept private by the Codice Labs team. Happy to walk through it in an interview.

---

## 💡 The problem

At UPSA people already sell every day: empanadas before an exam, last semester's Calculus book, tutoring, cakes to order.
All of it runs on **WhatsApp statuses and Instagram stories**, which:

- **disappear in 24 hours**, so sellers re-post the same photo every morning;
- **only reach your contacts**, so a seller and a hungry buyer in the same building may never meet;
- **can't be searched**, have **no stock** ("sorry, sold out" after 20 minutes) and **no trust signal**;
- force sellers to **hand their phone number to strangers**.

A real market with proven demand, running on the wrong tools.

## 🎯 What U Market is

A **Progressive Web App, exclusive to the UPSA community**, that gives that market a catalog, search, live stock, orders and a record of what happened.

- Sign-in with a **6-digit code sent to the institutional email** (students and staff domains only). Alumni can request a badge that an admin reviews.
- Buyers order and pick a **pickup point on campus**; sellers accept or reject; both **confirm the delivery**.
- Payment stays **between the two people**, on purpose: no commission, no payment gateway, no price increase on a 5 Bs empanada.

| It is **not** | Why |
|---|---|
| A delivery app | No couriers: buyer and seller are already on the same campus |
| A payment gateway | No fees, no middleman |
| A social network | No feed, no followers, no public likes. You come to buy and sell |

**Three sides:** sellers and buyers use it for free; brands pay for ad space to reach a verified student audience.

## ✨ Features

| Area | What it does |
|---|---|
| **Catalog & search** | Server-side search by product, store, person or category, accent-insensitive. Favorites, unique views per user, "trending today". |
| **Two ways to sell** | Personal listings (sell my calculator once) and **stores** with their own catalog, location and opening status. |
| **Orders** | Cart, pickup point, accept/reject, **atomic stock**, auto-expiry when nobody answers, cancel with stock restore, **two-party delivery confirmation**, one-tap reorder. |
| **Variants** | Flavors or versions with their own price that share one stock pool. |
| **Order chat** | Buyer and seller coordinate inside the app, with an inbox and new-message alerts. |
| **Privacy** | The seller's WhatsApp is revealed only to the buyer, and only once the order is accepted. |
| **Notifications** | **Web Push** plus an in-app bell. Every notification deep-links to its order, store or listing. |
| **Expiring listings** | Listings can last "until sold", 24 h or until a date. A daily job removes them and notifies the seller. |
| **Store analytics** | Sales today and over 7 days, best sellers, most viewed, best day and hour. |
| **U Market Pro** | Profit, inventory, ingredients, batches and off-app ("in hand") sales for small food businesses. |
| **Partners** | Stores can invite students to sell for them on shifts, with invitations, chat, shifts and ratings. |
| **Ads** | Admins schedule home-screen banners with start and end dates, no new release needed. A credit-based self-serve ad system is in progress. |
| **Moderation** | Listing reports with admin-only review, and a **content filter tuned to Bolivian slang** (diminutives, abbreviations, swapped letters) that still lets people sell *peras* or *pito de cañahua*. |
| **University directory** | Sellers can opt in to a supplier directory that authorized UPSA accounts can browse. |
| **MacIAs** | An on-device assistant for campus questions, math and trivia: nothing you type is sent to an AI service. |
| **Installable** | Add to home screen on Android and iOS. No store, no 100 MB download. |

## 🏗️ Architecture

```mermaid
flowchart LR
  subgraph Client["📱 Flutter Web PWA (Netlify)"]
    UI[Feature modules<br/>catalog · cart · orders · chat · store · Pro · Partners]
    SW[Service worker<br/>Web Push · install]
  end
  subgraph Supabase["☁️ Supabase"]
    AUTH[Auth<br/>email OTP]
    DB[(PostgreSQL<br/>RLS + SECURITY DEFINER RPCs)]
    RT[Realtime<br/>orders · chat · notifications]
    ST[Storage<br/>listing & ad images]
    EF[Edge Functions<br/>enviar-push · limpiar-publicaciones]
    CRON[pg_cron<br/>expiry & cleanup]
  end
  UI -->|supabase_flutter| AUTH
  UI -->|RPC calls, read-only tables| DB
  UI <-->|subscriptions| RT
  UI --> ST
  DB -->|notification rows| EF -->|VAPID-signed push| SW
  CRON --> DB
  CRON --> EF
```

**Frontend:** Flutter Web compiled as a PWA, organized by feature (`acceso_upsa`, `pedidos`, `carrito_compras`, `mi_local`, `finanzas_local`, `negocio_pro`, `notificaciones`, …). Netlify builds on every push to `main` and stamps the build date into the version shown in Settings, so "the fix doesn't work" can be told apart from "the fix hasn't reached this phone yet".

**Backend:** Supabase, with everything that matters enforced in Postgres:

| | |
|---|---|
| Tables | **65**, all with Row Level Security |
| Server functions | **260+**, about 190 of them `SECURITY DEFINER` RPCs |
| Migrations | **84**, versioned in the repo |
| Realtime | orders, order items, chat, notifications, stores, products |
| Edge Functions | `enviar-push` (Web Push signing) and `limpiar-publicaciones` (expiry cleanup) |

### Design decisions I'm proud of

1. **Identity backed by the university, not a form.** The institutional email domain is checked in a **database trigger before the user is created**. A `@gmail.com` account is not rejected later: it never exists.
2. **The client never writes state or stock.** `orders` is read-only from the app. Create, accept, reject, cancel, deliver and confirm all go through `SECURITY DEFINER` functions that check who the actor is and **decrement stock atomically**, so two buyers can't take the last unit.
3. **Delivery is closed by two people.** One side marks it delivered, the other confirms, and each confirmation is stored separately. That is what will make future ratings mean something.
4. **Phone numbers are not protected by RLS, on purpose.** A policy like "you can see whoever ordered from you" would leak them from a pending request. They are only returned by an RPC that requires being part of an **accepted** order.
5. **Two permission layers.** Automatic API exposure is off: every new object needs an explicit `grant` on top of its RLS policy (`revoke all … from public; grant execute … to authenticated`).
6. **Privacy switches leave no trace.** Favorites are private in RLS and exposed only through one function that returns empty when the user hides them, so "hidden" and "none" look the same from outside.
7. **Keys done right.** Only the publishable key and the public VAPID key ship in the client; security comes from RLS, not from hiding them. Service keys, the VAPID private key and SMTP credentials live only as Supabase secrets.

## 🧪 Quality

- **Backend tests** rebuild the schema in a throwaway PostgreSQL and check permissions, prices, variants, stock restore, expiring listings, Partners, ads and **concurrent order acceptance**. They run in **GitHub Actions** on every change to `Backend/`.
- **63 Flutter test files** (`flutter analyze` + `flutter test`).
- Uncaught errors in production are logged to an admin-only table with app version and platform.
- A static **performance audit** (asset sizes, image decoding, polling vs. realtime) guides the next optimizations.

## 🛠️ Tech stack

<p>
  <img src="https://skillicons.dev/icons?i=flutter,dart,supabase,postgres,ts,deno,netlify,githubactions" alt="Stack" />
</p>

Flutter Web (PWA) · Dart · Supabase (PostgreSQL, Auth, Realtime, Storage, Edge Functions) · PL/pgSQL · Row Level Security · pg_cron · TypeScript (Deno) · Web Push / VAPID · Netlify · GitHub Actions · Python test runner

## 👨‍💻 My role

**Juan Diego Salazar Méndez** ([@Jotade2406](https://github.com/Jotade2406)), **CEO and founder of Codice Labs** and lead developer of U Market.

- Founded Codice Labs and leads the product and the team.
- Author of most of the codebase (about 80% of the commits), across **frontend and backend**.
- Designed the **database schema, RLS policies and order RPCs** with atomic stock and two-party delivery confirmation.
- Built the **institutional sign-in** (email OTP + domain trigger), **Web Push** notifications and the **realtime** orders and chat.
- Wrote the **backend test runner** and set up CI on GitHub Actions.
- Shipped U Market Pro, Partners, expiring listings, store analytics and the ad manager.

## 🤝 Codice Labs

U Market is built by **Codice Labs**, the student startup I founded in Santa Cruz de la Sierra, Bolivia 🇧🇴.
Hecho por estudiantes de la UPSA, para la UPSA.

**Status:** open beta, in real use on campus since 2026.

---
<p align="center">📫 Want to see more? Reach me on <a href="https://www.linkedin.com/in/juan-diego-salazar-m%C3%A9ndez-226994318/">LinkedIn</a> or visit <a href="https://jotade2406.github.io">my portfolio</a>.</p>
