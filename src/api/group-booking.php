<?php
/*
 * 215 Happy Hour - group happy hour booking requests (/group-bookings/).
 *
 * Takes the form (JSON from the page's script, or a plain form post without JavaScript), checks it,
 * saves it to Supabase (group_booking_requests, insert-only with the publishable key), then emails
 * the site owner and sends the requester a short confirmation.
 *
 * Settings come from config.php next to this file, written by the deploy from GitHub secrets
 * (never committed). See docs/group-bookings.md.
 */
declare(strict_types=1);

const NEIGHBORHOODS = ['Center City', 'Old City', 'Fishtown', 'Northern Liberties', 'University City', 'South Philly', 'Manayunk', 'Other'];
const EVENT_TYPES = ['Team outing', 'Farewell/celebration', 'Client event', 'Holiday party', 'Other'];
const BUDGETS = ['Under $25', '$25-40', '$40-60', '$60+', 'Not sure'];
const NEEDS = ['Reserved/private area', 'Food package', 'Outdoor space', 'A/V or screen', 'Accessible venue', 'Non-alcoholic options'];

$cfgFile = __DIR__ . '/config.php';
$cfg = is_file($cfgFile) ? (array) require $cfgFile : [];
$cfg += [
    'supabase_url' => getenv('SUPABASE_URL') ?: '',
    'supabase_anon_key' => getenv('SUPABASE_ANON_KEY') ?: '',
    'resend_api_key' => getenv('RESEND_API_KEY') ?: '',
    'notify_email' => getenv('BOOKING_NOTIFY_EMAIL') ?: '',
    'from_email' => getenv('BOOKING_FROM_EMAIL') ?: '',
    'turnstile_secret' => getenv('TURNSTILE_SECRET_KEY') ?: '',
    'ip_salt' => getenv('BOOKING_IP_SALT') ?: '',
    'site_url' => 'https://215happyhour.com',
];
$wantsJson = stripos($_SERVER['HTTP_ACCEPT'] ?? '', 'application/json') !== false
    || stripos($_SERVER['CONTENT_TYPE'] ?? '', 'application/json') !== false;

function respond(int $code, array $body): void
{
    global $wantsJson, $cfg;
    if (!$wantsJson) {   // plain form post (no JavaScript): back to the page
        $q = $body['ok'] ?? false ? 'sent=1' : 'error=' . rawurlencode($body['message'] ?? 'Something went wrong');
        header('Location: ' . rtrim($cfg['site_url'], '/') . '/group-bookings/?' . $q . '#booking', true, 303);
        exit;
    }
    http_response_code($code);
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode($body);
    exit;
}

if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    header('Allow: POST');
    respond(405, ['ok' => false, 'message' => 'Use the form on the group bookings page.']);
}

$raw = file_get_contents('php://input', false, null, 0, 20000) ?: '';
$in = stripos($_SERVER['CONTENT_TYPE'] ?? '', 'application/json') !== false ? (json_decode($raw, true) ?: []) : $_POST;

// honeypot: people never see this field, bots fill it in. Pretend it worked.
if (trim((string) ($in['website'] ?? '')) !== '') {
    respond(200, ['ok' => true]);
}

$s = fn(string $k, int $max = 200): string => mb_substr(trim(preg_replace('/\s+/u', ' ', (string) ($in[$k] ?? ''))), 0, $max);
$list = function (string $k) use ($in): array {
    $v = $in[$k] ?? [];
    return array_values(array_unique(array_map('strval', is_array($v) ? $v : [$v])));
};

$d = [
    'name' => $s('name', 120), 'company' => $s('company', 160), 'email' => strtolower($s('email', 254)), 'phone' => $s('phone', 40),
    'event_type' => $s('event_type'), 'preferred_date' => $s('preferred_date', 10), 'backup_date' => $s('backup_date', 10),
    'start_time' => $s('start_time', 5), 'group_size' => $s('group_size', 4), 'budget' => $s('budget'),
    'neighborhoods' => $list('neighborhoods'), 'needs' => $list('needs'),
    'details' => mb_substr(trim((string) ($in['details'] ?? '')), 0, 3000),
    'consent' => in_array($in['consent'] ?? '', [true, 'on', 'yes', '1', 1, 'true'], true),
    'source_url' => $s('source_url', 1000), 'utm_source' => $s('utm_source'), 'utm_medium' => $s('utm_medium'), 'utm_campaign' => $s('utm_campaign'),
];

