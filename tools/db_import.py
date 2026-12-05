"""
Write the SQL that loads everything into Supabase: the Google Sheet's establishments,
the happy hours found on bar websites, map coordinates, bar descriptions and review notes.

    python tools/db_import.py sheet.csv import.sql          # full load (sheet + website happy hours)
    python tools/db_import.py --website-only import.sql     # only the repo's website happy hours, coordinates, descriptions
    psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f import.sql

--website-only runs on every push that changes those data files (e.g. the Monday check). It never
changes establishment details edited in Supabase; it only adds bars it doesn't know yet, fills in
missing coordinates, applies descriptions, and replaces happy hours whose source is 'website'.
To protect a website happy hour you corrected by hand in Supabase, set its source to 'manual'.

Safe to re-run. Establishments are matched by PLCB license number (or name + address
when there is none) and existing values are kept when the sheet cell is blank.
Happy hours from websites and from the sheet are replaced each run; ones entered
by hand in Supabase, from calls, or from owners are never touched.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
from common import addr_key, read_csv, sheet_rows  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data')
DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
WEBSITE_ONLY = sys.argv[1] == '--website-only'
SHEET, OUT = (None, sys.argv[2]) if WEBSITE_ONLY else (sys.argv[1], sys.argv[2])


def parse_days(s):
    s = (s or '').strip()
    if re.fullmatch(r'(?i)daily|every ?day|all', s):
        return DAYS[:]
    out = []
    for part in re.split(r'[,;/]+', s):
        ab = [x.strip()[:3].title() for x in re.split(r'[-–]', part)]
        if ab[0] not in DAYS:
            continue
        i = DAYS.index(ab[0])
        j = DAYS.index(ab[1]) if len(ab) > 1 and ab[1] in DAYS else i
        k = i
        while True:
            if DAYS[k] not in out:
                out.append(DAYS[k])
            if k == j:
                break
            k = (k + 1) % 7
    return sorted(out, key=DAYS.index)


def mins(t):
    m = re.fullmatch(r'(\d{1,2}):(\d{2})', (t or '').strip())
    return int(m.group(1)) * 60 + int(m.group(2)) if m else None


# Places that can't run a happy hour stay out of the call queue (establishments.exclude_from_calls).
# Google Places types win when the source has them; otherwise the name decides.
BAR_TYPES = {'bar', 'restaurant', 'night_club', 'pub', 'brewery', 'brewpub', 'wine_bar', 'cocktail_bar', 'sports_bar',
             'beer_garden', 'winery', 'distillery', 'lounge', 'bar_and_grill', 'gastropub', 'meal_takeaway', 'cafe'}
NOT_BAR_TYPES = {'grocery_or_supermarket', 'supermarket', 'grocery_store', 'liquor_store', 'convenience_store', 'gas_station',
                 'caterer', 'catering_service', 'event_venue', 'banquet_hall', 'wedding_venue', 'food_store', 'market',
                 'butcher_shop', 'drugstore', 'pharmacy', 'department_store', 'warehouse_store', 'wholesaler', 'beer_store',
                 'wine_store', 'bottle_shop'}
BAR_WORDS = re.compile(r'(?i)\b(bar|pub|tavern|taproom|tap room|taphouse|tap house|saloon|lounge|grill|grille|cafe|café|restaurant|kitchen|'
                       r'bistro|brasserie|cantina|trattoria|ristorante|osteria|beer garden|biergarten|brewing|brewery|inn)\b')
NOT_BAR_NAME = re.compile(r'(?i)\b(markets?|marketplace|mkt|supermarket|super market|grocery|groceries|deli|delicatessen|mini ?mart|food mart|'
                          r'foodery|acme|shoprite|giant company|whole foods|h mart|pjp|royal farms|wawa|sheetz|7-?eleven|trader joe|aldi|'
                          r'caterers?|catering|banquet|ballroom|event (hall|center|venue)s?|condominiums?|bottle shop|beverages?|'
                          r'six ?pack|food company|pharmacy|convenience)\b|\bbeer$')


def non_bar_reason(r):
    types = set()
    for col in ('types', 'google_types', 'place_types', 'primary_type', 'category', 'categories'):
        types |= {t.strip().lower().replace(' ', '_') for t in re.split(r'[,|;]', r.get(col) or '') if t.strip()}
    if types & BAR_TYPES:
        return None
    hit = types & NOT_BAR_TYPES
    if hit:
        return 'Automatic (import): place type ' + ', '.join(sorted(hit))
    name = r.get('name') or ''
    if NOT_BAR_NAME.search(name) and not BAR_WORDS.search(name):
        return 'Automatic (import): name looks like a store, caterer or venue, not a bar'
    return None


def status_for(r):
    t, st, hh = (r.get('type') or '').lower(), (r.get('status') or '').lower(), (r.get('happy_hour') or '').lower()
    if 'closed' in st:
        return 'closed'
    if t == 'private club':
        return 'private'
    if t.startswith('deli'):
        return 'inactive'
    if hh in ('no', 'none', 'no hh'):
        return 'no_happy_hour'
    return 'to_research'


def q(v):
    """SQL literal."""
    if v is None:
        return 'null'
    if isinstance(v, float):
        return repr(v)
    if isinstance(v, list):
        return 'array[' + ','.join(q(x) for x in v) + ']::text[]' if v else "'{}'::text[]"
    v = str(v).strip()
    return "'" + v.replace("'", "''") + "'" if v else 'null'


sheet = [] if WEBSITE_ONLY else sheet_rows(SHEET)
website_rows = read_csv(os.path.join(DATA, 'website-happy-hours.csv'))
special_rows = read_csv(os.path.join(DATA, 'daily-specials.csv'))
coords = {addr_key(r['address']): r for r in read_csv(os.path.join(DATA, 'coords.csv'))}
notes = {addr_key(r['address']): r for r in read_csv(os.path.join(DATA, 'bar-notes.csv'))}
reviews = {addr_key(r['address']): r for r in read_csv(os.path.join(DATA, 'review-notes.csv'))}

est, hh, skipped, keys, ds = [], [], [], set(), []


def add_est(r, status=None):
    k = addr_key(r.get('address'))
    c, n, rv = coords.get(k, {}), notes.get(k, {}), reviews.get(k)
    note = ' | '.join(x for x in [r.get('note'), r.get('notes'),
                                  rv and f"{rv['reason']}: {rv['note']} ({rv['date']})"] if x and x.strip())
    est.append([r.get('license_no'), r['name'], r.get('legal_name'), r.get('address'), k, r.get('zip'), r.get('neighborhood'),
                float(c['lat']) if c.get('lat') else None, float(c['lng']) if c.get('lng') else None,
                r.get('phone'), r.get('website') or r.get('suggested website'), r.get('instagram'), r.get('type'),
                r.get('license_type'), status or status_for(r), n.get('about'), note,
                None if status == 'listed' else non_bar_reason(r)])
    keys.add(k)


def add_hh(k, name, days, start, end, deals, tags, source, url, verified):
    end = '23:59' if end in ('24:00', '00:00') else end
    s, e = mins(start), mins(end)
    if not days or s is None or e is None or e <= s or e - s > 240:
        skipped.append(f'{name} ({",".join(days)} {start}-{end})')
        return
    hh.append([k, name, days, start, end, deals, tags, source, url, verified])


for r in sheet:
    if (r.get('name') or '').strip():
        add_est(r)
for r in website_rows:
    k = addr_key(r['address'])
    if k not in keys:   # a bar the sheet doesn't have under that address
        add_est({'name': r['name'], 'address': r['address'], 'neighborhood': r['neighborhood'], 'website': r['source_url']}, 'listed')
    add_hh(k, r['name'], parse_days(r['days']), r['start'], r['end'],
           [d.strip() for d in r['deals'].split('|') if d.strip()],
           [t.strip() for t in re.split(r'[,|]', r['tags']) if t.strip()], 'website', r['source_url'], r['verified'])
for r in special_rows:   # weekly specials from websites
    k = addr_key(r['address'])
    if k not in keys and not any(k == e[4] for e in est):
        add_est({'name': r['name'], 'address': r['address'], 'neighborhood': r['neighborhood'], 'website': r['source_url']}, 'to_research')
    days = parse_days(r['days'])
    if days and (r.get('special') or '').strip():
        ds.append([k, r['name'], days, r.get('start') or None, r.get('end') or None, r['special'], r.get('source_url'), r.get('verified') or None,
                   'true' if (r.get('happy_hour') or '').strip().lower() in ('yes', 'y', 'true', '1', 'x') else 'false'])
for r in sheet:
    days = parse_days(r.get('days'))
    if days and r.get('start') and r.get('end'):
        add_hh(addr_key(r['address']), r['name'], days, r['start'], r['end'],
               [d.strip() for d in (r.get('deals') or '').split('|') if d.strip()], [], 'sheet', None, r.get('last_checked'))

E_COLS = ['license_no', 'name', 'legal_name', 'address', 'addr_key', 'zip', 'neighborhood', 'lat', 'lng', 'phone', 'website',
          'instagram', 'type', 'license_type', 'status', 'about', 'notes']
KEEP = [c for c in E_COLS if c not in ('license_no', 'status')]   # blank sheet cell keeps the current value
sql = ['begin;',
       'create temp table s_est (' + ', '.join(f'{c} {"double precision" if c in ("lat", "lng") else "text"}' for c in E_COLS + ['exclude_reason']) + ') on commit drop;',
       'create temp table s_hh (k text, name text, days text[], start_time time, end_time time, deals text[], tags text[], '
       'source text, source_url text, verified_on date) on commit drop;']
for i in range(0, len(est), 500):
    sql.append(f'insert into s_est values\n' + ',\n'.join('(' + ','.join(q(v) for v in row) + ')' for row in est[i:i + 500]) + ';')
sql.append('create temp table s_ds (k text, name text, days text[], start_time time, end_time time, special text, source_url text, verified_on date, during_happy_hour boolean) on commit drop;')
if ds:
    sql.append('insert into s_ds values\n' + ',\n'.join('(' + ','.join(q(v) for v in row) + ')' for row in ds) + ';')
if hh:
    sql.append('insert into s_hh values\n' + ',\n'.join('(' + ','.join(q(v) for v in row) + ')' for row in hh) + ';')
cols = ', '.join(E_COLS)
upd = ', '.join(f'{c} = coalesce(excluded.{c}, establishments.{c})' for c in KEEP)
full = [
    f"""insert into establishments ({cols}) select distinct on (license_no) {cols} from s_est where license_no is not null
