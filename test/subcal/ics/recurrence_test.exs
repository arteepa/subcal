defmodule Subcal.ICS.RecurrenceTest do
  use ExUnit.Case, async: true

  alias Subcal.ICS
  alias Subcal.ICS.Event

  @from ~U[2026-01-01 00:00:00Z]
  @until ~U[2027-01-01 00:00:00Z]

  defp parse!(ics) do
    {:ok, %{events: events}} = ICS.parse(ics)
    events
  end

  defp wrap(vevent), do: "BEGIN:VCALENDAR\n#{vevent}\nEND:VCALENDAR\n"

  test "weekly all-day rule with COUNT, EXDATE and an override" do
    events =
      parse!(
        wrap("""
        BEGIN:VEVENT
        UID:rec
        DTSTART;VALUE=DATE:20260601
        RRULE:FREQ=WEEKLY;COUNT=4
        EXDATE;VALUE=DATE:20260608
        SUMMARY:Semanal
        END:VEVENT
        BEGIN:VEVENT
        UID:rec
        RECURRENCE-ID;VALUE=DATE:20260615
        DTSTART;VALUE=DATE:20260616
        SUMMARY:Movido
        END:VEVENT
        """)
      )

    occurrences = ICS.expand(events, @from, @until)

    assert Enum.map(occurrences, &{&1.dtstart, &1.summary, &1.recurrence_id}) == [
             {~D[2026-06-01], "Semanal", "20260601"},
             {~D[2026-06-16], "Movido", "20260615"},
             {~D[2026-06-22], "Semanal", "20260622"}
           ]

    assert Enum.all?(occurrences, &(&1.rrule == nil))
  end

  test "weekly timed rule keeps the local hour across a DST change" do
    # New York switches to DST on 2026-03-08.
    [event] =
      parse!(
        wrap("""
        BEGIN:VEVENT
        UID:dst
        DTSTART;TZID=America/New_York:20260301T200000
        DTEND;TZID=America/New_York:20260301T220000
        RRULE:FREQ=WEEKLY;BYDAY=SU;UNTIL=20260320T000000Z
        SUMMARY:Domingos
        END:VEVENT
        """)
      )

    starts = event |> ICS.Recurrence.occurrences(@from, @until) |> Enum.map(& &1.dtstart)

    assert starts == [
             ~U[2026-03-02 01:00:00Z],
             ~U[2026-03-09 00:00:00Z],
             ~U[2026-03-16 00:00:00Z]
           ]

    local_hours =
      Enum.map(starts, &(&1 |> DateTime.shift_zone!("America/New_York") |> Map.fetch!(:hour)))

    assert local_hours == [20, 20, 20]
  end

  test "weekly rule with several BYDAY values and INTERVAL" do
    [event] =
      parse!(
        wrap("""
        BEGIN:VEVENT
        UID:mw
        DTSTART;VALUE=DATE:20260602
        RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,TH;COUNT=5
        SUMMARY:Mar y Jue
        END:VEVENT
        """)
      )

    dates = event |> ICS.Recurrence.occurrences(@from, @until) |> Enum.map(& &1.dtstart)

    assert dates == [
             ~D[2026-06-02],
             ~D[2026-06-04],
             ~D[2026-06-16],
             ~D[2026-06-18],
             ~D[2026-06-30]
           ]
  end

  test "monthly by ordinal weekday and by negative month day" do
    [first_friday, last_day] =
      parse!(
        wrap("""
        BEGIN:VEVENT
        UID:ff
        DTSTART;VALUE=DATE:20260102
        RRULE:FREQ=MONTHLY;BYDAY=1FR;COUNT=3
        SUMMARY:Primer viernes
        END:VEVENT
        BEGIN:VEVENT
        UID:ld
        DTSTART;VALUE=DATE:20260131
        RRULE:FREQ=MONTHLY;BYMONTHDAY=-1;COUNT=3
        SUMMARY:Último día
        END:VEVENT
        """)
      )

    assert first_friday |> ICS.Recurrence.occurrences(@from, @until) |> Enum.map(& &1.dtstart) ==
             [~D[2026-01-02], ~D[2026-02-06], ~D[2026-03-06]]

    assert last_day |> ICS.Recurrence.occurrences(@from, @until) |> Enum.map(& &1.dtstart) ==
             [~D[2026-01-31], ~D[2026-02-28], ~D[2026-03-31]]
  end

  test "monthly on the 31st skips short months" do
    [event] =
      parse!(
        wrap("""
        BEGIN:VEVENT
        UID:m31
        DTSTART;VALUE=DATE:20260131
        RRULE:FREQ=MONTHLY;COUNT=3
        SUMMARY:31
        END:VEVENT
        """)
      )

    assert event |> ICS.Recurrence.occurrences(@from, @until) |> Enum.map(& &1.dtstart) ==
             [~D[2026-01-31], ~D[2026-03-31], ~D[2026-05-31]]
  end

  test "yearly rule and the window cut unbounded rules" do
    [event] =
      parse!(
        wrap("""
        BEGIN:VEVENT
        UID:y
        DTSTART;VALUE=DATE:20200915
        RRULE:FREQ=YEARLY
        SUMMARY:Aniversario
        END:VEVENT
        """)
      )

    assert event |> ICS.Recurrence.occurrences(@from, @until) |> Enum.map(& &1.dtstart) == [
             ~D[2026-09-15]
           ]
  end

  test "daily rule is bounded by the iteration cap even without COUNT/UNTIL" do
    [event] =
      parse!(
        wrap("""
        BEGIN:VEVENT
        UID:d
        DTSTART;VALUE=DATE:20260101
        RRULE:FREQ=DAILY
        SUMMARY:Diario
        END:VEVENT
        """)
      )

    occurrences = ICS.Recurrence.occurrences(event, @from, ~U[2026-01-11 00:00:00Z])
    assert length(occurrences) == 10
  end

  test "non-recurring events pass through and the window filter applies" do
    events = [
      %Event{
        uid: "in",
        summary: "in",
        all_day: true,
        dtstart: ~D[2026-05-01],
        dtend: ~D[2026-05-02]
      },
      %Event{
        uid: "out",
        summary: "out",
        all_day: true,
        dtstart: ~D[2025-05-01],
        dtend: ~D[2025-05-02]
      }
    ]

    assert [%Event{uid: "in"}] = ICS.expand(events, @from, @until)
  end
end