$tz = new DateTimeZone('America/New_York');
$today = new DateTimeImmutable('today', $tz);
$errors = [];
if ($d['name'] === '') $errors['name'] = 'Please enter your name.';
if ($d['company'] === '') $errors['company'] = 'Please enter your company.';
if (!filter_var($d['email'], FILTER_VALIDATE_EMAIL) || !preg_match('/\.[a-z]{2,}$/i', $d['email'])) $errors['email'] = 'Please enter a valid work email.';
if (!in_array($d['event_type'], EVENT_TYPES, true)) $errors['event_type'] = 'Please choose an event type.';
$pref = DateTimeImmutable::createFromFormat('!Y-m-d', $d['preferred_date'], $tz);
if (!$pref) $errors['preferred_date'] = 'Please choose a date.';
elseif ($pref < $today->modify('+3 days')) $errors['preferred_date'] = 'Please pick a date at least 3 days from today.';
if ($d['backup_date'] !== '') {
    $bk = DateTimeImmutable::createFromFormat('!Y-m-d', $d['backup_date'], $tz);
    if (!$bk || $bk < $today) $errors['backup_date'] = 'Please pick a backup date in the future, or leave it blank.';
}
if (!preg_match('/^([01]\d|2[0-3]):[0-5]\d$/', $d['start_time'])) $errors['start_time'] = 'Please choose a start time.';
if (!ctype_digit($d['group_size']) || (int) $d['group_size'] < 8 || (int) $d['group_size'] > 200) $errors['group_size'] = 'Group size must be between 8 and 200.';
if (!in_array($d['budget'], BUDGETS, true)) $errors['budget'] = 'Please choose a budget.';
if (!$d['neighborhoods'] || array_diff($d['neighborhoods'], NEIGHBORHOODS)) $errors['neighborhoods'] = 'Please choose at least one neighborhood.';
if (array_diff($d['needs'], NEEDS)) $errors['needs'] = 'Please choose from the list.';
if (!$d['consent']) $errors['consent'] = 'Please check the box so we can contact you about this event.';
if ($errors) {
    respond(422, ['ok' => false, 'message' => 'Please fix the highlighted fields.', 'errors' => $errors]);
}

$ip = $_SERVER['REMOTE_ADDR'] ?? '';

// Cloudflare Turnstile, when it's set up
if ($cfg['turnstile_secret'] !== '') {
    $token = (string) ($in['cf-turnstile-response'] ?? '');
    $ok = false;
    if ($token !== '') {
        $r = post('https://challenges.cloudflare.com/turnstile/v0/siteverify',
            http_build_query(['secret' => $cfg['turnstile_secret'], 'response' => $token, 'remoteip' => $ip]),
            ['Content-Type: application/x-www-form-urlencoded']);
        $ok = $r['code'] === 200 && (json_decode($r['body'], true)['success'] ?? false);
    }
    if (!$ok) {
        respond(400, ['ok' => false, 'message' => 'We couldn\'t confirm you\'re not a bot. Please try again.']);
    }
}

if ($cfg['supabase_url'] === '' || $cfg['supabase_anon_key'] === '') {
    error_log('group-booking: Supabase is not configured');
    respond(503, ['ok' => false, 'message' => 'Bookings are briefly unavailable. Please email 215hhphilly@gmail.com.']);
}

$id = sprintf('%04x%04x-%04x-4%03x-%04x-%04x%04x%04x', ...array_map(fn($n) => random_int(0, $n), [65535, 65535, 65535, 4095, 65535, 65535, 65535, 65535]));
$id = substr_replace($id, dechex(8 + random_int(0, 3)), 19, 1);
$row = $d;
$row['id'] = $id;
$row['group_size'] = (int) $d['group_size'];
$row['phone'] = $d['phone'] ?: null;
$row['backup_date'] = $d['backup_date'] ?: null;
$row['details'] = $d['details'] ?: null;
foreach (['source_url', 'utm_source', 'utm_medium', 'utm_campaign'] as $k) $row[$k] = $d[$k] ?: null;
$row['ip_hash'] = $ip !== '' ? hash('sha256', $cfg['ip_salt'] . '|' . $ip) : null;

$r = post(rtrim($cfg['supabase_url'], '/') . '/rest/v1/group_booking_requests', json_encode($row), [
    'Content-Type: application/json',
    'apikey: ' . $cfg['supabase_anon_key'],
    'Authorization: Bearer ' . $cfg['supabase_anon_key'],
    'Prefer: return=minimal',
]);
if ($r['code'] < 200 || $r['code'] >= 300) {
    if (str_contains($r['body'], 'rate_limited')) {
        respond(429, ['ok' => false, 'message' => 'We got several requests from you in the last hour. Please wait a bit, or email 215hhphilly@gmail.com.']);
    }
    error_log('group-booking: Supabase insert failed ' . $r['code'] . ' ' . substr($r['body'], 0, 300));
    respond(502, ['ok' => false, 'message' => 'Something went wrong saving your request. Please try again, or email 215hhphilly@gmail.com.']);
}

