# Live LLM calls cost money and need a key: run them with `mix test --only live_llm`.
#
# `assert_receive` and `render_async/1` wait up to `assert_receive_timeout`,
# 100 ms by default. A coach call's task takes 5-35 ms here, but on a loaded
# CI runner it took over 100 ms, and a test failed with "expected async
# processes to finish within 100ms". A second is a ceiling, not a wait: a
# test that passes returns as soon as its message or task arrives.
ExUnit.start(exclude: [:live_llm], assert_receive_timeout: 1_000)
Ecto.Adapters.SQL.Sandbox.mode(Uform.Repo, :manual)

Mox.defmock(Uform.LLM.Mock, for: Uform.LLM)
