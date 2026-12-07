# 215 Happy Hour

Philadelphia's happy hour source, since 2009. This repo builds 215happyhour.com as a fast static site from a Google Sheet, then uploads it to HostGator.

```
Google Sheet  ──►  GitHub Actions (node build.js)  ──►  HostGator /215happyhour.com
 (you edit)         every hour, or on demand              (the live site)
```

## What's in here

| Path | What it is |
| --- | --- |
| `build.js` | Builds every page into `dist/`. No packages to install. |
| `site.config.json` | Site name, URL, contact email, newsletter form link. |
| `data/venues.csv` | Sample listings. Import this into Google Sheets to start your sheet. |
| `src/styles.css`, `src/app.js` | Design and the live "happening now" / filter code. |
| `static/.htaccess` | HTTPS, no-www, 404 page, and redirects from the 2009 URLs (`monday.html` → `/monday/`). |
| `.github/workflows/deploy.yml` | Builds and uploads to HostGator. |

Pages it creates: home (live now), Monday-Sunday, late night, weekend, every neighborhood, every bar, about (with the 2011 archive), for bars, 404, `sitemap.xml`, `robots.txt`.

## One-time setup

### 1. Make the Google Sheet
1. In Google Sheets: **File → Import → Upload** `data/venues.csv`, "Replace spreadsheet".
2. Keep the header row exactly as is. One row = one happy hour block. A bar with a weekday and a late-night happy hour gets two rows with the same name.
3. **File → Share → Publish to web** → pick the sheet tab → **Comma-separated values (.csv)** → Publish. Copy the link.

| Column | Example | Notes |
| --- | --- | --- |
| name | McGillin's Olde Ale House | Rows with the same name become one bar page |
| neighborhood | Midtown Village | Creates the neighborhood page |
| address | 1310 Drury St | |
| phone, website, instagram | (215) 735-5562 | Optional |
| lat, lng | 39.9497, -75.1622 | Optional for now; used by the map later. Right-click a spot in Google Maps to copy |
| days | Mon-Fri | `Daily`, `Mon-Fri`, `Sun-Thu`, `Mon,Wed,Fri` |
| start, end | 16:00, 18:00 | 24-hour time. Use `23:59` for midnight |
| deals | $5 drafts\|$1 oysters | Separate deals with a `\|` |
| tags | beer,food,oysters | Drives the filter chips: beer, wine, cocktails, food, oysters |
| vibe | sports bar | Shown on the bar page |
| verified | 2026-11-04 | Date you last confirmed it. Older than 120 days shows "Needs re-check" |
| featured | yes | Paid placement. Highlighted and listed in "Featured bars" |
| classic | yes | Was on the original 2009-2012 site. Gets the "215 Classic" badge |
| sample | yes | Placeholder. **Delete every `sample = yes` row before launch** |
| active | yes | Set to `no` to hide a row without deleting it |

The build warns about rows that break Pennsylvania rules (more than 4 hours a day, more than 24 hours a week, or past midnight). Those are usually typos.

### 2. Put the code on GitHub
Create a private repo, e.g. `215happyhour`, and push this folder to the `main` branch.

### 3. Add GitHub secrets
Repo → **Settings → Secrets and variables → Actions → New repository secret**:

| Secret | Value |
| --- | --- |
| `SHEET_CSV_URL` | The "Publish to web" CSV link from step 1 |
| `FTP_SERVER` | From HostGator cPanel → FTP Accounts (often `ftp.215happyhour.com` or the server IP) |
| `FTP_USERNAME` | Your cPanel FTP username |
| `FTP_PASSWORD` | Its password |

If you create an FTP account that already opens inside `public_html`, (for example one created just for the 215happyhour.com folder), change `server-dir` in `deploy.yml` to `./`. If FTPS fails to connect, change `protocol: ftps` to `ftp`.

### 4. First deploy
215happyhour.com is an addon domain, so its files live in the `215happyhour.com` folder in your home directory, not `public_html`. Leave `.well-known` and `cgi-bin` there. Back up anything else in that folder, then go to **Actions → Build and deploy to HostGator → Run workflow**. In HostGator, make sure the free SSL certificate is on for the domain, since `.htaccess` sends everyone to `https://215happyhour.com` (www redirects there).

