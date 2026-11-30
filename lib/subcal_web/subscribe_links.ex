defmodule SubcalWeb.SubscribeLinks do
  @moduledoc """
  Builds the URLs calendar apps understand for subscribing to a calendar's feed.
  """
  use SubcalWeb, :verified_routes

  alias Subcal.Calendars.Calendar

  @doc "https URL of the feed, the one to paste in any calendar app."
  def feed_url(%Calendar{slug: slug}), do: url(~p"/#{slug}/feed.ics")

  @doc "webcal:// URL: opens Apple Calendar (and others) directly."
  def webcal_url(%Calendar{} = calendar) do
    calendar |> feed_url() |> String.replace(~r/^https?:\/\//, "webcal://")
  end

  @doc "Google Calendar 'add by URL' deep link."
  def google_url(%Calendar{} = calendar) do
    "https://calendar.google.com/calendar/u/0/r/settings/addbyurl?cid=" <>
      URI.encode_www_form(feed_url(calendar))
  end

  @doc "Outlook.com 'add from web' deep link."
  def outlook_url(%Calendar{} = calendar) do
    "https://outlook.live.com/calendar/0/addfromweb?url=" <>
      URI.encode_www_form(feed_url(calendar)) <> "&name=" <> URI.encode_www_form(calendar.name)
  end

  @doc "Public page URL to share."
  def page_url(%Calendar{slug: slug}), do: url(~p"/#{slug}")
end
