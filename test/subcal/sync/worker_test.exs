defmodule Subcal.Sync.WorkerTest do
  use Subcal.DataCase, async: true

  @moduletag :capture_log

  import Subcal.AccountsFixtures
  import Subcal.CalendarsFixtures

  alias Subcal.Calendars
  alias Subcal.Calendars.Source
  alias Subcal.Sync.Worker

  setup do
    scope = user_scope_fixture()
    calendar = calendar_fixture(scope)
    %{scope: scope, calendar: calendar, source: source_fixture(calendar)}
  end

  test "a successful sync stores events and schedules the next run", %{
    calendar: calendar,
    source: source
  } do
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      conn
      |> Plug.Conn.put_resp_header("etag", "\"v1\"")
      |> Req.Test.text(fixture_ics("artee.ics"))
    end)

    Calendars.subscribe(calendar)
    assert {:ok, :synced} = Worker.sync_source(source.id)
    assert_receive {:calendar_changed, _, :synced}

    source = Repo.reload!(source)
    assert source.event_count == 4
    assert source.etag == "\"v1\""
    assert source.failure_count == 0
    assert source.last_error == nil
    assert DateTime.compare(source.next_sync_at, DateTime.utc_now()) == :gt
    assert Source.status(source) == :ok

    events = Repo.all(Ecto.assoc(source, :events))
    assert length(events) == 4
    assert Enum.all?(events, &(&1.calendar_id == calendar.id))
  end

  test "a 304 keeps everything and only bumps timestamps", %{source: source} do
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      Req.Test.text(conn, fixture_ics("artee.ics"))
    end)

    assert {:ok, :synced} = Worker.sync_source(source.id)

    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      assert Plug.Conn.get_req_header(conn, "if-none-match") == []
      Plug.Conn.send_resp(conn, 304, "")
    end)

    assert {:ok, :not_modified} = Worker.sync_source(source.id)
    assert Repo.reload!(source).event_count == 4
    assert length(Repo.all(Ecto.assoc(source, :events))) == 4
  end

  test "re-syncing upserts by uid, deletes vanished events and keeps curation", %{
    scope: scope,
    calendar: calendar,
    source: source
  } do
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      Req.Test.text(conn, fixture_ics("artee.ics"))
    end)

    assert {:ok, :synced} = Worker.sync_source(source.id)

    sunday = Repo.get_by!(Calendars.Event, uid: "CD093A0B-A063-4A7A-882E-9B99565A82AA")
    {:ok, _} = Calendars.set_event_hidden(scope, calendar, sunday, true)

    smaller = """
    BEGIN:VCALENDAR
    BEGIN:VEVENT
    UID:CD093A0B-A063-4A7A-882E-9B99565A82AA
    DTSTART;VALUE=DATE:20260329
    SUMMARY:SundaySunday (nuevo título)
    END:VEVENT
    END:VCALENDAR
    """

    Req.Test.stub(Subcal.Sync.Fetcher, fn conn -> Req.Test.text(conn, smaller) end)
    assert {:ok, :synced} = Worker.sync_source(source.id)

    [only] = Repo.all(Ecto.assoc(source, :events))
    assert only.id == sunday.id
    assert only.title == "SundaySunday (nuevo título)"
    assert only.hidden == true
  end

  test "failures keep old events and back off exponentially", %{source: source} do
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      Req.Test.text(conn, fixture_ics("artee.ics"))
    end)

    assert {:ok, :synced} = Worker.sync_source(source.id)

    Req.Test.stub(Subcal.Sync.Fetcher, fn conn -> Plug.Conn.send_resp(conn, 500, "boom") end)
    assert {:error, reason} = Worker.sync_source(source.id)
    assert reason =~ "HTTP 500"

    failed = Repo.reload!(source)
    assert failed.failure_count == 1
    assert failed.last_error =~ "HTTP 500"
    assert Source.status(failed) == :error
    assert length(Repo.all(Ecto.assoc(source, :events))) == 4

    first_delay = DateTime.diff(failed.next_sync_at, failed.last_synced_at, :minute)
    assert first_delay == source.sync_interval_minutes * 2

    assert {:error, _} = Worker.sync_source(source.id)
    failed2 = Repo.reload!(source)

    assert DateTime.diff(failed2.next_sync_at, failed2.last_synced_at, :minute) ==
             source.sync_interval_minutes * 4
  end

  test "non-ICS responses and transport errors are reported in Spanish", %{source: source} do
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn -> Req.Test.html(conn, "<html>login</html>") end)
    assert {:error, "la respuesta no es un calendario ICS"} = Worker.sync_source(source.id)

    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      Req.Test.transport_error(conn, :econnrefused)
    end)

    assert {:error, reason} = Worker.sync_source(source.id)
    assert reason =~ "no se pudo conectar"
  end

  test "disabled sources are skipped and due sources are picked up", %{
    calendar: calendar,
    source: source
  } do
    Req.Test.stub(Subcal.Sync.Fetcher, fn conn ->
      Req.Test.text(conn, fixture_ics("artee.ics"))
    end)

    disabled = source_fixture(calendar, %{enabled: false})

    assert :skip = Worker.sync_source(disabled.id)
    due_ids = Calendars.sources_due_for_sync() |> Enum.map(& &1.id)
    assert source.id in due_ids
    refute disabled.id in due_ids

    assert {:ok, :synced} = Worker.sync_source(source.id)
    refute source.id in (Calendars.sources_due_for_sync() |> Enum.map(& &1.id))
  end
end
