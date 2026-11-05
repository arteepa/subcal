defmodule SubcalWeb.FeedController do
  @moduledoc """
  Serves a calendar's own iCalendar feed from the database. This is the URL
  subscribers' apps poll, so it never touches the upstream sources.
  """
  use SubcalWeb, :controller

  alias Subcal.Calendars
  alias Subcal.ICS.Feed

  @max_age 15 * 60

  def show(conn, %{"slug" => slug}) do
    case Calendars.get_calendar_by_slug(slug) do
      nil ->
        conn
        |> put_status(:not_found)
        |> put_resp_content_type("text/plain")
        |> text("Calendario no encontrado")

      calendar ->
        events = Calendars.list_feed_events(calendar)
        body = Feed.render(calendar, events, host: conn.host)

        etag =
          ~s("#{:crypto.hash(:sha256, body) |> Base.encode16(case: :lower) |> binary_part(0, 32)}")

        if etag in get_req_header(conn, "if-none-match") do
          conn
          |> put_resp_header("etag", etag)
          |> put_resp_header("cache-control", "public, max-age=#{@max_age}")
          |> send_resp(304, "")
        else
          conn
          |> put_resp_header("etag", etag)
          |> put_resp_header("cache-control", "public, max-age=#{@max_age}")
          |> put_resp_header("content-disposition", ~s(inline; filename="#{calendar.slug}.ics"))
          |> put_resp_content_type("text/calendar", "utf-8")
          |> send_resp(200, body)
        end
    end
  end
end
