# Throwaway harness for visual proof: the PR's real EnvBasicAuth middleware
# in front of a stand-in page. Made-up credentials; never deployed.
$LOAD_PATH.unshift File.expand_path(ENV.fetch('EBWIKI_ROOT') + '/lib')
require 'env_basic_auth'

env = {
  'BASIC_AUTH_ENABLED' => 'true',
  'BASIC_AUTH_USERNAME' => 'demo',
  'BASIC_AUTH_PASSWORD' => 'not-a-real-password',
  'BASIC_AUTH_REALM' => 'EBWiki review'
}

page = lambda do |_req_env|
  html = <<~HTML
    <!doctype html><html><head><meta charset="utf-8"><title>EBWiki (harness)</title>
    <style>body{font:16px system-ui;margin:40px} .ok{color:#126b2f;font-weight:600}</style></head>
    <body><h1>EBWiki</h1><p class="ok">Signed in: the login let this request through.</p>
    <p>Stand-in page behind <code>EnvBasicAuth::Middleware</code> at commit 79fb3ad.</p></body></html>
  HTML
  [200, { 'content-type' => 'text/html' }, [html]]
end

use EnvBasicAuth::Middleware, **EnvBasicAuth.middleware_options(env)
run page
