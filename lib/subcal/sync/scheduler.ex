defmodule Subcal.Sync.Scheduler do
  @moduledoc """
  Periodically syncs the sources that are due.

  Ticks every `:tick_ms` (default one minute) and hands the due sources to
  `Subcal.Sync.sync_due_sources/1`. A tick that is still running when the next
  one fires is skipped, so a slow upstream cannot pile up work.

  Disabled with `config :subcal, Subcal.Sync.Scheduler, enabled: false` or
  `SYNC_DISABLED=true` in production.
  """

  use GenServer
  require Logger

  @default_tick_ms 60_000

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Runs a tick immediately (used by tests and the dashboard)."
  def tick(server \\ __MODULE__), do: GenServer.cast(server, :tick)

  @impl true
  def init(opts) do
    config = Application.get_env(:subcal, __MODULE__, [])
    tick_ms = Keyword.get(opts, :tick_ms, Keyword.get(config, :tick_ms, @default_tick_ms))

    max_concurrency =
      Keyword.get(opts, :max_concurrency, Keyword.get(config, :max_concurrency, 4))

    state = %{tick_ms: tick_ms, max_concurrency: max_concurrency, running: nil}
    # First tick shortly after boot so a fresh deploy warms the cache quickly.
    Process.send_after(self(), :tick, Keyword.get(opts, :initial_delay_ms, 5_000))
    {:ok, state}
  end

  @impl true
  def handle_cast(:tick, state), do: {:noreply, run_tick(state)}

  @impl true
  def handle_info(:tick, state) do
    Process.send_after(self(), :tick, state.tick_ms)
    {:noreply, run_tick(state)}
  end

  def handle_info({ref, count}, %{running: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    if count > 0, do: Logger.info("sync tick processed #{count} source(s)")
    {:noreply, %{state | running: nil}}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{running: %Task{ref: ref}} = state) do
    Logger.error("sync tick crashed: #{inspect(reason)}")
    {:noreply, %{state | running: nil}}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp run_tick(%{running: %Task{}} = state), do: state

  defp run_tick(state) do
    max = state.max_concurrency

    task =
      Task.Supervisor.async_nolink(Subcal.Sync.TaskSupervisor, fn ->
        Subcal.Sync.sync_due_sources(max_concurrency: max)
      end)

    %{state | running: task}
  end
end