on conflict (license_no) do update set {upd},
  status = case when establishments.status in ('listed', 'to_call', 'do_not_call', 'no_happy_hour') and excluded.status = 'to_research'
                then establishments.status else excluded.status end;""",
    f"""update establishments e set {', '.join(f'{c} = coalesce(s.{c}, e.{c})' for c in KEEP)}
from s_est s where s.license_no is null and e.license_no is null and e.name = s.name and coalesce(e.address, '') = coalesce(s.address, '');""",
    f"""insert into establishments ({cols}) select {cols} from s_est s where s.license_no is null
and not exists (select 1 from establishments e where e.license_no is null and e.name = s.name and coalesce(e.address, '') = coalesce(s.address, ''));""",
    "delete from happy_hours where source in ('website', 'sheet');"]
website_only = [
    f"""insert into establishments ({cols}) select distinct on (s.addr_key) {cols} from s_est s
where not exists (select 1 from establishments e where e.addr_key = s.addr_key);""",
    "delete from happy_hours where source = 'website';"]
geo = [(k, float(c['lat']), float(c['lng'])) for k, c in coords.items() if c.get('lat')]
about = [(k, n['about']) for k, n in notes.items() if (n.get('about') or '').strip()]
fill = []
if geo:
    fill.append('update establishments e set lat = g.lat, lng = g.lng from (values ' + ', '.join(f'({q(k)}, {la}, {ln})' for k, la, ln in geo)
                + ') as g(k, lat, lng) where e.addr_key = g.k and e.lat is null;')
if about:
    fill.append('update establishments e set about = a.about from (values ' + ', '.join(f'({q(k)}, {q(t)})' for k, t in about)
                + ') as a(k, about) where e.addr_key = a.k;')
specials = ["delete from daily_specials where source = 'website';",
            """insert into daily_specials (establishment_id, days, start_time, end_time, special, source, source_url, verified_on, during_happy_hour, review_status)
