defmodule Uform.Coach.Schema do
  @moduledoc """
  Building blocks for the coach's JSON schemas.

  The model fills an object's properties in the order the schema sends them,
  and an Elixir map of a few keys sorts them, so `object/1` takes its fields
  as an ordered list: the thing first, then what describes it (a question
  before what a good answer covers, a skill before its level). `required`
  is built from the same list, so the two can't drift.
  """

  @doc """
  A closed object schema whose `fields` (`{name, schema}`, in order) are all
  required and go out in that order. Properties are a `Jason.OrderedObject`,
  which supports `Access` (`object["properties"]["name"]`) but not the `Map`
  functions.
  """
  @spec object([{String.t(), map()}]) :: map()
  def object(fields) when is_list(fields) do
    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => Enum.map(fields, &elem(&1, 0)),
      "properties" => Jason.OrderedObject.new(fields)
    }
  end
end
