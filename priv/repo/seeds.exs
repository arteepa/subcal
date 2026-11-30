# Seeds: the two calendars the previous version of subcal served, owned by a
# seed account. Idempotent: re-running updates instead of duplicating.
#
#   mix run priv/repo/seeds.exs
#
# In production (release, no Mix), run it inside the running app:
#
#   bin/subcal rpc "Subcal.Release.seed()"
#
# Env:
#   SEED_EMAIL       owner account (default seed@subcal.local)
#   SEED_FIXTURES    "true" loads events from test/support/fixtures/ics instead
#                    of waiting for the first remote sync (default: true in dev)

import Ecto.Query, warn: false

alias Subcal.{Accounts, Calendars, Repo}
alias Subcal.Accounts.Scope
alias Subcal.Calendars.{Calendar, Source}

email = System.get_env("SEED_EMAIL", "seed@subcal.local")

user =
  case Accounts.get_user_by_email(email) do
    nil ->
      {:ok, user} = Accounts.register_user(%{email: email})
      user

    user ->
      user
  end

scope = Scope.for_user(user)

calendars = [
  %{
    slug: "panorama",
    name: "Recomendaciones Panorama",
    description: "Curación de eventos locales por la revista Panorama.",
    timezone: "America/Hermosillo",
    color: "#e86b24",
    source_url:
      "https://calendar.google.com/calendar/ical/c_a323145e31d68becfab6a971a42df2462cdc130880df65e4c43754980f08b125%40group.calendar.google.com/public/basic.ics",
    fixture: "panorama.ics"
  },
  %{
    slug: "artee",
    name: "Artee (DJ)",
    description: "Fechas de tocadas. Sígueme para enterarte de las próximas.",
    timezone: "America/Mexico_City",
    color: "#0f9d58",
    source_url:
      "https://calendar.google.com/calendar/ical/c_4e1926d42f0dd420e8096dfa8692bca22b229a01c225352eabc68d9dd700dfff%40group.calendar.google.com/public/basic.ics",
    fixture: "artee.ics"
  }
]

load_fixtures? =
  System.get_env(
    "SEED_FIXTURES",
    if(Code.ensure_loaded?(Mix) and Mix.env() == :dev, do: "true", else: "false")
  ) == "true"

for attrs <- calendars do
  calendar =
    case Repo.get_by(Calendar, slug: attrs.slug) do
      nil ->
        {:ok, calendar} =
          Calendars.create_calendar(
            scope,
            Map.take(attrs, [:slug, :name, :description, :timezone, :color])
          )

        calendar

      calendar ->
        calendar
    end

  source =
    case Repo.get_by(Source, calendar_id: calendar.id, url: attrs.source_url) do
      nil ->
        %Source{calendar_id: calendar.id}
        |> Source.changeset(%{url: attrs.source_url, name: attrs.name})
        |> Repo.insert!()

      source ->
        source
    end

  fixture = Path.join([File.cwd!(), "test", "support", "fixtures", "ics", attrs.fixture])

  if load_fixtures? and File.exists?(fixture) do
    {:ok, parsed} = Subcal.ICS.parse(File.read!(fixture), default_timezone: calendar.timezone)
    # Fixtures are historical: expand a wide window so they show up in dev.
    now = DateTime.utc_now()

    events =
      Subcal.ICS.expand(
        parsed.events,
        DateTime.add(now, -3650, :day),
        DateTime.add(now, 3650, :day)
      )

    {:ok, count} = Calendars.replace_source_events(source, events, calendar.timezone)

    Calendars.record_sync_result(source, %{
      last_synced_at: DateTime.truncate(now, :second),
      last_success_at: DateTime.truncate(now, :second),
      event_count: count,
      next_sync_at: DateTime.add(now, 30 * 60, :second) |> DateTime.truncate(:second)
    })

    IO.puts("seeded /#{calendar.slug} with #{count} events from #{attrs.fixture}")
  else
    IO.puts("seeded /#{calendar.slug} (events arrive with the first sync)")
  end
end

IO.puts("owner: #{email} — log in with the magic link from /dev/mailbox (dev) or your inbox")
