defmodule Uform.Tooling.CheckLogsCleanTest do
  @moduledoc """
  Exercises `scripts/check_logs_clean.sh`, the leak check for the exported
  agent logs: one planted match per pattern, the redaction markers and kept
  placeholders, failing closed, the tracked files, and the repo itself.
  """
  use ExUnit.Case, async: true

  @project_root File.cwd!()
  @script Path.join(@project_root, "scripts/check_logs_clean.sh")

  # A fake owner, passed in through the environment.
  @env [
    {"HOME", "/Users/adaq"},
    {"LEAK_CHECK_HOME", "/Users/adaq"},
    {"LEAK_CHECK_NAME", "Ada Quill"},
    {"LEAK_CHECK_EMAIL", "4242424+adaq@users.noreply.github.com"},
    {"LEAK_CHECK_HOSTNAME", "Adas-MacBook-Pro"}
  ]
  @git_env [
    {"GIT_CONFIG_GLOBAL", "/dev/null"},
    {"GIT_CONFIG_NOSYSTEM", "1"},
    {"GIT_DIR", nil},
    {"GIT_INDEX_FILE", nil},
    {"GIT_WORK_TREE", nil}
  ]

  # One planted match per pattern: {pattern name, variant, JSONL line, the
  # secret part that must never be echoed}. Built at runtime so this file
  # never contains a key-shaped literal.
  text = &JSON.encode!(%{"type" => "text", "text" => &1})
  key = "sk-" <> "ant-" <> "api03-" <> String.duplicate("q", 24)
  token = "ghp_" <> String.duplicate("Ab3", 12)
  # A standard-base64 secret (as `mix phx.gen.secret` makes) from the first
  # seed whose `+` or `/` leaves a 16+ character mixed segment.
  mixed? = &(byte_size(&1) >= 16 and &1 =~ ~r/[A-Z]/ and &1 =~ ~r/[a-z]/ and &1 =~ ~r/\d/)

  base64 = fn hash ->
    Enum.find_value(1..100, fn seed ->
      secret = Base.encode64(:crypto.hash(hash, "uform-#{seed}"))
      segments = String.split(secret, ["+", "/"])
      if length(segments) > 1 and Enum.any?(segments, mixed?), do: secret
    end)
  end

  base64_44 = base64.(:sha256)
  base64_64 = base64.(:sha384)
  uuid = "7e2c41d0-" <> "1a2b-4c3d-8e9f-0a1b2c3d4e5f"
  png = "iVBORw0KGgo" <> "AAAANSUhEUgAAAAEAAAAB"
  jpeg = "/9j/4AAQ" <> "SkZJRgABAQ"
  signature = "c2ln" <> String.duplicate("Tm9wZQ", 3)

  @planted [
    {"anthropic-key", "a key", text.("use #{key} here"), key},
    {"youtube-channel", "a channel id", text.("see UC" <> String.duplicate("aB3", 7) <> "x now"),
     "UC" <> String.duplicate("aB3", 7) <> "x"},
    {"elevenlabs-key", "a key", text.("key sk_" <> String.duplicate("3f9a", 12)),
     "sk_" <> String.duplicate("3f9a", 12)},
    {"url-credentials", "a password in a URL",
     text.("psql postgres://uform:hunter2pw@db.internal/uform"), "hunter2pw"},
    {"secret-assignment", "an env value", text.("export SMTP_PASSWORD=smtpsecret77"),
     "smtpsecret77"},
    {"secret-assignment", "a quoted env value", text.(~s(export DB_PASSWORD="qsecret78")),
     "qsecret78"},
    {"secret-assignment", "a query parameter", text.("GET /v1?access_token=qptoken99&x=1"),
     "qptoken99"},
    {"secret-assignment", "a hyphenated parameter", text.("GET /v1?api-key=hyphenkey7"),
     "hyphenkey7"},
    {"secret-header", "an API key header", text.("curl -H 'x-api-key: hdrsecret1'"),
     "hdrsecret1"},
    {"secret-header", "a bearer token", text.("Authorization: Bearer hdrsecret2"), "hdrsecret2"},
    {"secret-header", "a YAML password", text.("db:\n  password: yamlsecret3"), "yamlsecret3"},
    {"secret-json-field", "JSON text", text.(JSON.encode!(%{"refreshToken" => "rtvalue01"})),
     "rtvalue01"},
    {"secret-json-field", "a real key", JSON.encode!(%{"databasePassword" => "dbvalue02"}),
     "dbvalue02"},
    {"secret-json-field", "an authorization field",
     text.(JSON.encode!(%{"Authorization" => "Bearer jsonauth99"})), "jsonauth99"},
    {"secret-json-field", "a header tuple",
     text.(~s(headers: [{"authorization", "Bearer tupleauth9"}])), "tupleauth9"},
    {"secret-json-field", "an Elixir map", text.(~s(%{"password" => "arrowpw55"})), "arrowpw55"},
    {"secret-json-field", "a Python dict", text.("{'password': 'pydictpw6'}"), "pydictpw6"},
    {"webhook-path", "a deploy hook",
     text.("curl https://deploy.example.net/api/deploy/Wh00deploy11"), "Wh00deploy11"},
    {"base64", "a 44-character secret", text.("secret #{base64_44} here"), base64_44},
    {"base64", "a 64-character secret", text.("secret #{base64_64} here"), base64_64},
    {"token", "a bearer token", text.("ci uses #{token}"), token},
    {"email", "an address", text.("write to someone@corp.io"), "someone@corp.io"},
    {"account-id", "a real key", JSON.encode!(%{"ownerAccountUuid" => uuid}), uuid},
    {"account-id", "JSON text", text.(JSON.encode!(%{"organizationUuid" => uuid})), uuid},
    {"github-id", "the id", text.("GitHub id 4242424"), "4242424"},
    {"home-path", "a path", text.("open /Users/adaq/notes.md"), "/Users/adaq"},
    {"home-path", "a project dir", text.("dir -Users-adaq-Code-uform"), "-Users-adaq-"},
    {"home-path", "a URL-encoded path", text.("?file=%2FUsers%2Fadaq%2Fnotes"),
     "%2FUsers%2Fadaq"},
    {"home-path", "a lower-case URL-encoded path", text.("?file=%2fusers%2fadaq%2fnotes"),
     "%2fusers%2fadaq"},
    {"hostname", "the machine", text.("ssh Adas-MacBook-Pro.local"), "Adas-MacBook-Pro"},
    {"owner-name", "a name part", text.("thanks, QUILL"), "QUILL"},
    {"username", "the user", text.("logged in as adaq"), "adaq"},
    {"image", "an image block",
     JSON.encode!(%{"type" => "image", "source" => %{"data" => "AAAA"}}), "AAAA"},
    {"image", "a document block",
     JSON.encode!(%{"type" => "document", "source" => %{"data" => "JVBE"}}), "JVBE"},
    {"image", "a data URI", text.("inline data:image/png;base64,AAAA"), "data:image/"},
    {"image", "PNG base64", text.(png), png},
    {"image", "JPEG base64", text.(jpeg), jpeg},
    {"signature", "a thinking signature",
     JSON.encode!(%{"type" => "thinking", "signature" => signature}), signature}
  ]

  setup do
    dir = Path.join(System.tmp_dir!(), "uform-leaks-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    %{dir: dir}
  end

  for {name, variant, line, secret} <- @planted do
    test "flags #{name} (#{variant}) without echoing it", %{dir: dir} do
      path = Path.join(dir, "planted.jsonl")
      File.write!(path, ~s({"type":"user","n":0}\n) <> unquote(line) <> "\n")

      {out, status} = check([path])

      assert status == 1
      assert out =~ "#{path}:2: #{unquote(name)}\n"
      refute out =~ unquote(secret)
      assert out =~ ~r/\A(.+:\d+: [a-z0-9-]+\n)+\z/
    end
  end

  test "accepts the redaction markers and what the export keeps", %{dir: dir} do
    path = Path.join(dir, "clean.jsonl")

    lines = [
      JSON.encode!(%{"type" => "text", "text" => "[image removed] [document removed]"}),
      JSON.encode!(%{"text" => "key sk-ant-[redacted], db postgres://[redacted]@db/uform"}),
      JSON.encode!(%{"text" => "voice key sk_[redacted]"}),
      JSON.encode!(%{"text" => "channel [channel-id], video [private]"}),
      JSON.encode!(%{"text" => "SMTP_PASSWORD=[redacted]\nKEY=$KEY TOKEN=<token> PASS= x"}),
      JSON.encode!(%{"text" => ~s(DB_PASSWORD="${DB_PASSWORD}" API_KEY="" ?token=&page=2)}),
      JSON.encode!(%{"text" => "x-api-key: [redacted]\nAuthorization: [redacted] $TOKEN"}),
      JSON.encode!(%{"text" => ~s(password: ""\ntoken: <token>\nsecret: ${{ secrets.X }})}),
      JSON.encode!(%{"text" => JSON.encode!(%{"refreshToken" => "[redacted]", "apiKey" => ""})}),
      JSON.encode!(%{"api_key" => "[redacted]", "ownerAccountUuid" => "[account-id]"}),
      JSON.encode!(%{"text" => "POST /api/deploy/[redacted] with [redacted-token]"}),
      JSON.encode!(%{"text" => "mail [email], noreply@anthropic.com or alex@example.com"}),
      JSON.encode!(%{"text" => "[name] on [hostname] in ~/Code/uform, -~-Code-uform, as user"}),
      JSON.encode!(%{
        "text" => ~s(%{"token" => "${TOKEN}", "secret" => "<secret>", "password" => ""})
      }),
      JSON.encode!(%{"text" => ~s([{"authorization", "[redacted]"}] {'password': '[redacted]'})}),
      JSON.encode!(%{"Authorization" => "[redacted]", "text" => "api-key=$API_KEY"}),
      JSON.encode!(%{"text" => "see docs/plans/2026-12-06-m6-polish.md and lib/uform/coach.ex"}),
      JSON.encode!(%{
        "text" =>
          "~/Code/uform/priv/repo/migrations/20261204120000_create_skills.exs and " <>
            "docs/plans/2026-12-06-session-cards.md"
      }),
      JSON.encode!(%{"id" => "toolu_01" <> String.duplicate("Xy7", 10)}),
      JSON.encode!(%{"text" => "\nnoreply@anthropic.com\n"})
    ]

    File.write!(path, Enum.join(lines, "\n") <> "\n")

    assert {"", 0} = check([path])
  end

  describe "fails closed" do
    test "on a file with a NUL byte", %{dir: dir} do
      path = Path.join(dir, "binary.jsonl")
      File.write!(path, ~s({"t":"x"}\n) <> <<0>> <> ~s({"t":"mail someone@corp.io"}\n))

      {out, status} = check([path])

      assert status == 1
      assert out =~ "#{path}:0: binary\n"
      assert out =~ "#{path}:2: email\n"
      refute out =~ "someone@corp.io"
    end

    test "on an unreadable file", %{dir: dir} do
      path = Path.join(dir, "locked.jsonl")
      File.write!(path, ~s({"t":"mail someone@corp.io"}\n))
      File.chmod!(path, 0o000)

      assert {"check_logs_clean: a scan failed\n", 2} = check([path])
    end

    test "when grep fails", %{dir: dir} do
      path = Path.join(dir, "clean.jsonl")
      File.write!(path, ~s({"t":"x"}\n))

      assert {"check_logs_clean: a scan failed\n", 2} =
               check_with_shim(dir, "grep", "echo 'grep: simulated failure' >&2\nexit 2", path)
    end

    # A middle stage killed by a signal: under bash (macOS /bin/sh) the
    # pipeline's status is only the last stage's.
    test "when a pipeline stage is killed", %{dir: dir} do
      path = Path.join(dir, "planted.jsonl")
      File.write!(path, ~s({"t":"mail someone@corp.io"}\n))

      assert {"check_logs_clean: a scan failed\n", 2} =
               check_with_shim(dir, "cut", "kill -9 $$", path)
    end
  end

  test "flags the owner's identity in tracked files", %{dir: dir} do
    git!(dir, ["init", "-q", "-b", "main"])
    git!(dir, ["config", "user.email", "test@example.com"])
    git!(dir, ["config", "user.name", "Zqxv Wyrmholt"])
    File.write!(Path.join(dir, "notes.md"), "Ada Quill keeps her work in /Users/adaq/Code\n")
    git!(dir, ["add", "notes.md"])
    git!(dir, ["commit", "-q", "-m", "Add notes"])

    {out, status} =
      System.cmd("sh", [@script, "--tracked"],
        cd: dir,
        # The owner's home from $HOME this time, not LEAK_CHECK_HOME.
        env: @git_env ++ List.keystore(@env, "LEAK_CHECK_HOME", 0, {"LEAK_CHECK_HOME", nil}),
        stderr_to_stdout: true
      )

    assert status == 1
    assert out =~ "notes.md:1: home-path\n"
    assert out =~ "notes.md:1: owner-name\n"
  end

  describe "the home on CI" do
    setup %{dir: dir} do
      path = Path.join(dir, "ci.jsonl")
      File.write!(path, ~s({"t":"checked out to /home/runner/work/x in -home-runner-work"}\n))

      env =
        @env
        |> List.keystore("HOME", 0, {"HOME", "/home/runner"})
        |> List.keystore("LEAK_CHECK_HOME", 0, {"LEAK_CHECK_HOME", nil})

      %{path: path, env: env}
    end

    test "is skipped: the runner's home isn't the owner's", %{path: path, env: env} do
      assert {"", 0} = System.cmd("sh", [@script, path], env: env, stderr_to_stdout: true)
    end

    test "is checked when LEAK_CHECK_HOME names it", %{path: path, env: env} do
      env = List.keystore(env, "LEAK_CHECK_HOME", 0, {"LEAK_CHECK_HOME", "/home/runner"})

      assert {out, 1} = System.cmd("sh", [@script, path], env: env, stderr_to_stdout: true)
      assert out == "#{path}:1: home-path\n"
    end
  end

  test "passes the repo as committed" do
    # CI's identity (the last commit's author, no home directory), so the
    # result doesn't depend on whose machine runs it: a runner named Alex
    # or with the username `dev` would otherwise match the persona and the
    # word in the tracked files.
    {ident, 0} = System.cmd("git", ["log", "-1", "--format=%an%n%ae"], cd: @project_root)
    [name, email] = ident |> String.split("\n", trim: true)

    env = [
      {"LEAK_CHECK_NAME", name},
      {"LEAK_CHECK_EMAIL", email},
      {"LEAK_CHECK_HOSTNAME", "localhost"},
      {"LEAK_CHECK_HOME", nil},
      {"HOME", "/nonexistent"}
    ]

    assert {"", 0} =
             System.cmd("sh", [@script, "--tracked"],
               cd: @project_root,
               env: env,
               stderr_to_stdout: true
             )
  end

  test "flags a string from the local redaction list without echoing it", %{dir: dir} do
    list = Path.join(dir, "redactions.txt")
    File.write!(list, "# titles\nQuiet Harbour\nТихая гавань\n")
    path = Path.join(dir, "private.jsonl")

    File.write!(
      path,
      ~s({"type":"user","n":0}\n) <>
        JSON.encode!(%{"text" => "my video Тихая гавань is up"}) <> "\n"
    )

    {out, status} =
      System.cmd("sh", [@script, path],
        env: [{"LEAK_CHECK_REDACTIONS", list} | @env],
        stderr_to_stdout: true
      )

    assert status == 1
    assert out == "#{path}:2: private\n"
  end

  defp check(paths) do
    System.cmd("sh", [@script | paths], env: @env, stderr_to_stdout: true)
  end

  # Runs the check with a fake `command` first on the PATH.
  defp check_with_shim(dir, command, body, path) do
    bin = Path.join(dir, "bin")
    File.mkdir_p!(bin)
    File.write!(Path.join(bin, command), "#!/bin/sh\n#{body}\n")
    File.chmod!(Path.join(bin, command), 0o755)
    env = [{"PATH", bin <> ":" <> System.get_env("PATH")} | @env]
    System.cmd("sh", [@script, path], env: env, stderr_to_stdout: true)
  end

  defp git!(dir, args) do
    {_out, 0} = System.cmd("git", args, cd: dir, env: @git_env, stderr_to_stdout: true)
    :ok
  end
end
