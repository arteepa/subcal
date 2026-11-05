defmodule Subcal.ICS.Recurrence do
  @moduledoc """
  Expands recurring events into concrete occurrences inside a window.

  Supported RRULE parts: `FREQ` (DAILY, WEEKLY, MONTHLY, YEARLY), `INTERVAL`,
  `COUNT`, `UNTIL`, `BYDAY` (weekly lists like `MO,WE`; monthly ordinals like
  `1MO`, `-1FR`), `BYMONTHDAY` and `BYMONTH`. Anything else falls back to the
  plain frequency, which is what the main exporters emit for everyday events.

  Occurrences are generated in the event's local zone so that times stay fixed
  across DST changes, then converted back to UTC.
  """

  alias Subcal.ICS.Event

  # Hard stop so a malformed rule can never spin forever.
  @max_iterations 5_000

  @weekdays %{"MO" => 1, "TU" => 2, "WE" => 3, "TH" => 4, "FR" => 5, "SA" => 6, "SU" => 7}

  @spec expand([Event.t()], DateTime.t(), DateTime.t()) :: [Event.t()]
  def expand(events, %DateTime{} = from, %DateTime{} = until) do
    {overrides, rest} = Enum.split_with(events, &Event.override?/1)
    overrides_by_key = Map.new(overrides, &{{&1.uid, &1.recurrence_id}, &1})

    expanded =
      Enum.flat_map(rest, fn event ->
        if Event.recurring?(event) do
          event
          |> occurrences(from, until)
          |> Enum.map(fn occ -> Map.get(overrides_by_key, {occ.uid, occ.recurrence_id}, occ) end)
        else
          [event]
        end
      end)

    # Overrides whose master is missing from the feed (or outside the window)
    # are still real events: keep the ones that were not consumed above.
    consumed = MapSet.new(expanded, &{&1.uid, &1.recurrence_id})

    orphan_overrides =
      Enum.reject(overrides, fn o -> MapSet.member?(consumed, {o.uid, o.recurrence_id}) end)

    (expanded ++ orphan_overrides)
    |> Enum.filter(&overlaps?(&1, from, until))
  end

  @doc """
  Generates occurrences of a single recurring event within the window.
  Each occurrence gets a `recurrence_id` (basic ISO 8601 of the original start)
  and has `rrule`/`exdates` cleared.
  """
  @spec occurrences(Event.t(), DateTime.t(), DateTime.t()) :: [Event.t()]
  def occurrences(%Event{rrule: nil} = event, _from, _until), do: [event]

  def occurrences(%Event{rrule: rule} = event, from, until) do
    freq = rule["FREQ"]
    interval = max(parse_int(rule["INTERVAL"], 1), 1)
    count = parse_int(rule["COUNT"], nil)
    until_limit = parse_until(rule["UNTIL"], event)
    exdates = MapSet.new(event.exdates, &normalize_key(&1, event))

    {local_start, zone} = local_start(event)
    duration = Event.duration(event)
    until_local = to_local(until, zone)

    local_start
    |> candidates(freq, interval, rule)
    |> Stream.take(@max_iterations)
    |> Stream.take_while(fn local -> NaiveDateTime.compare(local, until_local) == :lt end)
    |> take_until(until_limit, zone)
    |> take_count(count)
    |> Stream.reject(fn local -> MapSet.member?(exdates, normalize_key(local, event)) end)
    |> Enum.map(fn local -> occurrence(event, local, zone, duration) end)
    |> Enum.filter(&overlaps?(&1, from, until))
  end

  ## Candidate generation (local naive datetimes, start inclusive)

  defp candidates(start, "DAILY", interval, _rule) do
    Stream.iterate(start, &NaiveDateTime.add(&1, interval * 86_400, :second))
  end

  defp candidates(start, "WEEKLY", interval, rule) do
    days =
      case parse_byday(rule["BYDAY"]) do
        [] -> [Date.day_of_week(start)]
        list -> list |> Enum.map(&elem(&1, 1)) |> Enum.uniq() |> Enum.sort()
      end

    # Beginning of the week (Monday) containing the start date.
    week_start = NaiveDateTime.add(start, -(Date.day_of_week(start) - 1) * 86_400, :second)

    Stream.iterate(week_start, &NaiveDateTime.add(&1, interval * 7 * 86_400, :second))
    |> Stream.flat_map(fn week ->
      Enum.map(days, &NaiveDateTime.add(week, (&1 - 1) * 86_400, :second))
    end)
    |> Stream.drop_while(&(NaiveDateTime.compare(&1, start) == :lt))
  end

  defp candidates(start, "MONTHLY", interval, rule) do
    time = NaiveDateTime.to_time(start)
    start_date = NaiveDateTime.to_date(start)
    bydays = parse_byday(rule["BYDAY"])
    monthdays = parse_int_list(rule["BYMONTHDAY"])

    Stream.iterate(0, &(&1 + interval))
    |> Stream.flat_map(fn offset ->
      first = start_date |> Date.beginning_of_month() |> shift_months(offset)

      dates =
        cond do
          bydays != [] -> Enum.flat_map(bydays, &dates_for_byday_in_month(first, &1))
          monthdays != [] -> Enum.flat_map(monthdays, &date_for_monthday(first, &1))
          true -> date_for_monthday(first, start_date.day)
        end

      dates |> Enum.sort(Date) |> Enum.map(&NaiveDateTime.new!(&1, time))
    end)
    |> Stream.drop_while(&(NaiveDateTime.compare(&1, start) == :lt))
  end

  defp candidates(start, "YEARLY", interval, rule) do
    time = NaiveDateTime.to_time(start)
    start_date = NaiveDateTime.to_date(start)
    months = parse_int_list(rule["BYMONTH"])

    Stream.iterate(0, &(&1 + interval))
    |> Stream.flat_map(fn offset ->
      year = start_date.year + offset

      for month <- if(months == [], do: [start_date.month], else: months),
          {:ok, d} <- [Date.new(year, month, start_date.day)] do
        NaiveDateTime.new!(d, time)
      end
    end)
    |> Stream.drop_while(&(NaiveDateTime.compare(&1, start) == :lt))
  end

  # Unknown frequency: only the first occurrence.
  defp candidates(start, _freq, _interval, _rule), do: [start]

  defp dates_for_byday_in_month(first_of_month, {ordinal, weekday}) do
    last = Date.end_of_month(first_of_month)

    all =
      Date.range(first_of_month, last)
      |> Enum.filter(&(Date.day_of_week(&1) == weekday))

    cond do
      ordinal == 0 -> all
      ordinal > 0 -> all |> Enum.at(ordinal - 1) |> List.wrap()
      true -> all |> Enum.reverse() |> Enum.at(-ordinal - 1) |> List.wrap()
    end
  end

  defp date_for_monthday(first_of_month, day) when day > 0 do
    case Date.new(first_of_month.year, first_of_month.month, day) do
      {:ok, d} -> [d]
      _ -> []
    end
  end

  defp date_for_monthday(first_of_month, day) when day < 0 do
    last = Date.end_of_month(first_of_month)
    d = Date.add(last, day + 1)
    if d.month == last.month, do: [d], else: []
  end

  defp date_for_monthday(_, _), do: []

  defp shift_months(%Date{} = date, 0), do: date

  defp shift_months(%Date{year: y, month: m}, offset) do
    total = y * 12 + (m - 1) + offset
    Date.new!(div(total, 12), rem(total, 12) + 1, 1)
  end

  ## Limits

  defp take_until(stream, nil, _zone), do: stream

  defp take_until(stream, %Date{} = until_date, _zone),
    do: Stream.take_while(stream, &(Date.compare(NaiveDateTime.to_date(&1), until_date) != :gt))

  defp take_until(stream, %DateTime{} = until_dt, zone) do
    until_local = to_local(until_dt, zone)
    Stream.take_while(stream, &(NaiveDateTime.compare(&1, until_local) != :gt))
  end

  defp take_count(stream, nil), do: stream
  defp take_count(stream, count), do: Stream.take(stream, max(count, 0))

  defp parse_until(nil, _event), do: nil

  defp parse_until(value, event) do
    case Subcal.ICS.Parser.parse_date_or_datetime(
           value,
           %{"TZID" => event.tzid || ""},
           event.tzid || "Etc/UTC"
         ) do
      {:ok, %Date{} = d, _} -> d
      {:ok, %DateTime{} = dt, _} -> dt
      :error -> nil
    end
  end

  ## Building occurrences

  defp local_start(%Event{all_day: true, dtstart: %Date{} = d, tzid: tz}),
    do: {NaiveDateTime.new!(d, ~T[00:00:00]), tz || "Etc/UTC"}

  defp local_start(%Event{dtstart: %DateTime{} = dt, tzid: tz}) do
    zone = tz || "Etc/UTC"
    {dt |> DateTime.shift_zone!(zone) |> DateTime.to_naive(), zone}
  end

  defp occurrence(%Event{all_day: true} = event, local, _zone, {:days, days}) do
    date = NaiveDateTime.to_date(local)

    %Event{
      event
      | dtstart: date,
        dtend: Date.add(date, days),
        recurrence_id: Date.to_iso8601(date, :basic),
        rrule: nil,
        exdates: []
    }
  end

  defp occurrence(%Event{} = event, local, zone, {:seconds, seconds}) do
    start_utc = local_to_utc!(local, zone)

    %Event{
      event
      | dtstart: start_utc,
        dtend: DateTime.add(start_utc, seconds, :second),
        recurrence_id: start_utc |> DateTime.truncate(:second) |> DateTime.to_iso8601(:basic),
        rrule: nil,
        exdates: []
    }
  end

  # EXDATEs and RECURRENCE-IDs are compared by local date (all-day) or by UTC
  # instant (timed), which is how the parser encodes `recurrence_id` too.
  defp normalize_key(%Date{} = d, %Event{all_day: true}), do: Date.to_iso8601(d, :basic)

  defp normalize_key(%DateTime{} = dt, %Event{all_day: true}),
    do: dt |> DateTime.to_date() |> Date.to_iso8601(:basic)

  defp normalize_key(%NaiveDateTime{} = n, %Event{all_day: true}),
    do: n |> NaiveDateTime.to_date() |> Date.to_iso8601(:basic)

  defp normalize_key(%DateTime{} = dt, _event),
    do: dt |> DateTime.truncate(:second) |> DateTime.to_iso8601(:basic)

  defp normalize_key(%Date{} = d, _event), do: Date.to_iso8601(d, :basic)

  defp normalize_key(%NaiveDateTime{} = n, %Event{tzid: tz}),
    do:
      n
      |> local_to_utc!(tz || "Etc/UTC")
      |> DateTime.truncate(:second)
      |> DateTime.to_iso8601(:basic)

  defp to_local(%DateTime{} = dt, zone),
    do: dt |> DateTime.shift_zone!(zone) |> DateTime.to_naive()

  defp local_to_utc!(naive, zone) do
    case DateTime.from_naive(naive, zone) do
      {:ok, dt} -> DateTime.shift_zone!(dt, "Etc/UTC")
      {:gap, _before, after_dt} -> DateTime.shift_zone!(after_dt, "Etc/UTC")
      {:ambiguous, first, _} -> DateTime.shift_zone!(first, "Etc/UTC")
    end
  end

  @doc "True when the event overlaps the `[from, until)` window."
  def overlaps?(%Event{} = event, from, until) do
    tz = event.tzid || "Etc/UTC"
    starts = Event.starts_at(event, tz)
    ends = Event.ends_at(event, tz)
    DateTime.compare(starts, until) == :lt and DateTime.compare(ends, from) != :lt
  end

  ## Parsing helpers

  defp parse_byday(nil), do: []

  defp parse_byday(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.flat_map(fn part ->
      case Regex.run(~r/^([+-]?\d+)?(MO|TU|WE|TH|FR|SA|SU)$/, String.trim(part)) do
        [_, "", day] -> [{0, @weekdays[day]}]
        [_, ord, day] -> [{String.to_integer(ord), @weekdays[day]}]
        _ -> []
      end
    end)
  end

  defp parse_int_list(nil), do: []

  defp parse_int_list(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.flat_map(fn s ->
      case Integer.parse(String.trim(s)) do
        {n, _} -> [n]
        :error -> []
      end
    end)
  end

  defp parse_int(nil, default), do: default

  defp parse_int(str, default) do
    case Integer.parse(str) do
      {n, _} -> n
      :error -> default
    end
  end
end
