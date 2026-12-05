# Call agent API

The phone agent talks to Supabase over HTTPS. Two calls, both `POST`, both JSON.

**Base URL:** `https://drgmcdgejkqihmjlbcdq.supabase.co/rest/v1/rpc/`
**Headers on every request:**
- `apikey: <Supabase publishable (anon) key>` (Supabase: Project Settings > API Keys)
- `Content-Type: application/json`

**Token:** every body includes `"token"`. Get it in Supabase's SQL Editor:
`select value from private.settings where key = 'call_agent_token';`
To replace it: `update private.settings set value = encode(gen_random_bytes(24), 'hex') where key = 'call_agent_token';`

## 1. Who to call next: `next_calls`

```json
{ "token": "...", "how_many": 10, "skip": 0 }
```
Returns a list: `establishment_id`, `bar_name`, `address`, `neighborhood`, `phone`, `call_type` (`new` or `verify`),
`listed_info` (what the site lists now, for verify calls), `ask_for` (who to ask for, e.g. the bar inside a hotel),
`queue_position` (1 = first in line).
`how_many` is 1-100. To page past 100, add `skip`: `{"how_many": 100, "skip": 100}` gives positions 101-200, and so on.
`skip` is optional (default 0).

**The whole list at once (read-only): `all_call_targets`**

```json
{ "token": "..." }
```
Returns every bar that is due a call right now, in queue order, with the same fields as `next_calls` plus `total`
(how many are due). Neither function records anything or reserves a bar: a bar leaves the list only when
`record_call` reports a call for it. So the order can shift between requests as calls come in; page through quickly,
or use `all_call_targets` for a snapshot.
Some names come from liquor licenses and may be company names: use the name staff know, and report it as `public_name`. Never-called bars come first.

Who's in the queue: bars, restaurants, hotel bars, breweries, distilleries and winery tasting rooms with a phone
number. Grocery chains, markets, delis, bottle shops, convenience stores and gas stations are left out, and "beer only"
licenses count only when the name looks like a bar or restaurant. Override one place in Supabase with
`update establishments set call_eligible = false where name = '...';` (true = always call, empty = automatic).

**Not callable for happy hour: `exclude_from_calls`.** Places that can't run a happy hour (supermarkets, bottle and beer
shops, caterers, event halls, offices, condo buildings) have `establishments.exclude_from_calls = true` and a note in
`exclude_reason`. They never appear in `next_calls` or `all_call_targets`, whatever `call_eligible` says, and
`queue_position`, `skip` and `total` all count only the places left. Nothing is deleted. To exclude one:
`update establishments set exclude_from_calls = true, exclude_reason = 'Bottle shop' where id = '...';`
To undo: `update establishments set exclude_from_calls = false, call_eligible = true where id = '...';`
(`call_eligible = true` stops a later import from excluding it again.) New places imported from the license list or a
source with Google Places types are excluded automatically when they're a supermarket, grocery, liquor or convenience
store, caterer or event venue and have no bar or restaurant type, or when the name looks like a store or caterer and
not a bar. Grok: if a number on the list turns out not to be a bar or restaurant, say so in `notes`.

Nothing calls on its own: the agent only gets bars when someone asks it for the next batch. A bar rests for 180 days
only after a complete call: it confirmed what we list, gave days, times and deals that went live, or clearly said it
has no happy hour. Anything less (voicemail, no answer, unclear, low confidence, missing deals, rejected in review)
can be retried after 2 days. `record_call` returns `"complete": true/false`. Bars that
asked not to be called never come back. Change the timing in Supabase's SQL editor:
`update private.settings set value = '365' where key = 'recall_after_days';` (or `retry_after_days`).

## 2. Report a call: `record_call`

```json
{ "token": "...", "result": {
  "establishment_id": "from next_calls",
  "call_type": "new | verify",
  "outcome": "completed | voicemail | no_answer | busy_call_back | refused | wrong_number | permanently_closed",
  "has_happy_hour": "yes | no | unknown",
  "schedule": [ { "days": ["Mon","Tue","Wed","Thu","Fri"], "start": "16:00", "end": "19:00" } ],
  "deals": [ { "item": "draft beers", "price": "$5", "notes": "" } ],
  "where": "bar only | whole venue | unknown",
  "specials_change_frequency": "never | seasonal | monthly | weekly | daily | varies | unknown",
  "specials_change_notes": "",
  "listed_info_correct": "yes | no | partly | n/a",
  "other_specials": "",
  "weekly_specials": [ { "days": ["Tue"], "special": "$4 tacos & $7 margaritas", "start": "", "end": "", "during_happy_hour": false } ],
  "public_name": "the name the place goes by, if different from bar_name (e.g. the bar inside a hotel)",
  "spoke_with": "first name, role",
  "callback_time": "",
  "do_not_call": false,
  "confidence": "high | medium | low",
  "notes": "",
  "call_time": "2026-11-25T15:20:00-05:00",
  "transcript_url": ""
} }
```
Times are 24-hour. If `establishment_id` is missing, the call is matched by `phone`.

Returns `{"ok": true, "action": "...", "review": "..."}`:

| action | meaning |
|---|---|
| `published` | New happy hour, high confidence, within PA rules, nothing else on file: live at the next site build |
| `verified` | Bar confirmed what we list: verified date refreshed |
| `needs_review` | Held for the weekly review (reason in `review`): low confidence, breaks a PA rule, or differs from the bar's website |
| `no_happy_hour` | Bar has no happy hour |
| `saved` | Stored only (voicemail, no answer, refused...). `review` is set when a person should look (e.g. reported closed) |

Every call is stored untouched in the `calls` table either way.

## Weekly specials

Ask "Do you have any weekly specials on particular days?" and send each as `weekly_specials`: the days, the deal with
its price, and times only if they're limited (most run all day). Set `during_happy_hour` to true when the special is only served during happy hour (a different extra each day of happy hour). These are not happy hour (Taco Tuesday, $1 wings,
a Thursday burger deal). Leave out loyalty points, trivia nights and to-go discounts. With high confidence they go
live and replace the bar's earlier specials; otherwise they're held for the weekly review.
