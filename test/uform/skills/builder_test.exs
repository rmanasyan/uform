defmodule Uform.Skills.BuilderTest do
  use ExUnit.Case, async: true

  alias Uform.Skills.Builder

  @source Path.expand("../../../priv/catalog/dev", __DIR__)

  # Copies the real data into a tmp dir, then replaces one file with `contents`.
  defp fixture(tmp_dir, file, contents) do
    File.cp_r!(@source, tmp_dir)
    File.write!(Path.join(tmp_dir, file), contents)
    tmp_dir
  end

  @tag :tmp_dir
  test "builds the real data files", %{tmp_dir: tmp_dir} do
    File.cp_r!(@source, tmp_dir)
    assert %{skills: skills} = Builder.build(tmp_dir)
    assert map_size(skills) == 110
  end

  @tag :tmp_dir
  test "rejects an unknown prerequisite key", %{tmp_dir: tmp_dir} do
    dir = fixture(tmp_dir, "prerequisites.exs", ~s|[{"css", "htmx-nope", 1}]|)
    assert_raise ArgumentError, ~r/unknown skill key "htmx-nope"/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a prerequisite level out of range", %{tmp_dir: tmp_dir} do
    dir = fixture(tmp_dir, "prerequisites.exs", ~s|[{"css", "html", 5}]|)
    assert_raise ArgumentError, ~r/"css" -> "html".*level 5/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a prerequisite self-edge", %{tmp_dir: tmp_dir} do
    dir = fixture(tmp_dir, "prerequisites.exs", ~s|[{"css", "css", 1}]|)
    assert_raise ArgumentError, ~r/"css".*cannot require itself/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects an affinity factor out of range", %{tmp_dir: tmp_dir} do
    dir = fixture(tmp_dir, "affinities.exs", ~s|[{"css", "html", 0.9, "too big"}]|)
    assert_raise ArgumentError, ~r/"css" -> "html".*0\.9/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a duplicate skill key", %{tmp_dir: tmp_dir} do
    dir =
      fixture(
        tmp_dir,
        "extensions.exs",
        ~s|[%{key: "css", name: "CSS again", category: nil, complexity: 1.0}]|
      )

    assert_raise ArgumentError, ~r/duplicate skill keys.*"css"/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a goal target level out of range", %{tmp_dir: tmp_dir} do
    dir =
      fixture(
        tmp_dir,
        "goals.exs",
        ~s|[%{key: "g", kind: :role, title: "G", targets: [{"css", 0, :core}]}]|
      )

    assert_raise ArgumentError, ~r/goal "g" target "css".*level 0/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a bad goal kind and importance", %{tmp_dir: tmp_dir} do
    dir =
      fixture(tmp_dir, "goals.exs", ~s|[%{key: "g", kind: :hobby, title: "G", targets: []}]|)

    assert_raise ArgumentError, ~r/kind :hobby/, fn -> Builder.build(dir) end

    File.write!(
      Path.join(dir, "goals.exs"),
      ~s|[%{key: "g", kind: :role, title: "G", targets: [{"css", 1, :nice}]}]|
    )

    assert_raise ArgumentError, ~r/importance :nice/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects bad complexity data", %{tmp_dir: tmp_dir} do
    dir = fixture(tmp_dir, "complexity.exs", ~s|%{"nope" => 1.0}|)

    assert_raise ArgumentError, ~r/unknown skill key "nope" in complexity/, fn ->
      Builder.build(dir)
    end

    File.write!(Path.join(dir, "complexity.exs"), ~s|%{"css" => 2.5}|)
    assert_raise ArgumentError, ~r/2\.5.*"css"/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects an extension missing a field", %{tmp_dir: tmp_dir} do
    dir = fixture(tmp_dir, "extensions.exs", ~s|[%{key: "zig", name: "Zig"}]|)
    assert_raise ArgumentError, ~r/missing required field :category/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a goal target that is not a {key, level, importance} tuple", %{tmp_dir: tmp_dir} do
    dir =
      fixture(
        tmp_dir,
        "goals.exs",
        ~s|[%{key: "g", kind: :role, title: "G", targets: [{"css", 3, :core}, {"html", 2}]}]|
      )

    assert_raise ArgumentError, ~r/goal "g".*\{"html", 2\}/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a malformed kit entry", %{tmp_dir: tmp_dir} do
    kit = @source |> Path.join("skills.json") |> File.read!() |> Jason.decode!()
    dir = fixture(tmp_dir, "skills.json", Jason.encode!(kit ++ [%{"id" => 999}]))

    assert_raise ArgumentError, ~r/kit entry.*999.*skills\.json/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects a kit entry with an unknown parent", %{tmp_dir: tmp_dir} do
    kit = @source |> Path.join("skills.json") |> File.read!() |> Jason.decode!()
    orphan = %{"id" => 999, "name" => "Orphan", "parent_id" => 12_345}
    dir = fixture(tmp_dir, "skills.json", Jason.encode!(kit ++ [orphan]))

    assert_raise ArgumentError, ~r/"Orphan".*parent_id 12345/, fn -> Builder.build(dir) end
  end

  @tag :tmp_dir
  test "rejects malformed prerequisite, affinity and goal entries", %{tmp_dir: tmp_dir} do
    dir = fixture(tmp_dir, "prerequisites.exs", ~s|[{"css", "html"}]|)
    assert_raise ArgumentError, ~r/prerequisite \{"css", "html"\}/, fn -> Builder.build(dir) end

    File.cp!(Path.join(@source, "prerequisites.exs"), Path.join(dir, "prerequisites.exs"))
    File.write!(Path.join(dir, "affinities.exs"), ~s|[{"css", "html", 0.3}]|)
    assert_raise ArgumentError, ~r/affinity \{"css", "html", 0\.3\}/, fn -> Builder.build(dir) end

    File.cp!(Path.join(@source, "affinities.exs"), Path.join(dir, "affinities.exs"))
    File.write!(Path.join(dir, "goals.exs"), ~s|[%{key: "g", title: "G"}]|)
    assert_raise ArgumentError, ~r/goal %\{.*key: "g"/, fn -> Builder.build(dir) end
  end
end
