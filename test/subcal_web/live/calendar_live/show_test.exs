defmodule SubcalWeb.CalendarLive.ShowTest do
  use SubcalWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Subcal.AccountsFixtures
  import Subcal.CalendarsFixtures

  alias Subcal.Calendars

  setup do
    scope = user_scope_fixture()
    calendar = calendar_fixture(scope, %{name: "Artee (DJ)", description: "Gigs"})
    day = Date.add(Calendars.Agenda.today(calendar.timezone), 2)

    a =
      event_fixture(scope, calendar, %{
        title: "Primera tocada",
        start_date: day,
        all_day: false,
        start_time: "21:00",
        location: "Centro"
      })

    b =
      event_fixture(scope, calendar, %{
        title: "Segunda tocada",
        start_date: day,
        all_day: false,
        start_time: "23:00"
      })

    c = event_fixture(scope, calendar, %{title: "Otro día", start_date: Date.add(day, 3)})
    hidden = event_fixture(scope, calendar, %{title: "Oculto", start_date: day})
    {:ok, _} = Calendars.set_event_hidden(scope, calendar, hidden, true)

    %{scope: scope, calendar: calendar, day: day, events: {a, b, c}, hidden: hidden}
  end

  test "renders the calendar header and groups same-day events under one date", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/#{ctx.calendar.slug}")
    {a, b, c} = ctx.events

    assert has_element?(view, "#calendar-name", "Artee (DJ)")
    assert has_element?(view, "#event-count", "3")

    # One section per day, both evening events inside the same one.
    day_id = "#day-#{Date.to_iso8601(ctx.day)}"
    assert has_element?(view, day_id)
    assert has_element?(view, "#{day_id} #event-#{a.id}", "Primera tocada")
    assert has_element?(view, "#{day_id} #event-#{b.id}", "Segunda tocada")
    assert has_element?(view, "#{day_id}", "2 eventos")

    assert has_element?(
             view,
             "#day-#{Date.to_iso8601(Date.add(ctx.day, 3))} #event-#{c.id}",
             "Otro día"
           )

    assert has_element?(view, "#event-#{a.id}", "9:00 pm")
    assert has_element?(view, "#event-#{a.id}", "Centro")

    refute has_element?(view, "#event-#{ctx.hidden.id}")
  end

  test "subscribe button opens the modal with per-app links", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/#{ctx.calendar.slug}")
    refute has_element?(view, "#subscribe-modal")

    render_click(view, "open_subscribe", %{})
    assert has_element?(view, "#subscribe-modal")

    view |> element("#subscribe-modal button", "Apple Calendar") |> render_click()
    assert has_element?(view, "#apple-open[href^='webcal://']")
    assert has_element?(view, "#copy-webcal[data-text^='webcal://']")

    view |> element("#subscribe-modal button", "Volver") |> render_click()
    view |> element("#subscribe-modal button", "Google Calendar") |> render_click()

    assert has_element?(
             view,
             "#google-open[href^='https://calendar.google.com/calendar/u/0/r/settings/addbyurl?cid=']"
           )

    render_click(view, "close_subscribe", %{})
    refute has_element?(view, "#subscribe-modal")
  end

  test "?suscribir opens the modal on load", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/#{ctx.calendar.slug}?suscribir")
    assert has_element?(view, "#subscribe-modal")
  end

  test "re-renders when the calendar changes", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/#{ctx.calendar.slug}")
    assert has_element?(view, "#event-count", "3")

    event_fixture(ctx.scope, ctx.calendar, %{title: "Nuevo", start_date: Date.add(ctx.day, 10)})
    assert has_element?(view, "#event-count", "4")
    assert has_element?(view, "#agenda", "Nuevo")
  end

  test "unknown slugs are 404", ctx do
    assert_raise SubcalWeb.NotFoundError, fn -> live(ctx.conn, ~p"/no-existe") end
  end

  test "empty calendars show an empty state", ctx do
    empty = calendar_fixture(ctx.scope)
    {:ok, view, _html} = live(ctx.conn, ~p"/#{empty.slug}")
    assert has_element?(view, "#agenda", "Todavía no hay eventos próximos")
  end
end
