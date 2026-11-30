defmodule Subcal.Calendars.Source do
  @moduledoc """
  A remote ICS feed that is synchronised into a calendar in the background.
  Sync bookkeeping (etag, failures, next run) lives here so the scheduler can
  decide what to fetch without any extra state.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "sources" do
    field :name, :string
    field :url, :string
    field :enabled, :boolean, default: true
    field :sync_interval_minutes, :integer, default: 30

    field :etag, :string
    field :last_modified, :string
    field :last_synced_at, :utc_datetime
    field :last_success_at, :utc_datetime
    field :last_error, :string
    field :failure_count, :integer, default: 0
    field :next_sync_at, :utc_datetime
    field :event_count, :integer, default: 0

    belongs_to :calendar, Subcal.Calendars.Calendar
    has_many :events, Subcal.Calendars.Event

    timestamps(type: :utc_datetime)
  end

  def changeset(source, attrs) do
    source
    |> cast(attrs, [:name, :url, :enabled, :sync_interval_minutes])
    |> update_change(:url, &normalize_url/1)
    |> update_change(:name, &trim_or_nil/1)
    |> validate_required([:url])
    |> validate_length(:name, max: 80)
    |> validate_url()
    |> validate_number(:sync_interval_minutes,
      greater_than_or_equal_to: 5,
      less_than_or_equal_to: 1440
    )
    |> unique_constraint([:calendar_id, :url], message: "esa fuente ya está en este calendario")
  end

  @doc "Changeset used by the sync worker to record the outcome of a run."
  def sync_changeset(source, attrs) do
    cast(source, attrs, [
      :etag,
      :last_modified,
      :last_synced_at,
      :last_success_at,
      :last_error,
      :failure_count,
      :next_sync_at,
      :event_count,
      :name
    ])
  end

  @doc "Human readable state used in the dashboard."
  def status(%__MODULE__{enabled: false}), do: :disabled
  def status(%__MODULE__{last_synced_at: nil}), do: :pending
  def status(%__MODULE__{last_error: nil}), do: :ok
  def status(%__MODULE__{}), do: :error

  @doc "webcal:// links are what calendar apps hand out; fetch them over https."
  def normalize_url(nil), do: nil

  def normalize_url(url) do
    url = String.trim(url)

    cond do
      String.starts_with?(url, "webcal://") ->
        "https://" <> String.replace_prefix(url, "webcal://", "")

      String.starts_with?(url, "webcals://") ->
        "https://" <> String.replace_prefix(url, "webcals://", "")

      true ->
        url
    end
  end

  defp validate_url(changeset) do
    validate_change(changeset, :url, fn :url, url ->
      case URI.new(url) do
        {:ok, %URI{scheme: scheme, host: host}}
        when scheme in ["http", "https"] and is_binary(host) and host != "" ->
          []

        _ ->
          [url: "debe ser un link http(s):// o webcal://"]
      end
    end)
  end

  defp trim_or_nil(nil), do: nil

  defp trim_or_nil(str) do
    case String.trim(str) do
      "" -> nil
      s -> s
    end
  end
end
