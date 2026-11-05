defmodule Subcal.ICS.FeedTest do
  use ExUnit.Case, async: true

  alias Subcal.ICS
  alias Subcal.ICS.Feed

  @calendar %{
    slug: "artee",
    name: "Artee (DJ)",
    description: "Gigs, fiestas; etc",
    timezone: "America/Mexico_City"
  }

  defp event(attrs) do
    Map.merge(
      %{
        uid: "u1",
        recurrence_id: "",
        title: "Tocada",
        description: nil,
        location: nil,
        url: nil,
        status: "CONFIRMED",
        all_day: true,
        starts_at: ~U[2026-03-29 06:00:00Z],
        ends_at: ~U[2026-03-30 06:00:00Z],
        start_date: ~D[2026-03-29],
        end_date: ~D[2026-03-30],
        sequence: 1,
        updated_at: ~U[2026-03-25 00:00:00Z]
      },
      attrs
    )
  end

  test "renders a valid calendar that our own parser can read back" do
    events = [
      event(%{}),
      event(%{
        uid: "u2",
        recurrence_id: "20260401T030000Z",
        title: "Noche, con; comas",
        all_day: false,
        starts_at: ~U[2026-04-01 03:00:00Z],
        ends_at: ~U[2026-04-01 07:00:00Z],
        start_date: nil,
        end_date: nil,
        description: "línea 1\nlínea 2",
        location: "Tabaqueros 16, Centro",
        url: "https://example.com/e"
      })
    ]

    ics = Feed.render(@calendar, events, host: "subcal.test", now: ~U[2026-03-26 00:00:00Z])

    assert String.starts_with?(ics, "BEGIN:VCALENDAR\r\n")
    assert String.ends_with?(ics, "END:VCALENDAR\r\n")
    assert ics =~ "X-WR-CALNAME:Artee (DJ)\r\n"
    assert ics =~ "X-WR-CALDESC:Gigs\\, fiestas\; etc\r\n"
    assert ics =~ "DTSTART;VALUE=DATE:20260329\r\n"
    assert ics =~ "DTEND;VALUE=DATE:20260330\r\n"
    assert ics =~ "DTSTART:20260401T030000Z\r\n"
    assert ics =~ "UID:u1-artee@subcal.test\r\n"
    assert ics =~ "UID:u2-20260401T030000Z-artee@subcal.test\r\n"
    assert ics =~ "SUMMARY:Noche\\, con\; comas\r\n"

    # Every line fits in 75 octets.
    ics |> String.split("\r\n") |> Enum.each(fn line -> assert byte_size(line) <= 75 end)

    {:ok, parsed} = ICS.parse(ics)
    assert parsed.name == "Artee (DJ)"
    assert parsed.description == "Gigs, fiestas; etc"
    assert [a, b] = parsed.events
    assert a.dtstart == ~D[2026-03-29]
    assert b.dtstart == ~U[2026-04-01 03:00:00Z]
    assert b.summary == "Noche, con; comas"
    assert b.description == "línea 1\nlínea 2"
    assert b.location == "Tabaqueros 16, Centro"
  end

  test "folds long lines without splitting multi-byte characters" do
    long = String.duplicate("ñ", 100)
    folded = Feed.fold("DESCRIPTION:" <> long)
    lines = String.split(folded, "\r\n")

    assert length(lines) > 1
    Enum.each(lines, fn line -> assert byte_size(line) <= 75 and String.valid?(line) end)
    assert lines |> Enum.map_join(&String.replace_prefix(&1, " ", "")) == "DESCRIPTION:" <> long
  end
end
