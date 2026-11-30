defmodule Subcal.ICS.ParserTest do
  use ExUnit.Case, async: true

  import Subcal.CalendarsFixtures, only: [fixture_ics: 1]

  alias Subcal.ICS
  alias Subcal.ICS.Event

  describe "real feeds" do
    test "parses the Apple-exported DJ feed" do
      {:ok, cal} = ICS.parse(fixture_ics("artee.ics"))

      assert cal.name == "Artee (DJ)"
      assert cal.description == "Gigs"
      assert cal.timezone == "America/Mexico_City"
      assert length(cal.events) == 4

      sunday = Enum.find(cal.events, &(&1.summary == "SundaySunday"))
      assert %Event{all_day: true, dtstart: ~D[2026-03-29], dtend: ~D[2026-03-30]} = sunday
      assert sunday.location == "Tabaqueros 16, Centro CDMX"
      assert sunday.description =~ "Lineup: Coco Maria, Dirty Channels"
      assert sunday.url == "https://www.instagram.com/sundaysundaymx/"
      assert sunday.status == "CONFIRMED"
      assert sunday.sequence == 1
    end

    test "parses the Google-exported magazine feed" do
      {:ok, cal} = ICS.parse(fixture_ics("panorama.ics"))

      assert cal.name == "Recomendaciones Panorama"
      assert cal.timezone == "America/Hermosillo"
      assert length(cal.events) == 137
      assert Enum.all?(cal.events, &(is_binary(&1.uid) and &1.uid != ""))
      assert Enum.all?(cal.events, &(&1.summary != ""))

      timed = Enum.find(cal.events, &(not &1.all_day))
      assert %DateTime{} = timed.dtstart
      assert DateTime.compare(timed.dtend, timed.dtstart) in [:gt, :eq]
    end
  end

  describe "value parsing" do
    test "handles folded lines, escapes and TZID date-times" do
      ics = """
      BEGIN:VCALENDAR
      VERSION:2.0
      BEGIN:VEVENT
      UID:abc
      DTSTART;TZID=America/Mexico_City:20260401T210000
      DTEND;TZID=America/Mexico_City:20260402T010000
      SUMMARY:Noche de\\, DJs\; parte 1
      DESCRIPTION:Línea uno\\nLínea dos que es muy larga y se dobla en la sig
       uiente línea
      END:VEVENT
      END:VCALENDAR
      """

      {:ok, %{events: [event]}} = ICS.parse(ics)

      assert event.summary == "Noche de, DJs; parte 1"

      assert event.description ==
               "Línea uno\nLínea dos que es muy larga y se dobla en la siguiente línea"

      assert event.all_day == false
      assert event.tzid == "America/Mexico_City"
      # 21:00 CDMX (UTC-6) == 03:00Z next day
      assert event.dtstart == ~U[2026-04-02 03:00:00Z]
      assert event.dtend == ~U[2026-04-02 07:00:00Z]
    end

    test "uses X-WR-TIMEZONE for floating times and DURATION for the end" do
      ics = """
      BEGIN:VCALENDAR
      X-WR-TIMEZONE:America/Hermosillo
      BEGIN:VEVENT
      UID:float
      DTSTART:20260110T200000
      DURATION:PT2H30M
      SUMMARY:Flotante
      END:VEVENT
      END:VCALENDAR
      """

      {:ok, %{events: [event]}} = ICS.parse(ics)
      # Hermosillo is UTC-7 all year.
      assert event.dtstart == ~U[2026-01-11 03:00:00Z]
      assert event.dtend == ~U[2026-01-11 05:30:00Z]
    end

    test "all-day events default to a one day duration and CRLF endings are fine" do
      ics =
        "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:x\r\nDTSTART;VALUE=DATE:20260501\r\nSUMMARY:Día\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"

      {:ok, %{events: [event]}} = ICS.parse(ics)
      assert event.all_day
      assert event.dtstart == ~D[2026-05-01]
      assert event.dtend == ~D[2026-05-02]
    end

    test "skips events without UID or DTSTART instead of failing" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:sin uid
      DTSTART;VALUE=DATE:20260501
      END:VEVENT
      BEGIN:VEVENT
      UID:ok
      DTSTART;VALUE=DATE:20260501
      SUMMARY:bien
      END:VEVENT
      BEGIN:VEVENT
      UID:no-start
      SUMMARY:sin fecha
      END:VEVENT
      END:VCALENDAR
      """

      {:ok, %{events: events}} = ICS.parse(ics)
      assert Enum.map(events, & &1.uid) == ["ok"]
    end

    test "returns an error for non-calendar content" do
      assert {:error, :not_a_calendar} = ICS.parse("<html>nope</html>")
    end

    test "parses RRULE, EXDATE and RECURRENCE-ID" do
      ics = """
      BEGIN:VCALENDAR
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
      END:VCALENDAR
      """

      {:ok, %{events: [master, override]}} = ICS.parse(ics)
      assert master.rrule == %{"FREQ" => "WEEKLY", "COUNT" => "4"}
      assert master.exdates == [~D[2026-06-08]]
      assert override.recurrence_id == "20260615"
      assert Event.override?(override)
    end
  end

  describe "parse_duration/1" do
    test "supports weeks, days and time parts" do
      assert {:ok, 604_800} = ICS.Parser.parse_duration("P1W")
      assert {:ok, 90_000} = ICS.Parser.parse_duration("P1DT1H")
      assert {:ok, -900} = ICS.Parser.parse_duration("-PT15M")
      assert :error = ICS.Parser.parse_duration("nope")
    end
  end
end