// emails: a failure here doesn't lose the request (it's saved), so the visitor still sees success
$ref = strtoupper(substr($id, 0, 8));
$date = $pref->format('l, F j, Y');
$time = DateTimeImmutable::createFromFormat('H:i', $d['start_time'], $tz)->format('g:i a');
$lines = [
    'Reference' => $ref, 'Name' => $d['name'], 'Company' => $d['company'], 'Email' => $d['email'], 'Phone' => $d['phone'] ?: '-',
    'Event type' => $d['event_type'], 'Preferred date' => $date,
    'Backup date' => $d['backup_date'] ? DateTimeImmutable::createFromFormat('!Y-m-d', $d['backup_date'], $tz)->format('l, F j, Y') : '-',
    'Start time' => $time, 'Group size' => $d['group_size'], 'Budget per person' => $d['budget'],
    'Neighborhoods' => implode(', ', $d['neighborhoods']), 'Needs' => $d['needs'] ? implode(', ', $d['needs']) : '-',
    'Anything else' => $d['details'] ?: '-', 'Page' => $d['source_url'] ?: '-',
    'UTM' => trim(implode(' / ', array_filter([$d['utm_source'], $d['utm_medium'], $d['utm_campaign']]))) ?: '-',
];
$text = '';
$html = '<table cellpadding="6" style="border-collapse:collapse;font:15px/1.4 Arial,sans-serif">';
foreach ($lines as $k => $v) {
    $text .= "$k: $v\n";
    $html .= '<tr><td style="color:#61684f;vertical-align:top;white-space:nowrap">' . h($k) . '</td><td>' . nl2br(h((string) $v)) . '</td></tr>';
}
$html .= '</table>';

if ($cfg['notify_email'] !== '') {
    send_mail($cfg['notify_email'], "Group booking: {$d['company']}, {$d['group_size']} people, {$pref->format('M j')}",
        $html, "New group happy hour request\n\n$text", $d['email']);
}
$first = explode(' ', $d['name'])[0];
send_mail($d['email'], 'We got your group happy hour request',
    '<div style="font:15px/1.5 Arial,sans-serif;color:#23271c"><p>Hi ' . h($first) . ',</p>'
    . '<p>Thanks for telling us about your ' . h(strtolower($d['event_type'])) . ' for ' . h($d['group_size']) . ' people on ' . h($date) . '. '
    . 'We\'ll send 2-3 bars that fit your group, with a reserved area and food options, usually within one business day.</p>'
    . '<p>If anything changes, just reply to this email.</p><p>Cheers,<br>215 Happy Hour</p>'
    . '<p style="color:#61684f;font-size:13px">Reference ' . h($ref) . '</p></div>',
    "Hi $first,\n\nThanks for telling us about your " . strtolower($d['event_type']) . " for {$d['group_size']} people on $date. "
    . "We'll send 2-3 bars that fit your group, with a reserved area and food options, usually within one business day.\n\n"
    . "If anything changes, just reply to this email.\n\nCheers,\n215 Happy Hour\n\nReference $ref\n",
    $cfg['notify_email'] ?: null);

respond(200, ['ok' => true, 'reference' => $ref]);

// ---------------------------------------------------------------------------------------------

function h($v): string
{
    return htmlspecialchars((string) $v, ENT_QUOTES, 'UTF-8');
}

function post(string $url, string $body, array $headers): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_POST => true, CURLOPT_POSTFIELDS => $body, CURLOPT_HTTPHEADER => $headers,
        CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 15, CURLOPT_CONNECTTIMEOUT => 8]);
    $out = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    if ($out === false) error_log('group-booking: ' . $url . ' ' . curl_error($ch));
    curl_close($ch);
    return ['code' => $code, 'body' => (string) $out];
}

// Resend when RESEND_API_KEY is set; otherwise the server's own mail (PHP mail on HostGator).
function send_mail(string $to, string $subject, string $html, string $text, ?string $replyTo): void
{
    global $cfg;
    $from = $cfg['from_email'] ?: '215 Happy Hour <bookings@215happyhour.com>';
    if ($cfg['resend_api_key'] !== '') {
        $msg = ['from' => $from, 'to' => [$to], 'subject' => $subject, 'html' => $html, 'text' => $text];
        if ($replyTo) $msg['reply_to'] = $replyTo;
        $r = post('https://api.resend.com/emails', json_encode($msg),
            ['Content-Type: application/json', 'Authorization: Bearer ' . $cfg['resend_api_key']]);
        if ($r['code'] < 200 || $r['code'] >= 300) error_log('group-booking: Resend ' . $r['code'] . ' ' . substr($r['body'], 0, 300));
        return;
    }
    $headers = ['MIME-Version: 1.0', 'Content-Type: text/plain; charset=UTF-8', 'From: ' . $from];
    if ($replyTo) $headers[] = 'Reply-To: ' . $replyTo;
    if (!@mail($to, '=?UTF-8?B?' . base64_encode($subject) . '?=', $text, implode("\r\n", $headers))) {
        error_log('group-booking: mail() failed for ' . $subject);
    }
}
