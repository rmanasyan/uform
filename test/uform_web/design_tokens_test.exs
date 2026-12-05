defmodule UformWeb.DesignTokensTest do
  @moduledoc """
  Guards the design tokens in `assets/css/app.css` (docs/design.md, D9).

  Every text and fill pair must pass WCAG 2.2 AA, read from the `@theme`
  block (the app is light only, so there is one set of values). The type
  tokens must name the self-hosted faces.
  """
  use ExUnit.Case, async: true

  @css_path Path.expand("../../assets/css/app.css", __DIR__)
  @fonts_dir Path.expand("../../priv/static/fonts", __DIR__)

  # {foreground, background, minimum ratio}
  @pairs [
    # Running text on the page, on panels and in wells.
    {"ink", "canvas", 4.5},
    {"ink", "surface", 4.5},
    {"ink", "sunk", 4.5},
    {"ink-muted", "canvas", 4.5},
    {"ink-muted", "surface", 4.5},
    {"ink-muted", "sunk", 4.5},
    {"ink-faint", "canvas", 4.5},
    {"ink-faint", "surface", 4.5},
    {"ink-faint", "sunk", 4.5},
    # Signal colours used as text: links and the wordmark's u, readings, done, errors.
    {"primary", "canvas", 4.5},
    {"primary", "surface", 4.5},
    {"cool", "canvas", 4.5},
    {"cool", "surface", 4.5},
    {"ok", "canvas", 4.5},
    {"ok", "surface", 4.5},
    {"danger", "canvas", 4.5},
    {"danger", "surface", 4.5},
    # Text on solid fills.
    {"primary-ink", "primary", 4.5},
    {"primary-ink", "primary-hover", 4.5},
    {"sun-ink", "sun", 4.5},
    {"danger-ink", "danger", 4.5},
    {"danger-ink", "danger-hover", 4.5},
    # Text on soft tints.
    {"primary-soft-ink", "primary-soft", 4.5},
    {"sun-soft-ink", "sun-soft", 4.5},
    {"danger-soft-ink", "danger-soft", 4.5},
    {"warn-soft-ink", "warn-soft", 4.5},
    {"ai-soft-ink", "ai-soft", 4.5},
    {"cool-soft-ink", "cool-soft", 4.5},
    {"ok-soft-ink", "ok-soft", 4.5},
    # The current step's row (bg-sun-soft) holds a whole step: running text,
    # the struck baseline, the cool saving and the amber skill it came from.
    {"ink", "sun-soft", 4.5},
    {"ink-muted", "sun-soft", 4.5},
    {"ink-faint", "sun-soft", 4.5},
    {"primary", "sun-soft", 4.5},
    {"cool", "sun-soft", 4.5},
    # Control edges (WCAG 1.4.11, non-text contrast).
    {"line-strong", "surface", 3.0},
    {"line-strong", "canvas", 3.0},
    {"line-strong", "sunk", 3.0}
  ]

  for {fg, bg, min} <- @pairs do
    test "#{fg} on #{bg} reaches #{min}:1" do
      colours = hex_colours(theme_block())
      ratio = contrast(fetch!(colours, unquote(fg)), fetch!(colours, unquote(bg)))

      assert ratio >= unquote(min),
             "#{unquote(fg)} on #{unquote(bg)} is #{Float.round(ratio, 2)}:1"
    end
  end

  test "the app is light only: no dark theme block or variant" do
    refute css() =~ "data-theme"
    refute css() =~ "@custom-variant dark"
    assert css() =~ ~r/:root\s*\{[^}]*color-scheme:\s*light;/
  end

  test "the type tokens name the theme's faces" do
    theme = theme_block()

    assert theme =~ ~r/--font-sans:[^;]*"Host Grotesk"/
    assert theme =~ ~r/--font-display:[^;]*"Host Grotesk"/
    assert theme =~ ~r/--font-mono:[^;]*"Atkinson Hyperlegible Mono"/
  end

  test "both faces are self-hosted, with their licences beside them" do
    faces = [
      {"Host Grotesk", "host-grotesk-latin-wght.woff2", "OFL-HostGrotesk.txt"},
      {"Atkinson Hyperlegible Mono", "atkinson-hyperlegible-mono-latin-wght.woff2",
       "OFL-AtkinsonHyperlegibleMono.txt"}
    ]

    for {family, file, licence} <- faces do
      face = ~r/@font-face\s*\{[^}]*font-family:\s*"#{family}";[^}]*url\("\/fonts\/#{file}"\)/
      assert css() =~ face, "no @font-face for #{family} pointing at /fonts/#{file}"
      assert File.exists?(Path.join(@fonts_dir, file))
      assert File.read!(Path.join(@fonts_dir, licence)) =~ "SIL Open Font License"
    end
  end

  ## Parsing

  defp css, do: File.read!(@css_path)

  defp theme_block, do: block_after(css(), "@theme {")

  defp hex_colours(block) do
    ~r/--color-([a-z0-9-]+):\s*(#[0-9a-fA-F]{6})\s*;/
    |> Regex.scan(block, capture: :all_but_first)
    |> Map.new(fn [name, hex] -> {name, hex} end)
  end

  defp fetch!(colours, name) do
    case Map.fetch(colours, name) do
      {:ok, hex} -> hex
      :error -> flunk("no --color-#{name}: #rrggbb; token")
    end
  end

  # The text of the block that `opener` starts, up to its matching brace.
  defp block_after(css, opener) do
    case String.split(css, opener, parts: 2) do
      [_, rest] -> take_block(rest, 1, [])
      [_] -> flunk("no #{opener} block in app.css")
    end
  end

  defp take_block(<<"}", _::binary>>, 1, acc), do: acc |> Enum.reverse() |> IO.iodata_to_binary()
  defp take_block(<<"}", rest::binary>>, depth, acc), do: take_block(rest, depth - 1, ["}" | acc])
  defp take_block(<<"{", rest::binary>>, depth, acc), do: take_block(rest, depth + 1, ["{" | acc])

  defp take_block(<<c::utf8, rest::binary>>, depth, acc),
    do: take_block(rest, depth, [<<c::utf8>> | acc])

  defp take_block(<<>>, _depth, _acc), do: flunk("unclosed block in app.css")

  ## WCAG 2.2 contrast

  defp contrast(a, b) do
    [lo, hi] = Enum.sort([luminance(a), luminance(b)])
    (hi + 0.05) / (lo + 0.05)
  end

  defp luminance("#" <> hex) do
    [r, g, b] =
      for <<pair::binary-size(2) <- hex>> do
        channel(String.to_integer(pair, 16) / 255)
      end

    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp channel(c) when c <= 0.04045, do: c / 12.92
  defp channel(c), do: :math.pow((c + 0.055) / 1.055, 2.4)
end
