# News suggestions: fetching candidates from GDELT

Slice 2 of the news suggestion work (Linear GKT-560). Slice 1 matches and
ranks; this slice asks a news source for candidate articles. Nothing here
writes to the database, and nothing runs on a schedule, a route or a job yet.

## Pieces

| Class | Job |
| --- | --- |
| `NewsSuggestions::Fetcher` | Sends a case's search phrases to a source and collects the candidates, each article once. Its `Report` says which phrases were throttled or failed. |
| `NewsSuggestions::FetchResult` | What a source returned for one phrase: `:ok`, `:throttled` or `:failed`. |
| `NewsSuggestions::Gdelt::Source` | The GDELT source. Builds the request, waits its turn, reads the reply. |
| `NewsSuggestions::Gdelt::Request` | The article-list search address (newest first, last 3 months, 25 records by default, 250 at most). |
| `NewsSuggestions::Gdelt::Parser` | Reads `articles[].url` and `title`. Discovery time is not a publication date. |
| `NewsSuggestions::Gdelt::Pacer` | Admits one request at a time: the next starts only after the previous one finished (so its rate-limit cooldown is set), at least 5 seconds after the previous finish, and after any cooldown. Waiting is bounded to 60 seconds. A cooldown exceeding the remaining budget returns the phrase as throttled at once, without a request. A cancelled caller never leaves it busy. Every Source shares `Pacer.shared` by default. |
| `NewsSuggestions::Gdelt::RetryAfter` | Reads a Retry-After value: whole or decimal seconds, or an HTTP date. A value too large to be finite counts as unreadable. |
| `NewsSuggestions::Gdelt::HttpClient` | The only class that touches the network: Net::HTTP, 10 second connect and read timeouts, one 30 second deadline across connecting, headers and body (each socket read's timeout is cut to the time left, so net-http's own cleanup reads stop at the deadline too), a 2 MB limit on the decoded body, no automatic retry. It hands over the status and headers before reading the body. |
| `NewsSuggestions::Gdelt::ReplyTracker` | Checks each status and header line on the raw bytes and records the status and Retry-After of the reply being read. |
| `NewsSuggestions::Gdelt::HttpSyntax` | The token, field-value and quoted-string patterns the reply checks share. |
| `NewsSuggestions::Gdelt::Handoff` | Hands a reply's status and headers to HttpClient's caller at most once, including a 429 cut short by a limit, the deadline or the caller's cancellation. |
| `NewsSuggestions::Gdelt::StrictChunks` | Decodes a chunked body strictly: each size line is hex digits (with an optional extension) ending in CRLF, and each chunk ends in CRLF. Net::HTTP's own reader would accept `2xyz` as size 2 and skip the bytes after a chunk unchecked. It is prepended to Net::HTTPResponse but only acts on replies read through HttpClient's socket limits; other HTTP use in the app is unchanged. |

Any object with `call(query)` returning a `FetchResult` can replace
`Gdelt::Source`, so a second provider does not change the Fetcher or Ranker.

## How GDELT replies, and how each reply is read

- 200 with a list of articles: candidates. (The populated reply in
  `spec/fixtures/news_suggestions/gdelt_artlist_sample.json` is made up. No
  real one has been recorded yet; see "Not yet proven".)
- 200 with the body `{}`: GDELT found nothing. Recorded on 2026-12-04.
- 429 with a plain-text body asking for one request every 5 seconds:
  throttled. It is never parsed and never counted as "nothing found".
  Every later request in the process waits the Retry-After time (5 seconds
  when the header is missing or unreadable). A Retry-After in seconds is
  counted from when that header line arrived; otherwise the wait counts
  from when the 429 headers arrived. A chunked trailer is never read as a
  status line. The hold is set before the body is read, so it stands
  even if the body then fails. Recorded on 2026-12-04.
- A Content-Length that is not a plain number, that repeats with different
  values, or that comes with Transfer-Encoding, or response headers over
  64 KB (counted on the wire while they are read, so an oversized header
  block is never buffered whole): failed, before any of the body is read.
  The same 64 KB budget covers every line the connection reads: an early
  103 block, the final headers, chunk-size lines and chunked trailers.
- A 429 whose headers break off (a limit, the deadline, a dropped
  connection) before they are handed over: throttled. The Retry-After
  already read sets the hold, or the default 5 seconds if none was read.
  A Retry-After folded onto continuation lines is joined the way net-http
  joins it. A readable Retry-After in seconds is counted from when that
  header line arrived, so a stall after it does not lengthen the wait; the
  default 5 seconds is never shortened.
- A Transfer-Encoding other than a single `chunked` field (a second field,
  even an empty one, or a list counts as other): failed, before the body
  is read.
- A reply with Content-Range: failed, before the body is read. The client
  never asks for a range, and without Content-Length the HTTP library would
  read only the range's length, so part of a body could pass as all of it.
- A malformed chunked body (a size line with anything but hex digits and
  well-formed extensions, a chunk not followed by CRLF, or a trailer line
  or final empty line not ending in CRLF): failed, even if the bytes would
  still decode to valid JSON.
