defmodule Uform.Coach.TransferNotes do
  @moduledoc """
  The coach's notes for one path step: what carries over from skills the
  learner knows, what differs, pitfalls, an advisory shorten/skip suggestion,
  a 20-minute micro-task and doc links.

  `parse/2` validates the decoded JSON and clamps what can be clamped (list
  lengths, string lengths, the adjustment's percentage, links off the
  allow-list); it rejects what can't be trusted (a `from` outside the known
  skills, a blank micro-task, an unknown action). The adjustment is advisory:
  nothing here changes an estimate.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Coach.DocLinks

  @actions [:keep, :shorten, :skip]
  @max_text 280
  @max_pct 30
  @caps %{carries_over: 4, differs: 4, pitfalls: 3, doc_links: 3}

  @primary_key false
  embedded_schema do
    embeds_many :carries_over, CarriesOver, primary_key: false do
      field :from, :string
      field :note, :string
    end

    field :differs, {:array, :string}, default: []
    field :pitfalls, {:array, :string}, default: []

    embeds_one :adjust, Adjust, primary_key: false do
      field :action, Ecto.Enum, values: [:keep, :shorten, :skip]
      field :pct, :integer, default: 0
      field :reason, :string
    end

    field :micro_task, :string

    embeds_many :doc_links, DocLink, primary_key: false do
      field :title, :string
      field :url, :string
    end
  end

  @type t :: %__MODULE__{
          carries_over: [map()],
          differs: [String.t()],
          pitfalls: [String.t()],
          adjust: map(),
          micro_task: String.t(),
          doc_links: [map()]
        }

  @doc """
  The JSON schema the model's answer must fit. `from` is one of `known_keys`
  or `"experience"`.
  """
  @spec json_schema([String.t()]) :: map()
  def json_schema(known_keys) when is_list(known_keys) do
    strings = %{"type" => "array", "items" => %{"type" => "string"}}

    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ~w(carries_over differs pitfalls adjust micro_task doc_links),
      "properties" => %{
        "carries_over" => %{
          "type" => "array",
          "items" =>
            object(%{
              "from" => %{"type" => "string", "enum" => known_keys ++ ["experience"]},
              "note" => %{"type" => "string"}
            })
        },
        "differs" => strings,
        "pitfalls" => strings,
        "adjust" =>
          object(%{
            "action" => %{"type" => "string", "enum" => Enum.map(@actions, &Atom.to_string/1)},
            "pct" => %{"type" => "integer"},
            "reason" => %{"type" => "string"}
          }),
        "micro_task" => %{"type" => "string"},
        "doc_links" => %{
          "type" => "array",
          "items" => object(%{"title" => %{"type" => "string"}, "url" => %{"type" => "string"}})
        }
      }
    }
  end

  defp object(properties) do
    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => Map.keys(properties),
      "properties" => properties
    }
  end

  @doc "Clamps and validates the decoded answer. `known_keys` are the skills `from` may name."
  @spec parse(term(), [String.t()]) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def parse(%{} = json, known_keys) do
    allowed = ["experience" | known_keys]

    %__MODULE__{}
    |> cast(clamp(json), [:differs, :pitfalls, :micro_task])
    |> validate_required([:micro_task])
    |> cast_embed(:carries_over, with: &carries_changeset(&1, &2, allowed))
    |> cast_embed(:adjust, required: true, with: &adjust_changeset/2)
    |> cast_embed(:doc_links, with: &link_changeset/2)
    |> apply_action(:validate)
  end

  def parse(_other, _known_keys) do
    {:error, %__MODULE__{} |> change() |> add_error(:base, "is not an object")}
  end

  @doc "A JSON-safe map with string keys, for storing in `path_steps.coach`."
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = notes) do
    %{
      "carries_over" => Enum.map(notes.carries_over, &%{"from" => &1.from, "note" => &1.note}),
      "differs" => notes.differs,
      "pitfalls" => notes.pitfalls,
      "adjust" => %{
        "action" => Atom.to_string(notes.adjust.action),
        "pct" => notes.adjust.pct,
        "reason" => notes.adjust.reason
      },
      "micro_task" => notes.micro_task,
      "doc_links" => Enum.map(notes.doc_links, &%{"title" => &1.title, "url" => &1.url})
    }
  end

  @doc """
  Rebuilds notes from a stored map, unchecked. A stored map was valid when it
  was saved; missing keys fall back to empty values.
  """
  @spec load(map()) :: t()
  def load(%{} = map) do
    adjust = map["adjust"] || %{}

    %__MODULE__{
      carries_over:
        for(
          c <- list(map["carries_over"]),
          do: struct!(__MODULE__.CarriesOver, from: c["from"], note: c["note"])
        ),
      differs: list(map["differs"]),
      pitfalls: list(map["pitfalls"]),
      adjust: %__MODULE__.Adjust{
        action: action(adjust["action"]),
        pct: adjust["pct"] || 0,
        reason: adjust["reason"]
      },
      micro_task: map["micro_task"],
      doc_links:
        for(
          l <- list(map["doc_links"]),
          do: struct!(__MODULE__.DocLink, title: l["title"], url: l["url"])
        )
    }
  end

  defp list(value) when is_list(value), do: value
  defp list(_), do: []

  defp action(value) when is_binary(value) do
    Enum.find(@actions, :keep, &(Atom.to_string(&1) == value))
  end

  defp action(_), do: :keep

  defp carries_changeset(item, params, allowed) do
    item
    |> cast(params, [:from, :note])
    |> validate_required([:from, :note])
    |> validate_inclusion(:from, allowed)
  end

  defp adjust_changeset(adjust, params) do
    adjust
    |> cast(params, [:action, :pct, :reason])
    |> validate_required([:action])
  end

  defp link_changeset(link, params) do
    link
    |> cast(params, [:title, :url])
    |> validate_required([:title, :url])
  end

  defp clamp(json) do
    %{
      "carries_over" =>
        json["carries_over"]
        |> maps()
        |> Enum.map(&Map.put(&1, "note", text(&1["note"])))
        |> Enum.take(@caps.carries_over),
      "differs" => strings(json["differs"], @caps.differs),
      "pitfalls" => strings(json["pitfalls"], @caps.pitfalls),
      "adjust" => adjust(json["adjust"]),
      "micro_task" => text(json["micro_task"]),
      "doc_links" =>
        json["doc_links"]
        |> maps()
        |> Enum.filter(&DocLinks.allowed?(&1["url"]))
        |> Enum.map(&%{"title" => text(&1["title"]), "url" => String.trim(&1["url"])})
        |> Enum.take(@caps.doc_links)
    }
  end

  defp adjust(%{} = adjust) do
    action = adjust["action"]

    pct =
      case {action, adjust["pct"]} do
        {"shorten", pct} when is_integer(pct) -> pct |> max(0) |> min(@max_pct)
        _ -> 0
      end

    %{"action" => action, "pct" => pct, "reason" => text(adjust["reason"])}
  end

  defp adjust(_), do: nil

  defp maps(list) when is_list(list), do: Enum.filter(list, &is_map/1)
  defp maps(_), do: []

  defp strings(list, max) when is_list(list) do
    list |> Enum.map(&text/1) |> Enum.reject(&(&1 == "")) |> Enum.take(max)
  end

  defp strings(_, _), do: []

  defp text(value) when is_binary(value) do
    value |> String.trim() |> String.slice(0, @max_text) |> String.trim_trailing()
  end

  defp text(_), do: ""
end
