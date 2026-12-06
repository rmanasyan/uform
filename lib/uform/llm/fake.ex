defmodule Uform.LLM.Fake do
  @moduledoc """
  An offline adapter that answers from hand-written API bodies in
  `priv/llm_fixtures` (one `<kind>.json` per request kind). It is the default
  in tests and in dev without a key. A missing fixture is `:unavailable`.
  Real answers recorded by `mix uform.llm.record` live in `recorded/` and are
  checked by `Uform.Coach.SamplesTest`, not served.
  """

  @behaviour Uform.LLM

  alias Uform.LLM.{Error, Request, Response}

  @doc "Path of the fixture for `kind` inside `dir`."
  @spec fixture_path(Request.kind(), Path.t()) :: Path.t()
  def fixture_path(kind, dir \\ default_dir()), do: "#{dir}/#{kind}.json"

  # sobelow_skip ["Traversal.FileModule"]
  # The kind comes from Request.kinds/0, never from user input.
  @impl true
  @spec complete(Request.t(), keyword()) :: {:ok, Response.t()} | {:error, Error.t()}
  def complete(%Request{kind: kind}, opts \\ []) do
    path = fixture_path(kind, Keyword.get(opts, :fixtures_dir, default_dir()))

    with {:ok, raw} <- File.read(path),
         {:ok, %{} = body} <- Jason.decode(raw) do
      Response.from_api(body)
    else
      _ -> {:error, Error.new(:unavailable, detail: {:no_fixture, kind})}
    end
  end

  defp default_dir, do: Application.app_dir(:uform, "priv/llm_fixtures")
end
