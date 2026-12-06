# Live LLM calls cost money and need a key: run them with `mix test --only live_llm`.
ExUnit.start(exclude: [:live_llm])
Ecto.Adapters.SQL.Sandbox.mode(Uform.Repo, :manual)

Mox.defmock(Uform.LLM.Mock, for: Uform.LLM)
