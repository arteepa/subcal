# Arquitectura

```
                 ┌────────────────────────────────────────────────────┐
  fuentes ICS    │  Subcal.Sync                                       │
 (Google, Apple, │  Scheduler (GenServer, tick 60s)                   │
  cualquier URL) │    └─ Task.Supervisor ─► Worker.sync_source/1      │
      │          │         ├─ Fetcher (Req, ETag / If-Modified-Since) │
      └─────────►│         ├─ Subcal.ICS.parse/2 + expand recurrences │
                 │         └─ Calendars.replace_source_events/3       │
                 └───────────────┬────────────────────────────────────┘
                                 │ upsert / delete        PubSub "calendar:<id>"
                                 ▼                                 │
                        ┌─────────────────┐                        ▼
                        │   PostgreSQL    │◄──── lectura ───┐  LiveView se
                        │ calendars       │                 │  re-renderiza
                        │ sources         │                 │
                        │ events          │                 │
                        └─────────────────┘                 │
                                 ▲                          │
                                 │                          │
   navegador ──► /:slug ─────────┤  SubcalWeb.CalendarLive.Show (agenda por día)
   app de        /:slug/feed.ics ┘  SubcalWeb.FeedController  (ICS generado)
   calendario
```

## Contextos (lib/subcal)

- **`Subcal.Accounts`** – generado por `phx.gen.auth` (magic link). `Scope`
  envuelve al usuario actual y se pasa a todas las funciones del contexto
  `Calendars` que mutan datos.
- **`Subcal.Calendars`** – calendarios, fuentes y eventos.
  - `Calendar`: `slug` (único, público), `name`, `description`, `timezone`,
    `color`, `user_id`.
  - `Source`: URL ICS por calendario con estado de sincronización
    (`last_synced_at`, `last_success_at`, `last_error`, `etag`,
    `last_modified`, `failure_count`, `next_sync_at`, `sync_interval_minutes`).
  - `Event`: fila por ocurrencia. `source_id` nulo ⇒ evento manual. Clave
    natural `(calendar_id, source_id, uid, recurrence_id)`. `hidden` permite
    curar (excluir del listado y del feed sin borrar).
  - `Agenda`: módulo puro que agrupa eventos por fecha local del calendario
    (`%{date, events}`), lo que la UI usa para mostrar la fecha una sola vez.
- **`Subcal.ICS`** – parser RFC 5545 tolerante (`Parser`), expansión de
  recurrencias (`Recurrence`) y serializador (`Feed`). No toca la BD.
- **`Subcal.Sync`** – `Fetcher` (HTTP condicional vía Req), `Worker`
  (sincroniza una fuente de punta a punta y registra resultado), `Scheduler`
  (decide cuándo). `Sync.sync_source_now/1` lo dispara a demanda desde el panel.

## Web (lib/subcal_web)

- `PageController` – landing.
- `CalendarLive.Show` – página pública. Se suscribe a `calendar:<id>` y
  recarga la agenda cuando una fuente termina de sincronizar.
- `FeedController` – `GET /:slug/feed.ics`, `Content-Type: text/calendar`,
  `ETag` derivado del contenido y `Cache-Control: public, max-age=900`.
- `DashboardLive.*` – panel del usuario (requiere sesión): índice de
  calendarios, formulario de calendario, detalle con fuentes y eventos.
- `UserLive.*` – generado por `phx.gen.auth`.

## Flujo de sincronización

1. `Scheduler` cada 60 s consulta `Calendars.sources_due_for_sync/1`
   (`enabled && (next_sync_at IS NULL || next_sync_at <= now)`) y lanza hasta
   `@max_concurrency` tareas supervisadas.
2. `Worker.sync_source/1`:
   - `Fetcher.fetch/1` con `If-None-Match`/`If-Modified-Since`.
   - `304` ⇒ solo actualiza marcas de tiempo.
   - `200` ⇒ `ICS.parse/2` → `Recurrence.expand/2` dentro del horizonte →
     `Calendars.replace_source_events/3` (upsert por clave natural, borrado de
     los que ya no vienen) en una transacción.
   - Éxito ⇒ `failure_count = 0`, `next_sync_at = now + interval`.
   - Error ⇒ `failure_count + 1`, `next_sync_at = now + min(interval · 2^n, 24h)`,
     `last_error` con el motivo. Los eventos existentes **se conservan**.
3. Emite `Phoenix.PubSub.broadcast(Subcal.PubSub, "calendar:<id>", {:calendar_synced, id})`.

## Horizonte y zonas horarias

- Eventos con hora se guardan como `utc_datetime` (`starts_at`/`ends_at`).
- Eventos de día completo se guardan con `all_day = true` y `start_date`/`end_date`
  (fin exclusivo, como en RFC 5545).
- `Agenda` agrupa usando la zona horaria del calendario (`calendar.timezone`).
- Recurrencias se expanden de −30 días a +18 meses desde el momento del sync.

## Configuración relevante

- `SYNC_DISABLED=true` apaga el scheduler (útil en consolas / tareas).
- `config :subcal, Subcal.Sync.Scheduler, tick_ms:, max_concurrency:`.
- `tzdata` con `autoupdate: :disabled` (datos empaquetados en la release).
