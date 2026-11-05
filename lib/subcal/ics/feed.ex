defmodule Subcal.ICS.Feed do
  @moduledoc """
  Renders a subcal calendar and its stored events as an iCalendar document.

  The feed is what subscribers' calendar apps poll, so it is deliberately
  conservative: UTC timestamps for timed events, `VALUE=DATE` for all-day
  events, CRLF line endings and 75-octet folding per RFC 5545 §3.1.
  """

  @prodid "-//subcal//subcal feed//ES"
  @refresh "PT1H"

  @type event :: %{
          uid: String.t(),
          recurrence_id: String.t(),
          title: String.t(),
          description: String.t() | nil,
          location: String.t() | nil,
          url: String.t() | nil,
          status: String.t() | nil,
          all_day: boolean,
          starts_at: DateTime.t(),
          ends_at: DateTime.t(),
          start_date: Date.t() | nil,
          end_date: Date.t() | nil,
          sequence: non_neg_integer,
          updated_at: DateTime.t() | nil
        }

  @doc """
  Renders the feed. `calendar` needs `name`, `description`, `timezone` and
  `slug`; `host` is used to build globally unique UIDs.
  """
  @spec render(map, [event], keyword) :: binary
  def render(calendar, events, opts \\ []) do
    host = Keyword.get(opts, :host, "subcal")
    now = Keyword.get(opts, :now, DateTime.utc_now())

    header = [
      "BEGIN:VCALENDAR",
      "VERSION:2.0",
      "PRODID:#{@prodid}",
      "CALSCALE:GREGORIAN",
      "METHOD:PUBLISH",
      "X-WR-CALNAME:#{escape(calendar.name)}",
      calendar.description && "X-WR-CALDESC:#{escape(calendar.description)}",
      calendar.timezone && "X-WR-TIMEZONE:#{calendar.timezone}",
      "REFRESH-INTERVAL;VALUE=DURATION:#{@refresh}",
      "X-PUBLISHED-TTL:#{@refresh}"
    ]

    body = Enum.flat_map(events, &vevent(&1, calendar, host, now))

    (header ++ body ++ ["END:VCALENDAR"])
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&fold/1)
    |> Enum.join("\r\n")
    |> Kernel.<>("\r\n")
  end

  defp vevent(event, calendar, host, now) do
    [
      "BEGIN:VEVENT",
      "UID:#{uid(event, calendar, host)}",
      "DTSTAMP:#{format_utc(event.updated_at || now)}",
      dt_line("DTSTART", event),
      dt_line("DTEND", %{event | starts_at: event.ends_at, start_date: event.end_date}),
      "SUMMARY:#{escape(event.title)}",
      event.description && "DESCRIPTION:#{escape(event.description)}",
      event.location && "LOCATION:#{escape(event.location)}",
      event.url && "URL:#{event.url}",
      event.status && "STATUS:#{event.status}",
      "SEQUENCE:#{event.sequence || 0}",
      "TRANSP:TRANSPARENT",
      "END:VEVENT"
    ]
  end

  # Occurrences of the same source UID become distinct events in our feed.
  defp uid(%{uid: uid, recurrence_id: ""}, calendar, host), do: "#{uid}-#{calendar.slug}@#{host}"

  defp uid(%{uid: uid, recurrence_id: rid}, calendar, host),
    do: "#{uid}-#{rid}-#{calendar.slug}@#{host}"

  defp dt_line(name, %{all_day: true, start_date: %Date{} = d}),
    do: "#{name};VALUE=DATE:#{Date.to_iso8601(d, :basic)}"

  defp dt_line(name, %{starts_at: %DateTime{} = dt}), do: "#{name}:#{format_utc(dt)}"

  defp format_utc(%DateTime{} = dt) do
    dt
    |> DateTime.shift_zone!("Etc/UTC")
    |> DateTime.truncate(:second)
    |> Calendar.strftime("%Y%m%dT%H%M%SZ")
  end

  @doc false
  def escape(nil), do: ""

  def escape(text) do
    text
    |> String.replace("\\", "\\\\")
    |> String.replace(";", "\;")
    |> String.replace(",", "\\,")
    |> String.replace("\r\n", "\\n")
    |> String.replace("\n", "\\n")
  end

  @doc false
  # Folds a content line at 75 octets without splitting UTF-8 sequences.
  def fold(line) when byte_size(line) <= 75, do: line

  def fold(line) do
    {first, rest} = split_bytes(line, 75)
    first <> "\r\n " <> fold_rest(rest)
  end

  defp fold_rest(rest) when byte_size(rest) <= 74, do: rest

  defp fold_rest(rest) do
    {chunk, more} = split_bytes(rest, 74)
    chunk <> "\r\n " <> fold_rest(more)
  end

  defp split_bytes(binary, limit) do
    binary
    |> String.graphemes()
    |> Enum.reduce_while({"", nil}, fn g, {acc, _} ->
      if byte_size(acc) + byte_size(g) > limit,
        do: {:halt, {acc, byte_size(acc)}},
        else: {:cont, {acc <> g, nil}}
    end)
    |> then(fn
      {acc, nil} -> {acc, ""}
      {acc, n} -> {acc, binary_part(binary, n, byte_size(binary) - n)}
    end)
  end
end
