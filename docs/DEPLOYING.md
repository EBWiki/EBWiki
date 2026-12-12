This guide will explain the process of deploying the latest version of EBWiki to production.  

**Important Note: If you are on a computer with the Windows Operating System, you must execute the following commands within the Windows Powershell or Command Prompt terminals, even if Windows Subsytem for Linux is installed.**

# Table of Contents

1. [Prerequisites](#prerequisites)
2. [Deploy to Heroku](#deploy-to-heroku)
3. [Handling the Database](#handling-the-database)
4. [Reindex for Search](#reindex-for-search)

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

## Reindex for Search

Finally, let's redo the indexes we use for searching in the app:

```
heroku run rake searchkick:reindex:all  --app ebwiki
```

And with that, we're done!
## Putting a deployment behind a login (HTTP Basic auth)

Any deployment, whatever its `RAILS_ENV`, can ask visitors for a username and
password. The check lives in `lib/env_basic_auth.rb` and is off until you
switch it on with environment variables:

| Variable | What it does |
| --- | --- |
| `BASIC_AUTH_ENABLED` | `true`, `1`, `yes` or `on` turns the login on. Anything else leaves it off. |
| `BASIC_AUTH_USERNAME` | The login name. |
| `BASIC_AUTH_PASSWORD` | The password. Keep it in Railway or Doppler, never in code. |
| `BASIC_AUTH_REALM` | Optional name the browser shows. Defaults to `EBWiki`. |

If the login is on but the username or password is blank, every page answers
401, so a half-finished setup never leaves the site open. `/up` stays open so
the platform's health check keeps passing.

On Railway, set the variables on the service and it redeploys by itself:

```sh
railway variables --service ebwiki-web \
  --set BASIC_AUTH_ENABLED=true \
  --set BASIC_AUTH_USERNAME=ebwiki \
  --set "BASIC_AUTH_PASSWORD=$(openssl rand -base64 24)"
```

To turn the login off again, set `BASIC_AUTH_ENABLED=false`.

Staging also has its own older login (`STAGING_USERNAME` / `STAGING_PASSWORD`,
see `lib/staging_basic_auth.rb`). Leave `BASIC_AUTH_ENABLED` off on staging so
visitors are not asked for two different logins.

### Manual test

1. Open the site in a private browser window. The browser asks for a login.
2. Press Cancel. The page reads `Unauthorized`.
3. Reload and enter the username and password. The home page loads.
4. From a terminal, `curl -sI https://<host>/` shows `HTTP/2 401` and a
   `www-authenticate: Basic realm="EBWiki"` header.
5. `curl -sI -u "<user>:<password>" https://<host>/` shows `HTTP/2 200`.
6. `curl -sI https://<host>/up` shows `HTTP/2 200` with no login.
