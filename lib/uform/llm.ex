defmodule Uform.LLM do
  @moduledoc """
  The one door to a language model.

  This module is the behaviour every adapter implements (`Uform.LLM.Anthropic`,
  `Uform.LLM.Fake`). Requests and answers are plain structs, so callers never see
  an HTTP detail.
  """

  alias Uform.LLM.{Error, Request, Response}

  @doc "Runs one request and returns the decoded answer, or an error with a reason."
  @callback complete(Request.t()) :: {:ok, Response.t()} | {:error, Error.t()}
end
