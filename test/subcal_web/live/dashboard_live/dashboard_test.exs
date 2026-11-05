defmodule SubcalWeb.DashboardLive.DashboardTest do
  use SubcalWeb.ConnCase, async: true

  @moduletag :capture_log

  import Phoenix.LiveViewTest
  import Subcal.CalendarsFixtures

  alias Subcal.Calendars

  setup :register_and_log_in_user

  test "requires a session", %{} do
    conn = build_conn() |> get(~p"/dashboard")
    assert redirected_to(conn) == ~p"/users/log-in"
  end

  test "creates a calendar from the form and lands on its page", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")
    assert has_element?(view, "#new-calendar")

    {:ok, form_view, _} =
      view |> element("#new-calendar") |> render_click() |> follow_redirect(conn)

    assert form_view
           |> form("#calendar-form", calendar: %{name: "x", slug: "Bad Slug"})
           |> render_change() =~ "usa solo minúsculas"

    {:ok, show_view, html} =
      form_view
      |> form("#calendar-form",
        calendar: %{
          name: "Mi agenda",
          slug: "mi-agenda",
          description: "Pruebas",
          timezone: "America/Mexico_City",
          color: "#e86b24"
        }
      )
      |> render_submit()
      |> follow_redirect(conn)

    assert html =~ "Mi agenda"
    assert has_element?(show_view, "#copy-page[data-text$='/mi-agenda']")
    assert has_element?(show_view, "#copy-feed[data-text$='/mi-agenda/feed.ics']")
    assert Calendars.get_calendar_by_slug("mi-agenda")
  end

  test "adds a source, syncs it and shows its status live", %{conn: conn, scope: scope} do
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      Req.Test.text(conn, upcoming_ics(4, "Artee (DJ)"))
    end)

    calendar = calendar_fixture(scope)

    {:ok, view, _html} = live(conn, ~p"/dashboard/calendars/#{calendar}")

    assert view
           |> form("#source-form", source: %{url: "ftp://nope"})
           |> render_change() =~ "debe ser un link"

    view
    |> form("#source-form", source: %{url: "webcal://example.com/artee.ics"})
    |> render_submit()

    [source] = Calendars.list_sources(calendar)
    assert source.url == "https://example.com/artee.ics"
    assert has_element?(view, "#source-#{source.id}", "Artee (DJ)")
    assert has_element?(view, "#source-#{source.id}", "4 eventos")

    # Synced events show up, and can be hidden/shown (curation).
    [event | _] = Calendars.list_upcoming_events(calendar, include_hidden: true)
    assert has_element?(view, "#event-#{event.id}")
    view |> element("#event-#{event.id} button[title='Ocultar']") |> render_click()
    assert has_element?(view, "#event-#{event.id}", "oculto")
    assert Subcal.Repo.reload!(event).hidden

    # Failures are surfaced without losing events.
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn -> Plug.Conn.send_resp(conn, 503, "") end)
    view |> element("#source-#{source.id} button[title='Sincronizar ahora']") |> render_click()
    assert has_element?(view, "#source-#{source.id}", "HTTP 503")
    assert length(Calendars.list_upcoming_events(calendar, include_hidden: true)) == 4
  end

  test "creates, edits and deletes a manual event", %{conn: conn, scope: scope} do
    calendar = calendar_fixture(scope)
    {:ok, view, _html} = live(conn, ~p"/dashboard/calendars/#{calendar}")

    {:ok, form_view, _} = view |> element("#new-event") |> render_click() |> follow_redirect(conn)
    day = Date.add(Date.utc_today(), 5)

    # Unticking "todo el día" reveals the time inputs.
    form_view |> form("#event-form", event: %{all_day: "false"}) |> render_change()

    {:ok, show_view, _html} =
      form_view
      |> form("#event-form",
        event: %{
          title: "Tocada",
          all_day: "false",
          start_date: Date.to_iso8601(day),
          start_time: "21:00",
          location: "Centro"
        }
      )
      |> render_submit()
      |> follow_redirect(conn)

    [event] = Calendars.list_upcoming_events(calendar)
    assert event.title == "Tocada"
    assert has_element?(show_view, "#event-#{event.id}", "manual")

    {:ok, edit_view, _} =
      show_view
      |> element("#event-#{event.id} a[title='Editar']")
      |> render_click()
      |> follow_redirect(conn)

    {:ok, show_view, _} =
      edit_view
      |> form("#event-form", event: %{title: "Tocada editada"})
      |> render_submit()
      |> follow_redirect(conn)

    assert has_element?(show_view, "#event-#{event.id}", "Tocada editada")

    show_view |> element("#event-#{event.id} button[title='Eliminar']") |> render_click()
    refute has_element?(show_view, "#event-#{event.id}")
    assert Calendars.list_upcoming_events(calendar) == []
  end

  test "other users' calendars are not reachable", %{conn: conn} do
    other = Subcal.AccountsFixtures.user_scope_fixture()
    calendar = calendar_fixture(other)

    assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/dashboard/calendars/#{calendar}") end
  end
end
