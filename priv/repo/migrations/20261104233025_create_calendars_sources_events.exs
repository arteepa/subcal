defmodule Subcal.Repo.Migrations.CreateCalendarsSourcesEvents do
  use Ecto.Migration

  def change do
    create table(:calendars) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :slug, :string, null: false
      add :name, :string, null: false
      add :description, :text
      add :timezone, :string, null: false, default: "America/Mexico_City"
      add :color, :string, null: false, default: "#e86b24"

      timestamps(type: :utc_datetime)
    end

    create unique_index(:calendars, [:slug])
    create index(:calendars, [:user_id])

    create table(:sources) do
      add :calendar_id, references(:calendars, on_delete: :delete_all), null: false
      add :name, :string
      add :url, :text, null: false
      add :enabled, :boolean, null: false, default: true
      add :sync_interval_minutes, :integer, null: false, default: 30

      # Sync bookkeeping
      add :etag, :string
      add :last_modified, :string
      add :last_synced_at, :utc_datetime
      add :last_success_at, :utc_datetime
      add :last_error, :text
      add :failure_count, :integer, null: false, default: 0
      add :next_sync_at, :utc_datetime
      add :event_count, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:sources, [:calendar_id, :url])
    create index(:sources, [:next_sync_at], where: "enabled = true")

    create table(:events) do
      add :calendar_id, references(:calendars, on_delete: :delete_all), null: false
      add :source_id, references(:sources, on_delete: :delete_all)
      add :uid, :string, null: false
      add :recurrence_id, :string, null: false, default: ""

      add :title, :string, null: false
      add :description, :text
      add :location, :string
      add :url, :text
      add :status, :string

      add :all_day, :boolean, null: false, default: false
      add :starts_at, :utc_datetime, null: false
      add :ends_at, :utc_datetime, null: false
      add :start_date, :date
      add :end_date, :date

      add :sequence, :integer, null: false, default: 0
      add :hidden, :boolean, null: false, default: false
      add :source_last_modified, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index(:events, [:calendar_id, :starts_at])
    create index(:events, [:source_id])

    create unique_index(:events, [:source_id, :uid, :recurrence_id],
             where: "source_id IS NOT NULL",
             name: :events_source_uid_recurrence_index
           )
  end
end