### 5. Tell Google
Add the site in [Google Search Console](https://search.google.com/search-console), submit `https://215happyhour.com/sitemap.xml`, and set up a Google Business Profile.

## Day to day
- **Add or change a bar:** edit the sheet. The site rebuilds every hour, or hit **Run workflow** to publish now.
- **Change the design or copy:** edit files in `src/` or `build.js`, commit, push. It deploys automatically.
- **Preview on your computer:** `node build.js`, then open `dist/index.html` through any local server (`npx serve dist`).
- **Newsletter:** put your MailerLite (or other) embedded form's `action` URL in `site.config.json` → `newsletterFormAction`.

## Next up
1. Replace the sample rows with real bars (start with 150+ in the busiest 8 neighborhoods).
2. Map view on the home page (uses the lat/lng columns).
3. "Claim your listing" form for bar owners, and the monthly stats email.
4. Analytics (Google Analytics 4 or Plausible) so you can show bars their numbers.

## Data: Supabase

Supabase is the one database (tables: establishments, happy_hours, calls, website_checks; view: call_queue).
The site builds from it every hour (`tools/site_export.sql`). The Google Sheet is no longer read.

- `data/website-happy-hours.csv`, `data/coords.csv`, `data/bar-notes.csv`: when a push changes them, the deploy job
  sends them to Supabase (`tools/db_import.py --website-only`). Website happy hours are replaced; anything edited in
  Supabase is kept. What a bar told us (call, owner, hand entry) beats what its website says.
- `data/review-decisions.csv`: decisions from the weekly review, applied on push (`tools/db_apply_decisions.py`).
- `data/daily-specials.csv`: weekly specials from websites (day-of-the-week deals that aren't happy hour), synced to the `daily_specials` table. They show on bar pages and day pages, apart from happy hours. Specials that run only during happy hour (a bar's "Happy Hour Daily Specials") have `happy_hour` = yes and the happy hour window as start/end: they show inside the happy hour section and on that day's card.
- Phone agent: `docs/call-agent-api.md` (`next_calls`, `record_call`).
- Nightly: encrypted backup of every table (job file, 30 days) and a size check that fails over 400 MB.

## Listing rule and the weekly check

The site lists only bars whose happy hour is published on their own website or confirmed by the bar (phone call,
owner, or hand entry in Supabase). Nobody guesses.

Every Monday a scheduled Claude task runs the check:

1. `read-db` task -> `sheet.csv` (every establishment), `review.csv` (waiting for a decision), `db.csv` (what the site shows)
2. `python tools/make_website_list.py sheet.csv tools/all-websites.csv`, commit and push
3. `scan-happy-hours` task (reads every website, PDF menus, and retries JavaScript sites in a browser)
4. `python tools/weekly_check.py happy-hour-scan.jsonl sheet.csv out/` -> `out/review.txt` and `out/listed-check.csv`; updates `data/scan-misses.csv`
5. Update `data/website-happy-hours.csv` and `data/review-notes.csv`. Bars whose site shows no happy hour 2 weeks in a row come off.
   Accuracy rules for this step:
   - Change a listed bar's days or times only when the source text states the new ones exactly. Never round (4:30 is not 4:00) and never fill in from a vague line.
   - When a site has a dedicated happy hour page (e.g. /happy-hour, /events/happy-hour, /specials), use that page as `source_url` and take times and deals from it over the home page.
   - If a page contradicts itself (a header time vs. a detailed list), use the detailed list and note it in `data/review-notes.csv`.
   - Fill in the deals whenever the page lists them. A listing with blank deals is incomplete.
   - Take deals from the full happy hour menu (its own page or PDF), not a home page summary, which often shows only a few.
6. Decide every row of `review.csv` in `data/review-decisions.csv` (see `tools/db_apply_decisions.py`), commit and push.
7. After the deploy, `read-db` again, then `DB_CSV=db.csv EXPORT_DATE=YYYY-MM-DD node build.js` for the week's citywide CSV
   (`dist/exports/philly-happy-hours.csv`).

## Bar descriptions

Every bar page opens with a short description of the place (`data/bar-notes.csv`, column `about`), not a repeat of the
deals. Two sentences, about 40-60 words: what kind of place it is, where, and what it's known for, plus a notable fact or
two (when it opened, who's behind it, its spaces). Facts come from the bar's own site first, then established local press
(Philadelphia Inquirer, Philadelphia Magazine, Eater Philly, Visit Philly, Billy Penn). Never invent a fact, no prices or
deals, no unsourced superlatives. Example: "Mia Ragazza is a lively, two-story Italian restaurant and cocktail bar on Main
Street in Manayunk, known for putting a Philly spin on Central Italian cooking. Opened in September 2023 by the team behind
Goat's Beard, it pairs a dressy-casual neighborhood feel with separate indoor and outdoor spaces."

## House style

Use plain hyphens (-) everywhere on the site: times (3-6 pm), day ranges (Mon-Fri), titles. Never en dashes (–) or em dashes (—). The build also converts any that slip in through the sheet or website data.

## Group bookings

See docs/group-bookings.md: the /group-bookings/ form, its PHP handler, the Supabase table and the emails.

## Guides

/guides/ pages are built from the listings on every deploy (build.js, "Guides"): Center City (built the same way but published at /neighborhoods/center-city/ and listed with the neighborhoods, not on /guides/: Rittenhouse, Avenue of the Arts / City Hall, Midtown Village, Wash Sq West, Old City, Society Hill, Logan Square, Chinatown; and build.js renames any bar still tagged "Center City" to "Avenue of the Arts / City Hall"), oysters, taco and wing nights (day specials and happy hour deals that mention tacos or wings), and cheap drinks (a drink at $5 or less). A guide is published only once it has at least 5 bars; until then it has no page and no link. /late-night/ and /weekend/ are listed on /guides/ too. To add a guide, add an entry to the `guides` array with a filter.
