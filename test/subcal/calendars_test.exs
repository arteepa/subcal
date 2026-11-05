defmodule Subcal.CalendarsTest do
  use Subcal.DataCase, async: true

  @moduletag :capture_log

  import Subcal.AccountsFixtures
  import Subcal.CalendarsFixtures

  alias Subcal.Calendars
  alias Subcal.Calendars.{Calendar, Event}

  setup do
    scope = user_scope_fixture()
    %{scope: scope, calendar: calendar_fixture(scope)}
  end

  describe "calendars" do
    test "create validates slug format, reserved names and uniqueness", %{
      scope: scope,
      calendar: existing
    } do
      assert {:error, cs} = Calendars.create_calendar(scope, %{slug: "Con Espacios", name: "x"})
      assert %{slug: [_], name: [_]} = errors_on(cs)

      assert {:error, cs} = Calendars.create_calendar(scope, %{slug: "dashboard", name: "Panel"})
      assert %{slug: ["ese nombre está reservado"]} = errors_on(cs)

      assert {:error, cs} =
               Calendars.create_calendar(scope, %{slug: String.upcase(existing.slug), name: "Dup"})

      assert %{slug: [_]} = errors_on(cs)

      assert {:error, cs} =
               Calendars.create_calendar(scope, %{
                 slug: "ok-slug",
                 name: "Ok",
                 timezone: "Mars/Olympus"
               })

      assert %{timezone: ["zona horaria desconocida"]} = errors_on(cs)
    end

    test "slugs are normalised and looked up case-insensitively", %{scope: scope} do
      {:ok, cal} = Calendars.create_calendar(scope, %{slug: "  Mi-Cal ", name: "Mi cal"})
      assert cal.slug == "mi-cal"
      assert %Calendar{id: id} = Calendars.get_calendar_by_slug("MI-CAL")
      assert id == cal.id
    end

    test "users only see and edit their own calendars", %{scope: scope, calendar: calendar} do
      other = user_scope_fixture()
      assert Calendars.list_calendars(other) == []
      assert_raise Ecto.NoResultsError, fn -> Calendars.get_calendar!(other, calendar.id) end

      assert_raise Ecto.NoResultsError, fn ->
        Calendars.update_calendar(other, calendar, %{name: "hack"})
      end

      assert [%Calendar{}] = Calendars.list_calendars(scope)
    end
  end

  describe "sources" do
    test "normalises webcal links and rejects other schemes", %{scope: scope, calendar: calendar} do
      Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
        Req.Test.text(conn, fixture_ics("artee.ics"))
      end)

      {:ok, source} =
        Calendars.create_source(scope, calendar, %{url: "webcal://example.com/cal.ics"})

      assert source.url == "https://example.com/cal.ics"

      assert {:error, cs} =
               Calendars.create_source(scope, calendar, %{url: "ftp://example.com/cal.ics"})

      assert %{url: [_]} = errors_on(cs)

      assert {:error, cs} =
               Calendars.create_source(scope, calendar, %{url: "https://example.com/cal.ics"})

      assert %{calendar_id: ["esa fuente ya está en este calendario"]} = errors_on(cs)
    end

    test "creating a source syncs it immediately when no supervisor is running", %{
      scope: scope,
      calendar: calendar
    } do
      Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
        Req.Test.text(conn, fixture_ics("artee.ics"))
      end)

      {:ok, _source} =
        Calendars.create_source(scope, calendar, %{url: "https://example.com/feed.ics"})

      [source] = Calendars.list_sources(calendar)

      assert source.event_count == 4
      assert source.name == "Artee (DJ)"
      assert Calendars.Source.status(source) == :ok
    end
  end

  describe "manual events" do
    test "timed events are converted from the calendar's zone", %{
      scope: scope,
      calendar: calendar
    } do
      {:ok, event} =
        Calendars.create_event(scope, calendar, %{
          title: "Tocada",
          start_date: "2026-04-01",
          start_time: "21:00",
          end_time: "23:30"
        })

      assert event.all_day == false
      assert event.starts_at == ~U[2026-04-02 03:00:00Z]
      assert event.ends_at == ~U[2026-04-02 05:30:00Z]
      assert is_binary(event.uid)

      # Editing round-trips the local fields.
      cs = Calendars.change_event(calendar, event)
      assert Ecto.Changeset.get_field(cs, :start_time) == ~T[21:00:00]
      assert Ecto.Changeset.get_field(cs, :start_date) == ~D[2026-04-01]
    end

    test "an end time earlier than the start on the same date rolls into the next day", %{
      scope: scope,
      calendar: calendar
    } do
      {:ok, event} =
        Calendars.create_event(scope, calendar, %{
          title: "Noche",
          start_date: "2026-04-01",
          start_time: "21:00",
          end_time: "01:00"
        })

      assert event.starts_at == ~U[2026-04-02 03:00:00Z]
      assert event.ends_at == ~U[2026-04-02 07:00:00Z]
    end

    test "all-day events get an exclusive end date and a default duration", %{
      scope: scope,
      calendar: calendar
    } do
      {:ok, event} =
        Calendars.create_event(scope, calendar, %{
          title: "Festival",
          all_day: true,
          start_date: "2026-05-01"
        })

      assert event.start_date == ~D[2026-05-01]
      assert event.end_date == ~D[2026-05-02]
      assert event.starts_at == ~U[2026-05-01 06:00:00Z]

      assert {:error, cs} =
               Calendars.create_event(scope, calendar, %{
                 title: "Sin hora",
                 start_date: "2026-05-01"
               })

      assert %{start_time: [_]} = errors_on(cs)
    end

    test "hidden events are excluded from the page and feed but kept", %{
      scope: scope,
      calendar: calendar
    } do
      event = event_fixture(scope, calendar)
      assert [%Event{}] = Calendars.list_upcoming_events(calendar)

      {:ok, hidden} = Calendars.set_event_hidden(scope, calendar, event, true)
      assert hidden.hidden
      assert Calendars.list_upcoming_events(calendar) == []
      assert Calendars.list_feed_events(calendar) == []

      assert [%Event{hidden: true}] =
               Calendars.list_upcoming_events(calendar, include_hidden: true)
    end

    test "upcoming keeps today's finished events and drops yesterday's", %{
      scope: scope,
      calendar: calendar
    } do
      today = Subcal.Calendars.Agenda.today(calendar.timezone)

      event_fixture(scope, calendar, %{
        title: "Hoy",
        start_date: today,
        all_day: false,
        start_time: "00:30",
        end_time: "01:00"
      })

      event_fixture(scope, calendar, %{title: "Ayer", start_date: Date.add(today, -1)})

      assert ["Hoy"] = calendar |> Calendars.list_upcoming_events() |> Enum.map(& &1.title)
    end
  end

  describe "upcoming_agenda/1" do
    test "groups by local day", %{scope: scope, calendar: calendar} do
      day = Date.add(Date.utc_today(), 10)
      event_fixture(scope, calendar, %{title: "A", start_date: day})

      event_fixture(scope, calendar, %{
        title: "B",
        start_date: day,
        all_day: false,
        start_time: "20:00"
      })

      event_fixture(scope, calendar, %{title: "C", start_date: Date.add(day, 1)})

      assert [%{date: ^day, events: [%{title: "A"}, %{title: "B"}]}, %{events: [%{title: "C"}]}] =
               Calendars.upcoming_agenda(calendar)
    end
  end
end