select m.eid, s.days, s.start_time, s.end_time, s.special, 'website', s.source_url, s.verified_on, s.during_happy_hour,
       case when exists (select 1 from daily_specials x where x.establishment_id = m.eid and x.review_status = 'live'
                         and x.source in ('call', 'owner', 'manual')) then 'retired' else 'live' end
from s_ds s cross join lateral (select e.id as eid from establishments e where e.addr_key = s.k
  order by (e.name = s.name) desc, (e.license_no is null), e.created_at limit 1) m;"""]
# new non-bars stay out of the call queue; never undoes a decision made in Supabase
# (to keep one in the queue: exclude_from_calls = false and call_eligible = true)
exclude = ["""update establishments e set exclude_from_calls = true, exclude_reason = s.exclude_reason
from s_est s where s.exclude_reason is not null and not e.exclude_from_calls and e.exclude_reason is null
  and e.call_eligible is distinct from true and e.status <> 'listed'
  and ((s.license_no is not null and e.license_no = s.license_no) or (s.license_no is null and e.license_no is null and e.addr_key = s.addr_key));"""]
sql += (website_only if WEBSITE_ONLY else full) + exclude + fill + specials + [
    """with m as (
  select s.*, (select e.id from establishments e where e.addr_key = s.k
               order by (e.name = s.name) desc, (e.license_no is null), e.created_at limit 1) as eid
  from s_hh s),
