defmodule UformWeb.Router do
  use UformWeb, :router

  import UformWeb.UserAuth

  # CSP is set per request, with a script nonce, by UformWeb.Plugs.ContentSecurityPolicy.
  # sobelow_skip ["Config.CSP"]
  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {UformWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
    plug UformWeb.Plugs.ContentSecurityPolicy
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", UformWeb do
    pipe_through :browser

    get "/", PageController, :home
    post "/demo", DemoController, :create
  end

  # Other scopes may use custom stacks.
  # scope "/api", UformWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:uform, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard",
        metrics: UformWeb.Telemetry,
        csp_nonce_assign_key: :csp_nonce,
        additional_pages: [llm: UformWeb.LLMDashboardPage]

      forward "/mailbox", Plug.Swoosh.MailboxPreview
      get "/sign-in", UformWeb.Dev.SignInController, :show

      live_session :styleguide, on_mount: [{UformWeb.UserAuth, :mount_current_scope}] do
        live "/styleguide", UformWeb.Dev.StyleguideLive
      end
    end
  end

  ## Authentication routes

  scope "/", UformWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [
        {UformWeb.UserAuth, :require_authenticated},
        UformWeb.LocalDate,
        UformWeb.ChaosHook
      ] do
      live "/today", TodayLive, :index
      live "/path", PathLive, :index
      live "/gaps", GapsLive, :index
      live "/progress", ProgressLive, :index
      live "/profile", ProfileLive, :edit
      live "/domain", DomainLive, :index
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    post "/users/update-password", UserSessionController, :update_password
    get "/path/export.ics", ExportController, :calendar
    get "/path/export.md", ExportController, :markdown
  end

  scope "/", UformWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{UformWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
