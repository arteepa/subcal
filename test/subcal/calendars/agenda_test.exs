defmodule Subcal.Calendars.AgendaTest do
  use ExUnit.Case, async: true

  alias Subcal.Calendars.Agenda

  @tz "America/Mexico_City"

  defp timed(title, utc), do: %{title: title, all_day: false, starts_at: utc, start_date: nil}

  defp all_day(title, date),
    do: %{
      title: title,
      all_day: true,
      starts_at: Subcal.ICS.Event.midnight_utc(date, @tz),
      start_date: date
    }

  test "groups events that fall on the same local day, all-day first then by time" do
    events = [
      # 02:30Z on the 30th is still the 29th at 20:30 in CDMX.
      timed("Late", ~U[2026-03-30 02:30:00Z]),
      all_day("Todo el día", ~D[2026-03-29]),
      timed("Early", ~U[2026-03-29 18:00:00Z]),
      timed("Otro día", ~U[2026-03-31 18:00:00Z])
    ]

    assert [
             %{date: ~D[2026-03-29], events: day1},
             %{date: ~D[2026-03-31], events: [%{title: "Otro día"}]}
           ] = Agenda.group_by_day(events, @tz)

    assert Enum.map(day1, & &1.title) == ["Todo el día", "Early", "Late"]
  end

  test "start_of_today is local midnight in UTC" do
    # 03:00Z on the 2nd is 21:00 on the 1st in CDMX (UTC-6).
    now = ~U[2026-02-02 03:00:00Z]
    assert Agenda.today(@tz, now) == ~D[2026-02-01]
    assert Agenda.start_of_today(@tz, now) == ~U[2026-02-01 06:00:00Z]
  end
end
