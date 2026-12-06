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
  @planted_email "someone" <> "@corp.io"
  # Isolate the throwaway repos from the developer's global git config and env.
  # The leak check matches the owner's name as whole words, so it gets one that
  # can't collide with ordinary words (the repos' "Hook Test" would flag "test").
  @git_env [
    {"GIT_CONFIG_GLOBAL", "/dev/null"},
    {"GIT_CONFIG_NOSYSTEM", "1"},
    {"GIT_DIR", nil},
    {"GIT_INDEX_FILE", nil},
    {"GIT_WORK_TREE", nil},
    {"LEAK_CHECK_NAME", "Zqxv Wyrmholt"}
  ]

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

    test "accepts trailers in a verbose commit message with a scissors diff", %{dir: dir} do
      msg = """
      Add thing

      Decision: D1
      # Please enter the commit message for your changes.
      # ------------------------ >8 ------------------------
      # Do not modify or remove the line above.
      diff --git a/notes.txt b/notes.txt
      +hello
      """

      assert {_out, 0} = commit_msg(dir, msg)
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

    test "pre-commit rejects staged agent logs that fail the leak check", %{dir: dir} do
      File.mkdir_p!(Path.join(dir, "agent-logs/claude-code"))

      File.write!(
        Path.join(dir, "agent-logs/claude-code/s.jsonl"),
        ~s({"type":"user","message":{"content":"mail #{@planted_email}"}}\n)
      )

      git!(dir, ["add", "agent-logs"])
      {out, status} = run_hook(dir, "pre-commit")
      assert status == 1
      assert out =~ "agent-logs/claude-code/s.jsonl:1: email"
      refute out =~ @planted_email
    end

    test "pre-commit rejects agent logs with unstaged changes", %{dir: dir} do
      File.mkdir_p!(Path.join(dir, "agent-logs/claude-code"))
      log = Path.join(dir, "agent-logs/claude-code/s.jsonl")
      File.write!(log, ~s({"type":"user","message":{"content":"clean"}}\n))
      git!(dir, ["add", "agent-logs"])
      File.write!(log, ~s({"type":"user","message":{"content":"edited after staging"}}\n))

      {out, status} = run_hook(dir, "pre-commit")
      assert status == 1
      assert out =~ "agent-logs/ has unstaged changes; git add agent-logs"
    end

    test "pre-commit accepts clean changes", %{dir: dir} do
      File.write!(Path.join(dir, "notes.txt"), "nothing secret\n")
      git!(dir, ["add", "notes.txt"])
      assert {_out, 0} = run_hook(dir, "pre-commit")
    end

    test "pre-commit format-checks staged Elixir files with spaces in their names", %{dir: dir} do
      File.mkdir_p!(Path.join(dir, "lib"))
      File.write!(Path.join(dir, "lib/my file.ex"), "defmodule MyFile do\nend\n")
      git!(dir, ["add", "lib/my file.ex"])
      assert {_out, 0} = run_hook(dir, "pre-commit")
    end
  end

  describe "scripts/decisions.sh" do
    test "lists tagged commits and fills the Commits line", %{dir: dir} do
      git!(dir, ["commit", "-q", "--no-verify", "-m", "First\n\nDecision: D1"])
      {sha, 0} = cmd(dir, "git", ["rev-parse", "--short", "HEAD"])
      sha = String.trim(sha)

      {out, 0} = cmd(dir, "sh", ["scripts/decisions.sh", "--write"])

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
    cmd(dir, "sh", [Path.join(".githooks", hook) | args])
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
    {_out, 0} = cmd(dir, "git", args)
    :ok
  end

  defp cmd(dir, executable, args) do
    System.cmd(executable, args, cd: dir, env: @git_env, stderr_to_stdout: true)
  end
end
