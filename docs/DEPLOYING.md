This guide will explain the process of deploying the latest version of EBWiki to production.  

**Important Note: If you are on a computer with the Windows Operating System, you must execute the following commands within the Windows Powershell or Command Prompt terminals, even if Windows Subsytem for Linux is installed.**

# Table of Contents

1. [Prerequisites](#prerequisites)
2. [Deploy to Heroku](#deploy-to-heroku)
3. [Handling the Database](#handling-the-database)
4. [Search indexes](#search-indexes)

## Prerequisites
Before getting started, install a copy of the Heroku CLI on your computer.  You can find the installation instructions at the link below:

[Heroku CLI](https://devcenter.heroku.com/categories/command-line)

Once you've installed the CLI, login in the terminal using the following command:

```
heroku login
```

Enter the email and password associated with your Heroku account when prompted.  Next, either create a new ssh key or upload an existing one when prompted.

## Deploy to Heroku
In your terminal, navigate to the EBWiki directory, and pull the latest version of the main branch.

If you need to add a remote to your local repository , use the following command:

```
heroku git:remote -a ebwiki
```

Deploy your app to Heroku using the following command:

```
git push heroku main
```

## Handling the Database
Now that you've successfully pushed your main branch to the remote, migrate the database:

```
heroku run rake db:migrate
```

If there are any changes to the database, then it's a good time to refresh the production backup stored on the repo.  To create a new backup and download it, use the following commands:

```
heroku pg:backups:capture
heroku pg:backups:download
```

In another terminal, delete the old production backup and rename the latest one from `latest.dump` to `MM_YYYY.dump`, with the appropriate values filled in. 

## Search indexes

Case search lives in Postgres (`cases.tsv` with a GIN index). After
`db:migrate` on deploy, no separate search reindex step is required.

### Release tasks and migrations

Railway staging runs `release-tasks.sh` as the pre-deploy command
(`railway.toml`); Heroku uses the same script via the `release:` process type
in `Procfile`. The script runs `bundle exec rails db:migrate` only. It uses
`set -euo pipefail`, so a failed migration exits nonzero. Whether that failure
blocks the new image depends on the platform's treatment of the script's exit
status.

And with that, we're done!

## Putting a deployment behind a login (HTTP Basic auth)

Any deployment except staging (see below) can ask visitors for a username and
password. The check lives in `lib/env_basic_auth.rb` and is off until you
switch it on with environment variables:

| Variable | What it does |
| --- | --- |
| `BASIC_AUTH_ENABLED` | `true`, `1`, `yes` or `on` turns the login on. Anything else leaves it off. |
| `BASIC_AUTH_USERNAME` | The login name. |
| `BASIC_AUTH_PASSWORD` | The password. Keep it in Railway or Doppler, never in code. |
| `BASIC_AUTH_REALM` | Optional name the browser shows. Defaults to `EBWiki`. |

If the login is on but the username or password is blank, every page answers
401, so a half-finished setup never leaves the site open. Only `GET` and `HEAD`
on `/up` stay open so the platform's health check keeps passing; other methods
on `/up` still ask for a login.

On Railway, set the variables on the service and it redeploys by itself:

```sh
railway variables --service ebwiki-web \
  --set BASIC_AUTH_ENABLED=true \
  --set BASIC_AUTH_USERNAME=ebwiki \
  --set "BASIC_AUTH_PASSWORD=$(openssl rand -base64 24)"
```

To turn the login off again, set `BASIC_AUTH_ENABLED=false`.

If a CDN (for example Cloudflare) sits in front of the host, purge that host's
cache right after you turn the login on. Otherwise visitors may keep seeing pages
that were cached before the login existed, until those entries expire. Use the
Cloudflare dashboard (**Caching** then **Configuration** then **Purge Cache**),
or the [Cloudflare purge cache API](https://developers.cloudflare.com/cache/how-to/purge-cache/).
Purge everything for the host, or at least the URLs you know were public.

The login does not ask for a password over plain HTTP. Where Rails forces HTTPS
(`config.force_ssl`, on in production), Rails' own redirect sends an `http://`
visitor to `https://` before the login runs, exactly as on `main`. Where Rails
does not force HTTPS, the login does that redirect itself. Either way, behind a
proxy that ends HTTPS, the app learns the original scheme from the proxy's
headers, as Rails does. Rack reads four of them: `X-Forwarded-Proto`,
`Forwarded` (its `proto=` part), `X-Forwarded-SSL` and, when `X-Forwarded-Proto`
is missing or holds no scheme Rack recognises, `X-Forwarded-Scheme`. This only
holds when the proxy controls those headers: it removes any of them the visitor
sent, and sets `X-Forwarded-Proto` either to the scheme the visitor really used
(`http` or `https`), or to a constant `https` only if it already redirects or
refuses plain HTTP before forwarding. Otherwise a visitor on plain HTTP can
claim to be on HTTPS. Railway's edge redirects plain HTTP and always sets
`X-Forwarded-Proto` to `https`; check that a proxy in front of any other
deployment does one of the two.

When the login does the redirect itself (no `force_ssl`), it uses the
request's own `Host` header, ignores `X-Forwarded-Host`, and answers
`400 Bad Request` when the `Host` header is missing or not a valid host name.
Rails' redirect in production follows its own rules for both.

Answers to a signed-in visitor are marked `Cache-Control: private`, so a CDN or
proxy cache in front of the site is told not to keep a copy for the next
visitor. The visitor's own browser still caches them as usual.

The login is part of the app's code, not of the platform. If you roll a
protected deployment back to a build from before this feature, the site opens
up again even though the variables are still set. Before you roll back that
far, protect it another way (for example, remove its public domain).

Staging has its own older login (`STAGING_USERNAME` / `STAGING_PASSWORD`, see
`lib/staging_basic_auth.rb`), so this login is never installed there, even if
`BASIC_AUTH_ENABLED` is set. Two logins with different passwords would lock
everyone out.

### Manual test

1. Open the site in a private browser window. The browser asks for a login.
2. Press Cancel. The page reads `Unauthorized`.
3. Reload and enter the username and password. The home page loads.
4. From a terminal, `curl -sI https://<host>/` shows `HTTP/2 401` and a
   `www-authenticate: Basic realm="EBWiki"` header.
5. `curl -sI -u "<user>" https://<host>/`, with the password typed at curl's
   prompt so it stays out of your shell history, shows `HTTP/2 200`.
6. `curl -sI https://<host>/up` shows `HTTP/2 200` with no login. `curl -sI -X POST https://<host>/up` shows `HTTP/2 401`.
7. `curl -sI http://<host>/cases` shows a `301` with
   `location: https://<host>/cases` and no `www-authenticate` header.
