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
end
