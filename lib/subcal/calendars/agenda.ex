defmodule Subcal.Calendars.Agenda do
  @moduledoc """
  Pure helpers to turn a flat list of events into the day-grouped agenda the
  public page shows: each local date appears once with every event of that day
  underneath, so visitors can compare events that overlap.
  """

  @type day :: %{date: Date.t(), events: [map]}

  @doc """
  Groups events by their local start date in `timezone`, preserving the
  chronological order of the input. Multi-day events appear under their first
  day only.
  """
  @spec group_by_day([map], String.t()) :: [day]
  def group_by_day(events, timezone) do
    events
    |> Enum.group_by(&local_date(&1, timezone))
    |> Enum.sort_by(fn {date, _} -> date end, Date)
    |> Enum.map(fn {date, evs} -> %{date: date, events: Enum.sort_by(evs, &sort_key/1)} end)
  end

  @doc "The local calendar date on which an event starts."
  def local_date(%{all_day: true, start_date: %Date{} = d}, _tz), do: d

  def local_date(%{starts_at: %DateTime{} = dt}, tz),
    do: dt |> DateTime.shift_zone!(tz) |> DateTime.to_date()

  @doc "Local midnight of today in `timezone`, as a UTC instant."
  def start_of_today(timezone, now \\ DateTime.utc_now()) do
    now
    |> DateTime.shift_zone!(timezone)
    |> DateTime.to_date()
    |> Subcal.ICS.Event.midnight_utc(timezone)
  end

  @doc "Today's date in `timezone`."
  def today(timezone, now \\ DateTime.utc_now()),
    do: now |> DateTime.shift_zone!(timezone) |> DateTime.to_date()

  # All-day events first, then by start time, then by title for stability.
  defp sort_key(%{all_day: all_day, starts_at: starts_at, title: title}),
    do: {if(all_day, do: 0, else: 1), DateTime.to_unix(starts_at), title}
end
