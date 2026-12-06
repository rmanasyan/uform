defmodule Uform.Tooling.CheckLogsCleanTest do
  @moduledoc """
  Exercises `scripts/check_logs_clean.sh`, the leak check for the exported
  agent logs: one planted match per pattern, the redaction markers, and the
  repo as committed.
  """
  use ExUnit.Case, async: true

  @project_root File.cwd!()
  @script Path.join(@project_root, "scripts/check_logs_clean.sh")

  # A fake owner, passed in through the environment.
  @env [
    {"HOME", "/Users/adaq"},
    {"LEAK_CHECK_NAME", "Ada Quill"},
    {"LEAK_CHECK_EMAIL", "4242424+adaq@users.noreply.github.com"}
  ]

  setup do
    dir = Path.join(System.tmp_dir!(), "uform-leaks-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    %{dir: dir}
  end

  test "flags each pattern without echoing it", %{dir: dir} do
    for {{name, line, secret}, i} <- Enum.with_index(planted()) do
      path = Path.join(dir, "#{i}-#{name}.jsonl")
      File.write!(path, ~s({"type":"user","n":0}\n) <> line <> "\n")

      {out, status} = check([path])

      assert status == 1, "#{name} was not flagged"
      assert out =~ "#{path}:2: #{name}\n"
      refute out =~ secret, "#{name} echoed what it found"
      assert out =~ ~r/\A(.+:\d+: [a-z-]+\n)+\z/
    end
  end

  test "accepts the redaction markers and what the export keeps", %{dir: dir} do
    path = Path.join(dir, "clean.jsonl")

    lines = [
      JSON.encode!(%{"type" => "text", "text" => "[image removed]"}),
      JSON.encode!(%{"text" => "key sk-ant-[redacted], db postgres://[redacted]@db/uform"}),
      JSON.encode!(%{"text" => "SMTP_PASSWORD=[redacted]\nKEY=$KEY TOKEN=<token> PASS= x"}),
      JSON.encode!(%{"text" => JSON.encode!(%{"refreshToken" => "[redacted]", "apiKey" => ""})}),
      JSON.encode!(%{"api_key" => "[redacted]", "ownerAccountUuid" => "[account-id]"}),
      JSON.encode!(%{"text" => "POST /api/deploy/[redacted] with [redacted-token]"}),
      JSON.encode!(%{"text" => "mail [email], noreply@anthropic.com or alex@example.com"}),
      JSON.encode!(%{"text" => "[name] in ~/Code/uform, -~-Code-uform, as user"}),
      JSON.encode!(%{"id" => "toolu_01" <> String.duplicate("Xy7", 10)}),
      JSON.encode!(%{"text" => "\nnoreply@anthropic.com\n"})
    ]

    File.write!(path, Enum.join(lines, "\n") <> "\n")

    assert {"", 0} = check([path])
  end

  test "passes the repo as committed" do
    assert {"", 0} = System.cmd("sh", [@script], cd: @project_root, stderr_to_stdout: true)
  end

  defp check(paths) do
    System.cmd("sh", [@script | paths], env: @env, stderr_to_stdout: true)
  end

  # One planted match per pattern: {pattern name, JSONL line, the secret part
  # that must never be echoed}. Built at runtime so this file never contains a
  # key-shaped literal.
  defp planted do
    key = "sk-" <> "ant-" <> "api03-" <> String.duplicate("q", 24)
    token = "ghp_" <> String.duplicate("Ab3", 12)
    uuid = "7e2c41d0-" <> "1a2b-4c3d-8e9f-0a1b2c3d4e5f"
    png = "iVBORw0KGgo" <> "AAAANSUhEUgAAAAEAAAAB"
    jpeg = "/9j/4AAQ" <> "SkZJRgABAQ"
    signature = "c2ln" <> String.duplicate("Tm9wZQ", 3)

    [
      {"anthropic-key", text("use #{key} here"), key},
      {"url-credentials", text("psql postgres://uform:hunter2pw@db.internal/uform"), "hunter2pw"},
      {"secret-assignment", text("export SMTP_PASSWORD=smtpsecret77"), "smtpsecret77"},
      {"secret-json-field", text(JSON.encode!(%{"refreshToken" => "rtvalue01"})), "rtvalue01"},
      {"secret-json-field", JSON.encode!(%{"databasePassword" => "dbvalue02"}), "dbvalue02"},
      {"webhook-path", text("curl https://deploy.example.net/api/deploy/Wh00deploy11"),
       "Wh00deploy11"},
      {"token", text("Authorization: Bearer #{token}"), token},
      {"email", text("write to someone@corp.io"), "someone@corp.io"},
      {"account-id", JSON.encode!(%{"ownerAccountUuid" => uuid}), uuid},
      {"account-id", text(JSON.encode!(%{"organizationUuid" => uuid})), uuid},
      {"github-id", text("GitHub id 4242424"), "4242424"},
      {"home-path", text("open /Users/adaq/notes.md"), "/Users/adaq"},
      {"home-path", text("dir -Users-adaq-Code-uform"), "-Users-adaq-"},
      {"owner-name", text("thanks, QUILL"), "QUILL"},
      {"username", text("logged in as adaq"), "adaq"},
      {"image", JSON.encode!(%{"type" => "image", "source" => %{"data" => "AAAA"}}), "AAAA"},
      {"image", text("inline data:image/png;base64,AAAA"), "data:image/"},
      {"image", text(png), png},
      {"image", text(jpeg), jpeg},
      {"signature", JSON.encode!(%{"type" => "thinking", "signature" => signature}), signature}
    ]
  end

  defp text(value), do: JSON.encode!(%{"type" => "text", "text" => value})
end
