defmodule Subcal.Calendars.Calendar do
  @moduledoc """
  A public, shareable calendar page. Aggregates events from `sources` and
  manual `events` and is served at `/:slug` with its own feed.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @slug_format ~r/^[a-z0-9](?:[a-z0-9-]{1,38}[a-z0-9])?$/
  @reserved_slugs ~w(dashboard users dev api assets images fonts favicon.ico robots.txt feed admin login logout settings new edit)

  schema "calendars" do
    field :slug, :string
    field :name, :string
    field :description, :string
    field :timezone, :string, default: "America/Mexico_City"
    field :color, :string, default: "#e86b24"

    belongs_to :user, Subcal.Accounts.User
    has_many :sources, Subcal.Calendars.Source
    has_many :events, Subcal.Calendars.Event

    timestamps(type: :utc_datetime)
  end

  def changeset(calendar, attrs) do
    calendar
    |> cast(attrs, [:slug, :name, :description, :timezone, :color])
    |> update_change(:slug, &normalize_slug/1)
    |> update_change(:name, &String.trim/1)
    |> validate_required([:slug, :name, :timezone])
    |> validate_length(:name, min: 2, max: 80)
    |> validate_length(:description, max: 500)
    |> validate_format(:slug, @slug_format,
      message: "usa solo minúsculas, números y guiones (3 a 40 caracteres)"
    )
    |> validate_exclusion(:slug, @reserved_slugs, message: "ese nombre está reservado")
    |> validate_timezone()
    |> validate_format(:color, ~r/^#[0-9a-fA-F]{6}$/,
      message: "debe ser un color hex como #e86b24"
    )
    |> unique_constraint(:slug, message: "ya existe un calendario con ese link")
  end

  def reserved_slugs, do: @reserved_slugs

  defp normalize_slug(nil), do: nil
  defp normalize_slug(slug), do: slug |> String.trim() |> String.downcase()

  defp validate_timezone(changeset) do
    validate_change(changeset, :timezone, fn :timezone, tz ->
      if Tzdata.zone_exists?(tz), do: [], else: [timezone: "zona horaria desconocida"]
    end)
  end
end
