# subcal – contexto para agentes

Lee `docs/PLAN.md` (qué y por qué) y `docs/ARCHITECTURE.md` (cómo) antes de tocar
código. `AGENTS.md` contiene las guías genéricas de Phoenix 1.8 / LiveView 1.1
generadas por `phx.new`; siguen vigentes.

## Resumen en tres líneas
- subcal sincroniza feeds ICS a Postgres en background (`Subcal.Sync`) y sirve
  una página pública por calendario (`/:slug`) más su propio feed
  (`/:slug/feed.ics`). La web nunca llama a la fuente original en un request.
- Los eventos se muestran agrupados por día (fecha una sola vez) para que la
  gente decida entre eventos que chocan.
- Usuarios con magic link administran sus calendarios, fuentes y eventos
  manuales desde `/dashboard`.

## Comandos
- `mix setup` – deps, BD, assets.
- `mix phx.server` – dev en http://localhost:4000 (mailbox en `/dev/mailbox`).
- `mix test` – la suite completa; `mix precommit` antes de commitear.
- Postgres local: usuario/clave `postgres`/`postgres` (ver `config/dev.exs`).

## Convenciones propias
- UI en español. Fechas con `Subcal.Calendars.Agenda` / `SubcalWeb.DateHelpers`.
- Todo acceso que mute datos de un calendario recibe `%Scope{}` y verifica
  pertenencia (`Calendars.get_calendar!(scope, id)`).
- Los fixtures ICS reales están en `test/support/fixtures/ics/`; cualquier
  cambio al parser debe seguir pasando esos archivos.
- No agregar dependencias para cosas que el stdlib/Phoenix ya resuelve.
