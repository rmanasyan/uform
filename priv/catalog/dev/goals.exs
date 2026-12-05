# Goal templates: %{key, kind, title, targets: [{skill, level, importance}]}.
[
  # Roles
  %{
    key: "elixir-backend-developer",
    kind: :role,
    title: "Elixir Backend Developer",
    targets: [
      {"elixir", 3, :core},
      {"phoenix", 3, :core},
      {"ecto", 3, :core},
      {"otp", 2, :core},
      {"exunit", 2, :core},
      {"postgresql", 3, :core},
      {"rest-api", 3, :core},
      {"git", 3, :core},
      {"liveview", 2, :recommended},
      {"docker", 2, :recommended},
      {"linux", 2, :recommended},
      {"github-actions", 2, :recommended}
    ]
  },
  %{
    key: "frontend-developer",
    kind: :role,
    title: "Frontend Developer",
    targets: [
      {"html", 3, :core},
      {"css", 3, :core},
      {"javascript", 3, :core},
      {"typescript", 2, :core},
      {"reactjs", 3, :core},
      {"git", 2, :core},
      {"jest", 2, :recommended},
      {"tailwind", 2, :recommended},
      {"nextjs", 2, :recommended}
    ]
  },
  %{
    key: "fullstack-typescript-developer",
    kind: :role,
    title: "Fullstack TypeScript Developer",
    targets: [
      {"typescript", 3, :core},
      {"reactjs", 3, :core},
      {"nodejs", 3, :core},
      {"postgresql", 2, :core},
      {"rest-api", 3, :core},
      {"git", 3, :core},
      {"nextjs", 2, :recommended},
      {"docker", 2, :recommended},
      {"jest", 2, :recommended}
    ]
  },
  %{
    key: "python-backend-developer",
    kind: :role,
    title: "Python Backend Developer",
    targets: [
      {"python", 3, :core},
      {"fastapi", 3, :core},
      {"postgresql", 3, :core},
      {"rest-api", 3, :core},
      {"git", 3, :core},
      {"docker", 2, :core},
      {"redis", 2, :recommended},
      {"github-actions", 2, :recommended}
    ]
  },
  %{
    key: "devops-engineer",
    kind: :role,
    title: "DevOps Engineer",
    targets: [
      {"linux", 3, :core},
      {"bash", 3, :core},
      {"git", 3, :core},
      {"docker", 3, :core},
      {"kubernetes", 3, :core},
      {"terraform", 2, :core},
      {"github-actions", 3, :core},
      {"aws", 2, :recommended},
      {"grafana", 2, :recommended}
    ]
  },
  %{
    key: "data-engineer",
    kind: :role,
    title: "Data Engineer",
    targets: [
      {"sql", 4, :core},
      {"python", 3, :core},
      {"data-engineering", 3, :core},
      {"postgresql", 3, :core},
      {"git", 2, :core},
      {"docker", 2, :recommended},
      {"pandas", 3, :recommended},
      {"aws", 2, :recommended}
    ]
  },
  %{
    key: "ai-engineer",
    kind: :role,
    title: "AI Engineer",
    targets: [
      {"python", 3, :core},
      {"machine-learning", 2, :core},
      {"ai-engineering", 3, :core},
      {"prompt-engineering", 3, :core},
      {"rag", 3, :core},
      {"openai-api", 3, :core},
      {"langchain", 2, :recommended},
      {"git", 2, :recommended}
    ]
  },
  %{
    key: "qa-automation-engineer",
    kind: :role,
    title: "QA Automation Engineer",
    targets: [
      {"qa", 3, :core},
      {"automation-testing", 3, :core},
      {"javascript", 2, :core},
      {"playwright", 3, :core},
      {"git", 2, :core},
      {"postman", 2, :recommended},
      {"cypress", 2, :recommended},
      {"jenkins", 2, :recommended}
    ]
  },
  # Projects
  %{
    key: "rest-api-service",
    kind: :project,
    title: "Build and deploy a REST API service",
    targets: [
      {"rest-api", 3, :core},
      {"postgresql", 2, :core},
      {"jwt", 2, :core},
      {"git", 2, :core},
      {"docker", 2, :core},
      {"github-actions", 2, :recommended}
    ]
  },
  %{
    key: "realtime-web-app",
    kind: :project,
    title: "Build a realtime web app",
    targets: [
      {"liveview", 3, :core},
      {"phoenix", 3, :core},
      {"elixir", 2, :core},
      {"postgresql", 2, :core},
      {"tailwind", 2, :recommended},
      {"git", 2, :recommended}
    ]
  },
  %{
    key: "mobile-app",
    kind: :project,
    title: "Ship a cross-platform mobile app",
    targets: [
      {"javascript", 3, :core},
      {"reactjs", 2, :core},
      {"react-native", 3, :core},
      {"firebase", 2, :core},
      {"git", 2, :core},
      {"typescript", 2, :recommended}
    ]
  },
  %{
    key: "rag-chatbot",
    kind: :project,
    title: "Build a RAG chatbot",
    targets: [
      {"python", 2, :core},
      {"openai-api", 2, :core},
      {"rag", 3, :core},
      {"prompt-engineering", 2, :core},
      {"langchain", 2, :recommended},
      {"docker", 1, :recommended}
    ]
  },
  # Stacks
  %{
    key: "elixir-phoenix-stack",
    kind: :stack,
    title: "Elixir and Phoenix stack",
    targets: [
      {"elixir", 3, :core},
      {"phoenix", 3, :core},
      {"ecto", 2, :core},
      {"otp", 2, :recommended},
      {"exunit", 2, :recommended}
    ]
  },
  %{
    key: "mern-stack",
    kind: :stack,
    title: "MERN stack",
    targets: [
      {"mongodb", 2, :core},
      {"expressjs", 3, :core},
      {"reactjs", 3, :core},
      {"nodejs", 3, :core},
      {"javascript", 3, :core}
    ]
  },
  %{
    key: "nextjs-postgres-stack",
    kind: :stack,
    title: "Next.js and PostgreSQL stack",
    targets: [
      {"nextjs", 3, :core},
      {"reactjs", 3, :core},
      {"typescript", 3, :core},
      {"postgresql", 2, :core},
      {"tailwind", 2, :recommended}
    ]
  },
  %{
    key: "django-stack",
    kind: :stack,
    title: "Django stack",
    targets: [
      {"python", 3, :core},
      {"django", 3, :core},
      {"postgresql", 2, :core},
      {"redis", 2, :recommended},
      {"docker", 2, :recommended}
    ]
  },
  %{
    key: "dotnet-stack",
    kind: :stack,
    title: ".NET stack",
    targets: [
      {"csharp", 3, :core},
      {"dotnet-core", 3, :core},
      {"mssql", 2, :core},
      {"azure", 2, :recommended},
      {"git", 2, :recommended}
    ]
  },
  %{
    key: "rust-systems-stack",
    kind: :stack,
    title: "Rust systems stack",
    targets: [
      {"rust", 3, :core},
      {"cargo", 3, :core},
      {"tokio", 2, :core},
      {"linux", 2, :recommended},
      {"git", 2, :recommended}
    ]
  }
]
