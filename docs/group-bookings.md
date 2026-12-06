# Group bookings (/group-bookings/)

Companies ask for help planning a team happy hour. We reply with 2-3 bars, usually within one business day.

## How it works

1. The page (built by `build.js`, "Group bookings") has the form. `src/app.js` checks it in the browser and
   sends it as JSON to `/api/group-booking.php`. Without JavaScript the form posts normally and the handler
   sends the visitor back to the page with `?sent=1` or `?error=...`.
2. `src/api/group-booking.php` (copied to `dist/api/` on live builds) runs on HostGator's PHP:
   - checks every field again (same rules as the page)
   - drops honeypot submissions (the hidden "website" field) and pretends they worked
   - checks Cloudflare Turnstile when `TURNSTILE_SECRET_KEY` is set
   - inserts into Supabase `group_booking_requests` with the publishable (anon) key. Anon can insert only,
     never read or update (RLS). A trigger checks the date (3+ days out) and rate-limits:
     3 requests per visitor per hour (by a salted hash of their IP) and 30 per hour overall.
   - emails you the request (reply goes straight to the requester) and sends the requester a short
     confirmation (reply comes to you). With `RESEND_API_KEY` it uses Resend; without it, HostGator's own mail.
3. Work requests in the Supabase table editor: `group_booking_requests`, newest first. Set `status`
   (new, contacted, matched, booked, closed, spam) and write in `admin_notes`.

## Settings (GitHub > Settings > Secrets and variables > Actions)

| Secret | Needed | What it is |
|---|---|---|
| `SUPABASE_ANON_KEY` | yes | Supabase > Project Settings > API Keys > publishable key (`sb_publishable_...`) |
| `BOOKING_NOTIFY_EMAIL` | no | where new requests go (default 215hhphilly@gmail.com) |
| `RESEND_API_KEY` | recommended | Resend API key; without it, mail goes out through HostGator |
| `BOOKING_FROM_EMAIL` | with Resend | e.g. `215 Happy Hour <bookings@215happyhour.com>`; the domain must be verified in Resend |
| `BOOKING_IP_SALT` | recommended | any long random string (makes the stored IP hashes useless to anyone else) |
| `TURNSTILE_SITE_KEY` + `TURNSTILE_SECRET_KEY` | optional | Cloudflare Turnstile widget; set both or neither |
| `SUPABASE_URL` | no | defaults to this project's URL |

The deploy writes these into `dist/api/config.php` (not in the repo; Apache refuses direct requests for it).

## Wording rule

Pennsylvania liquor rules: never promise discounts, free drinks or drink prices for groups. Talk about
venues, space, food and reservations. Drink pricing is set by each bar.
