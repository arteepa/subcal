defmodule SubcalWeb.Router do
  use SubcalWeb, :router

  import SubcalWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {SubcalWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  # The ICS feed is fetched by calendar apps, not browsers: no session, no CSRF.
  pipeline :feed do
    plug :accepts, ["ics", "html", "text"]
  end

  scope "/", SubcalWeb do
    pipe_through :browser

    get "/", PageController, :home
  end

  scope "/", SubcalWeb do
    pipe_through :feed

    get "/:slug/feed.ics", FeedController, :show
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:subcal, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: SubcalWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authenticated area: account settings and the calendar dashboard.

  scope "/", SubcalWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{SubcalWeb.UserAuth, :require_authenticated}] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email

      live "/dashboard", DashboardLive.Index, :index
      live "/dashboard/calendars/new", DashboardLive.CalendarForm, :new
      live "/dashboard/calendars/:id", DashboardLive.CalendarShow, :show
      live "/dashboard/calendars/:id/edit", DashboardLive.CalendarForm, :edit
      live "/dashboard/calendars/:id/events/new", DashboardLive.EventForm, :new
      live "/dashboard/calendars/:id/events/:event_id/edit", DashboardLive.EventForm, :edit
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  ## Public area (works with or without a session). The public calendar page
  ## is the catch-all, so it must stay last.

  scope "/", SubcalWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{SubcalWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new

      live "/:slug", CalendarLive.Show, :show
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
