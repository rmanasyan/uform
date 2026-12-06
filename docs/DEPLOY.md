# Deploying uform

uform is deployed to `https://uform.mnsn.pro` as a Docker image of an Elixir release, built and served by Dokploy on a self-managed VPS (decision D13 in the [work log](../.worklog/README.md)).

- The image comes from the repo's `Dockerfile`, made with `mix phx.gen.release --docker`. Dokploy builds it from `main`; nothing is built locally.
- The container starts `bin/server`, which runs `bin/migrate` (every pending Ecto migration) and then starts the app on `PORT` (4000 by default). A failed migration stops the start, so a broken release never serves traffic.
- The app reads its configuration from environment variables when it boots (`config/runtime.exs`). It refuses to start without `PHX_HOST`, `SECRET_KEY_BASE`, `DATABASE_URL`, `SMTP_USERNAME`, `SMTP_PASSWORD` or `MAIL_FROM`.

## Environment

Secrets are pasted by hand into the application's Environment tab in Dokploy, and never go into the repo or a chat. The others are plain settings.

| Variable | Secret | Value |
|---|---|---|
| `ANTHROPIC_API_KEY` | yes | The Anthropic API key. Without it every AI feature shows its fallback. |
| `SECRET_KEY_BASE` | yes | Signs and encrypts cookies. Generate one with `mix phx.gen.secret`. |
| `DATABASE_URL` | yes | The internal connection URL from Dokploy's Postgres page. Ecto reads the `postgresql://…` form as is. |
| `SMTP_USERNAME` | yes | The full iCloud Mail address of the sending account, such as `name@icloud.com`. |
| `SMTP_PASSWORD` | yes | An app-specific password for that account, made at account.apple.com under Sign-in and security. Never the account password. |
| `MAIL_FROM` | yes | The sender of login links. It must be an address the account can send from: its iCloud address, an alias, or an iCloud+ custom-domain address. The name shown is "uform". |
| `PHX_HOST` | no | `uform.mnsn.pro`. Used in links and for the WebSocket origin check. |
| `UFORM_LLM_MODEL` | no | Defaults to `claude-opus-5-5`. |
| `UFORM_LLM_DAILY_TOKENS` | no | Daily token cap across all LLM calls. Defaults to `200000`. |
| `UFORM_CHAOS` | no | `1` shows the LLM fault-injection panel (used in the demo). Defaults to `0`. |
| `UFORM_PROXY_HOPS` | no | Proxies in front of the app: `1` for Dokploy's Traefik (the default), `2` behind a CDN. The demo limit reads the visitor's address that many entries from the right of `X-Forwarded-For`. |
| `POOL_SIZE` | no | Database connections. Defaults to `10`. |

A change to any variable takes effect on the next deploy or restart.

## DNS

Create an `A` record (and an `AAAA` record if the VPS has IPv6) for `uform.mnsn.pro` that points at the VPS.

- Keep it DNS only, with no CDN or proxy in front (for Cloudflare, the grey cloud). Dokploy's Traefik terminates HTTPS with a Let's Encrypt certificate.
- Wait until `dig +short uform.mnsn.pro` returns the VPS address before adding the domain in Dokploy, so the certificate can be issued.

## Dokploy

uform was provisioned through Dokploy's REST API, with the API key kept in the git-ignored `.env.deploy` (`DOKPLOY_URL`, `DOKPLOY_API_KEY`). Every call is `POST $DOKPLOY_URL/api/<procedure>` with a JSON body, or `GET` with query parameters, and the header `x-api-key`. Ids come back in each response; none are recorded here. The same steps work in the Dokploy UI.

1. `project.create` with `name: "uform"`. Its response holds the default `production` environment's id.
2. `postgres.create` in that environment: `name: "uform-db"`, `databaseName` and `databaseUser` `"uform"`, `dockerImage: "postgres:18"`, and a `databasePassword` generated inside the call (`openssl rand -hex 24`) so it never appears in a terminal. Then `postgres.deploy`. Dokploy adds a suffix to the service name; its Postgres page shows the internal connection URL that becomes `DATABASE_URL`.
3. `application.create` in the same environment (`name: "uform-app"`), then:
   - `application.saveGithubProvider`: owner and repository of the GitHub repo, `branch: "main"`, `buildPath: "/"`, `triggerType: "push"`, and the `githubId` from `github.githubProviders` (Dokploy's GitHub app must be installed on the repo);
   - `application.saveBuildType`: `buildType: "dockerfile"`, `dockerfile: "Dockerfile"`, `dockerContextPath: "."`;
   - `application.update` with `autoDeploy: true`, so every push to `main` deploys.
4. `domain.create`: `host: "uform.mnsn.pro"`, `path: "/"`, `port: 4000`, `https: true`, `certificateType: "letsencrypt"`, `domainType: "application"`.
5. `application.saveEnvironment` with the non-secret variables only. This call replaces the whole environment, so it's never used once secrets are in. `SECRET_KEY_BASE` was generated and saved in the same way as the database password. The other secrets were pasted by hand in the Environment tab.
6. `application.deploy`, then `deployment.all?applicationId=…` until the newest deployment's `status` is `done`. A first build takes about a minute and a half; later ones reuse the cached layers.
7. Check `https://uform.mnsn.pro`: the landing page loads over HTTPS with `strict-transport-security`, "Try the demo" opens a guest's path, and a magic-link login works (below).

Responses from `application.one`, `postgres.one` and similar include the environment, passwords and the app's deploy-webhook token. Filter them (for example with `jq`) before printing.

## SMTP smoke test

After the first deploy, and after any change to the SMTP variables:

1. Open `https://uform.mnsn.pro/users/register` and sign up with an address you can read. Log-in only mails addresses that already have an account, and says the same thing either way, so use log-in only once that account exists.
2. The email should arrive within a minute, from `MAIL_FROM`. Check the spam folder too. Its link should log you in.

If it doesn't arrive, send one by hand from a shell in the running container (Dokploy's terminal for the app), which prints the result:

```sh
/app/bin/uform rpc 'IO.inspect(Uform.Mailer.deliver(Swoosh.Email.new(to: "you@example.com", from: Application.fetch_env!(:uform, :mail_from), subject: "uform SMTP check", text_body: "It works.")))'
```

- `{:ok, _}`: the relay took the mail, so look at spam filtering or the recipient's side.
- An error with `535` or `authentication`: `SMTP_USERNAME` isn't the full iCloud address, or `SMTP_PASSWORD` isn't a current app-specific password.
- An error with `550` or `553`: iCloud won't send from `MAIL_FROM` for this account.
- A TLS or certificate error: the container can't verify `smtp.mail.me.com`. The image installs `ca-certificates`; check outbound port 587 is open on the VPS.

The guest demo doesn't send email, so judges can use the app while mail is being fixed.

## Rolling back

- **Code:** revert the bad commit on `main` and push. Auto-deploy builds and starts the previous code; Dokploy's Deploy button does the same by hand.
- **Migrations:** `bin/server` only migrates forward. If the bad release ran a migration the previous code can't work with, roll it back from the running container before you deploy the revert:

  ```sh
  /app/bin/uform eval 'Uform.Release.rollback(Uform.Repo, <version>)'
  ```

  Replace `<version>` with the version to roll back to: the timestamp of the newest migration the previous code has (see `priv/repo/migrations`).
- **Configuration:** a bad variable only needs fixing in the Environment tab, then a redeploy.
