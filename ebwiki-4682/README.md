# Visual proof for EBWiki PR #4682

`harness-config.ru` runs the PR's real `EnvBasicAuth::Middleware` (loaded from the PR checkout's `lib/`) in front of a stand-in page, with made-up credentials. `shoot.mjs` takes the two screenshots with headless Chromium, sending `X-Forwarded-Proto: https` as Railway's edge does.

    gem install rackup webrick
    EBWIKI_ROOT=/path/to/EBWiki rackup harness-config.ru -p 9393 -o 127.0.0.1 &
    npm install @sparticuz/chromium playwright-core
    node shoot.mjs   # writes to /tmp/vp/shots/
