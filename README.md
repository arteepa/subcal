# subcal

Comparte tus eventos con un link y deja que la gente los siga desde la app de
calendario que ya usa (Apple Calendar, Google Calendar, Outlook).

subcal junta uno o más feeds iCalendar (ICS) —por ejemplo el calendario
público de Google de un DJ, o la curación de eventos de una revista— los
sincroniza en segundo plano a su propia base de datos y publica:

- una **página pública** por calendario (`/:slug`) con los eventos agrupados
  por día, y
- un **feed ICS propio** (`/:slug/feed.ics`) al que la gente se suscribe. Como
  el feed sale de nuestra copia, sigue funcionando aunque la fuente original
  falle, y se pueden mezclar fuentes, agregar eventos a mano y ocultar lo que
  no va.

Los usuarios crean una cuenta con un link por correo (sin contraseña) y
administran sus calendarios desde `/dashboard`.

Lee [`docs/PLAN.md`](docs/PLAN.md) para el porqué de cada decisión y
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) para cómo está armado.

## Stack

Elixir 1.18 · Phoenix 1.8 · Phoenix LiveView 1.1 · Ecto + PostgreSQL ·
Tailwind CSS 4 (+ daisyUI para los componentes base) · Req · tzdata.

## Desarrollo

Requisitos: Erlang/OTP 25+, Elixir 1.18, PostgreSQL (usuario `postgres` /
contraseña `postgres` en `localhost`, ver `config/dev.exs`).

```bash
mix setup          # deps, base de datos, migraciones, seeds, assets
mix phx.server     # http://localhost:4000
```

Los seeds crean la cuenta `seed@subcal.local` con los calendarios `/panorama`
y `/artee` (en dev se cargan eventos de ejemplo desde
`test/support/fixtures/ics`). Para entrar: pide el link en
`/users/log-in` y ábrelo desde el buzón local en `/dev/mailbox`.

```bash
mix test           # suite completa
mix precommit      # compile --warnings-as-errors, format, test
```

## Cómo se usa

1. Crea una cuenta y un calendario con su link corto (por ejemplo `artee`).
2. Agrega como fuente la "dirección pública en formato iCal" de tu calendario
   de Google (o cualquier URL `.ics` / `webcal://`). Se sincroniza al momento y
   luego cada 30 minutos.
3. Opcional: agrega eventos a mano y oculta los que no quieras publicar.
4. Comparte `https://tu-dominio/artee`. Desde ahí la gente ve las fechas o se
   suscribe con un toque; su app de calendario consulta
   `https://tu-dominio/artee/feed.ics`.

## Despliegue

El `Dockerfile` construye una release de Phoenix; `fly.toml` está listo para
Fly.io (`fly launch --copy-config` y luego `fly deploy`). Variables de entorno
en producción:

| Variable | Uso |
|---|---|
| `DATABASE_URL` | Postgres (`ecto://USER:PASS@HOST/DB`). |
| `SECRET_KEY_BASE` | `mix phx.gen.secret`. |
| `PHX_HOST` | Dominio público (se usa para los links del feed). |
| `RESEND_API_KEY` | Envío de los links de acceso por correo (Resend). Sin ella nadie puede entrar. |
| `MAIL_FROM` | Remitente (default `subcal@$PHX_HOST`). Su dominio debe estar verificado en Resend. |
| `SYNC_DISABLED` | `true` para apagar el sincronizador en ese proceso. |

El sincronizador corre dentro de la app, por eso `fly.toml` mantiene una
máquina encendida (`min_machines_running = 1`).

## Licencia

MIT
