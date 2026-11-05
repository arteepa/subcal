defmodule Subcal.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        SubcalWeb.Telemetry,
        Subcal.Repo,
        {DNSCluster, query: Application.get_env(:subcal, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Subcal.PubSub},
        {Task.Supervisor, name: Subcal.Sync.TaskSupervisor},
        # Start to serve requests, typically the last entry
        SubcalWeb.Endpoint
      ] ++ scheduler_children()

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Subcal.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp scheduler_children do
    config = Application.get_env(:subcal, Subcal.Sync.Scheduler, [])

    if Keyword.get(config, :enabled, true) do
      [{Subcal.Sync.Scheduler, []}]
    else
      []
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    SubcalWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
