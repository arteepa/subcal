# Plan de reconstrucción de subcal

> Estado: reconstrucción completada (nov 2026); todo lo listado en «Incluido» está implementado y con tests. Este documento es la
> fuente de verdad de *qué* se está construyendo y *por qué*. `ARCHITECTURE.md`
> describe *cómo* quedó construido.

## 1. Qué es subcal

subcal convierte uno o varios calendarios (feeds iCalendar/ICS, p. ej. un
calendario público de Google) en una **página pública curada** y en un **feed
propio** al que cualquier persona se puede suscribir desde la app de calendario
que ya usa (Apple Calendar, Google Calendar, Outlook) vía `webcal://`.

Casos de uso reales que motivan el diseño:

1. **Artista / DJ**: tengo mis fechas en mi calendario personal. Comparto un
   link; la gente ve las próximas tocadas y, si quiere, sigue el calendario.
2. **Revista local**: curamos eventos locales de varias fuentes. La gente que
   busca qué hacer entra a la lista; idealmente se suscribe.
3. **Futuro / red de selección**: cualquier persona crea una cuenta simple,
   junta sus fuentes y/o agrega eventos propios, y comparte su link.

## 2. Problemas de la versión anterior (Next.js)

- **Sin caché propio**: la página pedía el ICS a Google en cada render
  (`fetch` con `revalidate: 3600`). Si Google tardaba o fallaba, la página
  fallaba. Y el botón "suscribirse" apuntaba al ICS de Google directamente, así
  que el usuario quedaba atado a la fuente original.
- **Configuración en código**: cada calendario era una entrada en `lib/config.ts`.
  Agregar uno implicaba deploy.
- **Eventos del mismo día no se agrupaban visualmente** de forma clara para
  decidir entre dos eventos que chocan.
- **Código acumulado por pedazos** (stores Zustand para estado trivial, parsing
  en cliente y servidor, etc.).

## 3. Decisiones

| Tema | Decisión | Por qué |
|---|---|---|
| Stack | Elixir 1.18 / Phoenix 1.8 / LiveView 1.1 / Ecto + PostgreSQL | Pedido explícito; BEAM es ideal para el sincronizador en background y para actualizar páginas en vivo. |
| Caché | **Postgres es el caché**. Un `Scheduler` (GenServer) sincroniza cada fuente en background y guarda eventos normalizados. La web **nunca** llama a la fuente en el request. | Elimina la inestabilidad: si la fuente cae, servimos lo último conocido. |
| Feed | subcal **sirve su propio ICS** en `/:slug/feed.ics` generado desde la BD. El botón de suscripción apunta a nuestro feed. | Permite mezclar fuentes + eventos manuales + curación (ocultar) y cambiar de fuente sin romper suscriptores. |
| Scheduler | GenServer + `Task.Supervisor`, tick cada 60 s, `next_sync_at` por fuente, backoff exponencial, GET condicional (ETag / If-Modified-Since). Sin Oban. | Una sola máquina, pocas fuentes: no justifica una cola persistente. Oban queda como camino de upgrade si crece. |
| Parser ICS | Propio (`Subcal.ICS`), tolerante: unfolding, escapes, DATE vs DATE-TIME, TZID (IANA) con `tzdata`, RRULE básico (DAILY/WEEKLY/MONTHLY/YEARLY, INTERVAL, COUNT, UNTIL, BYDAY semanal), EXDATE, RECURRENCE-ID. | Las libs de hex están poco mantenidas; el subconjunto que exportan Google/Apple es acotado y así controlamos los casos raros con tests sobre los ICS reales (`test/support/fixtures/ics`). |
| Recurrencias | Se **expanden al sincronizar** en ocurrencias dentro de un horizonte (−30 días, +18 meses) y se guardan como filas. | Lectura trivial (lista y feed), sin lógica de recurrencia en request. |
| Agrupación por día | `Subcal.Calendars.Agenda` agrupa eventos por fecha local del calendario; la fecha se muestra una sola vez y debajo todos los eventos de ese día con su hora. | Requisito explícito: decidir entre eventos que chocan. |
| Cuentas | `phx.gen.auth` con **magic link** (sin contraseña obligatoria). | "Cuentas de una manera simple". |
| Modelo | `users` → `calendars` (slug público) → `sources` (URLs ICS) y `events` (de fuente o manuales, con `hidden` para curar). | Cubre artista, revista y "red de selección" con el mismo modelo. |
| Idioma UI | Español (público objetivo: México). Fechas en español. | El uso real es local. |
| Diseño | Paleta cálida oscura heredada (fondo `#1a1613`, acento `#e86b24`, fuente Instrument Sans), tema daisyUI personalizado. | Continuidad visual con la marca existente. |
| Deploy | Fly.io con release de Phoenix, Dockerfile multi-stage, `min_machines_running = 1`. | El scheduler necesita la máquina viva para sincronizar. |

## 4. Alcance de esta reconstrucción

### Incluido
- [x] Proyecto Phoenix 1.8 nuevo (reemplaza todo el código Next.js).
- [x] Cuentas con magic link (registro / login / settings).
- [x] Contexto `Calendars`: calendarios con slug, fuentes, eventos, curación (ocultar).
- [x] Contexto `ICS`: parser + expansión de recurrencias + serializador de feed.
- [x] Contexto `Sync`: fetcher con GET condicional, worker de sincronización con
      upsert/borrado diferencial, scheduler con backoff, PubSub al terminar.
- [x] Página pública `/:slug` (LiveView): eventos agrupados por día, botón
      "Suscribirse" con flujo por plataforma, actualización en vivo tras sync.
- [x] Feed propio `/:slug/feed.ics` con ETag y cache headers.
- [x] Panel `/dashboard`: crear/editar calendarios, agregar fuentes, "sincronizar
      ahora", estado de cada fuente, eventos manuales, ocultar/mostrar eventos.
- [x] Landing en `/`.
- [x] Seeds con los dos calendarios existentes (`panorama`, `artee`).
- [x] Tests: parser (con fixtures reales), agenda, feed, sync (Req.Test), LiveViews.
- [x] Dockerfile + fly.toml + README + archivos de contexto (`CLAUDE.md`, `docs/`).

### Fuera de alcance (siguientes pasos sugeridos)
- Seguir calendarios de otros usuarios dentro de subcal ("red social").
- Importar eventos de fuentes no-ICS (Instagram, Eventbrite, etc.).
- Páginas de evento individual con OpenGraph.
- Oban si el número de fuentes crece a cientos.
- Notificaciones (email / push) de eventos nuevos.

## 5. Orden de ejecución

1. Toolchain + esqueleto (`mix phx.new`, `phx.gen.auth`).
2. Documentos de contexto (este archivo, `ARCHITECTURE.md`, `CLAUDE.md`).
3. Migraciones y esquemas (`calendars`, `sources`, `events`).
4. `Subcal.ICS` (parser, RRULE, feed) con tests sobre fixtures.
5. `Subcal.Calendars` (CRUD, agenda, curación) con tests.
6. `Subcal.Sync` (fetcher, worker, scheduler) con tests.
7. Web: layouts/tema, landing, página pública, feed controller, dashboard.
8. Seeds, Dockerfile, fly.toml, README.
9. `mix precommit` (compile --warnings-as-errors, format, test) y push.
