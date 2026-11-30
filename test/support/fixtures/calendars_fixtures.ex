defmodule Subcal.CalendarsFixtures do
  @moduledoc "Test helpers for the `Subcal.Calendars` context."

  alias Subcal.Calendars

  def unique_slug, do: "cal-#{System.unique_integer([:positive])}"

  def calendar_fixture(scope, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        slug: unique_slug(),
        name: "Calendario de prueba",
        description: "Eventos de prueba",
        timezone: "America/Mexico_City"
      })

    {:ok, calendar} = Calendars.create_calendar(scope, attrs)
    calendar
  end

  @doc "Inserts a source without triggering the first sync."
  def source_fixture(calendar, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{url: "https://example.com/#{System.unique_integer([:positive])}.ics"})

    %Calendars.Source{calendar_id: calendar.id}
    |> Calendars.Source.changeset(attrs)
    |> Subcal.Repo.insert!()
  end

  def event_fixture(scope, calendar, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        title: "Evento manual",
        all_day: true,
        start_date: Date.add(Date.utc_today(), 3)
      })

    {:ok, event} = Calendars.create_event(scope, calendar, attrs)
    event
  end

  def fixture_ics(name), do: File.read!(Path.join([__DIR__, "ics", name]))

  @doc "A small ICS feed with `count` all-day events starting tomorrow (one per day)."
  def upcoming_ics(count, name \\ "Próximas fechas") do
    events =
      for n <- 1..count do
        date = Date.utc_today() |> Date.add(n) |> Date.to_iso8601(:basic)
        next = Date.utc_today() |> Date.add(n + 1) |> Date.to_iso8601(:basic)

        """
        BEGIN:VEVENT
        UID:upcoming-#{n}
        DTSTART;VALUE=DATE:#{date}
        DTEND;VALUE=DATE:#{next}
        SUMMARY:Evento #{n}
        END:VEVENT
        """
      end

    "BEGIN:VCALENDAR\nVERSION:2.0\nX-WR-CALNAME:#{name}\n" <>
      Enum.join(events) <> "END:VCALENDAR\n"
  end
end
