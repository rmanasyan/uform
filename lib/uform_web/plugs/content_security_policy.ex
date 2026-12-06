defmodule UformWeb.Plugs.ContentSecurityPolicy do
  @moduledoc """
  Sets a strict Content-Security-Policy with a fresh nonce per request.

  The nonce is assigned as `:csp_nonce`, so any inline script we allow opts
  in explicitly with `nonce={@csp_nonce}`. Today only LiveDashboard has one;
  the root layout has none since the app went light only (D9). Everything
  else must be served from our origin. Inline `style` attributes stay
  allowed for computed widths (progress bars).
  """
  @behaviour Plug

  import Plug.Conn

  @nonce_bytes 18

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    nonce = @nonce_bytes |> :crypto.strong_rand_bytes() |> Base.encode64(padding: false)

    conn
    |> assign(:csp_nonce, nonce)
    |> put_resp_header("content-security-policy", policy(nonce))
  end

  @spec policy(String.t()) :: String.t()
  defp policy(nonce) do
    Enum.join(
      [
        "default-src 'self'",
        "script-src 'self' 'nonce-#{nonce}'",
        "style-src 'self' 'unsafe-inline'",
        "img-src 'self' data: blob:",
        "font-src 'self' data:",
        "connect-src 'self'",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'self'"
      ],
      "; "
    )
  end
end