- A 429 whose caller is cancelled (Thread#raise or Thread#kill, such as
  the caller's own timeout) after its status line arrived: the hold for
  the Retry-After read so far is still set before the pacer lets the next
  request in. HttpClient's cleanup, which cannot be interrupted, hands
  the 429 over if the headers never got that far.
- Control bytes (other than tab) in a chunked trailer value: failed.
- A malformed header line: failed. Each line must be a token name, a
  colon and a value with no control bytes but tab (so no bare CR); a
  continuation line may only follow a field; a line of only spaces is
  refused. This is checked on the raw bytes, before the HTTP library
  parses them, so such a reply never raises anything but a bad-response
  error.
- A header line longer than what is left of the 64 KB budget: failed as
  soon as that many bytes are buffered, not when the read times out.
- A header line cut off by the connection closing: never taken as a whole
  header. A 429 cut off this way holds for the last complete Retry-After,
  or the default 5 seconds.
- A compressed reply: failed. The client asks for the body uncompressed
  (`Accept-Encoding: identity`), so no decompressor runs and a truncated
  compressed stream can never pass as a complete reply.
- Any other status, a body that is not JSON, JSON that is not an object, an
  `articles` value that is not a list, an object with other keys but no
  `articles`, a list with entries but no usable article, a body over 2 MB,
  past the 30 second deadline or badly compressed, a malformed header, a
  proxy that refuses the connection, or a network error: failed, with a
  category. Transport and JSON errors never copy reply text into the reason.
  One failed phrase does not stop the others.

Only `Report#complete?` being true means every phrase got an answer.

## Usage

```ruby
profile = NewsSuggestions::CaseProfile.from_case(Case.find(id))
report = NewsSuggestions::Fetcher.new(source: NewsSuggestions::Gdelt::Source.new).call(profile)
report.complete?            # false if any phrase was throttled or failed
report.throttled            # FetchResults with retry_after seconds
NewsSuggestions::Ranker.new.call(profile, report.candidates)
```

## Manual test

1. In a Rails console on a machine that can reach `api.gdeltproject.org`,
   pick a case with news coverage in the last 3 months.
2. Run the usage lines above. Expect `report.results` to hold one result per
   search phrase, at least 5 seconds apart (watch the time between them).
3. If throttled, wait at least the longest reported retry delay before
   trying again. Run searches through the same shared pacer in this console.
4. Check that the ranked suggestions name the person and the place, and that
   `Case.find(id).links.count` has not changed.
5. Inspect the returned candidates locally. Record only redacted field names
   and counts. Do not issue a separate request to capture a raw response.

## Scoring the 20-case staging sample

The epic's last check is a labeled sample of 20 cases on staging. Its
scoring rule is fixed in `NewsSuggestions::SampleScore` before any sample
runs, so the result cannot move the bar.

For each case, record its `Fetcher` report, the Ranker's top 3
suggestions, and a person's judgment of each shown address (relevant or
not). Then:

```ruby
entries = cases.map do |kase|
  NewsSuggestions::SampleScore::Entry.new(case_id: kase.id, report: report, suggestions: top3,
                                          judgments: { 'https://...' => true })
end
result = NewsSuggestions::SampleScore.new.call(entries)
result.ready?   # true only if result.problems is empty
```

The run is ready only when all of these hold:

| Rule | Why |
| --- | --- |
| At least 20 cases, each once | The sample size the ticket names. |
| Each case shows at most the Ranker's top 3, each article once (compared by `UrlKey`) | A fourth or repeated suggestion would raise the share without being shown to an editor. |
| At least 90% of the cases' searches fully answered (no throttled or failed phrase) | A run where most searches were throttled must not pass on the few that answered. |
| Every shown suggestion has a judgment, and at least 20 were judged | A share of 3 out of 3 says little. |
| At least 80% of judged suggestions are relevant | The ticket's success bar. |

Only cases whose search fully answered count toward the relevant share.
The result also reports cases with no suggestions (`no_results`) and
cases with a throttled or a failed phrase, so a report shows all of
them, not only the share.

Fetching and ranking never create a link: the flow spec runs them twice
and checks that the `links` table is unchanged. Accepting a suggestion is
slice 3's job.

## Not yet proven

- The exact fields of a populated reply. The parser uses URL and title.
- Whether GDELT throttles EBWiki's Railway address the way it throttled
  shared cloud addresses on 2026-12-04.

## Very long waits

A Retry-After longer than one day holds this process's fetches for one day
only (`Pacer::MAX_COOLDOWN`). A longer value usually means a misconfigured
or hostile reply, and honouring it would stop every fetch until a restart.
`FetchResult#retry_after` still reports the server's value, so a caller or
a later job can decide to wait longer.

## Proxies

The client connects to GDELT directly and ignores `http_proxy` and
`https_proxy`. Net::HTTP reads a proxy's CONNECT reply before the header
limit can be installed, so a proxy reply could not be bounded. GDELT is a
public host, so no proxy is needed. If a deployment ever has to send this
traffic through a proxy, that needs its own change with the same limits.

## Before running fetches from more than one process

`Pacer.shared` coordinates the threads of one Ruby process only. GDELT
counts requests per outgoing address, so two web or job processes behind
the same address would each keep their own 5-second spacing and cooldown and
together break the limit. Before any job runs fetches, confirm how many
processes will run them and whether they share an outgoing address. If more
than one does, either run fetches from a single worker or move all of the
pacer's state into a shared store such as the database:

- an in-flight slot taken atomically (for example a row lock or an advisory
  lock held for the whole request), so a second request cannot start while
  the first is still waiting for its reply and a possible 429;
- the time the last request finished, since the next one may start only an
  interval after that, not after the last start;
- the cooldown deadline set by the last 429.

Sharing only the last start time and the cooldown is not enough: a second
process could start five seconds into a ten-second request, before that
request's 429 has set its cooldown. Nothing schedules fetches yet, so this
is not a problem today.

## Rollback

Revert the commit. No migration, route, job or configuration changes.
