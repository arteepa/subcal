defmodule Subcal.Sync.Worker do
  @moduledoc """
  Synchronises a single source end to end: fetch → parse → expand → store,
  then records the outcome (and the next run time) on the source row.

  Failures never delete previously synced events: the page keeps serving the
  last known good data, which is the whole point of having our own cache.
  """

  require Logger

  alias Subcal.Calendars
  alias Subcal.Calendars.Source
  alias Subcal.ICS
  alias Subcal.Repo

  @max_backoff_minutes 24 * 60

  @spec sync_source(integer | Source.t()) ::
          {:ok, :synced | :not_modified} | {:error, String.t()} | :skip
  def sync_source(source_id) when is_integer(source_id) do
    case Calendars.get_source(source_id) do
      nil -> :skip
      %Source{} = source -> sync_source(source)
    end
  end

  def sync_source(%Source{enabled: false}), do: :skip

  def sync_source(%Source{} = source) do
    source = Repo.preload(source, :calendar)
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    result =
      with {:ok, fetched} <- Subcal.Sync.Fetcher.fetch(source),
           {:ok, outcome} <- store(source, fetched, now) do
        {:ok, outcome}
      end

    case result do
      {:ok, :not_modified} ->
        record_success(source, now, %{})
        {:ok, :not_modified}

      {:ok, {:synced, meta}} ->
        record_success(source, now, meta)
        {:ok, :synced}

      {:error, reason} ->
        record_failure(source, now, reason)
        Logger.warning("sync failed for source #{source.id} (#{source.url}): #{reason}")
        {:error, reason}
    end
  end

  defp store(_source, :not_modified, _now), do: {:ok, :not_modified}

  defp store(%Source{calendar: calendar} = source, %{body: body} = fetched, now) do
    case ICS.parse(body, default_timezone: calendar.timezone) do
      {:ok, parsed} ->
        {from, until} = Calendars.expansion_window(now)
        occurrences = ICS.expand(parsed.events, from, until)

        case Calendars.replace_source_events(source, occurrences, calendar.timezone) do
          {:ok, count} ->
            {:ok,
             {:synced,
              %{
                etag: fetched.etag,
                last_modified: fetched.last_modified,
                event_count: count,
                name: source.name || parsed.name
              }}}

          {:error, reason} ->
            {:error, "no se pudieron guardar los eventos (#{inspect(reason)})"}
        end

      {:error, reason} ->
        {:error, "no se pudo leer el ICS (#{inspect(reason)})"}
    end
  end

  defp record_success(source, now, meta) do
    attrs =
      Map.merge(meta, %{
        last_synced_at: now,
        last_success_at: now,
        last_error: nil,
        failure_count: 0,
        next_sync_at: DateTime.add(now, source.sync_interval_minutes * 60, :second)
      })

    Calendars.record_sync_result(source, attrs)
  end

  defp record_failure(source, now, reason) do
    failures = source.failure_count + 1

    backoff =
      min(source.sync_interval_minutes * Integer.pow(2, min(failures, 10)), @max_backoff_minutes)

    Calendars.record_sync_result(source, %{
      last_synced_at: now,
      last_error: String.slice(to_string(reason), 0, 1000),
      failure_count: failures,
      next_sync_at: DateTime.add(now, backoff * 60, :second)
    })
  end
end
