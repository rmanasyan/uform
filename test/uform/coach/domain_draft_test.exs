defmodule Uform.Coach.DomainDraftTest do
  use ExUnit.Case, async: true

  import Uform.DataCase, only: [errors_on: 1]

  alias Uform.Coach.DomainDraft
  alias Uform.LLMFixtures
  alias Uform.Skills.Pack

  @topic "underwater photography"

  defp skill(id, name, attrs \\ %{}) do
    Map.merge(
      %{
        "id" => id,
        "name" => name,
        "level" => 2,
        "hours" => 8,
        "requires" => [],
        "why" => "Because."
      },
      attrs
    )
  end

  defp json(skills, attrs \\ %{}) do
    Map.merge(
      %{"title" => "Underwater photography", "kind" => "project", "skills" => skills},
      attrs
    )
  end

  defp objects(%{"type" => "object"} = node),
    do: [node | node |> Map.values() |> Enum.flat_map(&objects/1)]

  defp objects(%{} = node), do: node |> Map.values() |> Enum.flat_map(&objects/1)
  defp objects(list) when is_list(list), do: Enum.flat_map(list, &objects/1)
  defp objects(_), do: []

  # The schema as it goes over the wire: properties are ordered objects there.
  defp wire(schema), do: schema |> Jason.encode!() |> Jason.decode!()

  describe "json_schema/0" do
    test "every object is closed and requires all its properties" do
      objects = DomainDraft.json_schema() |> wire() |> objects()
      assert length(objects) == 2

      for object <- objects do
        assert object["additionalProperties"] == false
        assert Enum.sort(object["required"]) == object["properties"] |> Map.keys() |> Enum.sort()
      end
    end

    test "asks for the map's title, kind and skills, and no field the facade reads as a catalog key" do
      schema = wire(DomainDraft.json_schema())
      skill = schema["properties"]["skills"]["items"]

      assert schema["required"] == ["title", "kind", "skills"]
      assert schema["properties"]["kind"]["enum"] == ["role", "project", "stack"]
      assert skill["required"] == ["id", "name", "level", "hours", "requires", "why"]
      assert skill["properties"]["level"] == %{"type" => "integer", "enum" => [1, 2, 3, 4]}

      assert skill["properties"]["requires"] == %{
               "type" => "array",
               "items" => %{"type" => "string"}
             }

      fields = Enum.flat_map(objects(schema), &Map.keys(&1["properties"]))
      refute "key" in fields
      refute "from" in fields
    end

    test "sets no length or number bounds, which the API refuses" do
      encoded = Jason.encode!(DomainDraft.json_schema())

      for bound <- ~w(minimum maximum minLength maxLength minItems maxItems) do
        refute encoded =~ ~s("#{bound}")
      end
    end
  end

  describe "parse/2" do
    test "the fixture is a valid pack of AI skills about the topic" do
      assert {:ok, %Pack{} = pack} =
               DomainDraft.parse(LLMFixtures.response(:draft_domain_pack).json, @topic)

      assert pack.topic == @topic
      assert pack.title == "Underwater photography"
      assert length(pack.skills) in 8..10
      assert Enum.all?(pack.skills, &(&1.origin == :ai))
      assert Enum.any?(pack.skills, &(Pack.key(&1) == "u-buoyancy-control"))
      assert Pack.changeset(pack, %{}).valid?
    end

    test "keeps the first fifteen of seventeen skills" do
      skills = for i <- 1..17, do: skill("s#{i}", "Skill #{i}")

      assert {:ok, pack} = DomainDraft.parse(json(skills), @topic)
      assert Enum.map(pack.skills, & &1.id) == for(i <- 1..15, do: "s#{i}")
    end

    test "a requirement on a skill past the fifteenth is dropped" do
      skills = for(i <- 1..15, do: skill("s#{i}", "Skill #{i}")) ++ [skill("late", "Late")]
      skills = List.update_at(skills, 0, &Map.put(&1, "requires", ["late"]))

      assert {:ok, %Pack{skills: [%{requires: []} | _]}} = DomainDraft.parse(json(skills), @topic)
    end

    test "a skill that requires itself loses that requirement" do
      skills = [skill("a", "Fins"), skill("b", "Masks", %{"requires" => ["b", "a"]})]

      assert {:ok, %Pack{skills: [%{requires: []}, %{requires: ["a"]}]}} =
               DomainDraft.parse(json(skills), @topic)
    end

    test "a requirement no skill holds is dropped" do
      skills = [skill("a", "Fins"), skill("b", "Masks", %{"requires" => ["zzz", "a", "a"]})]

      assert {:ok, %Pack{skills: [_, %{requires: ["a"]}]}} =
               DomainDraft.parse(json(skills), @topic)
    end

    test "hours are clamped into the level's range" do
      skills = [
        skill("a", "Fins", %{"level" => 2, "hours" => 400}),
        skill("b", "Masks", %{"level" => 3, "hours" => 0}),
        skill("c", "Strobes", %{"level" => 1, "hours" => 2.6})
      ]

      assert {:ok, pack} = DomainDraft.parse(json(skills), @topic)
      assert Enum.map(pack.skills, & &1.hours) == [16, 9, 3]
    end

    test "levels are clamped to 1..4" do
      skills = [
        skill("a", "Fins", %{"level" => 7, "hours" => 400}),
        skill("b", "Masks", %{"level" => 0, "hours" => 400})
      ]

      assert {:ok, pack} = DomainDraft.parse(json(skills), @topic)
      assert Enum.map(pack.skills, &{&1.level, &1.hours}) == [{4, 112}, {1, 3}]
    end

    test "ids are slugged, a repeated or blank id gets a fresh one, and requires follow the slugs" do
      skills = [
        skill("Buoyancy Control", "Buoyancy control"),
        skill("buoyancy_control", "Trim"),
        skill("??", "Fins"),
        skill("macro", "Macro", %{"requires" => ["Buoyancy Control", "buoyancy-control"]})
      ]

      assert {:ok, pack} = DomainDraft.parse(json(skills), @topic)

      assert Enum.map(pack.skills, & &1.id) ==
               ["buoyancy-control", "row-1", "row-2", "macro"]

      assert List.last(pack.skills).requires == ["buoyancy-control"]
    end

    test "a two-skill loop is an error naming both" do
      skills = [
        skill("a", "Fins", %{"requires" => ["b"]}),
        skill("b", "Masks", %{"requires" => ["a"]})
      ]

      assert {:error, %Ecto.Changeset{} = changeset} = DomainDraft.parse(json(skills), @topic)

      assert errors_on(changeset) == %{
               skills: [
                 "These skills build on each other in a loop: Fins, Masks. Remove one of them."
               ]
             }
    end

    test "of two skills of one name the first is kept, and requirements on the other go" do
      skills = [
        skill("a", "Strobe lighting"),
        skill("b", "strobe lighting!"),
        skill("c", "Wide-angle composition", %{"requires" => ["b"]}),
        skill("d", "Macro", %{"requires" => ["b", "a"]})
      ]

      assert {:ok, pack} = DomainDraft.parse(json(skills), @topic)

      assert Enum.map(pack.skills, &{&1.id, &1.name}) ==
               [{"a", "Strobe lighting"}, {"c", "Wide-angle composition"}, {"d", "Macro"}]

      assert Enum.map(pack.skills, & &1.requires) == [[], [], ["a"]]
    end

    test "two long names that are alike once cut to 60 characters keep only the first" do
      long = "Colour correction and white balance in post-processing software for"

      skills = [skill("a", long <> " reefs"), skill("b", long <> " wrecks")]

      assert {:ok, %Pack{skills: [%{id: "a"}]}} = DomainDraft.parse(json(skills), @topic)
    end

    test "duplicates go before the fifteen are counted" do
      skills = [skill("dup", "Skill 1") | for(i <- 1..15, do: skill("s#{i}", "Skill #{i}"))]

      assert {:ok, pack} = DomainDraft.parse(json(skills), @topic)
      assert Enum.map(pack.skills, & &1.id) == ["dup" | for(i <- 2..15, do: "s#{i}")]
    end

    test "no skills is an error" do
      assert {:error, changeset} = DomainDraft.parse(json([]), @topic)
      assert errors_on(changeset) == %{skills: ["Add at least one skill."]}
    end

    test "a blank title falls back to the topic, and a long one is cut to 120 characters" do
      assert {:ok, %Pack{title: @topic}} =
               DomainDraft.parse(json([skill("a", "Fins")], %{"title" => "  "}), @topic)

      long = String.duplicate("word ", 40)

      assert {:ok, %Pack{title: title}} =
               DomainDraft.parse(json([skill("a", "Fins")], %{"title" => long}), @topic)

      assert String.length(title) <= 120
      assert String.starts_with?(title, "word word")
    end

    test "a long name is cut to the pack's 60 characters" do
      name = "Colour correction and white balance in post-processing software"

      assert {:ok, %Pack{skills: [%{name: cut}]}} =
               DomainDraft.parse(json([skill("a", name)]), @topic)

      assert String.length(cut) <= 60
      assert String.starts_with?(cut, "Colour correction and white balance")
    end

    test "the kind is read, and a missing or unknown one is project" do
      assert {:ok, %Pack{kind: :role}} =
               DomainDraft.parse(json([skill("a", "Fins")], %{"kind" => "role"}), @topic)

      without = Map.delete(json([skill("a", "Fins")]), "kind")
      assert {:ok, %Pack{kind: :project}} = DomainDraft.parse(without, @topic)

      assert {:ok, %Pack{kind: :project}} =
               DomainDraft.parse(json([skill("a", "Fins")], %{"kind" => "hobby"}), @topic)
    end

    test "an answer that isn't an object is an error" do
      assert {:error, %Ecto.Changeset{valid?: false}} = DomainDraft.parse([], @topic)
    end
  end
end