ins as (
  insert into happy_hours (establishment_id, days, start_time, end_time, deals, tags, source, source_url, verified_on, review_status)
  select eid, days, start_time, end_time, deals, tags, source, source_url, verified_on,
         -- what the bar told us (call, owner, hand entry) beats what its website says
         case when exists (select 1 from happy_hours x where x.establishment_id = m.eid and x.review_status = 'live'
                           and x.source in ('call', 'owner', 'manual')) then 'retired' else 'live' end
  from m where eid is not null)
-- the name the bar uses on its own website wins over the license-list name
update establishments e set name = m.name from m where e.id = m.eid and m.source = 'website' and e.name <> m.name;""",
    """update establishments e set status = 'listed'
where exists (select 1 from happy_hours h where h.establishment_id = e.id and h.review_status = 'live')
  and e.status not in ('closed', 'do_not_call');""",
    """update establishments e set status = 'to_research'
where e.status = 'listed' and not exists (select 1 from happy_hours h where h.establishment_id = e.id and h.review_status = 'live');""",
    'commit;',
    "select status, count(*) as establishments from establishments group by 1 order by 2 desc;",
    "select count(*) as happy_hour_windows, count(distinct establishment_id) as listed_establishments from happy_hours where review_status = 'live';",
]
open(OUT, 'w', encoding='utf-8').write('\n'.join(sql) + '\n')
print(f'{len(est)} establishments, {len(hh)} happy hour windows and {len(ds)} weekly specials -> {OUT}')
if skipped:
    print('Skipped (no usable days/times, or longer than PA allows): ' + '; '.join(skipped))
