defmodule Uform.Coach.DocLinks do
  @moduledoc """
  The allow-list for links the coach may show: `https` with an exact host from
  `hosts/0`. Anything else the model writes is dropped. Pure.
  """

  @hosts ~w(
    hexdocs.pm elixir-lang.org www.phoenixframework.org www.postgresql.org
    docs.docker.com developer.mozilla.org react.dev nodejs.org
    docs.github.com git-scm.com www.typescriptlang.org doc.rust-lang.org
    docs.python.org kubernetes.io go.dev tailwindcss.com
    nextjs.org jestjs.io docs.djangoproject.com learn.microsoft.com
  )

  @doc "The hosts a doc link may point to."
  @spec hosts() :: [String.t()]
  def hosts, do: @hosts

  @doc "Whether `url` is an `https` link to an allowed host."
  @spec allowed?(term()) :: boolean()
  def allowed?(url) when is_binary(url) do
    case URI.parse(String.trim(url)) do
      %URI{scheme: "https", host: host, userinfo: nil} when is_binary(host) -> host in @hosts
      _ -> false
    end
  end

  def allowed?(_), do: false
end
