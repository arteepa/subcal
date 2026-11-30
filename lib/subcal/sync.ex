defmodule Subcal.Sync do
  @moduledoc """
  Background synchronisation of ICS sources into the database.

  The web layer never fetches a remote feed during a request: the `Scheduler`
  decides when a source is due, the `Worker` fetches, parses and stores it,
  and the `Fetcher` talks HTTP. Use `sync_source_now/1` to trigger a run on
  demand (for example right after a source is added).
  """

  alias Subcal.Calendars.Source
  alias Subcal.Sync.Worker

  @doc """
  Runs a sync for the source in a supervised task and returns immediately.

  With `config :subcal, Subcal.Sync, inline: true` (tests) or when the task
  supervisor is not running (scripts) the sync runs in the caller instead.
  """
  def sync_source_now(%Source{id: id}), do: sync_source_now(id)

  def sync_source_now(source_id) when is_integer(source_id) do
    inline? = Application.get_env(:subcal, __MODULE__, [])[:inline] == true

    case Process.whereis(Subcal.Sync.TaskSupervisor) do
      pid when is_pid(pid) and not inline? ->
        {:ok, _pid} = Task.Supervisor.start_child(pid, fn -> Worker.sync_source(source_id) end)
        :ok

      _ ->
        Worker.sync_source(source_id)
        :ok
    end
  end

  @doc "Synchronises every due source, with bounded concurrency. Returns the number of sources processed."
  def sync_due_sources(opts \\ []) do
    max_concurrency = Keyword.get(opts, :max_concurrency, 4)
    sources = Subcal.Calendars.sources_due_for_sync()

    sources
    |> Task.async_stream(&Worker.sync_source(&1.id),
      max_concurrency: max_concurrency,
      timeout: :infinity,
      ordered: false
    )
    |> Stream.run()

    length(sources)
  end
end
