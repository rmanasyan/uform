defmodule Uform.Tooling.GitHooksTest do
  @moduledoc """
  Exercises the repo's git hooks (`.githooks/`) and `scripts/decisions.sh`
  inside throwaway git repositories, so the decision-trailer rules from the
  work log stay enforced.
  """
  use ExUnit.Case, async: true

  @project_root File.cwd!()
  # Built at runtime so this file never contains a key-shaped literal.
  @fake_key "sk-" <> "ant-" <> "api03-" <> String.duplicate("x", 24)

  setup do
    dir = Path.join(System.tmp_dir!(), "uform-hooks-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)

    git!(dir, ["init", "-q", "-b", "main"])
    git!(dir, ["config", "user.email", "test@example.com"])
    git!(dir, ["config", "user.name", "Hook Test"])
    File.cp_r!(Path.join(@project_root, ".githooks"), Path.join(dir, ".githooks"))
    File.cp_r!(Path.join(@project_root, "scripts"), Path.join(dir, "scripts"))

    write_worklog(dir, ["D1", "D2"])
    git!(dir, ["add", ".worklog/README.md"])

    %{dir: dir}
  end

  describe "commit-msg" do
    test "rejects trailer for unknown decision", %{dir: dir} do
      {out, status} = commit_msg(dir, "Add thing\n\nDecision: D9\n")
      assert status == 1
      assert out =~ "D9"
    end

    test "rejects decision trailer not on last lines", %{dir: dir} do
      msg = "Add thing\n\nDecision: D1\nCo-Authored-By: Someone <a@example.com>\n"
      assert {_out, 1} = commit_msg(dir, msg)
    end

    test "rejects malformed decision trailer", %{dir: dir} do
      assert {_out, 1} = commit_msg(dir, "Add thing\n\nDecision: d1\n")
    end

    test "accepts known decision after co-authored-by", %{dir: dir} do
      msg = "Add thing\n\nCo-Authored-By: Someone <a@example.com>\nDecision: D1\nDecision: D2\n"
      assert {_out, 0} = commit_msg(dir, msg)
    end

    test "accepts a commit without trailers", %{dir: dir} do
      assert {_out, 0} = commit_msg(dir, "Fix typo in README\n")
    end
  end

  describe "pre-commit" do
    test "pre-commit rejects staged anthropic key", %{dir: dir} do
      File.write!(Path.join(dir, "notes.txt"), "token=#{@fake_key}\n")
      git!(dir, ["add", "notes.txt"])
      {out, status} = run_hook(dir, "pre-commit")
      assert status == 1
      assert out =~ "API key"
    end

    test "pre-commit rejects staged env file", %{dir: dir} do
      File.write!(Path.join(dir, ".env"), "FOO=bar\n")
      git!(dir, ["add", "-f", ".env"])
      assert {_out, 1} = run_hook(dir, "pre-commit")
    end

    test "pre-commit rejects 200-line worklog", %{dir: dir} do
      File.write!(Path.join(dir, ".worklog/README.md"), String.duplicate("line\n", 200))
      git!(dir, ["add", ".worklog/README.md"])
      {out, status} = run_hook(dir, "pre-commit")
      assert status == 1
      assert out =~ "200"
    end

    test "pre-commit accepts clean changes", %{dir: dir} do
      File.write!(Path.join(dir, "notes.txt"), "nothing secret\n")
      git!(dir, ["add", "notes.txt"])
      assert {_out, 0} = run_hook(dir, "pre-commit")
    end
  end

  describe "scripts/decisions.sh" do
    test "lists tagged commits and fills the Commits line", %{dir: dir} do
      git!(dir, ["commit", "-q", "-m", "First\n\nDecision: D1"])
      {sha, 0} = System.cmd("git", ["rev-parse", "--short", "HEAD"], cd: dir)
      sha = String.trim(sha)

      {out, 0} =
        System.cmd("sh", ["scripts/decisions.sh", "--write"], cd: dir, stderr_to_stdout: true)

      assert out =~ "D1: #{sha}"
      assert out =~ "D2: NONE"
      assert File.read!(Path.join(dir, ".worklog/README.md")) =~ "- **Commits:** `#{sha}`"
    end
  end

  defp commit_msg(dir, message) do
    msg_file = Path.join(dir, "COMMIT_MSG")
    File.write!(msg_file, message)
    run_hook(dir, "commit-msg", [msg_file])
  end

  defp run_hook(dir, hook, args \\ []) do
    System.cmd("sh", [Path.join(".githooks", hook) | args], cd: dir, stderr_to_stdout: true)
  end

  defp write_worklog(dir, ids) do
    blocks =
      Enum.map_join(ids, "\n", fn id ->
        "### #{id}. Title of #{id}\n\n- **When:** day 2\n- **Commits:** filled in later\n"
      end)

    File.mkdir_p!(Path.join(dir, ".worklog"))
    File.write!(Path.join(dir, ".worklog/README.md"), "# Work log\n\n## Decisions\n\n" <> blocks)
  end

  defp git!(dir, args) do
    {_out, 0} = System.cmd("git", args, cd: dir, stderr_to_stdout: true)
    :ok
  end
end
