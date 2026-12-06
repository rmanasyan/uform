defmodule Uform.LLMFixtures do
  @moduledoc """
  Test helpers for the coach: the hand-written API bodies in `priv/llm_fixtures`
  as `Uform.LLM.Response` structs, errors, and `script_llm/2` to script the
  `Uform.LLM.Mock` per request kind.
  """

  alias Uform.LLM.{Error, Fake, Mock, Request, Response}

  @doc "The response `Uform.LLM.Fake` would serve for `kind`, read from `priv/llm_fixtures/<kind>.json`."
  @spec response(Request.kind()) :: Response.t()
  def response(kind) do
    {:ok, response} =
      kind
      |> Fake.fixture_path()
      |> File.read!()
      |> Jason.decode!()
      |> Response.from_api()

    response
  end

  @doc """
  The `:transfer_notes` response with the answer's top-level fields replaced
  by `changes` (string keys), for a test that needs to tell two answers apart.
  """
  @spec notes_response(%{optional(String.t()) => term()}) :: Response.t()
  def notes_response(changes) do
    body = :transfer_notes |> Fake.fixture_path() |> File.read!() |> Jason.decode!()
    [block | rest] = body["content"]
    text = block["text"] |> Jason.decode!() |> Map.merge(changes) |> Jason.encode!()

    {:ok, response} = Response.from_api(%{body | "content" => [%{block | "text" => text} | rest]})
    response
  end

  @doc "`{:error, %Uform.LLM.Error{}}` for `reason`, as an adapter returns it."
  @spec error(Error.reason()) :: {:error, Error.t()}
  def error(reason), do: {:error, Error.new(reason)}

  @doc """
  Installs ONE `Mox.stub/3` for `Uform.LLM.Mock.complete/1`. Each call sends
  `{:llm_call, kind, pid}` to `test_pid`, then runs the function scripted for
  its kind in `scripts` (`%{kind => fun(request)}`), or falls back to
  `Uform.LLM.Fake` for any other kind.

  Use it in ConnCase and LiveView tests, and count calls by asserting on the
  messages. Never count with `Mox.expect/3` there: an expect replaces the
  default stub, and extra calls would vanish into `:unavailable`.
  """
  @spec script_llm(pid(), %{optional(Request.kind()) => (Request.t() -> term())}) :: :ok
  def script_llm(test_pid, scripts \\ %{}) do
    Mox.stub(Mock, :complete, fn %Request{kind: kind} = request ->
      send(test_pid, {:llm_call, kind, self()})

      case scripts do
        %{^kind => fun} -> fun.(request)
        _ -> Fake.complete(request)
      end
    end)
  end
end
