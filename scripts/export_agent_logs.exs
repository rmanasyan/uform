defmodule ExportAgentLogs do
  @moduledoc """
  Exports this project's Claude Code session logs, sanitized, for the
  submission: `agent-logs/claude-code/` plus an index in `agent-logs/README.md`.

      elixir scripts/export_agent_logs.exs [--source DIR]... [--out DIR]
        [--name NAME] [--email EMAIL] [--home DIR] [--hostname NAME]

  Defaults: the `~/.claude/projects/` dir named after this checkout and its
  `.claude/worktrees/` dirs, `agent-logs/claude-code`, and for the identity to
  redact `git config user.name`, `git config user.email`, `$HOME` and the
  machine's `scutil --get LocalHostName` (else `hostname`), so no identity
  lives in this file. It prints one summary line and nothing from the logs.

  The out dir is rebuilt from scratch, so it must be missing, empty or an
  earlier export (it carries an `.export-agent-logs` marker). The index is
  written to its parent's `README.md`, which must be missing or an earlier
  index. Otherwise the export refuses and changes nothing.

  What it keeps, per JSONL line: records of type `user`, `assistant` and
  `system`, with only `type`, `subtype`, `timestamp`, `uuid`, `parentUuid`,
  `isSidechain`, `agentId`, `content` and `message` (`role`, `model`,
  `content`). Image and document blocks become `[image removed]` and
  `[document removed]` text blocks, redacted thinking loses its `data`, and
  every `signature` key is dropped. A line that doesn't parse (a session still
  being written) is skipped and counted. Files: `<session>.jsonl`,
  `<session>/subagents/agent-<id>.jsonl` and `.meta.json`, and
  `<session>/custom-title.json`; `tool-results/`, `*.prefix.json` and memory
  files are not exported.

  Redaction runs on every string value, keys untouched, in this order. The
  names match the patterns in `scripts/check_logs_clean.sh`, which looks for
  what each rule would have left behind. A secret's value may be bare or
  quoted, but placeholders (`$VAR`, `${…}`, `<…>`) and empty values stay.

    * `image`: base64 images and data URIs pasted into text
    * `anthropic-key`: `sk-ant-…` keys
    * `elevenlabs-key`: `sk_…` keys (lowercase hex, which the `token` rule
      misses)
    * `youtube-channel`: YouTube channel ids (`UC` and 22 characters)
    * `private`: the literal strings in `--redact-file` (default
      `agent-logs/raw/redactions.txt`, gitignored), such as private video
      titles a tool listed
    * `url-credentials`: `user:password@` in URLs
    * `secret-assignment`: `…KEY=`, `…SECRET=`, `…TOKEN=`, `…PASSWORD=`,
      `…PASS=`, `…DATABASE_URL=` and `…ACCESS_CODE=` values, and
      `…api_key=`, `…api-key=`, `…token=`, `…secret=` and `…password=` in
      any case
    * `secret-header`: `…api-key:`, `…token:`, `…secret:`, `…password:` and
      `…authorization:` values (headers, YAML, keyword lists), with any
      `Bearer`, `Basic` or `Token` scheme
    * `secret-json-field`: the quoted value of a field whose name ends in
      password, secret, token, api key or authorization: a real key, or in
      JSON, map, keyword or tuple text (`"k": "v"`, `'k': 'v'`, `"k" => "v"`,
      `{"k", "v"}`)
    * `webhook-path`: `/api/deploy/<token>`
    * `base64`: runs of 40+ `[A-Za-z0-9+/_-]` (plus `=` padding) split by `+`
      or `/`, with a segment of 16+ characters mixing upper case, lower case
      and digits
    * `token`: runs of 32+ `[A-Za-z0-9_-]` mixing upper case, lower case and
      digits, except tool-use, message, request and call ids
    * `email`: addresses other than `noreply@anthropic.com` and the example
      domains
    * `account-id`: every value found under an `…account…id`/`…uuid` or
      `…organization…id`/`…uuid` key in the raw records, collected first
    * `github-id`: the digits of the owner's `…@users.noreply.github.com` email
    * `home-path`: `/Users/<user>`, `/home/<user>`, `-Users-<user>-` and their
      URL-encoded forms
    * `hostname`: the machine's name (skipped when shorter than 4 characters
      or `localhost`), as a whole word in any case
    * `owner-name`: the owner's full name and each part of 3+ letters, as
      whole words in any case
    * `username`: the home dir's basename as a whole word
  """

  @marker ".export-agent-logs"
  @index_title "# Agent session logs"
  @kept_types ~w(user assistant system)
  @kept_fields ~w(type subtype timestamp uuid parentUuid isSidechain agentId content message)
  @kept_message_fields ~w(role model content)
  @image_removed %{"type" => "text", "text" => "[image removed]"}
  @document_removed %{"type" => "text", "text" => "[document removed]"}
  @no_stats %{kept: 0, skipped: 0, messages: 0, start: nil}
  @word_before "(?<![A-Za-z0-9_])"
  @word_after "(?![A-Za-z0-9_])"

  # A secret's value, after the name group: quoted (the quote escaped any
  # number of times, the closing one optional at the end of a line) or bare.
  # Never a placeholder, an empty string or an earlier [redacted].
  @quoted_value ~S/(\\*)(["'])(?![$<\[{\s]|\2\3)(?:(?!\2\3).)+(?:\2\3)?/
  @bare_start ~S/(?![$<\[{=&,;)}\]*\s"'])/
  # The names whose values are secrets in fields and real keys.
  @secret_names "password|secret|token|api[_-]?key|authorization"

  @doc "Runs the export with the command-line arguments; see the moduledoc."
  @spec main([String.t()]) :: :ok
  def main(argv) do
    {opts, rest} =
      OptionParser.parse!(argv,
        strict: [
          source: :keep,
          out: :string,
          name: :string,
          email: :string,
          home: :string,
          hostname: :string,
          redact_file: :string
        ]
      )

    if rest != [], do: fail("unexpected arguments: #{Enum.join(rest, " ")}")

    sources = sources(Keyword.get_values(opts, :source))
    out = Path.expand(opts[:out] || "agent-logs/claude-code")
    index = Path.join(Path.dirname(out), "README.md")
    check_out!(out, index, sources)

    sessions = discover(sources)
    rules = rules(identity(opts), account_ids(sessions), private_strings(opts[:redact_file]))

    File.rm_rf!(out)
    File.mkdir_p!(out)
    File.write!(Path.join(out, @marker), "")

    results = Enum.map(sessions, &export_session(&1, out, rules))
    exported = Enum.filter(results, & &1.exported?)
    write_index(index, Path.basename(out), exported)

    IO.puts(summary(exported, results, out))
  end

  defp summary(exported, results, out) do
    subagents = exported |> Enum.map(& &1.subagents) |> Enum.sum()
    skipped = results |> Enum.map(& &1.skipped) |> Enum.sum()
    mb = :erlang.float_to_binary(du(out) / 1_048_576, decimals: 1)

    "exported #{length(exported)} sessions, #{subagents} subagent transcripts, " <>
      "#{skipped} lines skipped, #{mb} MB"
  end

  ## Sources, guards and identity

  defp sources([]) do
    root = Path.join(System.user_home!(), ".claude/projects")
    project = String.replace(File.cwd!(), ~r/[^A-Za-z0-9]/, "-")

    dirs =
      root
      |> ls()
      |> Enum.filter(
        &(&1 == project or String.starts_with?(&1, project <> "--claude-worktrees-"))
      )
      |> Enum.map(&Path.join(root, &1))
      |> Enum.filter(&File.dir?/1)

    if dirs == [], do: fail("no Claude Code project dirs found for this checkout")
    dirs
  end

  defp sources(dirs) do
    Enum.map(dirs, fn dir ->
      path = Path.expand(dir)
      if not File.dir?(path), do: fail("no such source dir: #{dir}")
      path
    end)
  end

  # Rebuilding the out dir deletes it and the index overwrites a README, so
  # both must be ours: checked before anything is touched.
  defp check_out!(out, index, sources) do
    cond do
      Enum.any?([File.cwd!(), System.user_home!() | sources], &inside?(&1, out)) ->
        fail("refusing to rebuild #{out}: it holds the working dir, the home dir or a source")

      not earlier_export?(out) ->
        fail("refusing to rebuild #{out}: it isn't empty and has no #{@marker} marker")

      not earlier_index?(index) ->
        fail("refusing to overwrite #{index}: it doesn't start with \"#{@index_title}\"")

      true ->
        :ok
    end
  end

  defp inside?(path, dir) do
    String.starts_with?(path <> "/", String.trim_trailing(dir, "/") <> "/")
  end

  defp earlier_export?(out) do
    case File.ls(out) do
      {:ok, []} -> true
      {:ok, _names} -> File.regular?(Path.join(out, @marker))
      {:error, :enoent} -> true
      {:error, _reason} -> false
    end
  end

  defp earlier_index?(index) do
    case File.open(index, [:read, :binary], &IO.binread(&1, byte_size(@index_title))) do
      {:ok, @index_title} -> true
      {:error, :enoent} -> true
      _other -> false
    end
  end

  defp identity(opts) do
    %{
      name: opts[:name] || run("git", ["config", "user.name"]) || "",
      email: opts[:email] || run("git", ["config", "user.email"]) || "",
      home: opts[:home] || System.get_env("HOME", ""),
      hostname:
        opts[:hostname] || run("scutil", ["--get", "LocalHostName"]) || run("hostname", []) ||
          ""
    }
  end

  # Literal strings to redact that no pattern can know, such as private video
  # titles a tool listed: one a line, blank lines and `#` comments skipped. The
  # list is local (agent-logs/raw/ is gitignored) and never exported.
  @default_redactions "agent-logs/raw/redactions.txt"
  defp private_strings(path) do
    file = path || @default_redactions

    case File.read(file) do
      {:ok, body} ->
        body
        |> String.split("\n")
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))

      {:error, :enoent} when is_nil(path) ->
        []

      {:error, reason} ->
        fail("can't read #{file}: #{:file.format_error(reason)}")
    end
  end

  # The trimmed output of a command, or nil when it's missing, fails or
  # prints nothing.
  defp run(command, args) do
    with path when is_binary(path) <- System.find_executable(command),
         {out, 0} <- System.cmd(path, args, stderr_to_stdout: true),
         value when value != "" <- String.trim(out) do
      value
    else
      _ -> nil
    end
  end

  defp discover(sources) do
    sources
    |> Enum.flat_map(fn source ->
      for name <- ls(source),
          String.ends_with?(name, ".jsonl"),
          File.regular?(Path.join(source, name)),
          do: session(source, name)
    end)
    |> Enum.uniq_by(& &1.id)
    |> Enum.sort_by(& &1.id)
  end

  defp session(source, name) do
    id = Path.basename(name, ".jsonl")
    subagents_dir = Path.join([source, id, "subagents"])

    subagents =
      for name <- ls(subagents_dir),
          String.starts_with?(name, "agent-") and String.ends_with?(name, ".jsonl") do
        jsonl = Path.join(subagents_dir, name)
        %{jsonl: jsonl, meta: existing(String.replace_suffix(jsonl, ".jsonl", ".meta.json"))}
      end

    %{
      id: id,
      jsonl: Path.join(source, name),
      title: existing(Path.join([source, id, "custom-title.json"])),
      subagents: subagents
    }
  end

  defp session_files(session) do
    subagent_files = Enum.flat_map(session.subagents, &[&1.jsonl, &1.meta])
    Enum.reject([session.jsonl, session.title | subagent_files], &is_nil/1)
  end

  ## First pass: account ids

  # Every value under an account or organization id key, at any depth: a real
  # key or one inside JSON text (its quotes escaped once or more). Short values
  # are left to the keyed rules, so a stray "1" can't be replaced everywhere.
  defp account_ids(sessions) do
    key_value = ~r/(?:account|organization)_?(?:uuid|id)\\*"\s*:\s*\\*"([^"\\]+)/i
    hint = :binary.compile_pattern(["ccount", "CCOUNT", "rganization", "RGANIZATION"])

    sessions
    |> Enum.flat_map(&session_files/1)
    |> Enum.flat_map(fn path ->
      path
      |> File.stream!()
      |> Stream.reject(&(:binary.match(&1, hint) == :nomatch))
      |> Enum.flat_map(&Regex.scan(key_value, &1, capture: :all_but_first))
    end)
    |> List.flatten()
    |> Enum.filter(&(String.length(&1) >= 8))
    |> Enum.uniq()
    |> Enum.sort()
  end

  ## Second pass: export

  defp export_session(session, out, rules) do
    stats = export_jsonl(session.jsonl, Path.join(out, session.id <> ".jsonl"), rules)

    if stats.kept == 0 do
      %{exported?: false, skipped: stats.skipped}
    else
      dir = Path.join(out, session.id)
      subagents = Enum.map(session.subagents, &export_subagent(&1, dir, rules))

      title =
        if session.title,
          do: export_json(session.title, Path.join(dir, "custom-title.json"), rules)

      # Subagents that kept nothing leave empty dirs behind; drop them.
      File.rmdir(Path.join(dir, "subagents"))
      File.rmdir(dir)

      %{
        exported?: true,
        id: session.id,
        start: stats.start,
        messages: stats.messages,
        subagents: Enum.count(subagents, &(&1.kept > 0)),
        title: custom_title(title),
        skipped: stats.skipped + (subagents |> Enum.map(& &1.skipped) |> Enum.sum())
      }
    end
  end

  defp export_subagent(subagent, dir, rules) do
    dest = Path.join([dir, "subagents", Path.basename(subagent.jsonl)])
    stats = export_jsonl(subagent.jsonl, dest, rules)

    if stats.kept > 0 and subagent.meta do
      meta_dest = Path.join(Path.dirname(dest), Path.basename(subagent.meta))
      export_json(subagent.meta, meta_dest, rules)
    end

    stats
  end

  defp custom_title(%{"customTitle" => title}) when is_binary(title), do: title
  defp custom_title(_title), do: nil

  defp export_jsonl(source, dest, rules) do
    File.mkdir_p!(Path.dirname(dest))

    stats =
      File.open!(dest, [:write, :binary], fn io ->
        source
        |> File.stream!()
        |> Enum.reduce(@no_stats, &export_line(&1, &2, io, rules))
      end)

    if stats.kept == 0, do: File.rm!(dest)
    stats
  end

  defp export_line(line, stats, io, rules) do
    with {:ok, record} <- decode(line),
         %{} = kept <- keep(record) do
      IO.binwrite(io, [JSON.encode!(clean(kept, rules)), ?\n])
      count(stats, kept)
    else
      :error -> %{stats | skipped: stats.skipped + 1}
      :ignore -> stats
      nil -> stats
    end
  end

  # A subagent's meta or a session's title: one JSON object, redacted whole.
  defp export_json(source, dest, rules) do
    case source |> File.read!() |> decode() do
      {:ok, map} ->
        cleaned = clean(map, rules)
        File.mkdir_p!(Path.dirname(dest))
        File.write!(dest, [JSON.encode!(cleaned), ?\n])
        cleaned

      _ ->
        nil
    end
  end

  # A blank line or a JSON value that isn't an object is ignored; a line that
  # doesn't parse (cut off mid-write) is an error, and counted.
  defp decode(line) do
    case String.trim(line) do
      "" ->
        :ignore

      json ->
        case JSON.decode(json) do
          {:ok, %{} = map} -> {:ok, map}
          {:ok, _other} -> :ignore
          {:error, _reason} -> :error
        end
    end
  end

  defp keep(%{"type" => type} = record) when type in @kept_types do
    case Map.take(record, @kept_fields) do
      %{"message" => %{} = message} = kept ->
        %{kept | "message" => Map.take(message, @kept_message_fields)}

      kept ->
        kept
    end
  end

  defp keep(_record), do: nil

  defp count(stats, record) do
    message = if record["type"] in ["user", "assistant"], do: 1, else: 0

    %{
      stats
      | kept: stats.kept + 1,
        messages: stats.messages + message,
        start: earliest(stats.start, record["timestamp"])
    }
  end

  defp earliest(nil, timestamp) when is_binary(timestamp), do: timestamp
  defp earliest(start, timestamp) when is_binary(timestamp), do: min(start, timestamp)
  defp earliest(start, _timestamp), do: start

  defp clean(%{"type" => "image"}, _rules), do: @image_removed
  defp clean(%{"type" => "document"}, _rules), do: @document_removed

  defp clean(%{"type" => "redacted_thinking"} = block, rules),
    do: block |> Map.delete("data") |> clean_map(rules)

  defp clean(%{} = map, rules), do: clean_map(map, rules)
  defp clean(list, rules) when is_list(list), do: Enum.map(list, &clean(&1, rules))
  defp clean(string, rules) when is_binary(string), do: redact(string, rules)
  defp clean(other, _rules), do: other

  defp clean_map(map, rules) do
    map
    |> Map.delete("signature")
    |> Map.new(fn {key, value} -> {key, clean_field(key, value, rules)} end)
  end

  defp clean_field(key, value, rules) when is_binary(value) and value != "" do
    cond do
      key =~ rules.secret_key -> "[redacted]"
      key =~ rules.account_key -> "[account-id]"
      true -> redact(value, rules)
    end
  end

  defp clean_field(_key, value, rules), do: clean(value, rules)

  defp redact(string, rules) do
    Enum.reduce(rules.pipeline, string, fn rule, acc -> rule.(acc) end)
  end

  ## Rules

  # Built once per run, in the moduledoc's order: the regexes, and the
  # identity from flags, git, $HOME and the hostname.
  defp rules(identity, account_ids, private) do
    user = username(identity.home)

    %{
      pipeline:
        Enum.concat([
          image_rules(),
          private_rules(private),
          secret_rules(),
          email_rules(),
          account_rules(account_ids, github_id(identity.email)),
          home_rules(user),
          hostname_rules(identity.hostname),
          name_rules(identity.name),
          username_rules(user)
        ]),
      secret_key: regex("(?:#{@secret_names})$", "i"),
      account_key: ~r/(?:account|organization)_?(?:uuid|id)$/i
    }
  end

  defp image_rules do
    [
      replace_if(
        ["data:image/", "iVBORw0KGgo", "/9j/4AAQ"],
        ~r/data:image\/[A-Za-z0-9.+;=,%\/_-]*|iVBORw0KGgo[A-Za-z0-9+\/=]*|\/9j\/4AAQ[A-Za-z0-9+\/=]*/,
        "[image removed]"
      )
    ]
  end

  defp secret_rules do
    [
      # anthropic-key
      replace_if("sk-ant-", ~r/sk-ant-[A-Za-z0-9_-]{10,}/, "sk-ant-[redacted]"),
      # elevenlabs-key
      replace_if("sk_", ~r/sk_[0-9a-f]{40,}/, "sk_[redacted]"),
      # youtube-channel
      replace_if(
        "UC",
        ~r/(?<![A-Za-z0-9_-])UC[A-Za-z0-9_-]{22}(?![A-Za-z0-9_-])/,
        "[channel-id]"
      ),
      # url-credentials
      replace_if("://", ~r/([a-z][a-z0-9+.-]*:\/\/)[^\/\s:@]+:[^\/\s@]+@/, "\\1[redacted]@"),
      # secret-assignment: upper-case env names, then any-case parameter names
      replace_if(
        "=",
        regex(
          ~S/\b([A-Z0-9_]*(?:KEY|SECRET|TOKEN|PASSWORD|PASS|DATABASE_URL|ACCESS_CODE)[A-Z0-9_]*)=/ <>
            secret_value(~S/[^\s"']+/)
        ),
        "\\1=[redacted]"
      ),
      replace_if(
        "=",
        regex(
          ~S/(?<![A-Za-z0-9_-])([A-Za-z0-9_-]*(?:api[_-]?key|token|secret|password))=/ <>
            secret_value(~S/[^\s"']+/),
          "i"
        ),
        "\\1=[redacted]"
      ),
      # secret-header: `Name: value`; markdown emphasis around the colon is
      # kept, an auth scheme goes with the value
      replace_if(
        ":",
        regex(
          ~S/(?<![A-Za-z0-9_-])([A-Za-z0-9_-]*(?:api[_-]?key|token|secret|password|authorization)\**\s*:\s*)/ <>
            ~S/(?:\*+\s*)?(?:(?:bearer|basic|token)\s+)?/ <> secret_value(~S/[^\s"',;)}]+/),
          "i"
        ),
        "\\1[redacted]"
      ),
      # secret-json-field: a quoted value under a secret-named key in JSON,
      # map or keyword text (`"k": "v"`, `'k': 'v'`, `"k" => "v"`) or in a
      # tuple (`{"k", "v"}`). The value runs to the quote that matches its
      # opening one, however deeply it's escaped; placeholders stay.
      replace_if(
        ["\"", "'"],
        regex(
          "((?:#{@secret_names})" <>
            ~S/\\*["']?\s*(?::|=>)\s*(\\*)(["']))(?![$<{\[]|\2\3)(?:(?!\2\3).)+/,
          "i"
        ),
        "\\1[redacted]"
      ),
      replace_if(
        "{",
        regex(
          ~S/(\{\s*\\*["'][A-Za-z0-9_-]*/ <>
            "(?:#{@secret_names})" <>
            ~S/\\*["']\s*,\s*(\\*)(["']))(?![$<{\[]|\2\3)(?:(?!\2\3).)+/,
          "i"
        ),
        "\\1[redacted]"
      ),
      # webhook-path
      replace_if("/api/deploy/", ~r/\/api\/deploy\/[A-Za-z0-9_-]{8,}/, "/api/deploy/[redacted]"),
      # base64, before token: its `+` and `/` would split a secret into runs
      # too short for the token rule
      run_rule(~r/(?<![A-Za-z0-9+\/_-])[A-Za-z0-9+\/_-]{40,}={0,2}/, 40, &base64?/1),
      # token
      run_rule(~r/[A-Za-z0-9_-]{32,}/, 32, &token?/1)
    ]
  end

  defp secret_value(bare), do: "(?:" <> @quoted_value <> "|" <> @bare_start <> bare <> ")"

  # Starting only where a run of address characters starts finds the same
  # addresses, and keeps a long run linear.
  defp email_rules do
    [
      replace_if(
        "@",
        ~r/(?<![A-Za-z0-9._%+-])[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/,
        &email/1
      )
    ]
  end

  # Keyed values of any length, then the collected values anywhere, then the
  # GitHub id.
  defp account_rules(account_ids, github_id) do
    keyed =
      replace_if(
        ~s("),
        ~r/((?:account|organization)_?(?:uuid|id)\\*"\s*:\s*(\\*)")(?:(?!\2").)+/i,
        "\\1[account-id]"
      )

    collected = if account_ids == [], do: [], else: [replace_all(account_ids, "[account-id]")]
    github = if github_id, do: [replace_words([github_id], "", "[account-id]")], else: []
    [keyed | collected] ++ github
  end

  defp home_rules(nil), do: []

  defp home_rules(user) do
    user = escape(user)

    [
      replace_if(["/Users/", "/home/"], regex("/(?:Users|home)/#{user}" <> @word_after), "~"),
      replace_if(["%2F", "%2f"], regex("%2F(?:Users|home)%2F#{user}" <> @word_after, "i"), "~"),
      replace_if("-Users-", regex("-Users-#{user}-"), "-~-")
    ]
  end

  defp private_rules([]), do: []
  defp private_rules(strings), do: [replace_all(strings, "[private]")]

  defp hostname_rules(hostname) do
    if String.length(hostname) < 4 or String.downcase(hostname) =~ ~r/^localhost(\.|$)/,
      do: [],
      else: [replace_words([escape(hostname)], "i", "[hostname]")]
  end

  defp name_rules(name) do
    words = String.split(name)
    parts = words |> Enum.filter(&(String.length(&1) >= 3)) |> Enum.uniq()

    full =
      if length(words) > 1,
        do: [replace_words([Enum.map_join(words, "\\s+", &escape/1)], "i", "[name]")],
        else: []

    each_part =
      if parts == [], do: [], else: [replace_words(Enum.map(parts, &escape/1), "i", "[name]")]

    full ++ each_part
  end

  defp username_rules(nil), do: []
  defp username_rules(user), do: [replace_words([escape(user)], "", "user")]

  # The regex runs only on strings that contain one of the needles.
  defp replace_if(needles, regex, replacement) do
    needles = :binary.compile_pattern(List.wrap(needles))

    fn string ->
      if :binary.match(string, needles) == :nomatch,
        do: string,
        else: Regex.replace(regex, string, replacement)
    end
  end

  defp replace_all(literals, replacement) do
    literals = :binary.compile_pattern(literals)
    &String.replace(&1, literals, replacement)
  end

  defp replace_words(alternatives, flags, replacement) do
    words = regex(@word_before <> "(?:#{Enum.join(alternatives, "|")})" <> @word_after, flags)
    &Regex.replace(words, &1, replacement)
  end

  # Replaces each run the regex finds with [redacted-token] when secret? says
  # it looks like one.
  defp run_rule(regex, min_size, secret?) do
    redact = fn run -> if secret?.(run), do: "[redacted-token]", else: run end

    fn string ->
      if byte_size(string) < min_size, do: string, else: Regex.replace(regex, string, redact)
    end
  end

  defp token?(run) do
    mixed?(run) and not String.starts_with?(run, ~w(toolu_ srvtoolu_ msg_ req_ call_))
  end

  # Split by `+` and `/`, one segment must be long and mixed, as in a real
  # secret; a path's segments rarely mix upper case, lower case and digits.
  defp base64?(run) do
    case String.split(run, ["+", "/"]) do
      [_no_separator] -> false
      segments -> Enum.any?(segments, &(byte_size(&1) >= 16 and mixed?(&1)))
    end
  end

  # Whether a run has an upper-case letter, a lower-case letter and a digit.
  defp mixed?(run), do: mixed?(run, false, false, false)

  defp mixed?(_rest, true, true, true), do: true

  defp mixed?(<<c, rest::binary>>, _upper, lower, digit) when c in ?A..?Z,
    do: mixed?(rest, true, lower, digit)

  defp mixed?(<<c, rest::binary>>, upper, _lower, digit) when c in ?a..?z,
    do: mixed?(rest, upper, true, digit)

  defp mixed?(<<c, rest::binary>>, upper, lower, _digit) when c in ?0..?9,
    do: mixed?(rest, upper, lower, true)

  defp mixed?(<<_c, rest::binary>>, upper, lower, digit), do: mixed?(rest, upper, lower, digit)
  defp mixed?(<<>>, _upper, _lower, _digit), do: false

  defp email(address) do
    lower = String.downcase(address)
    [_local, domain] = String.split(lower, "@", parts: 2)

    if lower == "noreply@anthropic.com" or domain in ~w(example.com example.org example.net),
      do: address,
      else: "[email]"
  end

  defp github_id(email) do
    case Regex.run(~r/^(\d+)\+[^@]+@users\.noreply\.github\.com$/i, email) do
      [_email, id] -> id
      nil -> nil
    end
  end

  defp username(home) do
    user = home |> String.trim_trailing("/") |> Path.basename()
    if user =~ ~r/^[A-Za-z0-9._-]+$/ and user not in [".", ".."], do: user
  end

  defp regex(source, flags \\ ""), do: Regex.compile!(source, flags)
  defp escape(text), do: Regex.escape(text)

  ## Index and helpers

  defp write_index(path, out_name, sessions) do
    rows =
      sessions
      |> Enum.sort_by(&{&1.start || "", &1.id})
      |> Enum.map(fn s ->
        date = if s.start, do: String.slice(s.start, 0, 10), else: ""
        link = "[#{String.slice(s.id, 0, 8)}](#{out_name}/#{s.id}.jsonl)"
        "| #{date} | #{link} | #{cell(s.title)} | #{s.messages} | #{s.subagents} |\n"
      end)

    File.write!(path, [index_header(out_name), rows])
  end

  defp index_header(out_name) do
    """
    #{@index_title}

    The Claude Code sessions that built uform, one JSONL file per session in \
    `#{out_name}/`, with the subagents each session dispatched under \
    `#{out_name}/<session>/subagents/`. Exported by `scripts/export_agent_logs.exs` \
    and checked for leaks by `scripts/check_logs_clean.sh`.

    - **Kept:** user, assistant and system messages (text, thinking, tool calls \
    and tool results) with their ids, parents and timestamps, each session's \
    title, and each subagent's type and task.
    - **Removed:** images, documents, thinking signatures and redacted thinking, \
    token usage, internal records (API requests, queue and data-flow records, \
    attachments), working directories, branches and raw tool-result metadata.
    - **Redacted:** keys, tokens, passwords and other secrets, credentials in \
    URLs, email addresses, account and organization IDs, home paths, the \
    machine's name, and the owner's name and username.

    | Started | Session | Title | Messages | Subagents |
    |---|---|---|---|---|
    """
  end

  defp cell(title) when is_binary(title) do
    title |> String.split() |> Enum.join(" ") |> String.replace("|", "\\|")
  end

  defp cell(_title), do: ""

  defp existing(path), do: if(File.regular?(path), do: path)

  defp ls(dir) do
    case File.ls(dir) do
      {:ok, names} -> Enum.sort(names)
      {:error, _reason} -> []
    end
  end

  defp du(dir) do
    dir
    |> ls()
    |> Enum.map(fn name ->
      path = Path.join(dir, name)
      if File.dir?(path), do: du(path), else: File.stat!(path).size
    end)
    |> Enum.sum()
  end

  defp fail(message) do
    IO.puts(:stderr, "export_agent_logs: " <> message)
    System.halt(1)
  end
end

ExportAgentLogs.main(System.argv())
