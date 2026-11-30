defmodule Subcal.Calendars do
  @moduledoc """
  Calendars, their ICS sources and the events shown on each public page.

  Every function that mutates data takes the caller's `%Scope{}` first and
  only operates on calendars owned by that user. Read functions used by the
  public page and feed take the calendar directly.
  """

  import Ecto.Query, warn: false

  alias Subcal.Accounts.Scope
  alias Subcal.Calendars.{Agenda, Calendar, Event, Source}
  alias Subcal.Repo

  # How far back/forward sources are expanded on each sync (configurable so
  # tests can use real, older fixtures).
  @default_past_days 30
  @default_future_days 548

  defp past_days,
    do: Application.get_env(:subcal, __MODULE__, [])[:expand_past_days] || @default_past_days

  defp future_days,
    do: Application.get_env(:subcal, __MODULE__, [])[:expand_future_days] || @default_future_days

  ## PubSub

  @doc "Subscribes the caller to sync notifications for a calendar."
  def subscribe(%Calendar{id: id}), do: Phoenix.PubSub.subscribe(Subcal.PubSub, topic(id))

  @doc "Notifies subscribers that a calendar's events or sources changed."
  def broadcast_changed(calendar_id, reason \\ :updated) do
    Phoenix.PubSub.broadcast(
      Subcal.PubSub,
      topic(calendar_id),
      {:calendar_changed, calendar_id, reason}
    )
  end

  defp topic(calendar_id), do: "calendar:#{calendar_id}"

  ## Calendars

  def list_calendars(%Scope{user: user}) do
    Calendar
    |> where(user_id: ^user.id)
    |> order_by(asc: :name)
    |> preload(:sources)
    |> Repo.all()
  end

  def get_calendar!(%Scope{user: user}, id) do
    Calendar
    |> where(user_id: ^user.id, id: ^id)
    |> preload(:sources)
    |> Repo.one!()
  end

  @doc "Public lookup by slug; nil when it does not exist."
  def get_calendar_by_slug(slug) when is_binary(slug) do
    Calendar
    |> where(slug: ^String.downcase(slug))
    |> preload(:sources)
    |> Repo.one()
  end

  def create_calendar(%Scope{user: user}, attrs) do
    %Calendar{user_id: user.id}
    |> Calendar.changeset(attrs)
    |> Repo.insert()
  end

  def update_calendar(%Scope{} = scope, %Calendar{} = calendar, attrs) do
    authorize!(scope, calendar)

    calendar
    |> Calendar.changeset(attrs)
    |> Repo.update()
    |> tap(fn
      {:ok, cal} -> broadcast_changed(cal.id, :calendar)
      _ -> :ok
    end)
  end

  def delete_calendar(%Scope{} = scope, %Calendar{} = calendar) do
    authorize!(scope, calendar)
    Repo.delete(calendar)
  end

  def change_calendar(%Calendar{} = calendar, attrs \\ %{}),
    do: Calendar.changeset(calendar, attrs)

  ## Sources

  def list_sources(%Calendar{id: id}) do
    Source |> where(calendar_id: ^id) |> order_by(asc: :inserted_at) |> Repo.all()
  end

  def get_source!(%Scope{} = scope, %Calendar{} = calendar, id) do
    authorize!(scope, calendar)
    Repo.get_by!(Source, id: id, calendar_id: calendar.id)
  end

  def get_source(id), do: Repo.get(Source, id)

  @doc """
  Adds an ICS source to a calendar. The first sync is kicked off right away
  (asynchronously) so the page fills in within seconds.
  """
  def create_source(%Scope{} = scope, %Calendar{} = calendar, attrs) do
    authorize!(scope, calendar)

    %Source{calendar_id: calendar.id}
    |> Source.changeset(attrs)
    |> Repo.insert()
    |> tap(fn
      {:ok, source} ->
        broadcast_changed(calendar.id, :sources)
        Subcal.Sync.sync_source_now(source)

      _ ->
        :ok
    end)
  end

  def update_source(%Scope{} = scope, %Source{} = source, attrs) do
    authorize_source!(scope, source)

    source
    |> Source.changeset(attrs)
    |> Repo.update()
    |> tap(fn
      {:ok, s} -> broadcast_changed(s.calendar_id, :sources)
      _ -> :ok
    end)
  end

  def delete_source(%Scope{} = scope, %Source{} = source) do
    authorize_source!(scope, source)

    source
    |> Repo.delete()
    |> tap(fn
      {:ok, s} -> broadcast_changed(s.calendar_id, :sources)
      _ -> :ok
    end)
  end

  def change_source(%Source{} = source, attrs \\ %{}), do: Source.changeset(source, attrs)

  ## Events (reading)

  @doc """
  Upcoming events for the public page: everything that has not finished
  before local midnight today, oldest first. Hidden events are excluded unless
  `include_hidden: true`.
  """
  def list_upcoming_events(%Calendar{} = calendar, opts \\ []) do
    now = Keyword.get(opts, :now, DateTime.utc_now())
    from = Agenda.start_of_today(calendar.timezone, now)
    limit = Keyword.get(opts, :limit, 500)

    Event
    |> where(calendar_id: ^calendar.id)
    |> where([e], e.ends_at > ^from)
    |> maybe_exclude_hidden(Keyword.get(opts, :include_hidden, false))
    |> order_by(asc: :starts_at, asc: :title)
    |> limit(^limit)
    |> Repo.all()
  end

  @doc "Upcoming events grouped by local day. See `Subcal.Calendars.Agenda`."
  def upcoming_agenda(%Calendar{} = calendar, opts \\ []) do
    calendar
    |> list_upcoming_events(opts)
    |> Agenda.group_by_day(calendar.timezone)
  end

  @doc "Events included in the public feed: visible, from 30 days ago onwards."
  def list_feed_events(%Calendar{} = calendar, now \\ DateTime.utc_now()) do
    from = DateTime.add(now, -past_days(), :day)

    Event
    |> where(calendar_id: ^calendar.id, hidden: false)
    |> where([e], e.ends_at > ^from)
    |> order_by(asc: :starts_at)
    |> Repo.all()
  end

  def get_event!(%Scope{} = scope, %Calendar{} = calendar, id) do
    authorize!(scope, calendar)
    Repo.get_by!(Event, id: id, calendar_id: calendar.id)
  end

  defp maybe_exclude_hidden(query, true), do: query
  defp maybe_exclude_hidden(query, false), do: where(query, hidden: false)

  ## Events (manual + curation)

  def create_event(%Scope{} = scope, %Calendar{} = calendar, attrs) do
    authorize!(scope, calendar)

    %Event{calendar_id: calendar.id}
    |> Event.manual_changeset(attrs, calendar.timezone)
    |> Repo.insert()
    |> tap(&broadcast_result(&1, :events))
  end

  @doc "Edits a manual event. Synced events can only be hidden/shown."
  def update_event(
        %Scope{} = scope,
        %Calendar{} = calendar,
        %Event{source_id: nil} = event,
        attrs
      ) do
    authorize!(scope, calendar)

    event
    |> Event.manual_changeset(attrs, calendar.timezone)
    |> Repo.update()
    |> tap(&broadcast_result(&1, :events))
  end

  def delete_event(%Scope{} = scope, %Calendar{} = calendar, %Event{source_id: nil} = event) do
    authorize!(scope, calendar)
    event |> Repo.delete() |> tap(&broadcast_result(&1, :events))
  end

  @doc "Curation: hides or shows an event (from any source) without deleting it."
  def set_event_hidden(%Scope{} = scope, %Calendar{} = calendar, %Event{} = event, hidden)
      when is_boolean(hidden) do
    authorize!(scope, calendar)

    event
    |> Ecto.Changeset.change(hidden: hidden)
    |> Repo.update()
    |> tap(&broadcast_result(&1, :events))
  end

  def change_event(%Calendar{} = calendar, %Event{} = event, attrs \\ %{}) do
    event
    |> Event.load_form_fields(calendar.timezone)
    |> Event.manual_changeset(attrs, calendar.timezone)
  end

  defp broadcast_result({:ok, %Event{calendar_id: id}}, reason), do: broadcast_changed(id, reason)
  defp broadcast_result(_, _), do: :ok

  ## Sync support (called by Subcal.Sync, not by the web layer)

  @doc "Enabled sources whose next sync is due (or never ran), oldest first."
  def sources_due_for_sync(now \\ DateTime.utc_now(), limit \\ 20) do
    Source
    |> where(enabled: true)
    |> where([s], is_nil(s.next_sync_at) or s.next_sync_at <= ^now)
    |> order_by(asc_nulls_first: :next_sync_at)
    |> limit(^limit)
    |> Repo.all()
  end

  @doc "The window recurring events are expanded into on each sync."
  def expansion_window(now \\ DateTime.utc_now()) do
    {DateTime.add(now, -past_days(), :day), DateTime.add(now, future_days(), :day)}
  end

  @doc """
  Replaces a source's events with the freshly parsed list, in one transaction.

  Existing rows are upserted by `(source_id, uid, recurrence_id)` so manual
  curation (`hidden`) survives a sync; rows that no longer appear in the feed
  are deleted. Returns `{:ok, count}`.
  """
  def replace_source_events(%Source{} = source, ics_events, timezone) when is_list(ics_events) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    rows =
      ics_events
      |> Enum.map(&ics_to_row(&1, source, timezone, now))
      |> Enum.uniq_by(&{&1.uid, &1.recurrence_id})

    # Composite key as a single string so we can `NOT IN` it (unit separator
    # can't appear in a UID).
    keys = Enum.map(rows, &"#{&1.uid}\x1F#{&1.recurrence_id}")

    Repo.transaction(fn ->
      rows
      |> Enum.chunk_every(500)
      |> Enum.each(fn chunk ->
        Repo.insert_all(Event, chunk,
          on_conflict:
            {:replace,
             [
               :title,
               :description,
               :location,
               :url,
               :status,
               :all_day,
               :starts_at,
               :ends_at,
               :start_date,
               :end_date,
               :sequence,
               :source_last_modified,
               :updated_at
             ]},
          conflict_target:
            {:unsafe_fragment, "(source_id, uid, recurrence_id) WHERE source_id IS NOT NULL"}
        )
      end)

      Event
      |> where(source_id: ^source.id)
      |> where([e], fragment("? || chr(31) || ?", e.uid, e.recurrence_id) not in ^keys)
      |> Repo.delete_all()

      length(rows)
    end)
  end

  defp ics_to_row(%Subcal.ICS.Event{} = ev, %Source{} = source, timezone, now) do
    %{
      calendar_id: source.calendar_id,
      source_id: source.id,
      uid: String.slice(ev.uid, 0, 255),
      recurrence_id: ev.recurrence_id,
      title: String.slice(ev.summary, 0, 255),
      description: ev.description,
      location: ev.location && String.slice(ev.location, 0, 255),
      url: ev.url,
      status: ev.status,
      all_day: ev.all_day,
      starts_at: Subcal.ICS.Event.starts_at(ev, timezone) |> DateTime.truncate(:second),
      ends_at: Subcal.ICS.Event.ends_at(ev, timezone) |> DateTime.truncate(:second),
      start_date: if(ev.all_day, do: ev.dtstart),
      end_date: if(ev.all_day, do: ev.dtend),
      sequence: ev.sequence,
      source_last_modified: ev.last_modified && DateTime.truncate(ev.last_modified, :second),
      inserted_at: now,
      updated_at: now
    }
  end

  @doc "Records a sync outcome on the source."
  def record_sync_result(%Source{} = source, attrs) do
    source
    |> Source.sync_changeset(attrs)
    |> Repo.update()
    |> tap(fn
      {:ok, s} -> broadcast_changed(s.calendar_id, :synced)
      _ -> :ok
    end)
  end

  ## Authorization

  defp authorize!(%Scope{user: %{id: user_id}}, %Calendar{user_id: user_id}), do: :ok
  defp authorize!(_scope, _calendar), do: raise(Ecto.NoResultsError, queryable: Calendar)

  defp authorize_source!(scope, %Source{calendar_id: calendar_id}) do
    calendar = Repo.get!(Calendar, calendar_id)
    authorize!(scope, calendar)
  end
end
