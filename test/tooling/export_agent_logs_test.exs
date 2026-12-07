defmodule Uform.Tooling.ExportAgentLogsTest do
  @moduledoc """
  Runs `scripts/export_agent_logs.exs` on synthetic Claude Code transcripts in a
  tmp dir, with a fake identity, and checks what the export keeps, drops and
  redacts. It never reads the real logs: every run passes `--source`.
  """
  use ExUnit.Case, async: true

  @project_root File.cwd!()
  @script Path.join(@project_root, "scripts/export_agent_logs.exs")
  @check Path.join(@project_root, "scripts/check_logs_clean.sh")

  @name "Ada Quill"
  @email "ada@quill.dev"
  @github_email "4242424+adaq@users.noreply.github.com"
  @home "/Users/adaq"
  @hostname "Adas-MacBook-Pro"
  @session "5d1b0c2e-7a41-4c3e-9f10-2b6c8d9e0a11"
  @agent "a3f9c1e"

  # Planted secrets, built at runtime so this file never contains a key-shaped
  # literal. None of them may survive the export.
  @anthropic_key "sk-" <> "ant-" <> "api03-" <> String.duplicate("q", 24)
  @elevenlabs_key "sk_" <> String.duplicate("a1b2", 12)
  @channel_id "UC" <> String.duplicate("aB3", 7) <> "x"
  @private_title "Quiet" <> " Harbour"
  @db_password "hunter" <> "2-db-pw"
  @smtp_password "smtp" <> "-pw-77"
  @quoted_password "quoted" <> "-pw-03"
  @query_token "query" <> "-tok-04"
  @header_secret "header" <> "-val-05"
  @bearer_secret "bearer" <> "-val-06"
  @yaml_password "yaml" <> "-pw-07"
  @refresh_token "rt" <> "-plain-value-01"
  @field_password "field" <> "-pw-02"
  @api_key "key" <> "-plain-42"
  @webhook "Wh" <> "00deploy11"
  @token "ghp_" <> String.duplicate("Ab3", 12)
  @json_auth "json" <> "auth-99"
  @tuple_auth "tuple" <> "auth-98"
  @input_auth "input" <> "auth-97"
  @arrow_password "arrow" <> "-pw-08"
  @python_password "python" <> "-pw-09"
  @hyphen_key "hyphen" <> "-key-10"

  # Standard-base64 secrets as `mix phx.gen.secret` makes them, from the first
  # seed whose `+` or `/` leaves a 16+ character mixed segment: their `+` and
  # `/` split them into runs the token rule alone would leave behind.
  mixed? = &(byte_size(&1) >= 16 and &1 =~ ~r/[A-Z]/ and &1 =~ ~r/[a-z]/ and &1 =~ ~r/\d/)

  base64 = fn hash ->
    Enum.find_value(1..100, fn seed ->
      secret = Base.encode64(:crypto.hash(hash, "uform-#{seed}"))
      segments = String.split(secret, ["+", "/"])
      if length(segments) > 1 and Enum.any?(segments, mixed?), do: secret
    end)
  end

  @base64_44 base64.(:sha256)
  @base64_64 base64.(:sha384)
  @signature "c2ln" <> String.duplicate("Tm9wZQ", 8)
  @redacted_thinking "cmVk" <> String.duplicate("YWN0ZWQ", 8)
  @pdf "JVBERi0" <> String.duplicate("xLjQK", 8)
  @account_id "7e2c41d0-" <> "1a2b-4c3d-8e9f-0a1b2c3d4e5f"
  @org_id "0b9e7f3a-" <> "5c6d-4e7f-9a0b-1c2d3e4f5a6b"
  @tool_use_id "toolu_01" <> String.duplicate("Xy7", 10)
  @png "iVBORw0KGgo" <> "AAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk"

  setup do
    dir = Path.join(System.tmp_dir!(), "uform-export-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(dir) end)

    source = Path.join(dir, "source")
    write_source(source)

    %{dir: dir, source: source, out: Path.join(dir, "agent-logs/claude-code")}
  end

  test "keeps the conversation and drops internal records", ctx do
    assert {_summary, 0} = export(ctx)

    records = records(ctx, "#{@session}.jsonl")
    assert Enum.map(records, & &1["type"]) == ["user", "assistant", "user", "system"]

    for record <- records, record["type"] in ["user", "assistant"] do
      assert is_binary(record["uuid"])
      assert Map.has_key?(record["message"], "content")

      for field <- ["cwd", "gitBranch", "requestId", "toolUseResult", "sessionId", "version"] do
        refute Map.has_key?(record, field), "#{field} survived the export"
      end

      expected = if record["type"] == "user", do: ~w(content role), else: ~w(content model role)
      assert Enum.sort(Map.keys(record["message"])) == expected
    end

    assert [%{"type" => "user", "isSidechain" => true, "agentId" => @agent} | _] =
             records(ctx, "#{@session}/subagents/agent-#{@agent}.jsonl")

    refute File.exists?(Path.join(ctx.out, "#{@session}/tool-results"))
    refute File.exists?(Path.join(ctx.out, "#{@session}.prefix.json"))
  end

  test "replaces images and documents and drops thinking signatures", ctx do
    assert {_summary, 0} = export(ctx)

    [_prompt, assistant, tool_result, _system] = records(ctx, "#{@session}.jsonl")

    assert [
             %{"type" => "thinking", "thinking" => "Plan the deploy."} = thinking,
             %{"type" => "redacted_thinking"} = redacted | _
           ] = assistant["message"]["content"]

    refute Map.has_key?(thinking, "signature")
    refute Map.has_key?(redacted, "data")

    [%{"type" => "tool_result", "content" => blocks}] = tool_result["message"]["content"]
    assert %{"type" => "text", "text" => "[image removed]"} in blocks
    assert %{"type" => "text", "text" => "[document removed]"} in blocks

    text = output(ctx)
    refute text =~ @png
    refute text =~ @pdf
    refute text =~ @signature
    refute text =~ @redacted_thinking
    refute text =~ ~s("signature")
    refute text =~ "data:image/"
  end

  test "redacts the strings listed in --redact-file, and YouTube channel ids", ctx do
    list = Path.join(ctx.dir, "redactions.txt")
    File.write!(list, "# private video titles\n\n" <> @private_title <> "\n")
    assert {_summary, 0} = export(ctx, [{:email, @github_email}, {:"redact-file", list}])
    text = output(ctx)

    refute text =~ @private_title
    assert text =~ "video [private]"
    refute text =~ @channel_id
    assert text =~ "channel [channel-id]"
  end

  test "redacts every rule", ctx do
    assert {_summary, 0} = export(ctx, email: @github_email)
    text = output(ctx)

    # 1 anthropic-key
    refute text =~ @anthropic_key
    assert text =~ "sk-ant-[redacted]"
    # 1b elevenlabs-key
    refute text =~ @elevenlabs_key
    assert text =~ "sk_[redacted]"
    # 2 url-credentials
    refute text =~ @db_password
    assert text =~ "postgres://[redacted]@db.internal:5432/uform"
    # 3 secret-assignment: inside a JSON string in a tool result, quoted, and
    #   a query parameter; placeholders stay
    refute text =~ @smtp_password
    refute text =~ @quoted_password
    refute text =~ @query_token
    refute text =~ @hyphen_key
    assert text =~ "SMTP_PASSWORD=[redacted]"
    assert text =~ "DB_PASSWORD=[redacted] psql"
    assert text =~ "access_token=[redacted]"
    assert text =~ "api-key=[redacted]"

    assert text =~
             ~s(Keep KEY=$KEY, TOKEN=<token>, DB_PASSWORD=\\"${DB_PASSWORD}\\" and token: $TOKEN.)

    # secret-header: a header, a bearer token and a YAML key
    refute text =~ @header_secret
    refute text =~ @bearer_secret
    refute text =~ @yaml_password
    assert text =~ "X-Auth-Token: [redacted]"
    assert text =~ "Authorization: [redacted]"
    assert text =~ "password: [redacted]"
    # 4 secret-json-field: a Dokploy response pasted into a tool result as text
    #   (Review Focus 1), and a tool input field
    refute text =~ @refresh_token
    refute text =~ @field_password
    refute text =~ @api_key
    assert dokploy_text(ctx) =~ ~s("refreshToken":"[redacted]")
    assert dokploy_text(ctx) =~ ~s("databasePassword":"[redacted]")
    assert text =~ ~s("api_key":"[redacted]")
    #   authorization as a field, a header tuple and a real key; map and dict
    #   syntaxes; placeholders stay
    for secret <- [@json_auth, @tuple_auth, @input_auth, @arrow_password, @python_password] do
      refute text =~ secret
    end

    strings = strings(ctx)
    assert strings =~ ~s("Authorization":"[redacted]")
    assert strings =~ ~s([{"authorization", "[redacted]"}])
    assert strings =~ ~s(%{"password" => "[redacted]"})
    assert strings =~ "{'password': '[redacted]'}"
    assert strings =~ ~s(%{"token" => "${TOKEN}", "secret" => "<secret>"})
    assert text =~ ~s("Authorization":"[redacted]")
    # 5 webhook-path
    refute text =~ @webhook
    assert text =~ "/api/deploy/[redacted]"
    # base64: 44- and 64-character secrets, but not the repo's paths
    for secret <- [@base64_44, @base64_64],
        segment <- String.split(secret, ["+", "/", "="]),
        byte_size(segment) >= 8 do
      refute text =~ segment
    end

    assert text =~ "A secret [redacted-token] from phx.gen.secret, and [redacted-token] too"
    assert text =~ "~/Code/uform/priv/repo/migrations/20261204120000_create_skills.exs"
    assert text =~ "docs/plans/2026-12-06-session-cards.md"
    # 6 token, but not tool-use ids
    refute text =~ @token
    assert text =~ "CI uses [redacted-token] today"
    assert text =~ @tool_use_id
    # 7 email, except Anthropic's noreply and example domains
    refute text =~ @email
    refute text =~ "someone@corp.io"
    refute text =~ @github_email
    assert text =~ "[email]"
    assert text =~ "noreply@anthropic.com"
    assert text =~ "alex@example.com"
    # 8 account-id: collected from a dropped field and from a JSON string,
    #   replaced wherever the value appears
    refute text =~ @account_id
    refute text =~ @org_id
    assert text =~ "account [account-id]"
    assert dokploy_text(ctx) =~ ~s("ownerOrganizationUuid":"[account-id]")
    # 9 github-id
    refute text =~ "4242424"
    assert text =~ "GitHub id [account-id]"
    # 10 home-path, URL-encoded too
    refute text =~ "/Users/adaq"
    refute text =~ "/home/adaq"
    refute text =~ "-Users-adaq-"
    refute text =~ "%2FUsers%2Fadaq"
    assert text =~ "~/Code/uform"
    assert text =~ "~/work"
    assert text =~ "-~-Code-uform"
    assert text =~ "file=~%2Fnotes.md"
    # hostname, which the possessive keeps out of the name rule
    refute text =~ @hostname
    assert text =~ "deployed from [hostname].local"
    # 11 owner-name, whole words in any case
    refute text =~ ~r/\b(ada|quill)\b/i
    assert text =~ "I'm [name] ("
    assert text =~ "[name] signed off"
    assert text =~ "Adapter stays"
    # 12 username
    refute text =~ ~r/\badaq\b/
    assert text =~ "logged in as user"
  end

  test "skips an unparseable line and counts it", ctx do
    path = Path.join(ctx.source, "#{@session}.jsonl")

    truncated =
      binary_part(JSON.encode!(user("u9", nil, "2026-12-05T09:09:00.000Z", "hi")), 0, 40)

    File.write!(path, truncated, [:append])

    assert {summary, 0} = export(ctx)
    assert summary =~ ", 1 lines skipped, "
    assert length(records(ctx, "#{@session}.jsonl")) == 4
  end

  test "is deterministic and rebuilds the out dir", ctx do
    assert {summary, 0} = export(ctx)

    assert summary =~
             ~r/\Aexported 1 sessions, 1 subagent transcripts, 0 lines skipped, \d+\.\d MB\n\z/

    first = snapshot(ctx)

    File.write!(Path.join(ctx.out, "stale-session.jsonl"), "{}\n")
    File.mkdir_p!(Path.join(ctx.out, "stale-session/subagents"))

    assert {^summary, 0} = export(ctx)
    assert snapshot(ctx) == first
    refute File.exists?(Path.join(ctx.out, "stale-session.jsonl"))
    refute File.exists?(Path.join(ctx.out, "stale-session"))
  end

  test "refuses an out dir that isn't an earlier export", ctx do
    File.mkdir_p!(ctx.out)
    File.write!(Path.join(ctx.out, "keep.md"), "mine\n")

    assert {message, 1} = export(ctx)
    assert message =~ "refusing to rebuild"
    assert File.read!(Path.join(ctx.out, "keep.md")) == "mine\n"
  end

  test "refuses to overwrite a README that isn't an index", ctx do
    readme = Path.join(Path.dirname(ctx.out), "README.md")
    File.mkdir_p!(Path.dirname(readme))
    File.write!(readme, "# My project\n")

    assert {message, 1} = export(ctx)
    assert message =~ "refusing to overwrite"
    assert File.read!(readme) == "# My project\n"
    refute File.exists?(ctx.out)
  end

  test "writes an index", ctx do
    assert {_summary, 0} = export(ctx)

    index = File.read!(Path.join(Path.dirname(ctx.out), "README.md"))
    [row] = Enum.filter(String.split(index, "\n"), &String.contains?(&1, "5d1b0c2e"))

    assert row =~ "2026-12-05"
    assert row =~ "[name]'s deploy for user"
    assert row =~ ~r/\| 3 \| 1 \|$/
    refute index =~ ~r/\b(ada|quill|adaq)\b/i
  end

  test "its output passes the leak check", ctx do
    assert {_summary, 0} = export(ctx)

    env = [
      {"HOME", @home},
      {"LEAK_CHECK_NAME", @name},
      {"LEAK_CHECK_EMAIL", @email},
      {"LEAK_CHECK_HOSTNAME", @hostname},
      {"LEAK_CHECK_HOME", @home}
    ]

    assert {"", 0} =
             System.cmd("sh", [@check, Path.dirname(ctx.out)],
               env: env,
               stderr_to_stdout: true
             )
  end

  # The export, run as a subprocess the way a developer runs it.
  defp export(ctx, overrides \\ []) do
    identity =
      Keyword.merge([name: @name, email: @email, home: @home, hostname: @hostname], overrides)

    args =
      [@script, "--source", ctx.source, "--out", ctx.out] ++
        Enum.flat_map(identity, fn {flag, value} -> ["--#{flag}", value] end)

    System.cmd(System.find_executable("elixir"), args, cd: ctx.dir, stderr_to_stdout: true)
  end

  defp records(ctx, relative) do
    ctx.out
    |> Path.join(relative)
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(&JSON.decode!/1)
  end

  # Every exported byte, the index included.
  defp output(ctx) do
    ctx.dir
    |> Path.join("agent-logs/**")
    |> Path.wildcard(match_dot: true)
    |> Enum.filter(&File.regular?/1)
    |> Enum.sort()
    |> Enum.map_join("\n", &File.read!/1)
  end

  # Every decoded string value of the session, one per line, so assertions can
  # read quotes the JSON encoding escaped.
  defp strings(ctx) do
    ctx |> records("#{@session}.jsonl") |> collect_strings() |> Enum.join("\n")
  end

  defp collect_strings(%{} = map), do: map |> Map.values() |> collect_strings()
  defp collect_strings(list) when is_list(list), do: Enum.flat_map(list, &collect_strings/1)
  defp collect_strings(string) when is_binary(string), do: [string]
  defp collect_strings(_other), do: []

  defp snapshot(ctx) do
    ctx.dir
    |> Path.join("agent-logs/**")
    |> Path.wildcard(match_dot: true)
    |> Enum.filter(&File.regular?/1)
    |> Map.new(&{&1, File.read!(&1)})
  end

  # The decoded text of the tool result that holds the pasted deploy response.
  defp dokploy_text(ctx) do
    [_prompt, _assistant, tool_result, _system] = records(ctx, "#{@session}.jsonl")
    [%{"content" => [%{"text" => text} | _]}] = tool_result["message"]["content"]
    text
  end

  defp write_source(source) do
    subagents = Path.join([source, @session, "subagents"])
    File.mkdir_p!(subagents)
    File.mkdir_p!(Path.join([source, @session, "tool-results"]))

    write_jsonl(Path.join(source, "#{@session}.jsonl"), session_records())
    write_jsonl(Path.join(subagents, "agent-#{@agent}.jsonl"), subagent_records())

    File.write!(
      Path.join(subagents, "agent-#{@agent}.meta.json"),
      JSON.encode!(%{
        "agentType" => "ui-reviewer",
        "description" => "Review #{@home}/Code/uform as #{@name}",
        "toolUseId" => @tool_use_id,
        "model" => "opus"
      })
    )

    File.write!(
      Path.join([source, @session, "custom-title.json"]),
      JSON.encode!(%{
        "customTitle" => "Ada's deploy for adaq",
        "by" => "host",
        "at" => "2026-12-05T09:00:00.000Z"
      })
    )

    File.write!(Path.join([source, @session, "tool-results", "out.txt"]), "raw output\n")
    File.write!(Path.join(source, "#{@session}.prefix.json"), "{}")
  end

  defp write_jsonl(path, records) do
    File.write!(path, Enum.map_join(records, "", &(JSON.encode!(&1) <> "\n")))
  end

  defp session_records do
    [
      %{"type" => "queue-operation", "operation" => "enqueue", "sessionId" => @session},
      user("u1", nil, "2026-12-05T09:00:01.000Z", prompt())
      |> Map.put("serverClassifierContext", %{"ownerAccountUuid" => @account_id}),
      assistant("a1", "u1", "2026-12-05T09:00:02.000Z", [
        %{"type" => "thinking", "thinking" => "Plan the deploy.", "signature" => @signature},
        %{"type" => "redacted_thinking", "data" => @redacted_thinking},
        %{"type" => "text", "text" => "Deploying for org #{@org_id} now."},
        %{
          "type" => "tool_use",
          "id" => @tool_use_id,
          "name" => "Bash",
          "input" => %{
            "command" => deploy_command(),
            "api_key" => @api_key,
            "headers" => %{"Authorization" => "Bearer " <> @input_auth}
          }
        }
      ]),
      %{
        "type" => "api-request",
        "request" => %{"metadata" => %{"organizationUuid" => @org_id, "userEmail" => @email}}
      },
      user("u2", "a1", "2026-12-05T09:00:03.000Z", [
        %{
          "type" => "tool_result",
          "tool_use_id" => @tool_use_id,
          "content" => [
            %{"type" => "text", "text" => dokploy_response()},
            %{"type" => "text", "text" => JSON.encode!(%{"env" => env_file()})},
            %{"type" => "text", "text" => map_syntax()},
            %{
              "type" => "image",
              "source" => %{"type" => "base64", "media_type" => "image/png", "data" => @png}
            },
            %{"type" => "text", "text" => "inline data:image/png;base64,#{@png} too"},
            %{
              "type" => "document",
              "source" => %{"type" => "base64", "media_type" => "application/pdf", "data" => @pdf}
            }
          ]
        }
      ])
      |> Map.put("toolUseResult", %{"stdout" => dokploy_response()}),
      %{"type" => "data-flow-records", "records" => [%{"from" => @home}]},
      %{
        "type" => "system",
        "subtype" => "compact_boundary",
        "content" => "Conversation compacted",
        "timestamp" => "2026-12-05T09:00:04.000Z",
        "uuid" => "s1",
        "cwd" => "#{@home}/Code/uform"
      },
      %{"type" => "attachment", "attachment" => %{"path" => "#{@home}/notes.md"}}
    ]
  end

  defp subagent_records do
    [
      user("b1", nil, "2026-12-05T09:01:00.000Z", "Check the page as adaq.")
      |> Map.merge(%{"isSidechain" => true, "agentId" => @agent}),
      assistant("b2", "b1", "2026-12-05T09:01:05.000Z", [
        %{
          "type" => "text",
          "text" => "Looks fine, QUILL. Config:\n  password: #{@yaml_password}\n"
        }
      ])
      |> Map.merge(%{"isSidechain" => true, "agentId" => @agent})
    ]
  end

  defp prompt do
    """
    I'm #{@name} (#{@email}, logged in as adaq). The repo is #{@home}/Code/uform, \
    the logs are in ~/.claude/projects/-Users-adaq-Code-uform and CI runs in /home/adaq/work. \
    Ping someone@corp.io, #{@github_email}, noreply@anthropic.com or alex@example.com. \
    GitHub id 4242424, account #{@account_id}. Adapter stays. QUILL signed off. \
    My key is #{@anthropic_key}, the voice key #{@elevenlabs_key}, channel #{@channel_id}, video #{@private_title}. CI uses #{@token} today. A secret #{@base64_64} from phx.gen.secret, and #{@base64_44} too. \
    Keep KEY=$KEY, TOKEN=<token>, DB_PASSWORD="${DB_PASSWORD}" and token: $TOKEN. \
    I deployed from #{@hostname}.local, see open?file=%2FUsers%2Fadaq%2Fnotes.md.\
    """
  end

  defp deploy_command do
    "curl -X POST https://deploy.example.net/api/deploy/#{@webhook} " <>
      "-H 'X-Auth-Token: #{@header_secret}' -H 'Authorization: Bearer #{@bearer_secret}' && " <>
      ~s(DB_PASSWORD="#{@quoted_password}" psql postgres://uform:#{@db_password}@db.internal:5432/uform && ) <>
      "curl 'https://api.example.net/v1/apps?access_token=#{@query_token}&page=2'"
  end

  defp dokploy_response do
    JSON.encode!(%{
      "name" => "uform",
      "refreshToken" => @refresh_token,
      "databasePassword" => @field_password,
      "ownerOrganizationUuid" => @org_id,
      "userEmail" => @email
    })
  end

  defp env_file, do: "SMTP_PASSWORD=#{@smtp_password}\nPHX_HOST=uform.example.net"

  # Secrets in other syntaxes, placeholders, and repo paths the base64 rule
  # must leave alone.
  defp map_syntax do
    """
    #{JSON.encode!(%{"Authorization" => "Bearer " <> @json_auth})}
    Req.get!(url, headers: [{"authorization", "Bearer #{@tuple_auth}"}])
    %{"password" => "#{@arrow_password}"}
    {'password': '#{@python_password}'}
    %{"token" => "${TOKEN}", "secret" => "<secret>"}
    curl 'https://x.example.net/v1?api-key=#{@hyphen_key}'
    See #{@home}/Code/uform/priv/repo/migrations/20261204120000_create_skills.exs \
    and docs/plans/2026-12-06-session-cards.md.
    """
  end

  defp user(uuid, parent, timestamp, content) do
    %{
      "type" => "user",
      "uuid" => uuid,
      "parentUuid" => parent,
      "isSidechain" => false,
      "timestamp" => timestamp,
      "sessionId" => @session,
      "cwd" => "#{@home}/Code/uform",
      "gitBranch" => "main",
      "version" => "2.1.0",
      "message" => %{"role" => "user", "content" => content}
    }
  end

  defp assistant(uuid, parent, timestamp, content) do
    %{
      "type" => "assistant",
      "uuid" => uuid,
      "parentUuid" => parent,
      "isSidechain" => false,
      "timestamp" => timestamp,
      "sessionId" => @session,
      "cwd" => "#{@home}/Code/uform",
      "gitBranch" => "main",
      "requestId" => "req_011" <> String.duplicate("Cd4", 8),
      "message" => %{
        "role" => "assistant",
        "model" => "claude-opus",
        "id" => "msg_01" <> String.duplicate("Ef5", 8),
        "content" => content,
        "usage" => %{"input_tokens" => 10, "output_tokens" => 20}
      }
    }
  end
end
