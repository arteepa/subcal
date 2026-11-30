defmodule SubcalWeb.FeedControllerTest do
  use SubcalWeb.ConnCase, async: true

  import Subcal.AccountsFixtures
  import Subcal.CalendarsFixtures

  setup do
    scope = user_scope_fixture()
    calendar = calendar_fixture(scope, %{slug: unique_slug(), name: "Fechas; con, comas"})
    event_fixture(scope, calendar, %{title: "Visible"})
    hidden = event_fixture(scope, calendar, %{title: "Oculto"})
    {:ok, _} = Subcal.Calendars.set_event_hidden(scope, calendar, hidden, true)
    %{calendar: calendar}
  end

  test "serves a text/calendar feed with visible events only", %{conn: conn, calendar: calendar} do
    conn = get(conn, ~p"/#{calendar.slug}/feed.ics")

    assert response_content_type(conn, :calendar) =~ "text/calendar"
    assert [etag] = get_resp_header(conn, "etag")
    assert get_resp_header(conn, "cache-control") == ["public, max-age=900"]

    body = response(conn, 200)
    assert body =~ "BEGIN:VCALENDAR\r\n"
    assert body =~ "X-WR-CALNAME:Fechas\; con\\, comas\r\n"
    assert body =~ "SUMMARY:Visible\r\n"
    refute body =~ "Oculto"

    {:ok, parsed} = Subcal.ICS.parse(body)
    assert [%{summary: "Visible", all_day: true}] = parsed.events

    # Conditional request
    conn =
      build_conn() |> put_req_header("if-none-match", etag) |> get(~p"/#{calendar.slug}/feed.ics")

    assert response(conn, 304) == ""
  end

  test "unknown calendars are 404", %{conn: conn} do
    conn = get(conn, ~p"/no-existe/feed.ics")
    assert response(conn, 404) =~ "Calendario no encontrado"
  end
end
