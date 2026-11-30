defmodule Subcal.ICS.Parser do
  @moduledoc """
  A tolerant RFC 5545 parser for the subset of iCalendar that calendar
  applications (Google Calendar, Apple Calendar, Outlook) export.

  Supports line unfolding, property parameters (quoted or not), text escapes,
  `DATE` and `DATE-TIME` values (UTC, `TZID`, floating), `DURATION`, `RRULE`,
  `EXDATE`, `RECURRENCE-ID`, `STATUS`, `SEQUENCE` and `LAST-MODIFIED`.
  Unknown properties and components are ignored; malformed events are skipped
  instead of failing the whole feed.
  """

  alias Subcal.ICS.Event

  @type property ::
          {name :: String.t(), params :: %{String.t() => String.t()}, value :: String.t()}

  @spec parse(binary, keyword) :: {:ok, Subcal.ICS.calendar()} | {:error, term}
  def parse(binary, opts \\ []) when is_binary(binary) do
    lines = binary |> normalize_newlines() |> unfold() |> Enum.reject(&(&1 == ""))

    with {:ok, tree} <- build_tree(lines),
         %{name: "VCALENDAR"} = vcal <- find_vcalendar(tree) do
      props = vcal.props
      declared_tz = first_value(props, "X-WR-TIMEZONE") |> valid_zone()
      default_tz = declared_tz || Keyword.get(opts, :default_timezone, "Etc/UTC")

      events =
        vcal.children
        |> Enum.filter(&(&1.name == "VEVENT"))
        |> Enum.flat_map(fn comp ->
          case build_event(comp, default_tz) do
            {:ok, event} -> [event]
            :skip -> []
          end
        end)

      {:ok,
       %{
         name: first_value(props, "X-WR-CALNAME") |> unescape_text(),
         description: first_value(props, "X-WR-CALDESC") |> unescape_text(),
         timezone: declared_tz,
         events: events
       }}
    else
      nil -> {:error, :not_a_calendar}
      {:error, _} = err -> err
    end
  end

  ## Line handling

  defp normalize_newlines(binary),
    do: binary |> String.replace("\r\n", "\n") |> String.replace("\r", "\n")

  # RFC 5545 §3.1: a line starting with a space or tab is a continuation.
  defp unfold(binary) do
    binary
    |> String.split("\n")
    |> Enum.reduce([], fn
      <<c, rest::binary>>, [prev | acc] when c in [?\s, ?\t] -> [prev <> rest | acc]
      line, acc -> [line | acc]
    end)
    |> Enum.reverse()
  end

  ## Component tree

  defp build_tree(lines) do
    result =
      Enum.reduce_while(lines, {[], [%{name: :root, props: [], children: []}]}, fn line,
                                                                                   {_, stack} =
                                                                                     acc ->
        case parse_content_line(line) do
          {"BEGIN", _, name} ->
            {:cont, {[], [%{name: String.upcase(name), props: [], children: []} | stack]}}

          {"END", _, _name} ->
            case stack do
              [current, parent | rest] ->
                parent = %{parent | children: [finalize(current) | parent.children]}
                {:cont, {[], [parent | rest]}}

              _ ->
                {:halt, {:error, :unbalanced_components}}
            end

          {_, _, _} = prop ->
            [current | rest] = stack
            {:cont, {[], [%{current | props: [prop | current.props]} | rest]}}

          :invalid ->
            {:cont, acc}
        end
      end)

    case result do
      {:error, _} = err ->
        err

      {_, [root]} ->
        {:ok, finalize(root)}

      # Unterminated components: keep what we got.
      {_, stack} ->
        {:ok,
         stack
         |> Enum.reverse()
         |> Enum.reduce(fn comp, acc -> %{comp | children: [finalize(acc) | comp.children]} end)
         |> finalize()}
    end
  end

  defp finalize(comp),
    do: %{comp | props: Enum.reverse(comp.props), children: Enum.reverse(comp.children)}

  defp find_vcalendar(%{name: :root, children: children}),
    do: Enum.find(children, &(&1.name == "VCALENDAR"))

  @doc false
  # Splits `NAME;PARAM=a;OTHER="b:c":value` into `{name, params, value}`.
  def parse_content_line(line) do
    case split_name_value(line) do
      {name_and_params, value} ->
        [name | params] = split_params(name_and_params)

        params =
          Enum.reduce(params, %{}, fn param, acc ->
            case String.split(param, "=", parts: 2) do
              [k, v] -> Map.put(acc, String.upcase(k), String.trim(v, "\""))
              _ -> acc
            end
          end)

        {String.upcase(name), params, value}

      :invalid ->
        :invalid
    end
  end

  # Finds the first ":" that is not inside double quotes.
  defp split_name_value(line), do: do_split_name_value(line, false, [])

  defp do_split_name_value(<<>>, _, _), do: :invalid

  defp do_split_name_value(<<?", rest::binary>>, q, acc),
    do: do_split_name_value(rest, not q, [?" | acc])

  defp do_split_name_value(<<?:, rest::binary>>, false, acc),
    do: {acc |> Enum.reverse() |> List.to_string(), rest}

  defp do_split_name_value(<<c::utf8, rest::binary>>, q, acc),
    do: do_split_name_value(rest, q, [c | acc])

  # Splits on ";" outside quotes.
  defp split_params(str), do: do_split_params(str, false, [], [])

  defp do_split_params(<<>>, _, cur, acc),
    do: Enum.reverse([cur |> Enum.reverse() |> List.to_string() | acc])

  defp do_split_params(<<?", rest::binary>>, q, cur, acc),
    do: do_split_params(rest, not q, [?" | cur], acc)

  defp do_split_params(<<?;, rest::binary>>, false, cur, acc),
    do: do_split_params(rest, false, [], [cur |> Enum.reverse() |> List.to_string() | acc])

  defp do_split_params(<<c::utf8, rest::binary>>, q, cur, acc),
    do: do_split_params(rest, q, [c | cur], acc)

  ## Events

  defp build_event(%{props: props}, default_tz) do
    uid = first_value(props, "UID")
    summary = first_value(props, "SUMMARY") |> unescape_text()

    with true <- is_binary(uid) and uid != "",
         {:ok, start, tzid, all_day} <- parse_dtstart(first(props, "DTSTART"), default_tz),
         {:ok, dtend} <-
           parse_dtend(
             first(props, "DTEND"),
             first(props, "DURATION"),
             start,
             all_day,
             tzid,
             default_tz
           ) do
      {:ok,
       %Event{
         uid: uid,
         recurrence_id: parse_recurrence_id(first(props, "RECURRENCE-ID"), tzid, default_tz),
         summary: blank_to(summary, "(Sin título)"),
         description: first_value(props, "DESCRIPTION") |> unescape_text() |> blank_to_nil(),
         location: first_value(props, "LOCATION") |> unescape_text() |> blank_to_nil(),
         url: first_value(props, "URL") |> blank_to_nil(),
         status: first_value(props, "STATUS") |> upcase_or_nil(),
         sequence: first_value(props, "SEQUENCE") |> to_int(0),
         all_day: all_day,
         dtstart: start,
         dtend: dtend,
         tzid: tzid,
         rrule: first_value(props, "RRULE") |> parse_rrule(),
         exdates: parse_exdates(all(props, "EXDATE"), tzid, default_tz),
         last_modified:
           parse_utc_stamp(first_value(props, "LAST-MODIFIED") || first_value(props, "DTSTAMP"))
       }}
    else
      _ -> :skip
    end
  end

  defp parse_dtstart(nil, _), do: :skip

  defp parse_dtstart({_, params, value}, default_tz) do
    case parse_date_or_datetime(value, params, default_tz) do
      {:ok, %Date{} = d, tz} -> {:ok, d, tz, true}
      {:ok, %DateTime{} = dt, tz} -> {:ok, dt, tz, false}
      :error -> :skip
    end
  end

  defp parse_dtend({_, params, value}, _duration, start, all_day, tzid, default_tz) do
    case parse_date_or_datetime(value, Map.put_new(params, "TZID", tzid || ""), default_tz) do
      {:ok, %Date{} = d, _} when all_day ->
        {:ok, if(Date.compare(d, start) == :gt, do: d, else: Date.add(start, 1))}

      {:ok, %DateTime{} = dt, _} when not all_day ->
        {:ok, if(DateTime.compare(dt, start) == :lt, do: start, else: dt)}

      # Mixed value types: fall back to defaults.
      _ ->
        parse_dtend(nil, nil, start, all_day, tzid, default_tz)
    end
  end

  defp parse_dtend(nil, {_, _, duration}, start, all_day, _tzid, _default_tz) do
    case parse_duration(duration) do
      {:ok, seconds} when all_day -> {:ok, Date.add(start, max(div(seconds, 86_400), 1))}
      {:ok, seconds} -> {:ok, DateTime.add(start, seconds, :second)}
      :error -> parse_dtend(nil, nil, start, all_day, nil, nil)
    end
  end

  defp parse_dtend(nil, nil, start, true, _, _), do: {:ok, Date.add(start, 1)}
  defp parse_dtend(nil, nil, start, false, _, _), do: {:ok, start}

  defp parse_recurrence_id(nil, _, _), do: ""

  defp parse_recurrence_id({_, params, value}, tzid, default_tz) do
    case parse_date_or_datetime(value, Map.put_new(params, "TZID", tzid || ""), default_tz) do
      {:ok, %Date{} = d, _} ->
        Date.to_iso8601(d, :basic)

      {:ok, %DateTime{} = dt, _} ->
        dt |> DateTime.truncate(:second) |> DateTime.to_iso8601(:basic)

      :error ->
        ""
    end
  end

  defp parse_exdates(props, tzid, default_tz) do
    Enum.flat_map(props, fn {_, params, value} ->
      value
      |> String.split(",", trim: true)
      |> Enum.flat_map(fn v ->
        case parse_date_or_datetime(v, Map.put_new(params, "TZID", tzid || ""), default_tz) do
          {:ok, d, _} -> [d]
          :error -> []
        end
      end)
    end)
  end

  @doc false
  # Parses `20260329`, `20260329T210000Z`, `20260329T210000` (with TZID or floating).
  def parse_date_or_datetime(value, params, default_tz) do
    value = String.trim(value)
    tzid = params["TZID"] |> blank_to_nil() |> valid_zone()

    cond do
      params["VALUE"] == "DATE" or Regex.match?(~r/^\d{8}$/, value) ->
        case basic_date(value) do
          {:ok, d} -> {:ok, d, tzid}
          _ -> :error
        end

      String.ends_with?(value, "Z") ->
        case NaiveDateTime.from_iso8601(
               String.trim_trailing(value, "Z")
               |> iso_basic_to_extended()
             ) do
          {:ok, naive} -> {:ok, DateTime.from_naive!(naive, "Etc/UTC"), tzid || "Etc/UTC"}
          _ -> :error
        end

      true ->
        zone = tzid || default_tz || "Etc/UTC"

        with {:ok, naive} <- NaiveDateTime.from_iso8601(iso_basic_to_extended(value)),
             {:ok, dt} <- local_to_utc(naive, zone) do
          {:ok, dt, zone}
        else
          _ -> :error
        end
    end
  end

  defp basic_date(<<y::binary-4, m::binary-2, d::binary-2>>) do
    with {y, ""} <- Integer.parse(y), {m, ""} <- Integer.parse(m), {d, ""} <- Integer.parse(d) do
      Date.new(y, m, d)
    else
      _ -> :error
    end
  end

  defp basic_date(_), do: :error

  defp local_to_utc(naive, zone) do
    case DateTime.from_naive(naive, zone) do
      {:ok, dt} -> {:ok, DateTime.shift_zone!(dt, "Etc/UTC")}
      {:gap, _before, after_dt} -> {:ok, DateTime.shift_zone!(after_dt, "Etc/UTC")}
      {:ambiguous, first, _second} -> {:ok, DateTime.shift_zone!(first, "Etc/UTC")}
      {:error, _} -> :error
    end
  end

  # 20260329T210000 -> 2026-03-29T21:00:00
  defp iso_basic_to_extended(
         <<y::binary-4, m::binary-2, d::binary-2, "T", hh::binary-2, mm::binary-2, ss::binary-2>>
       ),
       do: "#{y}-#{m}-#{d}T#{hh}:#{mm}:#{ss}"

  defp iso_basic_to_extended(
         <<y::binary-4, m::binary-2, d::binary-2, "T", hh::binary-2, mm::binary-2>>
       ),
       do: "#{y}-#{m}-#{d}T#{hh}:#{mm}:00"

  defp iso_basic_to_extended(other), do: other

  defp parse_utc_stamp(nil), do: nil

  defp parse_utc_stamp(value) do
    case parse_date_or_datetime(value, %{}, "Etc/UTC") do
      {:ok, %DateTime{} = dt, _} -> dt
      {:ok, %Date{} = d, _} -> DateTime.new!(d, ~T[00:00:00], "Etc/UTC")
      :error -> nil
    end
  end

  @doc false
  # RFC 5545 §3.3.6 duration: P1D, PT2H30M, P1W, -PT15M
  def parse_duration(value) when is_binary(value) do
    regex = ~r/^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$/

    case Regex.run(regex, String.trim(value)) do
      [_ | parts] ->
        [sign, w, d, h, m, s] = Enum.map(parts ++ List.duplicate("", 6 - length(parts)), & &1)

        total =
          to_int(w, 0) * 604_800 + to_int(d, 0) * 86_400 + to_int(h, 0) * 3600 + to_int(m, 0) * 60 +
            to_int(s, 0)

        {:ok, if(sign == "-", do: -total, else: total)}

      nil ->
        :error
    end
  end

  def parse_duration(_), do: :error

  @doc false
  # `FREQ=WEEKLY;COUNT=10;BYDAY=MO,WE` -> %{"FREQ" => "WEEKLY", "COUNT" => "10", "BYDAY" => "MO,WE"}
  def parse_rrule(nil), do: nil

  def parse_rrule(value) do
    rule =
      value
      |> String.split(";", trim: true)
      |> Enum.reduce(%{}, fn part, acc ->
        case String.split(part, "=", parts: 2) do
          [k, v] -> Map.put(acc, String.upcase(k), String.upcase(v))
          _ -> acc
        end
      end)

    if Map.has_key?(rule, "FREQ"), do: rule, else: nil
  end

  ## Helpers

  defp first(props, name), do: Enum.find(props, fn {n, _, _} -> n == name end)
  defp all(props, name), do: Enum.filter(props, fn {n, _, _} -> n == name end)

  defp first_value(props, name) do
    case first(props, name) do
      {_, _, value} -> value
      nil -> nil
    end
  end

  @doc false
  def unescape_text(nil), do: nil

  def unescape_text(text) do
    text
    |> String.replace(~r/\\n/i, "\n")
    |> String.replace("\\,", ",")
    |> String.replace("\;", ";")
    |> String.replace("\\\\", "\\")
    |> String.trim()
  end

  defp valid_zone(nil), do: nil

  defp valid_zone(tz) do
    cond do
      tz == "" -> nil
      Tzdata.zone_exists?(tz) -> tz
      tz == "Z" or String.upcase(tz) == "UTC" -> "Etc/UTC"
      true -> nil
    end
  end

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(str), do: str

  defp blank_to(nil, default), do: default
  defp blank_to("", default), do: default
  defp blank_to(str, _), do: str

  defp upcase_or_nil(nil), do: nil
  defp upcase_or_nil(str), do: String.upcase(str)

  defp to_int(nil, default), do: default
  defp to_int("", default), do: default

  defp to_int(str, default) do
    case Integer.parse(String.trim(str)) do
      {n, _} -> n
      :error -> default
    end
  end
end
