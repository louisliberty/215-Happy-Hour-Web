/* 215 Happy Hour: live status, filters and sorting. No dependencies. */
(function () {
  'use strict';
  var cfgEl = document.getElementById('hh-config');
  var cfg = cfgEl ? JSON.parse(cfgEl.textContent) : { tz: 'America/New_York', page: {} };
  var DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  var SHORT = { Mon: 0, Tue: 1, Wed: 2, Thu: 3, Fri: 4, Sat: 5, Sun: 6 };

  function nowPhilly() {
    var parts = new Intl.DateTimeFormat('en-US', {
      timeZone: cfg.tz, weekday: 'short', hour: '2-digit', minute: '2-digit', hourCycle: 'h23'
    }).formatToParts(new Date());
    var o = {};
    parts.forEach(function (p) { o[p.type] = p.value; });
    var h = parseInt(o.hour, 10) % 24, m = parseInt(o.minute, 10);
    return { day: SHORT[o.weekday], min: h * 60 + m };
  }
  function clock(min) {
    var h = Math.floor(min / 60), m = min % 60, h12 = ((h + 11) % 12) + 1;
    return h12 + (m ? ':' + String(m).padStart(2, '0') : '') + (h < 12 ? ' am' : ' pm');
  }
  function span(mins) {
    if (mins < 60) return mins + 'm';
    var h = Math.floor(mins / 60), m = mins % 60;
    return h + 'h' + (m ? ' ' + m + 'm' : '');
  }

  var main = document.getElementById('main');
  var cards = main ? Array.prototype.slice.call(main.querySelectorAll('.hh')) : [];
  var list = main ? main.querySelector('.hh-list') : null;
  var original = cards.slice();
  cards.forEach(function (c) {
    c._days = c.dataset.days.split(',').map(Number);
    c._start = +c.dataset.start; c._end = +c.dataset.end;
    c._tags = (c.dataset.tags || '').split(',');
    c._lat = c.dataset.lat ? +c.dataset.lat : null; c._lng = c.dataset.lng ? +c.dataset.lng : null;
  });
  var near = null; // the viewer's position once they tap "Near me"
  function miles(a, b, c, d) {
    var r = Math.PI / 180, x = Math.sin((c - a) * r / 2), y = Math.sin((d - b) * r / 2);
    return 2 * 3958.8 * Math.asin(Math.sqrt(x * x + Math.cos(a * r) * Math.cos(c * r) * y * y));
  }

  var form = document.querySelector('.filters');
  var fWhen = document.getElementById('f-when');
  var fHood = document.getElementById('f-hood');
  var fQ = document.getElementById('f-q');
  var results = document.getElementById('results');
  var empty = document.getElementById('empty');
  var defaultWhen = form ? form.dataset.defaultWhen : 'any';

  try {
    var saved = localStorage.getItem('hh-hood');
    if (fHood && saved && fHood.querySelector('option[value="' + saved + '"]')) fHood.value = saved;
  } catch (e) { /* storage unavailable */ }
  if (fWhen) fWhen.value = defaultWhen;
  try {
    var qs = new URLSearchParams(location.search).get('q');
    if (fQ && qs) { fQ.value = qs; if (fWhen) fWhen.value = 'any'; }
  } catch (e) { /* old browser */ }

  function tick() {
    var now = nowPhilly();
    var live = 0, today = 0;

    document.querySelectorAll('.daynav a[data-day]').forEach(function (a) {
      a.classList.toggle('is-today', +a.dataset.day === now.day);
    });

    cards.forEach(function (c) {
      var s = c.querySelector('.hh-status');
      c.classList.remove('is-live', 'is-ended', 'is-soon');
      c._rank = 3; c._key = c._start;
      if (c._days.indexOf(now.day) === -1) { s.textContent = ''; return; }
      today++;
      if (typeof cfg.page.day === 'number' && cfg.page.day !== now.day) { s.textContent = ''; return; }
      if (now.min >= c._start && now.min < c._end) {
        live++; c.classList.add('is-live'); c._rank = 0; c._key = c._end - now.min;
        s.textContent = 'Live · ' + span(c._end - now.min) + ' left';
      } else if (now.min < c._start) {
        c._rank = 1; c._key = c._start;
        var wait = c._start - now.min;
        s.textContent = wait <= 90 ? 'Starts in ' + span(wait) : 'Today ' + clock(c._start);
      } else {
        c._rank = 2; c.classList.add('is-ended'); s.textContent = 'Ended today';
      }
    });

    // bar page: today's row in the week table, and the live status pill
    document.querySelectorAll('.week li[data-day], .weekstrip li[data-day]').forEach(function (li) {
      li.classList.toggle('is-today', +li.dataset.day === now.day);
    });
    var vs = document.querySelector('.vstatus[data-blocks]');
    if (vs) {
      var blocks = JSON.parse(vs.dataset.blocks), txt = '', cls = '';
      blocks.forEach(function (b) {
        if (!txt && b[0].indexOf(now.day) !== -1 && now.min >= b[1] && now.min < b[2]) { txt = 'Happy hour now · ' + span(b[2] - now.min) + ' left'; cls = 'is-live'; }
      });
      if (!txt) {
        for (var k = 0; k < 8 && !txt; k++) {
          var d = (now.day + k) % 7, best = null;
          blocks.forEach(function (b) {
            if (b[0].indexOf(d) !== -1 && (k > 0 || b[1] > now.min) && (best === null || b[1] < best)) best = b[1];
          });
          if (best !== null) {
            if (k === 0) { var w = best - now.min; txt = w <= 90 ? 'Starts in ' + span(w) : 'Today at ' + clock(best); cls = 'is-soon'; }
            else txt = 'Next: ' + (k === 1 ? 'tomorrow' : DAYS[d]) + ' at ' + clock(best);
          }
        }
      }
      vs.className = 'vstatus' + (cls ? ' ' + cls : '');
      vs.querySelector('.vstatus-text').textContent = txt;
    }

    var clockEl = document.getElementById('clock');
    if (clockEl) clockEl.textContent = DAYS[now.day] + ' · ' + clock(now.min) + ' in Philly';
    var countEl = document.getElementById('live-count');
    var labelEl = document.getElementById('live-label');
    if (countEl && labelEl) {
      if (live) {
        countEl.textContent = live; countEl.classList.add('is-live');
        labelEl.textContent = live === 1 ? 'happy hour pouring right now' : 'happy hours pouring right now';
      } else {
        countEl.textContent = today; countEl.classList.remove('is-live');
        labelEl.textContent = today === 1 ? 'happy hour on today' : 'happy hours on today';
      }
    }
    apply(now);
  }

  function apply(now) {
    now = now || nowPhilly();
    var when = fWhen ? fWhen.value : defaultWhen;
    var hood = fHood ? fHood.value : '';
    var q = fQ ? fQ.value.trim().toLowerCase() : '';
    var types = form ? Array.prototype.map.call(form.querySelectorAll('input[name="type"]:checked'), function (i) { return i.value; }) : [];
    var day = when === 'today' || when === 'now' ? now.day : when === 'any' ? -1 : +when;
    var shown = 0;

    cards.forEach(function (c) {
      var ok = true;
      if (when === 'now') ok = c.classList.contains('is-live');
      else if (day >= 0) ok = c._days.indexOf(day) !== -1;
      if (ok && hood) ok = c.dataset.hood === hood;
      if (ok && q) ok = c.dataset.name.indexOf(q) !== -1;
      if (ok && types.length) ok = types.every(function (t) { return c._tags.indexOf(t) !== -1; });
      c.hidden = !ok;
      if (ok) shown++;
    });

    // that day's happy hour special on each row
    cards.forEach(function (c) {
      c.querySelectorAll('.hh-special[data-sday]').forEach(function (p) { p.hidden = day < 0 || +p.dataset.sday !== day; });
      var dist = c.querySelector('.hh-dist');
      c._dist = near && c._lat != null ? miles(near[0], near[1], c._lat, c._lng) : 9999;
      if (dist) dist.textContent = near && c._lat != null ? ' · ' + (c._dist < 0.1 ? 'steps away' : c._dist.toFixed(1) + ' mi') : '';
    });

    if (list) {
      // groups: today -> happening now / starting soon / later today / ended; another day -> afternoon / evening / late night
      var group = function (c) {
        if (day < 0) return '';
        if (day === now.day) {
          if (c._rank === 0) return 'Happening now';
          if (c._rank === 1) return c._start - now.min <= 60 ? 'Starting soon' : 'Later today';
          return 'Ended earlier today';
        }
        return c._start < 17 * 60 ? 'Afternoon' : c._start < 21 * 60 ? 'Evening' : 'Late night';
      };
      var gOrder = ['Happening now', 'Starting soon', 'Later today', 'Ended earlier today', 'Afternoon', 'Evening', 'Late night', ''];
      var order = cards.slice().sort(function (a, b) {
        return gOrder.indexOf(group(a)) - gOrder.indexOf(group(b)) ||
          (near ? a._dist - b._dist : 0) ||
          (day === now.day && a._rank === 0 ? a._end - b._end : a._start - b._start) ||
          original.indexOf(a) - original.indexOf(b);
      });
      list.querySelectorAll('.grp-h').forEach(function (h) { h.remove(); });
      var last = null, counts = {};
      order.forEach(function (c) { if (!c.hidden) { var g = group(c); counts[g] = (counts[g] || 0) + 1; } });
      order.forEach(function (c) {
        var g = group(c);
        if (!c.hidden && g && g !== last) {
          var h = document.createElement('h2');
          h.className = 'grp-h';
          h.innerHTML = '<span></span><span class="grp-n"></span>';
          h.firstChild.textContent = g;
          h.lastChild.textContent = counts[g] + (near ? ' · nearest first' : '');
          list.appendChild(h);
          last = g;
        }
        list.appendChild(c);
      });
    }
    if (empty) empty.hidden = shown !== 0;
    if (results && form) {
      var label = shown === 1 ? ' happy hour' : ' happy hours';
      var where = when === 'now' ? ' live right now' : day === now.day ? ' today' : day >= 0 ? ' on ' + DAYS[day] : '';
      results.textContent = shown + label + where;
    }
  }

  var nearBtn = document.getElementById('f-near');
  if (nearBtn) {
    nearBtn.addEventListener('click', function () {
      if (near) { near = null; nearBtn.setAttribute('aria-pressed', 'false'); nearBtn.lastChild.textContent = 'Near me'; apply(); return; }
      if (!navigator.geolocation) { nearBtn.lastChild.textContent = 'Location unavailable'; return; }
      nearBtn.lastChild.textContent = 'Finding you...';
      navigator.geolocation.getCurrentPosition(function (pos) {
        near = [pos.coords.latitude, pos.coords.longitude];
        nearBtn.setAttribute('aria-pressed', 'true'); nearBtn.lastChild.textContent = 'Nearest first';
        apply();
      }, function () { nearBtn.lastChild.textContent = 'Location blocked'; }, { timeout: 10000, maximumAge: 300000 });
    });
  }

  if (form) {
    form.addEventListener('input', function () { apply(); });
    form.addEventListener('change', function (e) {
      if (e.target === fHood) { try { localStorage.setItem('hh-hood', fHood.value); } catch (err) { /* ignore */ } }
      apply();
    });
  }

  document.querySelectorAll('.copy[data-copy]').forEach(function (b) {
    b.addEventListener('click', function () {
      var text = b.dataset.copy;
      var done = function () { b.textContent = 'Copied'; setTimeout(function () { b.textContent = 'Copy'; }, 1800); };
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, function () { selectEmail(); });
      } else selectEmail();
      function selectEmail() {
        var el = document.getElementById('email');
        if (!el) return;
        var r = document.createRange(); r.selectNodeContents(el);
        var s = window.getSelection(); s.removeAllRanges(); s.addRange(r);
      }
    });
  });

  tick();
  setInterval(tick, 60000);

  // Group bookings form (/group-bookings/): inline errors, then send without leaving the page
  var gb = document.getElementById('gb-form');
  if (gb) {
    var gbAlert = document.getElementById('gb-alert');
    var gbDone = document.getElementById('gb-done');
    var ymd = function (d) { return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); };
    var phl = new Date(new Date().toLocaleString('en-US', { timeZone: cfg.tz }));
    var minDate = new Date(phl); minDate.setDate(minDate.getDate() + 3);
    gb.elements.preferred_date.min = ymd(minDate);
    gb.elements.backup_date.min = ymd(phl);
    var qs = new URLSearchParams(location.search);
    gb.elements.source_url.value = location.href.slice(0, 1000);
    ['utm_source', 'utm_medium', 'utm_campaign'].forEach(function (k) { gb.elements[k].value = (qs.get(k) || '').slice(0, 200); });
    if (qs.get('sent')) { gb.hidden = true; gbDone.hidden = false; }
    else if (qs.get('error')) { gbAlert.textContent = qs.get('error'); gbAlert.hidden = false; }

    var showErr = function (name, msg) {
      var wrap = gb.querySelector('[data-field="' + name + '"]');
      var p = document.getElementById(name + '-err');
      if (!wrap || !p) return;
      wrap.classList.toggle('has-err', !!msg);
      p.textContent = msg || ''; p.hidden = !msg;
      wrap.querySelectorAll('input, select, textarea').forEach(function (el) { if (msg) el.setAttribute('aria-invalid', 'true'); else el.removeAttribute('aria-invalid'); });
    };
    var checked = function (name) { return Array.prototype.filter.call(gb.querySelectorAll('input[name="' + name + '"]'), function (x) { return x.checked; }).map(function (x) { return x.value; }); };
    var validate = function () {
      var f = gb.elements, e = {};
      if (!f.name.value.trim()) e.name = 'Please enter your name.';
      if (!f.company.value.trim()) e.company = 'Please enter your company.';
      if (!/^[^@\s]+@[^@\s]+\.[a-z]{2,}$/i.test(f.email.value.trim())) e.email = 'Please enter a valid work email.';
      if (!f.event_type.value) e.event_type = 'Please choose an event type.';
      var n = Number(f.group_size.value);
      if (!f.group_size.value || !Number.isInteger(n) || n < 8 || n > 200) e.group_size = 'Group size must be between 8 and 200.';
      if (!f.preferred_date.value) e.preferred_date = 'Please choose a date.';
      else if (f.preferred_date.value < f.preferred_date.min) e.preferred_date = 'Please pick a date at least 3 days from today.';
      if (f.backup_date.value && f.backup_date.value < f.backup_date.min) e.backup_date = 'Please pick a backup date in the future, or leave it blank.';
      if (!f.start_time.value) e.start_time = 'Please choose a start time.';
      if (!f.budget.value) e.budget = 'Please choose a budget.';
      if (!checked('neighborhoods').length) e.neighborhoods = 'Please choose at least one neighborhood.';
      if (!f.consent.checked) e.consent = 'Please check the box so we can contact you about this event.';
      return e;
    };
    var paint = function (errors) {
      ['name', 'company', 'email', 'phone', 'event_type', 'group_size', 'preferred_date', 'backup_date', 'start_time', 'budget', 'neighborhoods', 'needs', 'details', 'consent']
        .forEach(function (k) { showErr(k, errors[k]); });
    };
    // clear a field's error as soon as it's fixed
    gb.addEventListener('change', function (ev) {
      var wrap = ev.target.closest('[data-field]');
      if (wrap && wrap.classList.contains('has-err')) { var k = wrap.dataset.field; showErr(k, validate()[k]); }
    });
    gb.addEventListener('submit', function (ev) {
      ev.preventDefault();
      gbAlert.hidden = true;
      var errors = validate();
      paint(errors);
      var first = Object.keys(errors)[0];
      if (first) {
        gbAlert.textContent = 'Please fix the highlighted fields.'; gbAlert.hidden = false;
        var el = document.getElementById('gb-' + first); if (el) el.focus();
        return;
      }
      var f = gb.elements, data = {};
      ['name', 'company', 'email', 'phone', 'event_type', 'group_size', 'preferred_date', 'backup_date', 'start_time', 'budget', 'details', 'website',
        'source_url', 'utm_source', 'utm_medium', 'utm_campaign'].forEach(function (k) { data[k] = f[k].value; });
      data.neighborhoods = checked('neighborhoods'); data.needs = checked('needs'); data.consent = f.consent.checked;
      var ts = gb.querySelector('[name="cf-turnstile-response"]'); if (ts) data['cf-turnstile-response'] = ts.value;
      var btn = gb.querySelector('.gb-submit');
      btn.disabled = true; btn.textContent = 'Sending...';
      var fail = function (msg) {
        btn.disabled = false; btn.textContent = 'Get my bar matches';
        gbAlert.textContent = msg; gbAlert.hidden = false; gbAlert.focus && gbAlert.scrollIntoView({ block: 'center' });
        if (window.turnstile) { try { window.turnstile.reset(); } catch (e) { /* ignore */ } }
      };
      fetch(gb.action, { method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify(data) })
        .then(function (r) { return r.json().catch(function () { return { ok: false }; }); })
        .then(function (res) {
          if (res && res.ok) {
            gb.hidden = true;
            if (res.reference) document.getElementById('gb-ref').textContent = ' (reference ' + res.reference + ')';
            gbDone.hidden = false; gbDone.focus();
            return;
          }
          if (res && res.errors) { paint(res.errors); var k = Object.keys(res.errors)[0]; var el = document.getElementById('gb-' + k); if (el) el.focus(); }
          fail((res && res.message) || 'Something went wrong. Please try again, or email 215hhphilly@gmail.com.');
        })
        .catch(function () { fail('We couldn\'t reach the server. Check your connection and try again.'); });
    });
  }
})();
