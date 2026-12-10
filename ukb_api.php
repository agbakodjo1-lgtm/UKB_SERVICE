<?php
// =========================================================
// API REST MYSQL SÉCURISÉE POUR UKB_SERVICE
// Téléversez ce fichier sur votre serveur web (WAMP, XAMPP, cPanel, Hostinger)
// =========================================================

header("Content-Type: application/json; charset=UTF-8");
header("Access-Control-Allow-Origin: *");
header("Access-Control-Allow-Methods: GET, POST, OPTIONS");
header("Access-Control-Allow-Headers: Content-Type, Access-Control-Allow-Headers, Authorization, X-Requested-With");

if (isset($_SERVER['REQUEST_METHOD']) && $_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit();
}

// --- CONFIGURATION MYSQL ---
$host = getenv('MYSQLHOST') ?: 'localhost';
$db_port = getenv('MYSQLPORT') ?: '3306';
$db_name = getenv('MYSQLDATABASE') ?: 'ukb_service_db';
$username = getenv('MYSQLUSER') ?: 'root';
$password = getenv('MYSQLPASSWORD') ?: '';
try {
    $pdo = new PDO(
        "mysql:host=$host;port=$db_port;dbname=$db_name;charset=utf8mb4",
        $username,
        $password
    );
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
} catch (PDOException $e) {
    http_response_code(503);
    error_log('Database connection failed: ' . $e->getMessage());
    echo json_encode(["status" => "error", "message" => "Service temporairement indisponible."]);
    exit();
}

$composerAutoload = __DIR__ . '/vendor/autoload.php';
if (is_file($composerAutoload)) {
    require_once $composerAutoload;
}

$contentType = strtolower((string)($_SERVER['CONTENT_TYPE'] ?? ''));
$isMultipart = strpos($contentType, 'multipart/form-data') === 0;
$rawInput = $isMultipart ? '' : file_get_contents("php://input");
$data = !empty($rawInput) ? json_decode($rawInput, true) : [];
if (!is_array($data)) $data = [];
if (!$data && !empty($_POST)) $data = $_POST;

$action = isset($_GET['action']) ? $_GET['action'] : (isset($data['action']) ? $data['action'] : '');

function getBearerToken() {
    $authorization = $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '';
    if ($authorization === '' && function_exists('getallheaders')) {
        foreach (getallheaders() as $name => $value) {
            if (strcasecmp($name, 'Authorization') === 0) {
                $authorization = $value;
                break;
            }
        }
    }

    if (!preg_match('/^Bearer\s+([a-f0-9]{64})$/i', trim($authorization), $matches)) {
        return null;
    }
    return $matches[1];
}

function createLiveKitCallCredentials($authUser, string $roomName, string $callType): array {
    $serverUrl = trim((string)(getenv('LIVEKIT_URL') ?: ''));
    $apiKey = trim((string)(getenv('LIVEKIT_API_KEY') ?: ''));
    $apiSecret = trim((string)(getenv('LIVEKIT_API_SECRET') ?: ''));
    if ($serverUrl === '' || $apiKey === '' || $apiSecret === '') {
        throw new RuntimeException('LiveKit server credentials are not configured.');
    }
    if (!preg_match('#^wss?://[^/]+#i', $serverUrl)) {
        throw new RuntimeException('LIVEKIT_URL must be a reachable ws:// or wss:// URL.');
    }
    if (!class_exists(\Agence104\LiveKit\AccessToken::class)) {
        throw new RuntimeException('The LiveKit server SDK is not installed.');
    }

    $options = (new \Agence104\LiveKit\AccessTokenOptions())
        ->setIdentity('ukb-user-' . (int)$authUser['id'])
        ->setName((string)$authUser['name'])
        ->setTtl(7200);
    $videoSources = $callType === 'audio'
        ? ['microphone']
        : ['camera', 'microphone'];
    $grant = (new \Agence104\LiveKit\VideoGrant())
        ->setRoomJoin()
        ->setRoomName($roomName)
        ->setCanPublish()
        ->setCanSubscribe()
        ->setCanPublishData()
        ->setCanPublishSources($videoSources);
    $token = (new \Agence104\LiveKit\AccessToken($apiKey, $apiSecret))
        ->init($options)
        ->setGrant($grant)
        ->toJwt();
    if (!is_string($token) || $token === '') {
        throw new RuntimeException('LiveKit did not create an access token.');
    }

    return [
        'livekit_url' => $serverUrl,
        'livekit_token' => $token
    ];
}

function getAuthenticatedUser($pdo) {
    $token = getBearerToken();
    if (!$token) return null;

    $stmt = $pdo->prepare(
        "SELECT users.id, users.name, users.phone, users.role, users.is_vip,
                users.notifications_enabled, users.profile_photo_uri
         FROM users
         INNER JOIN user_sessions ON user_sessions.user_id = users.id
         WHERE user_sessions.token_hash = ? AND user_sessions.expires_at > UTC_TIMESTAMP()
         LIMIT 1"
    );
    $stmt->execute([hash('sha256', $token)]);
    return $stmt->fetch(PDO::FETCH_ASSOC);
}

function createSessionToken($pdo, $userId) {
    $token = bin2hex(random_bytes(32));
    $stmt = $pdo->prepare(
        "INSERT INTO user_sessions (user_id, token_hash, expires_at)
         VALUES (?, ?, DATE_ADD(UTC_TIMESTAMP(), INTERVAL 30 DAY))"
    );
    $stmt->execute([$userId, hash('sha256', $token)]);
    return $token;
}

function requireAuthenticatedUser($pdo) {
    $user = getAuthenticatedUser($pdo);
    if ($user) return $user;

    http_response_code(401);
    echo json_encode(["status" => "error", "message" => "Connexion requise ou session expirée."]);
    return null;
}

function requireAdminUser($pdo) {
    $user = requireAuthenticatedUser($pdo);
    if (!$user) return null;
    if (strtoupper((string)$user['role']) === 'ADMIN') return $user;

    http_response_code(403);
    echo json_encode(["status" => "error", "message" => "Action réservée à l’administrateur."]);
    return null;
}

function hidePaidCouponCodes($coupons) {
    foreach ($coupons as &$coupon) {
        $price = strtolower(trim((string)($coupon['price'] ?? '')));
        $isFree = $price === '' || $price === 'gratuit' || $price === 'free'
            || preg_match('/^0(?:[.,]0+)?(?:\s|$)/', $price) === 1;
        if (!$isFree) {
            $coupon['booking_code'] = '';
            $coupon['photo_uri'] = '';
        }
    }
    unset($coupon);
    return $coupons;
}

function isFreeCouponPrice($price) {
    $price = strtolower(trim((string)$price));
    return $price === '' || $price === 'gratuit' || $price === 'free'
        || preg_match('/^0(?:[.,]0+)?(?:\s|$)/', $price) === 1;
}

function parseXofCouponPrice($price) {
    $normalized = preg_replace('/[\s\x{00A0}]+/u', '', trim((string)$price));
    if (!preg_match('/^([0-9]+)(?:[.,]0+)?(?:FCFA|XOF|F)?$/i', $normalized, $matches)) {
        return null;
    }
    return filter_var($matches[1], FILTER_VALIDATE_INT);
}

function normalizePaymentPhone($phone) {
    $digits = preg_replace('/\D+/', '', (string)$phone);
    if (str_starts_with($digits, '00')) $digits = substr($digits, 2);
    return $digits;
}

function normalizeAccountPhone($phone) {
    $normalized = preg_replace('/[\s().-]+/', '', trim((string)$phone));
    if (!is_string($normalized) || preg_match('/^\+[1-9][0-9]{7,14}$/', $normalized) !== 1) {
        return null;
    }
    return $normalized;
}

function calculateCreatorWithdrawalFee($amount) {
    $feeRate = ($amount <= 1000 || $amount >= 5000) ? 0.10 : 0.15;
    return (int)round($amount * $feeRate, 0, PHP_ROUND_HALF_UP);
}

function manualCouponReceiptDirectory() {
    $configuredDirectory = getenv('UKB_PRIVATE_RECEIPT_DIR');
    return $configuredDirectory !== false && trim($configuredDirectory) !== ''
        ? rtrim($configuredDirectory, DIRECTORY_SEPARATOR)
        : sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'ukb_service_private_receipts';
}

function isManualCouponReceiptFilename($filename) {
    return preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', (string)$filename) === 1;
}

function fetchSportsJson($url, array $headers) {
    $handle = curl_init($url);
    if ($handle === false) {
        throw new RuntimeException('Unable to initialize the sports API request.');
    }
    curl_setopt_array($handle, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_CONNECTTIMEOUT => 8,
        CURLOPT_TIMEOUT => 15,
        CURLOPT_FOLLOWLOCATION => false
    ]);
    $body = curl_exec($handle);
    $status = (int)curl_getinfo($handle, CURLINFO_HTTP_CODE);
    $curlError = curl_error($handle);
    curl_close($handle);
    if (!is_string($body) || $status < 200 || $status >= 300) {
        throw new RuntimeException(
            'Sports API request failed with HTTP ' . $status
                . ($curlError !== '' ? ': ' . $curlError : '.')
        );
    }
    $decoded = json_decode($body, true);
    if (!is_array($decoded)) {
        throw new RuntimeException('Sports API returned invalid JSON.');
    }
    if (!empty($decoded['errors'])) {
        throw new RuntimeException('Sports API returned an API error.');
    }
    return $decoded;
}

function fetchApiFootballPredictionBatch(array $fixtures, string $apiKey): array {
    if (!$fixtures) return [];
    $multiHandle = curl_multi_init();
    $handles = [];
    foreach ($fixtures as $fixture) {
        $fixtureId = (int)($fixture['fixture']['id'] ?? 0);
        if ($fixtureId < 1) continue;
        $handle = curl_init(
            'https://v3.football.api-sports.io/predictions?fixture=' . $fixtureId
        );
        if ($handle === false) continue;
        curl_setopt_array($handle, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_HTTPHEADER => [
                'x-apisports-key: ' . $apiKey,
                'Accept: application/json'
            ],
            CURLOPT_CONNECTTIMEOUT => 8,
            CURLOPT_TIMEOUT => 15,
            CURLOPT_FOLLOWLOCATION => false
        ]);
        curl_multi_add_handle($multiHandle, $handle);
        $handles[$fixtureId] = $handle;
    }

    $running = null;
    do {
        $status = curl_multi_exec($multiHandle, $running);
        if ($status !== CURLM_OK) {
            break;
        }
        if ($running > 0) {
            $selected = curl_multi_select($multiHandle, 1.0);
            if ($selected === -1) usleep(100000);
        }
    } while ($running > 0);

    $predictions = [];
    foreach ($handles as $fixtureId => $handle) {
        $body = curl_multi_getcontent($handle);
        $httpStatus = (int)curl_getinfo($handle, CURLINFO_HTTP_CODE);
        if (is_string($body) && $httpStatus >= 200 && $httpStatus < 300) {
            $decoded = json_decode($body, true);
            if (is_array($decoded) && empty($decoded['errors'])
                && isset($decoded['response'][0]['predictions'])
                && is_array($decoded['response'][0]['predictions'])) {
                $predictions[$fixtureId] = $decoded['response'][0]['predictions'];
            }
        }
        curl_multi_remove_handle($multiHandle, $handle);
        curl_close($handle);
    }
    curl_multi_close($multiHandle);
    return $predictions;
}

function normalizeSportsTeamKey($name) {
    $plain = iconv('UTF-8', 'ASCII//TRANSLIT//IGNORE', (string)$name);
    if (!is_string($plain)) $plain = (string)$name;
    return strtolower((string)preg_replace('/[^a-z0-9]+/i', '', $plain));
}

function addSportsPrediction(array &$match, array $prediction) {
    $source = (string)($prediction['source'] ?? '');
    if ($source === '') return;
    foreach ($match['predictions'] as $existing) {
        if ($existing['source'] === $source) return;
    }
    $match['predictions'][] = $prediction;
    if (!in_array($source, $match['sources'], true)) {
        $match['sources'][] = $source;
    }
}

function loadTodaySportsPredictions($pdo): array {
    $timezone = new DateTimeZone('Africa/Lome');
    $today = (new DateTimeImmutable('now', $timezone))->format('Y-m-d');
    $cacheStmt = $pdo->prepare(
        "SELECT refreshed_at, payload_json,
                TIMESTAMPDIFF(MINUTE, refreshed_at, UTC_TIMESTAMP()) AS age_minutes
         FROM daily_sports_cache WHERE cache_date = ? LIMIT 1"
    );
    $cacheStmt->execute([$today]);
    $cached = $cacheStmt->fetch(PDO::FETCH_ASSOC);
    if ($cached && (int)$cached['age_minutes'] < 360) {
        $payload = json_decode((string)$cached['payload_json'], true);
        if (is_array($payload) && ($payload['provider'] ?? null) === 'api-football-v1') {
            $payload['cached'] = true;
            return $payload;
        }
    }

    $apiFootballKey = trim((string)(getenv('API_FOOTBALL_KEY') ?: ''));
    if ($apiFootballKey === '') {
        throw new RuntimeException(
            'Configure API_FOOTBALL_KEY on the server.'
        );
    }

    $matches = [];
    $sources = ['api_football' => 'unavailable'];
    $warnings = [];
    try {
        $query = http_build_query([
            'date' => $today,
            'timezone' => 'Africa/Lome'
        ]);
        $response = fetchSportsJson(
            'https://v3.football.api-sports.io/fixtures?' . $query,
            ['x-apisports-key: ' . $apiFootballKey, 'Accept: application/json']
        );
        $fixtures = $response['response'] ?? [];
        if (!is_array($fixtures)) $fixtures = [];
        $normalized = [];
        $fixtureKeys = [];
        foreach ($fixtures as $fixture) {
            if (!is_array($fixture)) continue;
            $fixtureId = (int)($fixture['fixture']['id'] ?? 0);
            $homeName = (string)($fixture['teams']['home']['name'] ?? '');
            $awayName = (string)($fixture['teams']['away']['name'] ?? '');
            $start = (string)($fixture['fixture']['date'] ?? '');
            if ($fixtureId < 1 || $homeName === '' || $awayName === '' || $start === '') continue;
            $dateTime = (new DateTimeImmutable($start))->setTimezone($timezone);
            $key = normalizeSportsTeamKey($homeName) . '|'
                . normalizeSportsTeamKey($awayName) . '|'
                . $dateTime->format('Y-m-d');
            $normalized[] = $fixture;
            $fixtureKeys[$fixtureId] = $key;
            $matches[$key] = [
                'id' => 'api-football-' . $fixtureId,
                'fixture_id' => $fixtureId,
                'kickoff' => $dateTime->format(DateTimeInterface::ATOM),
                'event_type' => (string)($fixture['league']['type'] ?? 'Match'),
                'league' => (string)($fixture['league']['name'] ?? ''),
                'league_country' => (string)($fixture['league']['country'] ?? ''),
                'league_round' => (string)($fixture['league']['round'] ?? ''),
                'venue' => (string)($fixture['fixture']['venue']['name'] ?? ''),
                'venue_city' => (string)($fixture['fixture']['venue']['city'] ?? ''),
                'status' => (string)($fixture['fixture']['status']['long'] ?? ''),
                'home_team' => $homeName,
                'home_logo' => (string)($fixture['teams']['home']['logo'] ?? ''),
                'away_team' => $awayName,
                'away_logo' => (string)($fixture['teams']['away']['logo'] ?? ''),
                'sources' => ['API-Football'],
                'predictions' => [],
                'bookmaker_odds' => []
            ];
        }

        $sources['api_football'] = 'available';
        $predictionMatches = array_slice($normalized, 0, 7);
        $apiPredictions = fetchApiFootballPredictionBatch($predictionMatches, $apiFootballKey);
        foreach ($predictionMatches as $fixture) {
            $fixtureId = (int)($fixture['fixture']['id'] ?? 0);
            $key = $fixtureKeys[$fixtureId] ?? '';
            if ($key === '' || !isset($matches[$key], $apiPredictions[$fixtureId])) continue;
            $prediction = $apiPredictions[$fixtureId];
            $percent = $prediction['percent'] ?? [];
            $values = [];
            foreach (['home', 'draw', 'away'] as $outcome) {
                $rawValue = trim((string)($percent[$outcome] ?? ''));
                $values[$outcome] = (float)str_replace('%', '', $rawValue);
            }
            $homeName = (string)($fixture['teams']['home']['name'] ?? '');
            $awayName = (string)($fixture['teams']['away']['name'] ?? '');
            $choice = (string)($prediction['winner']['name'] ?? '');
            if ($choice === '') {
                $choice = $values['home'] >= $values['draw'] && $values['home'] >= $values['away']
                    ? $homeName
                    : ($values['away'] >= $values['draw'] ? $awayName : 'Match nul');
            }
            $advice = trim((string)($prediction['advice'] ?? ''));
            $winOrDraw = $prediction['win_or_draw'] ?? null;
            addSportsPrediction($matches[$key], [
                'source' => 'API-Football',
                'market' => 'Résultat du match',
                'recommendation' => $advice !== '' ? $advice : $choice,
                'confidence_percent' => max($values),
                'expected_goals_home' => (string)($prediction['goals']['home'] ?? ''),
                'expected_goals_away' => (string)($prediction['goals']['away'] ?? ''),
                'under_over' => (string)($prediction['under_over'] ?? ''),
                'win_or_draw' => is_bool($winOrDraw)
                    ? ($winOrDraw ? 'Oui' : 'Non')
                    : (string)($winOrDraw ?? ''),
                'probabilities' => [
                    'domicile' => $values['home'],
                    'nul' => $values['draw'],
                    'extérieur' => $values['away']
                ]
            ]);
        }

        $oddsFixtures = [];
        try {
            $oddsResponse = fetchSportsJson(
                'https://v3.football.api-sports.io/odds?' . $query,
                ['x-apisports-key: ' . $apiFootballKey, 'Accept: application/json']
            );
            $oddsFixtures = $oddsResponse['response'] ?? [];
        } catch (Throwable $error) {
            error_log('API-Football odds request failed: ' . $error->getMessage());
            $warnings[] = str_contains($error->getMessage(), 'HTTP 429')
                ? 'API-Football a limité les demandes de cotes (HTTP 429). Les matchs restent accessibles; réessaie plus tard.'
                : 'Les cotes API-Football sont indisponibles avec ce forfait ou temporairement.';
        }
        if (!is_array($oddsFixtures)) $oddsFixtures = [];
        foreach ($oddsFixtures as $fixtureOdds) {
            if (!is_array($fixtureOdds)) continue;
            $fixtureId = (int)($fixtureOdds['fixture']['id'] ?? 0);
            $key = $fixtureKeys[$fixtureId] ?? '';
            if ($key === '' || !isset($matches[$key])) continue;
            $bookmakerOdds = [];
            $rawBookmakers = $fixtureOdds['bookmakers'] ?? [];
            if (!is_array($rawBookmakers)) continue;
            foreach (array_slice($rawBookmakers, 0, 12) as $bookmaker) {
                if (!is_array($bookmaker)) continue;
                $markets = [];
                $rawBets = $bookmaker['bets'] ?? [];
                if (!is_array($rawBets)) continue;
                foreach (array_slice($rawBets, 0, 40) as $bet) {
                    if (!is_array($bet)) continue;
                    $options = [];
                    $rawValues = $bet['values'] ?? [];
                    if (!is_array($rawValues)) continue;
                    foreach (array_slice($rawValues, 0, 30) as $value) {
                        if (!is_array($value)) continue;
                        $odd = (float)($value['odd'] ?? 0);
                        $name = trim((string)($value['value'] ?? ''));
                        if ($name !== '' && is_finite($odd) && $odd > 1) {
                            $options[] = ['name' => $name, 'odd' => $odd];
                        }
                    }
                    if ($options) {
                        $markets[] = [
                            'name' => (string)($bet['name'] ?? 'Autre'),
                            'options' => $options
                        ];
                    }
                }
                if ($markets) {
                    $bookmakerOdds[] = [
                        'bookmaker' => (string)($bookmaker['name'] ?? ''),
                        'markets' => $markets
                    ];
                }
            }
            $matches[$key]['bookmaker_odds'] = $bookmakerOdds;
        }
    } catch (Throwable $error) {
        error_log('API-Football daily fixtures, predictions or odds request failed: ' . $error->getMessage());
        $sources['api_football'] = 'unavailable';
        $warnings[] = 'API-Football ne répond pas ou les données demandées ne sont pas incluses dans le forfait.';
    }

    if (!$matches && $warnings && $cached) {
        $payload = json_decode((string)$cached['payload_json'], true);
        if (is_array($payload) && ($payload['provider'] ?? null) === 'api-football-v1') {
            $payload['cached'] = true;
            $payload['stale'] = true;
            $payload['warnings'] = array_values(array_unique(array_merge(
                $payload['warnings'] ?? [],
                $warnings
            )));
            return $payload;
        }
    }

    if (!$matches && $warnings) {
        throw new RuntimeException(implode(' ', $warnings));
    }

    $payload = [
        'provider' => 'api-football-v1',
        'date' => $today,
        'timezone' => 'Africa/Lome',
        'sources' => $sources,
        'warnings' => array_values(array_unique($warnings)),
        'matches' => array_values($matches),
        'cached' => false,
        'stale' => false
    ];
    usort($payload['matches'], static function ($left, $right) {
        return strcmp($left['kickoff'], $right['kickoff']);
    });
    $cacheJson = json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    if (!is_string($cacheJson)) {
        throw new RuntimeException('Unable to encode sports prediction cache.');
    }
    $store = $pdo->prepare(
        "INSERT INTO daily_sports_cache (cache_date, refreshed_at, payload_json)
         VALUES (?, UTC_TIMESTAMP(), ?)
         ON DUPLICATE KEY UPDATE refreshed_at = VALUES(refreshed_at),
                                 payload_json = VALUES(payload_json)"
    );
    $store->execute([$today, $cacheJson]);
    return $payload;
}

function notifyNetworkMembers(
    $pdo,
    $networkCode,
    $actorId,
    $eventType,
    $title,
    $body,
    $relatedId = null,
    $callRoom = null,
    $callType = null,
    $membersOnly = false
) {
    $recipientQuery = $membersOnly
        ? "SELECT user_id FROM network_members WHERE network_code = ?"
        : "SELECT user_id FROM network_members WHERE network_code = ?
           UNION
           SELECT user_id FROM network_followers WHERE network_code = ?
           UNION
           SELECT owner_id AS user_id FROM networks WHERE network_code = ?";
    $recipientParams = $membersOnly
        ? [$networkCode, $actorId]
        : [$networkCode, $networkCode, $networkCode, $actorId];
    $notificationPreference = $membersOnly
        ? ""
        : "AND users.notifications_enabled = 1";
    $stmt = $pdo->prepare(
        "SELECT recipients.user_id
         FROM ($recipientQuery) AS recipients
         INNER JOIN users ON users.id = recipients.user_id
         WHERE recipients.user_id <> ? $notificationPreference"
    );
    $stmt->execute($recipientParams);
    $insert = $pdo->prepare(
        "INSERT INTO app_notifications
            (user_id, actor_user_id, network_code, event_type, title, body,
             related_id, call_room, call_type)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
    );
    foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $recipientId) {
        $insert->execute([
            $recipientId,
            $actorId,
            $networkCode,
            $eventType,
            $title,
            $body,
            $relatedId,
            $callRoom,
            $callType
        ]);
    }
}

function notifyAllUsers($pdo, $actorId, $eventType, $title, $body, $relatedId = null) {
    $stmt = $pdo->prepare(
        "SELECT id FROM users WHERE id <> ? AND notifications_enabled = 1"
    );
    $stmt->execute([$actorId]);
    $insert = $pdo->prepare(
        "INSERT INTO app_notifications
            (user_id, actor_user_id, event_type, title, body, related_id)
         VALUES (?, ?, ?, ?, ?, ?)"
    );
    foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $recipientId) {
        $insert->execute([$recipientId, $actorId, $eventType, $title, $body, $relatedId]);
    }
}

function isNetworkMemberBlocked($pdo, $networkCode, $userId) {
    $stmt = $pdo->prepare(
        "SELECT 1 FROM network_member_blocks
         WHERE network_code = ? AND user_id = ? LIMIT 1"
    );
    $stmt->execute([$networkCode, $userId]);
    return (bool)$stmt->fetchColumn();
}

function generateUniqueNetworkCode($pdo) {
    $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    $check = $pdo->prepare("SELECT 1 FROM networks WHERE network_code = ? LIMIT 1");

    for ($attempt = 0; $attempt < 10; $attempt++) {
        $bytes = random_bytes(10);
        $code = '';
        for ($index = 0; $index < 10; $index++) {
            $code .= $alphabet[ord($bytes[$index]) & 31];
        }

        $check->execute([$code]);
        if (!$check->fetchColumn()) return $code;
    }

    throw new RuntimeException('Impossible de générer un code réseau unique.');
}

function publicProfilePhotoUri($userId, $filename) {
    if (!is_string($filename) || $filename === '') return '';
    return 'ukb_api.php?action=get_profile_photo&user_id=' . (int)$userId
        . '&v=' . rawurlencode($filename);
}

// --- ROUTAGE DES REQUÊTES ---
switch ($action) {
    case 'health_check':
        echo json_encode(["status" => "success", "message" => "API et base de données disponibles."]);
        break;

    case 'get_today_sports_predictions':
        try {
            echo json_encode([
                "status" => "success",
                "data" => loadTodaySportsPredictions($pdo)
            ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        } catch (Throwable $error) {
            error_log('Daily sports predictions unavailable: ' . $error->getMessage());
            http_response_code(503);
            $message = str_starts_with($error->getMessage(), 'Configure ')
                ? 'Configure API_FOOTBALL_KEY dans Apache, puis redémarre le serveur.'
                : 'API-Football est indisponible. Vérifie la clé, les droits du forfait et la connexion du serveur.';
            echo json_encode(["status" => "error", "message" => $message]);
        }
        break;

    case 'request_manual_coupon_payment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $couponId = filter_var($data['coupon_id'] ?? null, FILTER_VALIDATE_INT);
        $provider = (string)($data['provider'] ?? '');
        $payerPhone = normalizePaymentPhone($data['phone_number'] ?? '');
        if (!$couponId || $couponId < 1
            || !in_array($provider, ['tmoney_tg', 'moov_tg'], true)
            || !str_starts_with($payerPhone, '228')
            || strlen($payerPhone) !== 11) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Coupon, mode de paiement ou numéro payeur invalide."]);
            break;
        }

        $couponStmt = $pdo->prepare(
            "SELECT coupons.id, coupons.author_user_id, coupons.price,
                    coupons.network_code, coupons.title,
                    authors.name AS seller_name, authors.phone AS seller_phone
             FROM coupons
             LEFT JOIN users AS authors ON authors.id = coupons.author_user_id
             WHERE coupons.id = ? LIMIT 1"
        );
        $couponStmt->execute([$couponId]);
        $coupon = $couponStmt->fetch(PDO::FETCH_ASSOC);
        if (!$coupon) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Coupon introuvable."]);
            break;
        }
        if (isFreeCouponPrice($coupon['price'])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Ce coupon est gratuit et ne nécessite aucun paiement."]);
            break;
        }

        $amount = parseXofCouponPrice($coupon['price']);
        $sellerUserId = (int)($coupon['author_user_id'] ?? 0);
        $recipientPhone = normalizePaymentPhone($coupon['seller_phone'] ?? '');
        if ($amount === null || $amount < 100) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Le prix doit être un montant entier d’au moins 100 FCFA."]);
            break;
        }
        if ($sellerUserId < 1 || $recipientPhone === '') {
            http_response_code(409);
            echo json_encode(["status" => "error", "message" => "L’auteur doit avoir un compte avec un numéro de téléphone enregistré pour recevoir ce paiement."]);
            break;
        }
        if (!str_starts_with($recipientPhone, '228') || strlen($recipientPhone) !== 11) {
            http_response_code(409);
            echo json_encode(["status" => "error", "message" => "Le numéro enregistré de l’auteur n’est pas un numéro togolais valide pour recevoir ce paiement."]);
            break;
        }
        if ($sellerUserId === (int)$authUser['id']) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Tu ne peux pas acheter ton propre coupon."]);
            break;
        }

        $networkCode = strtoupper(trim((string)($coupon['network_code'] ?? '')));
        if ($networkCode !== '') {
            $memberStmt = $pdo->prepare(
                "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
            );
            $memberStmt->execute([$networkCode, $authUser['id']]);
            if (!$memberStmt->fetch()) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Rejoins le réseau avant d’acheter ce coupon."]);
                break;
            }
        }

        try {
            $pdo->beginTransaction();
            $buyerLockStmt = $pdo->prepare(
                "SELECT id FROM users WHERE id = ? FOR UPDATE"
            );
            $buyerLockStmt->execute([$authUser['id']]);
            $existingStmt = $pdo->prepare(
                "SELECT order_id, status, payment_method, recipient_phone_snapshot,
                        buyer_reference, buyer_confirmed_at, receipt_filename
                 FROM coupon_payments
                 WHERE user_id = ? AND coupon_id = ?
                   AND status IN ('PENDING', 'SUCCESSFUL')
                 ORDER BY id DESC LIMIT 1 FOR UPDATE"
            );
            $existingStmt->execute([$authUser['id'], $couponId]);
            $existing = $existingStmt->fetch(PDO::FETCH_ASSOC);
            if ($existing) {
                if ($existing['status'] === 'PENDING'
                    && $existing['payment_method'] !== 'MANUAL') {
                    $pdo->rollBack();
                    http_response_code(409);
                    echo json_encode(["status" => "error", "message" => "Une ancienne demande FeexPay est encore en cours. Vérifie son statut avant d’effectuer un transfert manuel."]);
                    break;
                }
                $pdo->commit();
                echo json_encode([
                    "status" => "success",
                    "payment_id" => $existing['order_id'],
                    "payment_status" => $existing['status'],
                    "recipient_phone" => $existing['recipient_phone_snapshot'],
                    "seller_name" => (string)$coupon['seller_name'],
                    "buyer_confirmed" => $existing['buyer_confirmed_at'] !== null,
                    "buyer_reference" => (string)($existing['buyer_reference'] ?? ''),
                    "receipt_available" => isManualCouponReceiptFilename($existing['receipt_filename'] ?? ''),
                    "message" => $existing['status'] === 'SUCCESSFUL'
                        ? "Ce coupon est déjà payé."
                        : "Transfère le montant au numéro affiché, puis indique la référence de la transaction."
                ]);
                break;
            }

            $orderId = bin2hex(random_bytes(16));
            $callbackToken = bin2hex(random_bytes(16));
            $insertPayment = $pdo->prepare(
                "INSERT INTO coupon_payments
                    (order_id, user_id, coupon_id, provider, payment_method,
                     phone_number, amount, callback_token_hash, seller_user_id,
                     network_code_snapshot, coupon_title_snapshot, recipient_phone_snapshot)
                 VALUES (?, ?, ?, ?, 'MANUAL', ?, ?, ?, ?, ?, ?, ?)"
            );
            $insertPayment->execute([
                $orderId,
                $authUser['id'],
                $couponId,
                $provider,
                $payerPhone,
                $amount,
                hash('sha256', $callbackToken),
                $sellerUserId,
                $networkCode === '' ? null : $networkCode,
                (string)$coupon['title'],
                $recipientPhone
            ]);
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        echo json_encode([
            "status" => "success",
            "payment_id" => $orderId,
            "payment_status" => "PENDING",
            "recipient_phone" => $recipientPhone,
            "seller_name" => (string)$coupon['seller_name'],
            "buyer_confirmed" => false,
            "buyer_reference" => '',
            "receipt_available" => false,
            "message" => "Transfère le montant au numéro affiché, puis indique la référence de la transaction."
        ]);
        break;

    case 'request_coupon_payment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $couponId = filter_var($data['coupon_id'] ?? null, FILTER_VALIDATE_INT);
        $provider = (string)($data['provider'] ?? '');
        $providerEndpoints = [
            'tmoney_tg' => 'https://api-v2.feexpay.me/api/transactions/public/requesttopay/togocom_tg',
            'moov_tg' => 'https://api-v2.feexpay.me/api/transactions/public/requesttopay/moov_tg'
        ];
        if (!$couponId || $couponId < 1 || !isset($providerEndpoints[$provider])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Coupon ou mode de paiement invalide."]);
            break;
        }

        $couponStmt = $pdo->prepare(
            "SELECT coupons.id, coupons.price, coupons.network_code, coupons.title,
                    networks.owner_id AS network_owner_id
             FROM coupons
             LEFT JOIN networks ON networks.network_code = coupons.network_code
             WHERE coupons.id = ? LIMIT 1"
        );
        $couponStmt->execute([$couponId]);
        $coupon = $couponStmt->fetch(PDO::FETCH_ASSOC);
        if (!$coupon) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Coupon introuvable."]);
            break;
        }
        if (isFreeCouponPrice($coupon['price'])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Ce coupon est gratuit et ne nécessite aucun paiement."]);
            break;
        }

        $amount = parseXofCouponPrice($coupon['price']);
        if ($amount === null || $amount < 100) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Le prix doit être un montant entier d’au moins 100 FCFA."]);
            break;
        }

        $networkCode = strtoupper(trim((string)($coupon['network_code'] ?? '')));
        $sellerUserId = $networkCode === '' ? null : (int)($coupon['network_owner_id'] ?? 0);
        if ($sellerUserId === 0) $sellerUserId = null;
        if ($networkCode !== '') {
            $memberStmt = $pdo->prepare(
                "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
            );
            $memberStmt->execute([$networkCode, $authUser['id']]);
            if (!$memberStmt->fetch()) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Rejoignez le réseau avant d’acheter ce coupon."]);
                break;
            }
        }

        $countryCode = strtoupper(trim((string)($data['country_code'] ?? '')));
        $phoneNumber = normalizePaymentPhone($data['phone_number'] ?? '');
        if ($countryCode !== 'TG'
            || !str_starts_with($phoneNumber, '228')
            || strlen($phoneNumber) !== 11) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Sélectionnez le Togo et saisissez un numéro complet commençant par 228."]);
            break;
        }

        $existingStmt = $pdo->prepare(
            "SELECT order_id, status FROM coupon_payments
             WHERE user_id = ? AND coupon_id = ?
               AND status IN ('PENDING', 'SUCCESSFUL')
             ORDER BY id DESC LIMIT 1"
        );
        $existingStmt->execute([$authUser['id'], $couponId]);
        $existing = $existingStmt->fetch(PDO::FETCH_ASSOC);
        if ($existing) {
            echo json_encode([
                "status" => "success",
                "payment_id" => $existing['order_id'],
                "payment_status" => $existing['status'],
                "message" => $existing['status'] === 'SUCCESSFUL'
                    ? "Ce coupon est déjà payé."
                    : "Une demande de paiement est déjà en cours. Confirmez-la sur votre téléphone."
            ]);
            break;
        }

        $apiKey = trim(getenv('FEEXPAY_API_KEY') ?: ($_SERVER['FEEXPAY_API_KEY'] ?? ''));
        $shopId = trim(getenv('FEEXPAY_SHOP_ID') ?: ($_SERVER['FEEXPAY_SHOP_ID'] ?? ''));
        if ($apiKey === '' || $shopId === '') {
            http_response_code(503);
            echo json_encode(["status" => "error", "message" => "Le paiement FeexPay n’est pas encore configuré sur le serveur."]);
            break;
        }
        if (!function_exists('curl_init')) {
            http_response_code(503);
            echo json_encode(["status" => "error", "message" => "Le module cURL PHP est requis pour le paiement FeexPay."]);
            break;
        }

        $orderId = bin2hex(random_bytes(16));
        $callbackToken = bin2hex(random_bytes(16));
        $callbackInfo = $orderId . '.' . $callbackToken;
        $insertPayment = $pdo->prepare(
            "INSERT INTO coupon_payments
                (order_id, user_id, coupon_id, provider, phone_number, amount,
                 callback_token_hash, seller_user_id, network_code_snapshot, coupon_title_snapshot)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
        );
        $insertPayment->execute([
            $orderId,
            $authUser['id'],
            $couponId,
            $provider,
            $phoneNumber,
            $amount,
            hash('sha256', $callbackToken),
            $sellerUserId,
            $networkCode === '' ? null : $networkCode,
            $networkCode === '' ? null : (string)$coupon['title']
        ]);

        $nameParts = preg_split('/\s+/', trim((string)$authUser['name']), 2);
        $requestBody = [
            'phoneNumber' => $phoneNumber,
            'amount' => $amount,
            'shop' => $shopId,
            'first_name' => $nameParts[0] ?? '',
            'last_name' => $nameParts[1] ?? '',
            'callback_info' => $callbackInfo
        ];
        $curl = curl_init($providerEndpoints[$provider]);
        curl_setopt_array($curl, [
            CURLOPT_POST => true,
            CURLOPT_POSTFIELDS => json_encode($requestBody, JSON_UNESCAPED_UNICODE),
            CURLOPT_HTTPHEADER => [
                'Accept: application/json',
                'Content-Type: application/json',
                'Authorization: Bearer ' . $apiKey
            ],
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => 10,
            CURLOPT_TIMEOUT => 30
        ]);
        $providerResponse = curl_exec($curl);
        $curlError = curl_error($curl);
        $providerHttpStatus = (int)curl_getinfo($curl, CURLINFO_HTTP_CODE);
        curl_close($curl);

        if ($providerResponse === false) {
            error_log('FeexPay request error: ' . $curlError);
            echo json_encode([
                "status" => "success",
                "payment_id" => $orderId,
                "payment_status" => "PENDING",
                "message" => "La réponse du prestataire tarde. Vérifiez votre téléphone avant de recommencer."
            ]);
            break;
        }

        $providerData = json_decode($providerResponse, true);
        $providerStatus = is_array($providerData)
            ? (int)($providerData['statusCode'] ?? $providerHttpStatus)
            : $providerHttpStatus;
        if ($providerHttpStatus < 200 || $providerHttpStatus >= 300
            || $providerStatus < 200 || $providerStatus >= 300
            || !is_array($providerData)) {
            $providerMessage = '';
            if (is_array($providerData)) {
                foreach (['message', 'error', 'description'] as $messageKey) {
                    $candidate = $providerData[$messageKey] ?? null;
                    if (is_array($candidate)) {
                        $candidate = $candidate['message'] ?? $candidate['description'] ?? null;
                    }
                    if (is_string($candidate) && trim($candidate) !== '') {
                        $providerMessage = trim(strip_tags($candidate));
                        break;
                    }
                }
            }
            $providerMessage = preg_replace('/[\r\n\t]+/', ' ', $providerMessage);
            $providerMessage = preg_replace('/Bearer\s+\S+/i', 'Bearer [masqué]', $providerMessage);
            $providerMessage = substr(trim((string)$providerMessage), 0, 240);
            if ($providerMessage === '') {
                $providerMessage = 'Erreur HTTP ' . $providerHttpStatus
                    . ' (code prestataire ' . $providerStatus . ').';
            }
            if (in_array($providerStatus, [401, 403], true)
                || strcasecmp($providerMessage, 'Unauthorized') === 0) {
                $providerMessage = 'Authentification refusée par FeexPay. Vérifiez la clé API '
                    . '(sans préfixe « Bearer »), le Shop ID, les droits du compte et '
                    . 'la cohérence entre les identifiants et le mode test/production.';
            }
            error_log('FeexPay rejected a payment request: ' . $providerMessage);
            $failPayment = $pdo->prepare(
                "UPDATE coupon_payments SET status = 'FAILED' WHERE order_id = ? AND status = 'PENDING'"
            );
            $failPayment->execute([$orderId]);
            http_response_code(502);
            echo json_encode([
                "status" => "error",
                "message" => "FeexPay a refusé la demande : " . $providerMessage
            ]);
            break;
        }

        $providerReference = $providerData['transref']
            ?? $providerData['reference']
            ?? $providerData['order_id']
            ?? null;
        if (is_scalar($providerReference) && (string)$providerReference !== '') {
            $saveReference = $pdo->prepare(
                "UPDATE coupon_payments SET provider_reference = ? WHERE order_id = ?"
            );
            $saveReference->execute([substr((string)$providerReference, 0, 100), $orderId]);
        }

        echo json_encode([
            "status" => "success",
            "payment_id" => $orderId,
            "payment_status" => "PENDING",
            "message" => "Demande envoyée. Confirmez le paiement sur votre téléphone."
        ]);
        break;

    case 'feexpay_webhook':
        $callbackInfo = (string)($data['callback_info'] ?? '');
        if (!preg_match('/^([a-f0-9]{32})\.([a-f0-9]{32})$/i', $callbackInfo, $matches)) {
            http_response_code(401);
            echo json_encode(["status" => "error", "message" => "Rappel de paiement non authentifié."]);
            break;
        }

        $paymentStmt = $pdo->prepare(
            "SELECT id, order_id, user_id, coupon_id, callback_token_hash, amount,
                    phone_number, status, payment_method, seller_user_id,
                    network_code_snapshot, coupon_title_snapshot
             FROM coupon_payments WHERE order_id = ? LIMIT 1"
        );
        $paymentStmt->execute([strtolower($matches[1])]);
        $payment = $paymentStmt->fetch(PDO::FETCH_ASSOC);
        if (!$payment || !hash_equals(
            $payment['callback_token_hash'],
            hash('sha256', strtolower($matches[2]))
        )) {
            http_response_code(401);
            echo json_encode(["status" => "error", "message" => "Rappel de paiement non authentifié."]);
            break;
        }
        if ($payment['payment_method'] !== 'FEEXPAY') {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Ce paiement manuel ne peut pas être confirmé par un webhook."]);
            break;
        }

        $webhookAmount = filter_var($data['amount'] ?? null, FILTER_VALIDATE_INT);
        $webhookPhone = normalizePaymentPhone($data['phoneNumber'] ?? '');
        if ($webhookAmount === false || $webhookAmount !== (int)$payment['amount']
            || ($webhookPhone !== '' && $webhookPhone !== $payment['phone_number'])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Les détails du paiement ne correspondent pas à la demande."]);
            break;
        }

        $webhookStatus = strtoupper(trim((string)($data['status'] ?? '')));
        if ($webhookStatus === 'SUCCESSFUL') {
            try {
                $pdo->beginTransaction();
                $lockedPaymentStmt = $pdo->prepare(
                    "SELECT id, user_id, coupon_id, amount, status, seller_user_id,
                            network_code_snapshot, coupon_title_snapshot
                     FROM coupon_payments WHERE order_id = ? FOR UPDATE"
                );
                $lockedPaymentStmt->execute([$payment['order_id']]);
                $lockedPayment = $lockedPaymentStmt->fetch(PDO::FETCH_ASSOC);
                if ($lockedPayment && $lockedPayment['status'] === 'PENDING') {
                    $updatePayment = $pdo->prepare(
                        "UPDATE coupon_payments SET status = 'SUCCESSFUL'
                         WHERE id = ? AND status = 'PENDING'"
                    );
                    $updatePayment->execute([$lockedPayment['id']]);
                    if ($updatePayment->rowCount() === 1
                        && (int)($lockedPayment['seller_user_id'] ?? 0) > 0
                        && trim((string)($lockedPayment['network_code_snapshot'] ?? '')) !== '') {
                        $sellerId = (int)$lockedPayment['seller_user_id'];
                        $walletStmt = $pdo->prepare(
                            "INSERT IGNORE INTO creator_wallets (user_id) VALUES (?)"
                        );
                        $walletStmt->execute([$sellerId]);
                        $walletLockStmt = $pdo->prepare(
                            "SELECT user_id FROM creator_wallets WHERE user_id = ? FOR UPDATE"
                        );
                        $walletLockStmt->execute([$sellerId]);
                        $walletLockStmt->fetchColumn();

                        $buyerStmt = $pdo->prepare(
                            "SELECT name FROM users WHERE id = ? LIMIT 1"
                        );
                        $buyerStmt->execute([$lockedPayment['user_id']]);
                        $buyerName = $buyerStmt->fetchColumn();
                        $insertSale = $pdo->prepare(
                            "INSERT INTO creator_wallet_transactions
                                (owner_user_id, transaction_type, amount, coupon_payment_id,
                                 network_code, coupon_id, coupon_title, buyer_user_id, buyer_name)
                             VALUES (?, 'COUPON_SALE', ?, ?, ?, ?, ?, ?, ?)"
                        );
                        $insertSale->execute([
                            $sellerId,
                            $lockedPayment['amount'],
                            $lockedPayment['id'],
                            $lockedPayment['network_code_snapshot'],
                            $lockedPayment['coupon_id'],
                            $lockedPayment['coupon_title_snapshot'],
                            $lockedPayment['user_id'],
                            $buyerName === false ? '' : $buyerName
                        ]);
                    }
                }
                $pdo->commit();
            } catch (Throwable $error) {
                if ($pdo->inTransaction()) $pdo->rollBack();
                throw $error;
            }
        } elseif (in_array($webhookStatus, ['FAILED', 'REJECTED', 'CANCELLED', 'CANCELED'], true)) {
            $updatePayment = $pdo->prepare(
                "UPDATE coupon_payments SET status = 'FAILED'
                 WHERE order_id = ? AND status = 'PENDING'"
            );
            $updatePayment->execute([$payment['order_id']]);
        } elseif (!in_array($webhookStatus, ['PENDING', 'PROCESSING'], true)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Statut de paiement inconnu."]);
            break;
        }

        echo json_encode(["status" => "success", "message" => "Rappel de paiement traité."]);
        break;

    case 'get_coupon_payment_status':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $paymentId = strtolower(trim((string)($_GET['payment_id'] ?? $data['payment_id'] ?? '')));
        $paymentStmt = $pdo->prepare(
            "SELECT order_id, status, payment_method, buyer_confirmed_at, receipt_filename
             FROM coupon_payments
             WHERE order_id = ? AND user_id = ? LIMIT 1"
        );
        $paymentStmt->execute([$paymentId, $authUser['id']]);
        $payment = $paymentStmt->fetch(PDO::FETCH_ASSOC);
        if (!$payment) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Paiement introuvable."]);
            break;
        }
        echo json_encode([
            "status" => "success",
            "payment_id" => $payment['order_id'],
            "payment_status" => $payment['status'],
            "payment_method" => $payment['payment_method'],
            "buyer_confirmed" => $payment['buyer_confirmed_at'] !== null,
            "receipt_available" => isManualCouponReceiptFilename($payment['receipt_filename'] ?? '')
        ]);
        break;

    case 'submit_manual_coupon_payment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $paymentId = strtolower(trim((string)($data['payment_id'] ?? '')));
        $reference = trim((string)($data['buyer_reference'] ?? ''));
        if (!preg_match('/^[a-f0-9]{32}$/', $paymentId)
            || strlen($reference) < 4
            || strlen($reference) > 100) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Identifiant ou référence de transaction invalide."]);
            break;
        }

        $upload = $_FILES['receipt'] ?? null;
        if ($upload !== null && $upload['error'] !== UPLOAD_ERR_OK) {
            http_response_code($upload['error'] === UPLOAD_ERR_NO_FILE ? 400 : 413);
            echo json_encode(["status" => "error", "message" => "Sélectionne une capture de reçu valide (5 Mo maximum)."]);
            break;
        }
        $receiptMime = null;
        $receiptExtension = null;
        if ($upload !== null) {
            if ($upload['size'] < 1 || $upload['size'] > 5 * 1024 * 1024) {
                http_response_code(413);
                echo json_encode(["status" => "error", "message" => "La capture du reçu ne doit pas dépasser 5 Mo."]);
                break;
            }
            $receiptMime = (new finfo(FILEINFO_MIME_TYPE))->file($upload['tmp_name']);
            $receiptExtensions = [
                'image/jpeg' => 'jpg',
                'image/png' => 'png',
                'image/webp' => 'webp'
            ];
            $dimensions = @getimagesize($upload['tmp_name']);
            if (!isset($receiptExtensions[$receiptMime]) || !$dimensions
                || $dimensions[0] > 6000 || $dimensions[1] > 6000) {
                http_response_code(415);
                echo json_encode(["status" => "error", "message" => "Format non pris en charge. Utilise JPG, PNG ou WebP."]);
                break;
            }
            $receiptExtension = $receiptExtensions[$receiptMime];
        }

        $newReceiptPath = null;
        $oldReceiptFilename = null;
        try {
            $pdo->beginTransaction();
            $paymentStmt = $pdo->prepare(
                "SELECT id, status, payment_method, seller_user_id, coupon_id,
                        amount, network_code_snapshot, coupon_title_snapshot,
                        buyer_reference, buyer_confirmed_at, receipt_filename
                 FROM coupon_payments
                 WHERE order_id = ? AND user_id = ? FOR UPDATE"
            );
            $paymentStmt->execute([$paymentId, $authUser['id']]);
            $payment = $paymentStmt->fetch(PDO::FETCH_ASSOC);
            if (!$payment || $payment['payment_method'] !== 'MANUAL') {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Demande de paiement manuel introuvable."]);
                break;
            }
            if ($payment['status'] !== 'PENDING') {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Cette demande de paiement n’est plus en attente."]);
                break;
            }
            if ($payment['receipt_filename'] !== null
                && !isManualCouponReceiptFilename($payment['receipt_filename'])) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Le reçu déjà enregistré est invalide."]);
                break;
            }
            if ($upload === null && $payment['receipt_filename'] === null) {
                $pdo->rollBack();
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Ajoute la capture du reçu avant d’envoyer le transfert."]);
                break;
            }

            $referenceUpdated = $payment['buyer_confirmed_at'] !== null;
            if ($referenceUpdated && $upload === null
                && hash_equals((string)$payment['buyer_reference'], $reference)) {
                $pdo->commit();
                echo json_encode(["status" => "success", "message" => "Le créateur doit encore confirmer la réception du transfert."]);
                break;
            }

            $receiptFilename = $payment['receipt_filename'];
            if ($upload !== null) {
                $uploadDir = manualCouponReceiptDirectory();
                if (!is_dir($uploadDir)
                    && !mkdir($uploadDir, 0700, true)
                    && !is_dir($uploadDir)) {
                    $pdo->rollBack();
                    http_response_code(500);
                    echo json_encode(["status" => "error", "message" => "Impossible de préparer le stockage privé des reçus."]);
                    break;
                }
                $receiptFilename = bin2hex(random_bytes(32)) . '.' . $receiptExtension;
                $newReceiptPath = $uploadDir . DIRECTORY_SEPARATOR . $receiptFilename;
                if (!move_uploaded_file($upload['tmp_name'], $newReceiptPath)) {
                    $newReceiptPath = null;
                    $pdo->rollBack();
                    http_response_code(500);
                    echo json_encode(["status" => "error", "message" => "Échec de l’enregistrement privé du reçu."]);
                    break;
                }
                $oldReceiptFilename = $payment['receipt_filename'];
            }
            $updatePayment = $pdo->prepare(
                "UPDATE coupon_payments
                 SET buyer_reference = ?, buyer_confirmed_at = UTC_TIMESTAMP(),
                     receipt_filename = ?
                 WHERE id = ? AND status = 'PENDING'"
            );
            $updatePayment->execute([$reference, $receiptFilename, $payment['id']]);
            if ($updatePayment->rowCount() !== 1) {
                $pdo->rollBack();
                if ($newReceiptPath !== null && is_file($newReceiptPath)) {
                    unlink($newReceiptPath);
                    $newReceiptPath = null;
                }
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "La demande a changé. Actualise son statut puis réessaie."]);
                break;
            }
            $notificationTitle = $referenceUpdated
                ? "Référence de transfert modifiée"
                : "Transfert à vérifier";
            $notificationBody = sprintf(
                "%s a signalé un transfert de %s FCFA pour le coupon « %s ». Référence : %s.",
                (string)$authUser['name'],
                number_format((int)$payment['amount'], 0, ',', ' '),
                (string)$payment['coupon_title_snapshot'],
                $reference
            );
            $notificationStmt = $pdo->prepare(
                "INSERT INTO app_notifications
                    (user_id, actor_user_id, network_code, event_type, title, body, related_id)
                 SELECT ?, ?, ?, 'manual_coupon_payment', ?, ?, ?
                 FROM users WHERE id = ? AND notifications_enabled = 1"
            );
            $notificationStmt->execute([
                $payment['seller_user_id'],
                $authUser['id'],
                $payment['network_code_snapshot'],
                $notificationTitle,
                $notificationBody,
                $payment['coupon_id'],
                $payment['seller_user_id']
            ]);
            $pdo->commit();
            if (isManualCouponReceiptFilename($oldReceiptFilename ?? '')) {
                $oldReceiptPath = manualCouponReceiptDirectory()
                    . DIRECTORY_SEPARATOR . $oldReceiptFilename;
                if (is_file($oldReceiptPath)) unlink($oldReceiptPath);
            }
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            if ($newReceiptPath !== null && is_file($newReceiptPath)) {
                unlink($newReceiptPath);
            }
            throw $error;
        }

        echo json_encode(["status" => "success", "message" => "Référence envoyée. Le coupon sera débloqué après confirmation du créateur."]);
        break;

    case 'confirm_manual_coupon_payment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $paymentId = strtolower(trim((string)($data['payment_id'] ?? '')));
        if (!preg_match('/^[a-f0-9]{32}$/', $paymentId)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Demande de paiement invalide."]);
            break;
        }

        try {
            $pdo->beginTransaction();
            $paymentStmt = $pdo->prepare(
                "SELECT id, user_id, coupon_id, amount, status, payment_method,
                        buyer_confirmed_at, receipt_filename, network_code_snapshot, coupon_title_snapshot
                 FROM coupon_payments
                 WHERE order_id = ? AND seller_user_id = ? FOR UPDATE"
            );
            $paymentStmt->execute([$paymentId, $authUser['id']]);
            $payment = $paymentStmt->fetch(PDO::FETCH_ASSOC);
            if (!$payment || $payment['payment_method'] !== 'MANUAL') {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Demande de paiement manuel introuvable."]);
                break;
            }
            if ($payment['status'] === 'SUCCESSFUL') {
                $pdo->commit();
                echo json_encode(["status" => "success", "payment_status" => "SUCCESSFUL"]);
                break;
            }
            if ($payment['status'] !== 'PENDING' || $payment['buyer_confirmed_at'] === null
                || !isManualCouponReceiptFilename($payment['receipt_filename'] ?? '')) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Le client n’a pas encore envoyé sa référence et la capture du reçu."]);
                break;
            }

            $updatePayment = $pdo->prepare(
                "UPDATE coupon_payments SET status = 'SUCCESSFUL'
                 WHERE id = ? AND status = 'PENDING' AND buyer_confirmed_at IS NOT NULL"
            );
            $updatePayment->execute([$payment['id']]);
            if ($updatePayment->rowCount() !== 1) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "La demande a changé. Actualise la liste puis réessaie."]);
                break;
            }
            $walletStmt = $pdo->prepare(
                "INSERT IGNORE INTO creator_wallets (user_id) VALUES (?)"
            );
            $walletStmt->execute([$authUser['id']]);
            $walletLockStmt = $pdo->prepare(
                "SELECT user_id FROM creator_wallets WHERE user_id = ? FOR UPDATE"
            );
            $walletLockStmt->execute([$authUser['id']]);
            $walletLockStmt->fetchColumn();
            $buyerStmt = $pdo->prepare("SELECT name FROM users WHERE id = ? LIMIT 1");
            $buyerStmt->execute([$payment['user_id']]);
            $buyerName = $buyerStmt->fetchColumn();
            $insertManualSale = $pdo->prepare(
                "INSERT INTO creator_wallet_transactions
                    (owner_user_id, transaction_type, amount, coupon_payment_id,
                     network_code, coupon_id, coupon_title, buyer_user_id, buyer_name)
                 VALUES (?, 'MANUAL_COUPON_SALE', ?, ?, ?, ?, ?, ?, ?)"
            );
            $insertManualSale->execute([
                $authUser['id'],
                $payment['amount'],
                $payment['id'],
                $payment['network_code_snapshot'],
                $payment['coupon_id'],
                $payment['coupon_title_snapshot'],
                $payment['user_id'],
                $buyerName === false ? '' : $buyerName
            ]);
            $notificationStmt = $pdo->prepare(
                "INSERT INTO app_notifications
                    (user_id, actor_user_id, network_code, event_type, title, body, related_id)
                 SELECT ?, ?, ?, 'manual_coupon_payment', ?, ?, ?
                 FROM users WHERE id = ? AND notifications_enabled = 1"
            );
            $notificationStmt->execute([
                $payment['user_id'],
                $authUser['id'],
                $payment['network_code_snapshot'],
                "Paiement confirmé",
                sprintf(
                    "L’auteur a confirmé la réception du paiement de %s FCFA pour le coupon « %s ». Le coupon est débloqué.",
                    number_format((int)$payment['amount'], 0, ',', ' '),
                    (string)$payment['coupon_title_snapshot']
                ),
                $payment['coupon_id'],
                $payment['user_id']
            ]);
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        echo json_encode([
            "status" => "success",
            "payment_status" => "SUCCESSFUL",
            "wallet_credit_amount" => (int)$payment['amount'],
            "wallet_credit_withdrawable" => false
        ]);
        break;

    case 'get_manual_coupon_payment_receipt':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $paymentId = strtolower(trim((string)($_GET['payment_id'] ?? $data['payment_id'] ?? '')));
        if (!preg_match('/^[a-f0-9]{32}$/', $paymentId)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Demande de paiement invalide."]);
            break;
        }
        $receiptStmt = $pdo->prepare(
            "SELECT receipt_filename
             FROM coupon_payments
             WHERE order_id = ? AND (user_id = ? OR seller_user_id = ?)
               AND payment_method = 'MANUAL'
             LIMIT 1"
        );
        $receiptStmt->execute([$paymentId, $authUser['id'], $authUser['id']]);
        $receiptFilename = $receiptStmt->fetchColumn();
        if (!isManualCouponReceiptFilename($receiptFilename)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Reçu introuvable ou accès non autorisé."]);
            break;
        }
        $receiptPath = manualCouponReceiptDirectory()
            . DIRECTORY_SEPARATOR . $receiptFilename;
        if (!is_file($receiptPath)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Le fichier du reçu est introuvable."]);
            break;
        }
        $receiptMime = (new finfo(FILEINFO_MIME_TYPE))->file($receiptPath);
        if (!in_array($receiptMime, ['image/jpeg', 'image/png', 'image/webp'], true)) {
            http_response_code(415);
            echo json_encode(["status" => "error", "message" => "Le fichier du reçu n’est pas une image valide."]);
            break;
        }
        header('Cache-Control: private, no-store');
        echo json_encode([
            "status" => "success",
            "mime_type" => $receiptMime,
            "image_base64" => base64_encode(file_get_contents($receiptPath))
        ]);
        break;

    case 'get_purchased_coupon':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $couponId = filter_var($_GET['coupon_id'] ?? $data['coupon_id'] ?? null, FILTER_VALIDATE_INT);
        if (!$couponId || $couponId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Coupon invalide."]);
            break;
        }
        $purchaseStmt = $pdo->prepare(
            "SELECT 1 FROM coupon_payments
             WHERE user_id = ? AND coupon_id = ? AND status = 'SUCCESSFUL'
             LIMIT 1"
        );
        $purchaseStmt->execute([$authUser['id'], $couponId]);
        if (!$purchaseStmt->fetch()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Le paiement de ce coupon n’est pas confirmé."]);
            break;
        }
        $couponStmt = $pdo->prepare("SELECT * FROM coupons WHERE id = ? LIMIT 1");
        $couponStmt->execute([$couponId]);
        $coupon = $couponStmt->fetch(PDO::FETCH_ASSOC);
        if (!$coupon) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Coupon introuvable."]);
            break;
        }
        $networkCode = strtoupper(trim((string)($coupon['network_code'] ?? '')));
        if ($networkCode !== '') {
            $memberStmt = $pdo->prepare(
                "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
            );
            $memberStmt->execute([$networkCode, $authUser['id']]);
            if (!$memberStmt->fetch()) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "L’accès à ce coupon est réservé aux membres du réseau."]);
                break;
            }
        }
        $photoUri = (string)($coupon['photo_uri'] ?? '');
        if (preg_match('/filename=([a-f0-9]{64}\.(?:jpg|png|webp))/', $photoUri, $matches) === 1) {
            $imagePath = __DIR__ . '/uploads/coupons/' . $matches[1];
            if (is_file($imagePath)) {
                $imageMime = (new finfo(FILEINFO_MIME_TYPE))->file($imagePath);
                if (in_array($imageMime, ['image/jpeg', 'image/png', 'image/webp'], true)) {
                    $coupon['photo_uri'] = 'data:' . $imageMime . ';base64,'
                        . base64_encode(file_get_contents($imagePath));
                } else {
                    $coupon['photo_uri'] = '';
                }
            } else {
                $coupon['photo_uri'] = '';
            }
        } else {
            $coupon['photo_uri'] = '';
        }
        $coupon['is_unlocked'] = true;
        echo json_encode(["status" => "success", "coupon" => $coupon]);
        break;

    case 'get_creator_wallet':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $creatorStmt = $pdo->prepare(
            "SELECT EXISTS(
                 SELECT 1 FROM networks WHERE owner_id = ?
             ) OR EXISTS(
                 SELECT 1 FROM creator_wallets WHERE user_id = ?
             ) OR EXISTS(
                 SELECT 1 FROM coupons WHERE author_user_id = ?
             )"
        );
        $creatorStmt->execute([
            $authUser['id'],
            $authUser['id'],
            $authUser['id']
        ]);
        $isCreator = (bool)$creatorStmt->fetchColumn();

        $walletStmt = $pdo->prepare(
            "SELECT COALESCE(SUM(amount), 0)
             FROM creator_wallet_transactions
             WHERE owner_user_id = ? AND transaction_type <> 'MANUAL_COUPON_SALE'"
        );
        $walletStmt->execute([$authUser['id']]);
        $availableBalance = (int)$walletStmt->fetchColumn();
        $nonWithdrawableStmt = $pdo->prepare(
            "SELECT COALESCE(SUM(amount), 0)
             FROM creator_wallet_transactions
             WHERE owner_user_id = ? AND transaction_type = 'MANUAL_COUPON_SALE'"
        );
        $nonWithdrawableStmt->execute([$authUser['id']]);
        $nonWithdrawableBalance = (int)$nonWithdrawableStmt->fetchColumn();
        $reservedStmt = $pdo->prepare(
            "SELECT COALESCE(SUM(requested_amount), 0)
             FROM creator_withdrawals
             WHERE user_id = ? AND status IN ('REQUESTED', 'APPROVED')"
        );
        $reservedStmt->execute([$authUser['id']]);
        $reservedBalance = (int)$reservedStmt->fetchColumn();

        $transactionsStmt = $pdo->prepare(
            "SELECT id, transaction_type, amount, coupon_payment_id, withdrawal_id,
                    network_code, coupon_id, coupon_title, buyer_user_id, buyer_name, created_at
             FROM creator_wallet_transactions
             WHERE owner_user_id = ? ORDER BY id DESC"
        );
        $transactionsStmt->execute([$authUser['id']]);
        $withdrawalsStmt = $pdo->prepare(
            "SELECT id, requested_amount, fee_amount, payout_amount, provider,
                    phone_number, status, created_at, updated_at, paid_at, payout_reference
             FROM creator_withdrawals
             WHERE user_id = ? ORDER BY id DESC"
        );
        $withdrawalsStmt->execute([$authUser['id']]);
        $manualPaymentsStmt = $pdo->prepare(
            "            SELECT coupon_payments.order_id AS payment_id,
                    coupon_payments.amount, coupon_payments.provider,
                    coupon_payments.phone_number AS buyer_phone,
                    coupon_payments.buyer_reference, coupon_payments.created_at,
                   CASE WHEN coupon_payments.receipt_filename IS NOT NULL
                        THEN 1 ELSE 0 END AS receipt_available,
                    COALESCE(NULLIF(coupon_payments.coupon_title_snapshot, ''),
                             coupons.title, 'Coupon') AS coupon_title,
                    buyers.name AS buyer_name
             FROM coupon_payments
             LEFT JOIN coupons ON coupons.id = coupon_payments.coupon_id
             LEFT JOIN users AS buyers ON buyers.id = coupon_payments.user_id
             WHERE coupon_payments.seller_user_id = ?
               AND coupon_payments.payment_method = 'MANUAL'
               AND coupon_payments.status = 'PENDING'
               AND coupon_payments.buyer_confirmed_at IS NOT NULL
             ORDER BY coupon_payments.id DESC"
        );
        $manualPaymentsStmt->execute([$authUser['id']]);
        echo json_encode([
            "status" => "success",
            "is_creator" => $isCreator,
            "available_balance" => $availableBalance,
            "non_withdrawable_balance" => $nonWithdrawableBalance,
            "reserved_balance" => $reservedBalance,
            "transactions" => $transactionsStmt->fetchAll(PDO::FETCH_ASSOC),
            "withdrawals" => $withdrawalsStmt->fetchAll(PDO::FETCH_ASSOC),
            "pending_manual_payments" => $manualPaymentsStmt->fetchAll(PDO::FETCH_ASSOC)
        ]);
        break;

    case 'request_creator_withdrawal':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $amount = filter_var($data['amount'] ?? null, FILTER_VALIDATE_INT);
        $provider = (string)($data['provider'] ?? '');
        $phoneNumber = normalizePaymentPhone($data['phone_number'] ?? '');
        if ($amount === false || $amount < 500) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Le retrait minimum est de 500 FCFA."]);
            break;
        }
        if (!in_array($provider, ['tmoney_tg', 'moov_tg'], true)
            || !str_starts_with($phoneNumber, '228')
            || strlen($phoneNumber) !== 11) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Choisissez TMoney ou Flooz et saisissez un numéro togolais complet commençant par 228."]);
            break;
        }

        $feeAmount = calculateCreatorWithdrawalFee($amount);
        $payoutAmount = $amount - $feeAmount;
        try {
            $pdo->beginTransaction();
            $ensureWallet = $pdo->prepare(
                "INSERT IGNORE INTO creator_wallets (user_id) VALUES (?)"
            );
            $ensureWallet->execute([$authUser['id']]);
            $walletLockStmt = $pdo->prepare(
                "SELECT user_id FROM creator_wallets WHERE user_id = ? FOR UPDATE"
            );
            $walletLockStmt->execute([$authUser['id']]);
            $walletLockStmt->fetchColumn();

            $balanceStmt = $pdo->prepare(
                "SELECT COALESCE(SUM(amount), 0)
                 FROM creator_wallet_transactions
                 WHERE owner_user_id = ? AND transaction_type <> 'MANUAL_COUPON_SALE'"
            );
            $balanceStmt->execute([$authUser['id']]);
            $availableBalance = (int)$balanceStmt->fetchColumn();
            if ($availableBalance < $amount) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Votre solde disponible est insuffisant."]);
                break;
            }

            $insertWithdrawal = $pdo->prepare(
                "INSERT INTO creator_withdrawals
                    (user_id, requested_amount, fee_amount, payout_amount, provider, phone_number)
                 VALUES (?, ?, ?, ?, ?, ?)"
            );
            $insertWithdrawal->execute([
                $authUser['id'],
                $amount,
                $feeAmount,
                $payoutAmount,
                $provider,
                $phoneNumber
            ]);
            $withdrawalId = (int)$pdo->lastInsertId();
            $insertTransaction = $pdo->prepare(
                "INSERT INTO creator_wallet_transactions
                    (owner_user_id, transaction_type, amount, withdrawal_id)
                 VALUES (?, 'WITHDRAWAL_REQUEST', ?, ?)"
            );
            $insertTransaction->execute([
                $authUser['id'],
                -$amount,
                $withdrawalId
            ]);
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        echo json_encode([
            "status" => "success",
            "withdrawal_id" => $withdrawalId,
            "requested_amount" => $amount,
            "fee_amount" => $feeAmount,
            "payout_amount" => $payoutAmount,
            "withdrawal_status" => "REQUESTED"
        ]);
        break;

    case 'get_admin_withdrawals':
        $authUser = requireAdminUser($pdo);
        if (!$authUser) break;

        $withdrawalsStmt = $pdo->query(
            "SELECT creator_withdrawals.id, creator_withdrawals.user_id,
                    users.name AS creator_name,
                    creator_withdrawals.requested_amount, creator_withdrawals.fee_amount,
                    creator_withdrawals.payout_amount, creator_withdrawals.provider,
                    creator_withdrawals.phone_number, creator_withdrawals.status,
                    creator_withdrawals.admin_note, creator_withdrawals.created_at,
                    creator_withdrawals.updated_at, creator_withdrawals.paid_at,
                    creator_withdrawals.payout_reference
             FROM creator_withdrawals
             INNER JOIN users ON users.id = creator_withdrawals.user_id
             WHERE creator_withdrawals.status IN ('REQUESTED', 'APPROVED')
             ORDER BY creator_withdrawals.id DESC"
        );
        echo json_encode([
            "status" => "success",
            "withdrawals" => $withdrawalsStmt->fetchAll(PDO::FETCH_ASSOC)
        ]);
        break;

    case 'review_creator_withdrawal':
        $adminUser = requireAdminUser($pdo);
        if (!$adminUser) break;

        $withdrawalId = filter_var($data['withdrawal_id'] ?? null, FILTER_VALIDATE_INT);
        $decision = strtoupper(trim((string)($data['decision'] ?? '')));
        if (!$withdrawalId || $withdrawalId < 1
            || !in_array($decision, ['APPROVE', 'REJECT'], true)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Demande ou décision invalide."]);
            break;
        }

        try {
            $pdo->beginTransaction();
            $withdrawalStmt = $pdo->prepare(
                "SELECT id, user_id, requested_amount, status
                 FROM creator_withdrawals WHERE id = ? FOR UPDATE"
            );
            $withdrawalStmt->execute([$withdrawalId]);
            $withdrawal = $withdrawalStmt->fetch(PDO::FETCH_ASSOC);
            if (!$withdrawal) {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Demande de retrait introuvable."]);
                break;
            }
            if ($withdrawal['status'] !== 'REQUESTED') {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Cette demande a déjà été traitée."]);
                break;
            }

            $walletLockStmt = $pdo->prepare(
                "SELECT user_id FROM creator_wallets WHERE user_id = ? FOR UPDATE"
            );
            $walletLockStmt->execute([$withdrawal['user_id']]);
            $walletLockStmt->fetchColumn();
            if ($decision === 'APPROVE') {
                $updateWithdrawal = $pdo->prepare(
                    "UPDATE creator_withdrawals
                     SET status = 'APPROVED', admin_user_id = ? WHERE id = ?"
                );
                $updateWithdrawal->execute([$adminUser['id'], $withdrawalId]);
            } else {
                $insertRefund = $pdo->prepare(
                    "INSERT INTO creator_wallet_transactions
                        (owner_user_id, transaction_type, amount, withdrawal_id)
                     VALUES (?, 'WITHDRAWAL_REFUND', ?, ?)"
                );
                $insertRefund->execute([
                    $withdrawal['user_id'],
                    $withdrawal['requested_amount'],
                    $withdrawalId
                ]);
                $updateWithdrawal = $pdo->prepare(
                    "UPDATE creator_withdrawals
                     SET status = 'REJECTED', admin_user_id = ? WHERE id = ?"
                );
                $updateWithdrawal->execute([$adminUser['id'], $withdrawalId]);
            }
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        echo json_encode([
            "status" => "success",
            "withdrawal_status" => $decision === 'APPROVE' ? 'APPROVED' : 'REJECTED'
        ]);
        break;

    case 'google_login':
        http_response_code(410);
        echo json_encode(["status" => "error", "message" => "La connexion Google est désactivée. Utilise ton numéro de téléphone et ton mot de passe."]);
        break;

    // Phone number is the sole login identifier.
    case 'login':
        $phone = normalizeAccountPhone($data['phone'] ?? '');
        $pass = trim($data['password'] ?? '');

        if ($phone !== null && $pass !== '') {
            $stmt = $pdo->prepare("SELECT id, name, phone, password, role, is_vip, notifications_enabled, created_at, profile_photo_uri FROM users WHERE phone = ? LIMIT 1");
            $stmt->execute([$phone]);
            $user = $stmt->fetch(PDO::FETCH_ASSOC);

            if ($user) {
                // Vérification du mot de passe (Haché ou clair rétrocompatible)
                $isValidPassword = password_verify($pass, $user['password']) || ($user['password'] === $pass);

                if ($isValidPassword) {
                    // Si le mot de passe était en texte clair (ex: seed initial admin), on le hache automatiquement
                    if ($user['password'] === $pass) {
                        $newHash = password_hash($pass, PASSWORD_BCRYPT);
                        $upStmt = $pdo->prepare("UPDATE users SET password = ? WHERE id = ?");
                        $upStmt->execute([$newHash, $user['id']]);
                    }

                    $sessionToken = createSessionToken($pdo, $user['id']);
                    unset($user['password']); // Ne jamais renvoyer le mot de passe
                    $user['profile_photo_uri'] = publicProfilePhotoUri(
                        $user['id'],
                        $user['profile_photo_uri'] ?? null
                    );
                    $user['is_vip'] = (bool)$user['is_vip'];
                    echo json_encode([
                        "status" => "success",
                        "message" => "Connexion réussie !",
                        "user" => $user,
                        "session_token" => $sessionToken
                    ]);
                } else {
                    echo json_encode(["status" => "error", "message" => "Numéro ou mot de passe incorrect."]);
                }
            } else {
                echo json_encode(["status" => "error", "message" => "Numéro ou mot de passe incorrect."]);
            }
        } else {
            echo json_encode(["status" => "error", "message" => "Numéro de téléphone international et mot de passe requis."]);
        }
        break;

    // Registration uses a phone number and a user-defined password.
    case 'register':
        $name = trim($data['name'] ?? '');
        $phone = normalizeAccountPhone($data['phone'] ?? '');
        $pass = trim($data['password'] ?? '');
        $referralCode = strtoupper(trim((string)($data['referral_code'] ?? '')));

        $role = 'USER';

        if ($name !== '' && $phone !== null && strlen($pass) >= 6) {
            $checkStmt = $pdo->prepare("SELECT id FROM users WHERE phone = ? LIMIT 1");
            $checkStmt->execute([$phone]);
            if ($checkStmt->fetch()) {
                echo json_encode(["status" => "error", "message" => "Ce numéro de téléphone est déjà utilisé."]);
                break;
            }

            $referrerId = null;
            if ($referralCode !== '') {
                $referrerStmt = $pdo->prepare(
                    "SELECT id FROM users WHERE referral_code = ? LIMIT 1"
                );
                $referrerStmt->execute([$referralCode]);
                $referrerId = $referrerStmt->fetchColumn();
                if (!$referrerId) {
                    http_response_code(400);
                    echo json_encode([
                        "status" => "error",
                        "message" => "Le lien de parrainage n’est pas valide."
                    ]);
                    break;
                }
            }

            $hashedPassword = password_hash($pass, PASSWORD_BCRYPT);

            $stmt = $pdo->prepare(
                "INSERT INTO users
                    (name, email, phone, password, role, is_vip, referred_by_user_id)
                 VALUES (?, NULL, ?, ?, ?, 0, ?)"
            );
            $stmt->execute([$name, $phone, $hashedPassword, $role, $referrerId]);
            $newId = (int)$pdo->lastInsertId();
            $newReferralCode = 'UKB' . str_pad(
                strtoupper(dechex($newId)),
                10,
                '0',
                STR_PAD_LEFT
            );
            $setReferralCode = $pdo->prepare(
                "UPDATE users SET referral_code = ? WHERE id = ?"
            );
            $setReferralCode->execute([$newReferralCode, $newId]);
            notifyAllUsers(
                $pdo,
                $newId,
                'member_registered',
                'Nouvel utilisateur',
                $name . ' vient de rejoindre UKB_Service.'
            );
            $sessionToken = createSessionToken($pdo, $newId);

            $user = [
                "id" => $newId,
                "name" => $name,
                "phone" => $phone,
                "referral_code" => $newReferralCode,
                "referred_by_user_id" => $referrerId ? (int)$referrerId : null,
                "role" => $role,
                "is_vip" => false,
                "is_new_user" => true,
                "profile_photo_uri" => null,
                "created_at" => date("Y-m-d H:i:s")
            ];

            echo json_encode([
                "status" => "success",
                "message" => "Compte créé avec succès sur MySQL !",
                "user" => $user,
                "session_token" => $sessionToken
            ]);
        } else {
            echo json_encode(["status" => "error", "message" => "Nom complet, numéro international et mot de passe de 6 caractères minimum requis."]);
        }
        break;

    case 'get_current_user':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $authUser['profile_photo_uri'] = publicProfilePhotoUri(
            $authUser['id'],
            $authUser['profile_photo_uri'] ?? null
        );
        $authUser['is_vip'] = (bool)$authUser['is_vip'];
        echo json_encode(["status" => "success", "user" => $authUser]);
        break;

    case 'logout':
        $token = getBearerToken();
        if ($token) {
            $stmt = $pdo->prepare("DELETE FROM user_sessions WHERE token_hash = ?");
            $stmt->execute([hash('sha256', $token)]);
        }
        echo json_encode(["status" => "success", "message" => "Déconnexion réussie."]);
        break;

    case 'update_profile':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $name = trim($data['name'] ?? '');
        $notifications = (int)($data['notifications_enabled'] ?? 1) === 1 ? 1 : 0;

        if ($name === '') {
            echo json_encode(["status" => "error", "message" => "Nom complet requis."]);
            break;
        }

        $stmt = $pdo->prepare(
            "UPDATE users SET name = ?, notifications_enabled = ?, updated_at = UTC_TIMESTAMP() WHERE id = ?"
        );
        $stmt->execute([$name, $notifications, $authUser['id']]);

        echo json_encode([
            "status" => "success",
            "message" => "Paramètres du compte enregistrés.",
            "user" => [
                "id" => (int)$authUser['id'],
                "name" => $name,
                "phone" => $authUser['phone'],
                "role" => $authUser['role'],
                "is_vip" => (bool)$authUser['is_vip'],
                "notifications_enabled" => (bool)$notifications,
                "profile_photo_uri" => publicProfilePhotoUri(
                    $authUser['id'],
                    $authUser['profile_photo_uri'] ?? null
                )
            ]
        ]);
        break;

    case 'change_password':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $currentPassword = $data['current_password'] ?? '';
        $newPassword = $data['new_password'] ?? '';
        if (strlen($newPassword) < 6) {
            echo json_encode(["status" => "error", "message" => "Le nouveau mot de passe doit contenir au moins 6 caractères."]);
            break;
        }

        $stmt = $pdo->prepare("SELECT password FROM users WHERE id = ?");
        $stmt->execute([$authUser['id']]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$row || (!password_verify($currentPassword, $row['password']) && $row['password'] !== $currentPassword)) {
            echo json_encode(["status" => "error", "message" => "Mot de passe actuel incorrect."]);
            break;
        }

        $update = $pdo->prepare("UPDATE users SET password = ?, updated_at = UTC_TIMESTAMP() WHERE id = ?");
        $update->execute([password_hash($newPassword, PASSWORD_BCRYPT), $authUser['id']]);
        echo json_encode(["status" => "success", "message" => "Mot de passe modifié avec succès."]);
        break;

    case 'delete_account':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $password = (string)($data['password'] ?? '');
        if ($password === '') {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Confirme ton identité avec ton mot de passe."]);
            break;
        }

        $credentialsStmt = $pdo->prepare(
            "SELECT password, profile_photo_uri
             FROM users WHERE id = ? LIMIT 1"
        );
        $credentialsStmt->execute([$authUser['id']]);
        $credentials = $credentialsStmt->fetch(PDO::FETCH_ASSOC);
        if (!$credentials) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Compte introuvable."]);
            break;
        }

        $storedPassword = (string)$credentials['password'];
        if (!password_verify($password, $storedPassword)
            && !hash_equals($storedPassword, $password)) {
            http_response_code(401);
            echo json_encode(["status" => "error", "message" => "Le mot de passe est incorrect."]);
            break;
        }

        $userId = (int)$authUser['id'];
        $couponPhotoUris = [];
        $audioFilenames = [];
        $publicMomentFilenames = [];
        $profilePhoto = (string)($credentials['profile_photo_uri'] ?? '');
        try {
            $pdo->beginTransaction();
            $userLockStmt = $pdo->prepare("SELECT id FROM users WHERE id = ? FOR UPDATE");
            $userLockStmt->execute([$userId]);
            if (!$userLockStmt->fetchColumn()) {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Compte introuvable."]);
                break;
            }

            if (strtoupper((string)$authUser['role']) === 'ADMIN') {
                $adminsStmt = $pdo->query("SELECT id FROM users WHERE role = 'ADMIN' FOR UPDATE");
                if (count($adminsStmt->fetchAll(PDO::FETCH_COLUMN)) <= 1) {
                    $pdo->rollBack();
                    http_response_code(409);
                    echo json_encode(["status" => "error", "message" => "Le dernier compte administrateur ne peut pas être supprimé."]);
                    break;
                }
            }

            $networkStmt = $pdo->prepare("SELECT network_code FROM networks WHERE owner_id = ? LIMIT 1");
            $networkStmt->execute([$userId]);
            if ($networkStmt->fetchColumn()) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Supprime d’abord séparément les réseaux que tu possèdes. Leur contenu ne sera pas effacé automatiquement."]);
                break;
            }

            $pendingPaymentStmt = $pdo->prepare(
                "SELECT 1 FROM coupon_payments
                 WHERE status = 'PENDING' AND (user_id = ? OR seller_user_id = ?)
                 LIMIT 1"
            );
            $pendingPaymentStmt->execute([$userId, $userId]);
            if ($pendingPaymentStmt->fetchColumn()) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Termine ou attends la résolution des paiements en cours avant de supprimer ton compte."]);
                break;
            }

            $pendingWithdrawalStmt = $pdo->prepare(
                "SELECT 1 FROM creator_withdrawals
                 WHERE user_id = ? AND status IN ('REQUESTED', 'APPROVED')
                 LIMIT 1"
            );
            $pendingWithdrawalStmt->execute([$userId]);
            if ($pendingWithdrawalStmt->fetchColumn()) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Attends la résolution de tes demandes de retrait avant de supprimer ton compte."]);
                break;
            }

            $balanceStmt = $pdo->prepare(
                "SELECT COALESCE(SUM(amount), 0)
                 FROM creator_wallet_transactions
                 WHERE owner_user_id = ? AND transaction_type <> 'MANUAL_COUPON_SALE'"
            );
            $balanceStmt->execute([$userId]);
            if ((int)$balanceStmt->fetchColumn() > 0) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Retire d’abord ton solde créateur disponible avant de supprimer ton compte."]);
                break;
            }

            $couponPhotosStmt = $pdo->prepare(
                "SELECT photo_uri FROM coupons
                 WHERE author_user_id = ? AND photo_uri IS NOT NULL"
            );
            $couponPhotosStmt->execute([$userId]);
            $couponPhotoUris = $couponPhotosStmt->fetchAll(PDO::FETCH_COLUMN);
            $audioStmt = $pdo->prepare(
                "SELECT audio_filename FROM network_messages
                 WHERE user_id = ? AND audio_filename IS NOT NULL"
            );
            $audioStmt->execute([$userId]);
            $audioFilenames = $audioStmt->fetchAll(PDO::FETCH_COLUMN);
            $momentStmt = $pdo->prepare(
                "SELECT media_filename FROM public_moments
                 WHERE user_id = ? AND media_filename IS NOT NULL"
            );
            $momentStmt->execute([$userId]);
            $publicMomentFilenames = $momentStmt->fetchAll(PDO::FETCH_COLUMN);

            $deleteComments = $pdo->prepare(
                "DELETE FROM coupon_comments
                 WHERE user_id = ?
                    OR coupon_id IN (
                        SELECT id FROM coupons WHERE author_user_id = ?
                    )"
            );
            $deleteComments->execute([$userId, $userId]);
            $deleteCoupons = $pdo->prepare(
                "DELETE FROM coupons WHERE author_user_id = ?"
            );
            $deleteCoupons->execute([$userId]);
            $deleteProofs = $pdo->prepare(
                "DELETE FROM winning_proofs WHERE user_id = ?"
            );
            $deleteProofs->execute([$userId]);
            $deleteMessages = $pdo->prepare(
                "DELETE FROM network_messages WHERE user_id = ?"
            );
            $deleteMessages->execute([$userId]);
            $deleteMoments = $pdo->prepare(
                "DELETE FROM public_moments WHERE user_id = ?"
            );
            $deleteMoments->execute([$userId]);
            $deleteFollowers = $pdo->prepare(
                "DELETE FROM network_followers WHERE user_id = ?"
            );
            $deleteFollowers->execute([$userId]);
            $deleteMembers = $pdo->prepare(
                "DELETE FROM network_members WHERE user_id = ?"
            );
            $deleteMembers->execute([$userId]);
            $deleteBlocks = $pdo->prepare(
                "DELETE FROM network_member_blocks WHERE user_id = ? OR blocked_by = ?"
            );
            $deleteBlocks->execute([$userId, $userId]);
            $deleteNotifications = $pdo->prepare(
                "DELETE FROM app_notifications
                 WHERE user_id = ? OR actor_user_id = ?"
            );
            $deleteNotifications->execute([$userId, $userId]);
            $deleteSessions = $pdo->prepare(
                "DELETE FROM user_sessions WHERE user_id = ?"
            );
            $deleteSessions->execute([$userId]);

            $anonymizePayments = $pdo->prepare(
                "UPDATE coupon_payments SET phone_number = '' WHERE user_id = ?"
            );
            $anonymizePayments->execute([$userId]);
            $anonymizeWithdrawals = $pdo->prepare(
                "UPDATE creator_withdrawals SET phone_number = '' WHERE user_id = ?"
            );
            $anonymizeWithdrawals->execute([$userId]);
            $anonymizeBuyerNames = $pdo->prepare(
                "UPDATE creator_wallet_transactions
                 SET buyer_name = 'Compte supprimé'
                 WHERE buyer_user_id = ?"
            );
            $anonymizeBuyerNames->execute([$userId]);
            $deleteWallet = $pdo->prepare(
                "DELETE FROM creator_wallets WHERE user_id = ?"
            );
            $deleteWallet->execute([$userId]);

            $tombstonePassword = password_hash(bin2hex(random_bytes(32)), PASSWORD_BCRYPT);
            $anonymizeUser = $pdo->prepare(
                "UPDATE users
                 SET name = 'Compte supprimé', email = NULL, phone = NULL, password = ?,
                     role = 'USER', is_vip = 0, notifications_enabled = 0,
                     google_id = NULL, profile_photo_uri = NULL,
                     updated_at = UTC_TIMESTAMP()
                 WHERE id = ?"
            );
            $anonymizeUser->execute([$tombstonePassword, $userId]);
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            error_log('Account deletion failed: ' . $error->getMessage());
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "La suppression du compte a échoué. Aucune modification n’a été confirmée."]);
            break;
        }

        if (preg_match('/^[a-f0-9]{64}\.(?:jpg|png|webp)$/', $profilePhoto)) {
            $profilePath = __DIR__ . '/uploads/profiles/' . $profilePhoto;
            if (is_file($profilePath) && !unlink($profilePath)) {
                error_log('Unable to remove profile photo after account deletion: ' . $profilePath);
            }
        }
        foreach (array_unique($couponPhotoUris) as $photoUri) {
            if (preg_match('/filename=([a-f0-9]{64}\.(?:jpg|png|webp))/', (string)$photoUri, $matches) !== 1) {
                continue;
            }
            $referencesStmt = $pdo->prepare("SELECT COUNT(*) FROM coupons WHERE photo_uri = ?");
            $referencesStmt->execute([$photoUri]);
            $imagePath = __DIR__ . '/uploads/coupons/' . $matches[1];
            if ((int)$referencesStmt->fetchColumn() === 0 && is_file($imagePath)
                && !unlink($imagePath)) {
                error_log('Unable to remove coupon image after account deletion: ' . $imagePath);
            }
        }
        foreach (array_unique($audioFilenames) as $audioFilename) {
            if (!preg_match('/^[a-f0-9]{64}\.m4a$/', (string)$audioFilename)) {
                continue;
            }
            $referencesStmt = $pdo->prepare(
                "SELECT COUNT(*) FROM network_messages WHERE audio_filename = ?"
            );
            $referencesStmt->execute([$audioFilename]);
            $audioPath = __DIR__ . '/uploads/network_audio/' . $audioFilename;
            if ((int)$referencesStmt->fetchColumn() === 0 && is_file($audioPath)
                && !unlink($audioPath)) {
                error_log('Unable to remove network audio after account deletion: ' . $audioPath);
            }
        }
        foreach (array_unique($publicMomentFilenames) as $mediaFilename) {
            if (!preg_match(
                '/^[a-f0-9]{64}\.(?:jpg|png|webp|mp4|mov|webm|3gp|m4v)$/',
                (string)$mediaFilename
            )) {
                continue;
            }
            $referencesStmt = $pdo->prepare(
                "SELECT COUNT(*) FROM public_moments WHERE media_filename = ?"
            );
            $referencesStmt->execute([$mediaFilename]);
            $mediaPath = __DIR__ . '/uploads/public_moments/' . $mediaFilename;
            if ((int)$referencesStmt->fetchColumn() === 0 && is_file($mediaPath)
                && !unlink($mediaPath)) {
                error_log('Unable to remove public moment media after account deletion: ' . $mediaPath);
            }
        }

        echo json_encode(["status" => "success", "message" => "Compte supprimé et données personnelles anonymisées."]);
        break;

    // 3. Récupérer l'ensemble des données partagées (Coupons + Preuves + Réseaux)
    case 'get_all':
        $couponsStmt = $pdo->query(
            "SELECT * FROM coupons WHERE network_code IS NULL OR network_code = '' ORDER BY id DESC LIMIT 100"
        );
        $coupons = hidePaidCouponCodes($couponsStmt->fetchAll(PDO::FETCH_ASSOC));

        $proofsStmt = $pdo->query("SELECT * FROM winning_proofs ORDER BY id DESC LIMIT 100");
        $proofs = $proofsStmt->fetchAll(PDO::FETCH_ASSOC);

        $networksStmt = $pdo->query("SELECT * FROM networks ORDER BY id DESC LIMIT 50");
        $networks = $networksStmt->fetchAll(PDO::FETCH_ASSOC);

        echo json_encode([
            "status" => "success",
            "coupons" => $coupons,
            "proofs" => $proofs,
            "networks" => $networks
        ]);
        break;

    case 'get_free_coupons':
        $couponsStmt = $pdo->query(
            "SELECT * FROM coupons WHERE (network_code IS NULL OR network_code = '') ORDER BY id DESC LIMIT 100"
        );
        $coupons = [];
        foreach ($couponsStmt->fetchAll(PDO::FETCH_ASSOC) as $coupon) {
            if (isFreeCouponPrice($coupon['price'] ?? '')) {
                $coupons[] = $coupon;
            }
        }
        echo json_encode(["status" => "success", "coupons" => $coupons]);
        break;

    case 'get_coupon_comments':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $couponId = filter_var(
            $_GET['coupon_id'] ?? $data['coupon_id'] ?? null,
            FILTER_VALIDATE_INT
        );
        if (!$couponId || $couponId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Identifiant de coupon invalide."]);
            break;
        }

        $couponStmt = $pdo->prepare("SELECT network_code FROM coupons WHERE id = ? LIMIT 1");
        $couponStmt->execute([$couponId]);
        $coupon = $couponStmt->fetch(PDO::FETCH_ASSOC);
        if (!$coupon) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Coupon introuvable."]);
            break;
        }

        $networkCode = strtoupper(trim((string)($coupon['network_code'] ?? '')));
        if ($networkCode !== '') {
            $memberStmt = $pdo->prepare(
                "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
            );
            $memberStmt->execute([$networkCode, $authUser['id']]);
            if (isNetworkMemberBlocked($pdo, $networkCode, $authUser['id'])
                || !$memberStmt->fetch()) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Les commentaires de ce coupon sont réservés aux membres du réseau."]);
                break;
            }
        }

        $commentsStmt = $pdo->prepare(
            "SELECT recent.* FROM (
                SELECT comments.id, comments.user_id, users.name AS author_name,
                       comments.content, comments.created_at
                FROM coupon_comments AS comments
                INNER JOIN users ON users.id = comments.user_id
                WHERE comments.coupon_id = ?
                ORDER BY comments.id DESC
                LIMIT 100
             ) AS recent
             ORDER BY recent.id ASC"
        );
        $commentsStmt->execute([$couponId]);
        echo json_encode([
            "status" => "success",
            "comments" => $commentsStmt->fetchAll(PDO::FETCH_ASSOC)
        ]);
        break;

    case 'add_coupon_comment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $couponId = filter_var($data['coupon_id'] ?? null, FILTER_VALIDATE_INT);
        $content = trim((string)($data['content'] ?? ''));
        if (!$couponId || $couponId < 1 || $content === '' || strlen($content) > 4000) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Le commentaire est vide ou trop long."]);
            break;
        }

        $couponStmt = $pdo->prepare("SELECT network_code FROM coupons WHERE id = ? LIMIT 1");
        $couponStmt->execute([$couponId]);
        $coupon = $couponStmt->fetch(PDO::FETCH_ASSOC);
        if (!$coupon) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Coupon introuvable."]);
            break;
        }

        $networkCode = strtoupper(trim((string)($coupon['network_code'] ?? '')));
        if ($networkCode !== '') {
            $memberStmt = $pdo->prepare(
                "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
            );
            $memberStmt->execute([$networkCode, $authUser['id']]);
            if (isNetworkMemberBlocked($pdo, $networkCode, $authUser['id'])
                || !$memberStmt->fetch()) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Rejoignez le réseau pour commenter ce coupon."]);
                break;
            }
        }

        $insertComment = $pdo->prepare(
            "INSERT INTO coupon_comments (coupon_id, user_id, content) VALUES (?, ?, ?)"
        );
        $insertComment->execute([$couponId, $authUser['id'], $content]);
        echo json_encode([
            "status" => "success",
            "comment_id" => (int)$pdo->lastInsertId()
        ]);
        break;

    case 'delete_coupon_comment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $commentId = filter_var($data['comment_id'] ?? null, FILTER_VALIDATE_INT);
        if (!$commentId || $commentId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Identifiant de commentaire invalide."]);
            break;
        }

        $commentStmt = $pdo->prepare(
            "SELECT comments.user_id, coupons.author_user_id, networks.owner_id
             FROM coupon_comments AS comments
             INNER JOIN coupons ON coupons.id = comments.coupon_id
             LEFT JOIN networks ON networks.network_code = coupons.network_code
             WHERE comments.id = ? LIMIT 1"
        );
        $commentStmt->execute([$commentId]);
        $comment = $commentStmt->fetch(PDO::FETCH_ASSOC);
        if (!$comment) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Commentaire introuvable."]);
            break;
        }

        $userId = (int)$authUser['id'];
        $canDelete = (int)$comment['user_id'] === $userId
            || (int)($comment['author_user_id'] ?? 0) === $userId
            || (int)($comment['owner_id'] ?? 0) === $userId
            || strtoupper((string)$authUser['role']) === 'ADMIN';
        if (!$canDelete) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Tu peux supprimer uniquement tes commentaires; le créateur du coupon ou du réseau peut aussi les modérer."]);
            break;
        }

        $deleteComment = $pdo->prepare(
            "DELETE FROM coupon_comments WHERE id = ?"
        );
        $deleteComment->execute([$commentId]);
        if ($deleteComment->rowCount() !== 1) {
            http_response_code(409);
            echo json_encode(["status" => "error", "message" => "Le commentaire n’a pas pu être supprimé."]);
            break;
        }
        echo json_encode(["status" => "success", "message" => "Commentaire supprimé."]);
        break;

    case 'upload_profile_photo':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        if (!isset($_FILES['image']) || $_FILES['image']['error'] !== UPLOAD_ERR_OK) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Sélectionnez une photo valide."]);
            break;
        }

        $upload = $_FILES['image'];
        if ($upload['size'] < 1 || $upload['size'] > 5 * 1024 * 1024) {
            http_response_code(413);
            echo json_encode(["status" => "error", "message" => "La photo ne doit pas dépasser 5 Mo."]);
            break;
        }

        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($upload['tmp_name']);
        $extensions = [
            'image/jpeg' => 'jpg',
            'image/png' => 'png',
            'image/webp' => 'webp'
        ];
        $dimensions = @getimagesize($upload['tmp_name']);
        if (!isset($extensions[$mime]) || !$dimensions
            || $dimensions[0] > 6000 || $dimensions[1] > 6000) {
            http_response_code(415);
            echo json_encode(["status" => "error", "message" => "Format non pris en charge. Utilisez JPG, PNG ou WebP."]);
            break;
        }

        $uploadDir = __DIR__ . '/uploads/profiles';
        if (!is_dir($uploadDir) && !mkdir($uploadDir, 0700, true) && !is_dir($uploadDir)) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "Impossible de préparer le stockage des photos."]);
            break;
        }

        $filename = bin2hex(random_bytes(32)) . '.' . $extensions[$mime];
        if (!move_uploaded_file($upload['tmp_name'], $uploadDir . '/' . $filename)) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "Échec de l’enregistrement de la photo."]);
            break;
        }

        $updateStmt = $pdo->prepare("UPDATE users SET profile_photo_uri = ? WHERE id = ?");
        $updateStmt->execute([$filename, $authUser['id']]);
        $oldPhoto = (string)($authUser['profile_photo_uri'] ?? '');
        if (preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', $oldPhoto)) {
            $oldPath = $uploadDir . '/' . $oldPhoto;
            if (is_file($oldPath)) unlink($oldPath);
        }

        echo json_encode([
            "status" => "success",
            "user" => [
                "id" => (int)$authUser['id'],
                "name" => $authUser['name'],
                "phone" => $authUser['phone'],
                "role" => $authUser['role'],
                "is_vip" => (bool)$authUser['is_vip'],
                "notifications_enabled" => (bool)$authUser['notifications_enabled'],
                "profile_photo_uri" => publicProfilePhotoUri($authUser['id'], $filename)
            ]
        ]);
        break;

    case 'get_profile_photo':
        $userId = filter_var($_GET['user_id'] ?? null, FILTER_VALIDATE_INT);
        if (!$userId || $userId < 1) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Photo introuvable."]);
            break;
        }

        $photoStmt = $pdo->prepare("SELECT profile_photo_uri FROM users WHERE id = ? LIMIT 1");
        $photoStmt->execute([$userId]);
        $filename = $photoStmt->fetchColumn();
        if (!is_string($filename)
            || !preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', $filename)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Photo introuvable."]);
            break;
        }

        $imagePath = __DIR__ . '/uploads/profiles/' . $filename;
        if (!is_file($imagePath)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Photo introuvable."]);
            break;
        }
        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($imagePath);
        if (!in_array($mime, ['image/jpeg', 'image/png', 'image/webp'], true)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Photo invalide."]);
            break;
        }
        header('Content-Type: ' . $mime);
        header('X-Content-Type-Options: nosniff');
        header('Cache-Control: public, max-age=86400');
        readfile($imagePath);
        exit();

    case 'upload_coupon_image':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        if (!isset($_FILES['image']) || $_FILES['image']['error'] !== UPLOAD_ERR_OK) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Sélectionnez une capture valide."]);
            break;
        }

        $upload = $_FILES['image'];
        if ($upload['size'] < 1 || $upload['size'] > 10 * 1024 * 1024) {
            http_response_code(413);
            echo json_encode(["status" => "error", "message" => "La capture ne doit pas dépasser 10 Mo."]);
            break;
        }

        $finfo = new finfo(FILEINFO_MIME_TYPE);
        $mime = $finfo->file($upload['tmp_name']);
        $extensions = [
            'image/jpeg' => 'jpg',
            'image/png' => 'png',
            'image/webp' => 'webp'
        ];
        $dimensions = @getimagesize($upload['tmp_name']);
        if (!isset($extensions[$mime]) || !$dimensions || $dimensions[0] > 6000 || $dimensions[1] > 6000) {
            http_response_code(415);
            echo json_encode(["status" => "error", "message" => "Format non pris en charge. Utilisez JPG, PNG ou WebP."]);
            break;
        }

        $uploadDir = __DIR__ . '/uploads/coupons';
        if (!is_dir($uploadDir) && !mkdir($uploadDir, 0700, true) && !is_dir($uploadDir)) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "Impossible de préparer le stockage des captures."]);
            break;
        }

        $filename = bin2hex(random_bytes(32)) . '.' . $extensions[$mime];
        if (!move_uploaded_file($upload['tmp_name'], $uploadDir . '/' . $filename)) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "Échec de l’enregistrement de la capture."]);
            break;
        }

        echo json_encode(["status" => "success", "filename" => $filename]);
        break;

    case 'get_coupon_image':
        $filename = (string)($_GET['filename'] ?? '');
        if (!preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', $filename)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Image introuvable."]);
            break;
        }

        $photoUri = 'ukb_api.php?action=get_coupon_image&filename=' . rawurlencode($filename);
        $couponStmt = $pdo->prepare("SELECT price FROM coupons WHERE photo_uri = ?");
        $couponStmt->execute([$photoUri]);
        $linkedCoupons = $couponStmt->fetchAll(PDO::FETCH_ASSOC);
        if (!$linkedCoupons) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Image introuvable."]);
            break;
        }
        foreach ($linkedCoupons as $linkedCoupon) {
            if (!isFreeCouponPrice($linkedCoupon['price'] ?? '')) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "La capture est masquée pour ce coupon payant."]);
                break 2;
            }
        }

        $imagePath = __DIR__ . '/uploads/coupons/' . $filename;
        if (!is_file($imagePath)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Image introuvable."]);
            break;
        }

        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($imagePath);
        if (!in_array($mime, ['image/jpeg', 'image/png', 'image/webp'], true)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Image invalide."]);
            break;
        }

        header('Content-Type: ' . $mime);
        header('X-Content-Type-Options: nosniff');
        header('Cache-Control: public, max-age=86400');
        readfile($imagePath);
        exit();

    case 'upload_network_coupon_win_image':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($_POST['network_code'] ?? '')));
        $ownerStmt = $pdo->prepare(
            "SELECT 1 FROM networks WHERE network_code = ? AND owner_id = ? LIMIT 1"
        );
        $ownerStmt->execute([$networkCode, $authUser['id']]);
        if ($networkCode === '' || !$ownerStmt->fetchColumn()) {
            http_response_code(403);
            echo json_encode([
                "status" => "error",
                "message" => "Seul le créateur du réseau peut publier un gain."
            ]);
            break;
        }
        if (!isset($_FILES['image']) || $_FILES['image']['error'] !== UPLOAD_ERR_OK) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Sélectionnez une capture valide."]);
            break;
        }

        $upload = $_FILES['image'];
        if ($upload['size'] < 1 || $upload['size'] > 10 * 1024 * 1024) {
            http_response_code(413);
            echo json_encode(["status" => "error", "message" => "La capture ne doit pas dépasser 10 Mo."]);
            break;
        }
        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($upload['tmp_name']);
        $extensions = [
            'image/jpeg' => 'jpg',
            'image/png' => 'png',
            'image/webp' => 'webp'
        ];
        $dimensions = @getimagesize($upload['tmp_name']);
        if (!isset($extensions[$mime]) || !$dimensions
            || $dimensions[0] > 6000 || $dimensions[1] > 6000) {
            http_response_code(415);
            echo json_encode([
                "status" => "error",
                "message" => "Format non pris en charge. Utilisez JPG, PNG ou WebP."
            ]);
            break;
        }

        $uploadDir = __DIR__ . '/uploads/network_wins';
        if (!is_dir($uploadDir)
            && !mkdir($uploadDir, 0700, true)
            && !is_dir($uploadDir)) {
            http_response_code(500);
            echo json_encode([
                "status" => "error",
                "message" => "Impossible de préparer le stockage des captures de gains."
            ]);
            break;
        }
        $filename = bin2hex(random_bytes(32)) . '.' . $extensions[$mime];
        if (!move_uploaded_file($upload['tmp_name'], $uploadDir . '/' . $filename)) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "Échec de l’enregistrement de la capture."]);
            break;
        }
        echo json_encode(["status" => "success", "filename" => $filename]);
        break;

    case 'get_network_coupon_win_image':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($_GET['network_code'] ?? '')));
        $filename = (string)($_GET['filename'] ?? '');
        if (!preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', $filename)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Image introuvable."]);
            break;
        }
        $accessStmt = $pdo->prepare(
            "SELECT 1
             FROM network_coupon_wins AS wins
             INNER JOIN network_members AS members
                 ON members.network_code = wins.network_code
             WHERE wins.network_code = ? AND wins.image_filename = ?
               AND members.user_id = ?
             LIMIT 1"
        );
        $accessStmt->execute([$networkCode, $filename, $authUser['id']]);
        if (!$accessStmt->fetchColumn()) {
            http_response_code(403);
            echo json_encode([
                "status" => "error",
                "message" => "Cette capture est réservée aux membres du réseau."
            ]);
            break;
        }
        $imagePath = __DIR__ . '/uploads/network_wins/' . $filename;
        if (!is_file($imagePath)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Image introuvable."]);
            break;
        }
        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($imagePath);
        if (!in_array($mime, ['image/jpeg', 'image/png', 'image/webp'], true)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Image invalide."]);
            break;
        }
        header('Content-Type: ' . $mime);
        header('Content-Length: ' . filesize($imagePath));
        header('X-Content-Type-Options: nosniff');
        header('Cache-Control: private, max-age=3600');
        readfile($imagePath);
        exit();

    case 'get_notifications':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $stmt = $pdo->prepare(
            "SELECT notifications.id, notifications.event_type, notifications.title,
                    notifications.body, notifications.network_code, notifications.related_id,
                    notifications.call_room, notifications.call_type,
                    (notifications.call_joined_at IS NOT NULL) AS call_joined,
                    notifications.is_read, notifications.created_at, actor.name AS actor_name
             FROM app_notifications AS notifications
             LEFT JOIN users AS actor ON actor.id = notifications.actor_user_id
             WHERE notifications.user_id = ?
             ORDER BY notifications.id DESC
             LIMIT 100"
        );
        $stmt->execute([$authUser['id']]);
        $unreadStmt = $pdo->prepare(
            "SELECT COUNT(*) FROM app_notifications WHERE user_id = ? AND is_read = 0"
        );
        $unreadStmt->execute([$authUser['id']]);
        echo json_encode([
            "status" => "success",
            "notifications" => $stmt->fetchAll(PDO::FETCH_ASSOC),
            "unread_count" => (int)$unreadStmt->fetchColumn()
        ]);
        break;

    case 'get_referral_info':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $referralStmt = $pdo->prepare(
            "SELECT referral_code FROM users WHERE id = ? LIMIT 1"
        );
        $referralStmt->execute([$authUser['id']]);
        $referralCode = $referralStmt->fetchColumn();
        if (!is_string($referralCode) || $referralCode === '') {
            http_response_code(500);
            echo json_encode([
                "status" => "error",
                "message" => "Le lien de parrainage n’est pas encore disponible."
            ]);
            break;
        }

        $countStmt = $pdo->prepare(
            "SELECT COUNT(*) FROM users WHERE referred_by_user_id = ?"
        );
        $countStmt->execute([$authUser['id']]);
        $inviteesStmt = $pdo->prepare(
            "SELECT name, created_at
             FROM users
             WHERE referred_by_user_id = ?
             ORDER BY id DESC
             LIMIT 100"
        );
        $inviteesStmt->execute([$authUser['id']]);
        echo json_encode([
            "status" => "success",
            "referral_code" => $referralCode,
            "invited_count" => (int)$countStmt->fetchColumn(),
            "invitees" => $inviteesStmt->fetchAll(PDO::FETCH_ASSOC)
        ]);
        break;

    case 'claim_network_call_join':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $notificationId = filter_var(
            $data['notification_id'] ?? null,
            FILTER_VALIDATE_INT
        );
        if ($notificationId === false || $notificationId === null || $notificationId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Invitation invalide."]);
            break;
        }

        $invitationStmt = $pdo->prepare(
            "SELECT network_code, call_room, call_type
             FROM app_notifications
             WHERE id = ? AND user_id = ? AND event_type = 'network_call'
               AND call_room IS NOT NULL AND call_joined_at IS NULL
             LIMIT 1"
        );
        $invitationStmt->execute([$notificationId, $authUser['id']]);
        $invitation = $invitationStmt->fetch(PDO::FETCH_ASSOC);
        if (!$invitation) {
            http_response_code(409);
            echo json_encode([
                "status" => "error",
                "message" => "Cette invitation a déjà été utilisée ou n’est plus disponible."
            ]);
            break;
        }

        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$invitation['network_code'], $authUser['id']]);
        if (!$memberStmt->fetchColumn()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Tu ne fais plus partie de ce réseau."]);
            break;
        }

        try {
            $liveKitCredentials = createLiveKitCallCredentials(
                $authUser,
                (string)$invitation['call_room'],
                (string)$invitation['call_type']
            );
        } catch (RuntimeException $error) {
            error_log('LiveKit call token unavailable: ' . $error->getMessage());
            http_response_code(503);
            echo json_encode([
                "status" => "error",
                "message" => "Les appels LiveKit ne sont pas configurés sur le serveur."
            ]);
            break;
        }

        $claimStmt = $pdo->prepare(
            "UPDATE app_notifications
             SET call_joined_at = CURRENT_TIMESTAMP, is_read = 1
             WHERE id = ? AND user_id = ? AND event_type = 'network_call'
               AND call_joined_at IS NULL"
        );
        $claimStmt->execute([$notificationId, $authUser['id']]);
        if ($claimStmt->rowCount() !== 1) {
            http_response_code(409);
            echo json_encode([
                "status" => "error",
                "message" => "Cette invitation a déjà été utilisée ou n’est plus disponible."
            ]);
            break;
        }

        echo json_encode([
            "status" => "success",
            "room" => $invitation['call_room'],
            "call_type" => $invitation['call_type']
        ] + $liveKitCredentials);
        break;

    case 'get_user_history':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $userId = (int)$authUser['id'];
        $historyStmt = $pdo->prepare(
            "SELECT *
             FROM (
                 SELECT CONCAT('coupon:', coupons.id) COLLATE utf8mb4_unicode_ci AS history_key,
                        'coupon_published' COLLATE utf8mb4_unicode_ci AS event_type,
                        coupons.title COLLATE utf8mb4_unicode_ci AS title,
                        CONCAT('Coupon publié • ', COALESCE(coupons.price, 'Gratuit'))
                            COLLATE utf8mb4_unicode_ci AS description,
                        NULL AS amount, coupons.status COLLATE utf8mb4_unicode_ci AS status,
                        coupons.created_at
                 FROM coupons
                 WHERE coupons.author_user_id = ?
                 UNION ALL
                 SELECT CONCAT('proof:', winning_proofs.id) COLLATE utf8mb4_unicode_ci,
                        'proof_published' COLLATE utf8mb4_unicode_ci,
                        winning_proofs.coupon_title COLLATE utf8mb4_unicode_ci,
                        CONCAT('Preuve de gain • ', winning_proofs.profit_amount)
                            COLLATE utf8mb4_unicode_ci,
                        NULL, 'PUBLISHED' COLLATE utf8mb4_unicode_ci, winning_proofs.created_at
                 FROM winning_proofs
                 WHERE winning_proofs.user_id = ?
                 UNION ALL
                 SELECT CONCAT('network_created:', networks.id) COLLATE utf8mb4_unicode_ci,
                        'network_created' COLLATE utf8mb4_unicode_ci,
                        networks.network_name COLLATE utf8mb4_unicode_ci,
                        CONCAT('Réseau créé • ', networks.network_code)
                            COLLATE utf8mb4_unicode_ci,
                        NULL, 'ACTIVE' COLLATE utf8mb4_unicode_ci, networks.created_at
                 FROM networks
                 WHERE networks.owner_id = ?
                 UNION ALL
                 SELECT CONCAT('network_joined:', network_members.network_code)
                            COLLATE utf8mb4_unicode_ci,
                        'network_joined' COLLATE utf8mb4_unicode_ci,
                        networks.network_name COLLATE utf8mb4_unicode_ci,
                        CONCAT('Réseau rejoint • ', networks.network_code)
                            COLLATE utf8mb4_unicode_ci,
                        NULL, 'ACTIVE' COLLATE utf8mb4_unicode_ci, network_members.joined_at
                 FROM network_members
                 INNER JOIN networks ON networks.network_code = network_members.network_code
                 WHERE network_members.user_id = ? AND networks.owner_id <> ?
                 UNION ALL
                 SELECT CONCAT('network_followed:', network_followers.network_code)
                            COLLATE utf8mb4_unicode_ci,
                        'network_followed' COLLATE utf8mb4_unicode_ci,
                        networks.network_name COLLATE utf8mb4_unicode_ci,
                        CONCAT('Réseau suivi • ', networks.network_code)
                            COLLATE utf8mb4_unicode_ci,
                        NULL, 'ACTIVE' COLLATE utf8mb4_unicode_ci, network_followers.followed_at
                 FROM network_followers
                 INNER JOIN networks ON networks.network_code = network_followers.network_code
                 WHERE network_followers.user_id = ?
                 UNION ALL
                 SELECT CONCAT('payment:', coupon_payments.id) COLLATE utf8mb4_unicode_ci,
                        'coupon_purchase' COLLATE utf8mb4_unicode_ci,
                        COALESCE(NULLIF(coupon_payments.coupon_title_snapshot, ''), coupons.title, 'Coupon')
                            COLLATE utf8mb4_unicode_ci,
                        CONCAT('Achat de coupon • ', coupon_payments.provider)
                            COLLATE utf8mb4_unicode_ci,
                        coupon_payments.amount,
                        coupon_payments.status COLLATE utf8mb4_unicode_ci,
                        coupon_payments.created_at
                 FROM coupon_payments
                 LEFT JOIN coupons ON coupons.id = coupon_payments.coupon_id
                 WHERE coupon_payments.user_id = ?
                 UNION ALL
                 SELECT CONCAT('wallet:', creator_wallet_transactions.id)
                            COLLATE utf8mb4_unicode_ci,
                        'coupon_sale' COLLATE utf8mb4_unicode_ci,
                        COALESCE(creator_wallet_transactions.coupon_title, 'Coupon')
                            COLLATE utf8mb4_unicode_ci,
                        CONCAT('Vente de coupon • Réseau ',
                               COALESCE(creator_wallet_transactions.network_code, ''))
                            COLLATE utf8mb4_unicode_ci,
                        creator_wallet_transactions.amount, 'SUCCESSFUL' COLLATE utf8mb4_unicode_ci,
                        creator_wallet_transactions.created_at
                 FROM creator_wallet_transactions
                 WHERE creator_wallet_transactions.owner_user_id = ?
                   AND creator_wallet_transactions.transaction_type = 'COUPON_SALE'
                 UNION ALL
                 SELECT CONCAT('wallet:', creator_wallet_transactions.id)
                            COLLATE utf8mb4_unicode_ci,
                        'coupon_sale_manual' COLLATE utf8mb4_unicode_ci,
                        COALESCE(creator_wallet_transactions.coupon_title, 'Coupon')
                            COLLATE utf8mb4_unicode_ci,
                        CONCAT('Vente directe confirmée • Crédit non retirable')
                            COLLATE utf8mb4_unicode_ci,
                        creator_wallet_transactions.amount,
                        'SUCCESSFUL' COLLATE utf8mb4_unicode_ci,
                        creator_wallet_transactions.created_at
                 FROM creator_wallet_transactions
                 WHERE creator_wallet_transactions.owner_user_id = ?
                   AND creator_wallet_transactions.transaction_type = 'MANUAL_COUPON_SALE'
                 UNION ALL
                 SELECT CONCAT('withdrawal:', creator_withdrawals.id)
                            COLLATE utf8mb4_unicode_ci,
                        'withdrawal' COLLATE utf8mb4_unicode_ci,
                        'Demande de retrait' COLLATE utf8mb4_unicode_ci,
                        CONCAT('Retrait via ', creator_withdrawals.provider)
                            COLLATE utf8mb4_unicode_ci,
                        creator_withdrawals.requested_amount,
                        creator_withdrawals.status COLLATE utf8mb4_unicode_ci,
                        creator_withdrawals.created_at
                 FROM creator_withdrawals
                 WHERE creator_withdrawals.user_id = ?
             ) AS user_history
             WHERE NOT EXISTS (
                 SELECT 1 FROM user_hidden_history
                 WHERE user_hidden_history.user_id = ?
                   AND user_hidden_history.entry_key =
                       user_history.history_key COLLATE utf8mb4_unicode_ci
             )
             ORDER BY created_at DESC
             LIMIT 100"
        );
        $historyStmt->execute([
            $userId,
            $userId,
            $userId,
            $userId,
            $userId,
            $userId,
            $userId,
            $userId,
            $userId,
            $userId,
            $userId
        ]);
        echo json_encode([
            "status" => "success",
            "history" => $historyStmt->fetchAll(PDO::FETCH_ASSOC)
        ]);
        break;

    case 'delete_user_history_entry':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $entryKey = trim((string)($data['history_key'] ?? ''));
        if (!preg_match('/^[A-Za-z0-9:_-]{1,120}$/', $entryKey)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Entrée d’historique invalide."]);
            break;
        }
        $hideHistoryStmt = $pdo->prepare(
            "INSERT IGNORE INTO user_hidden_history (user_id, entry_key) VALUES (?, ?)"
        );
        $hideHistoryStmt->execute([$authUser['id'], $entryKey]);
        echo json_encode(["status" => "success", "message" => "Entrée masquée de ton historique."]);
        break;

    case 'mark_notifications_read':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $notificationId = (int)($data['notification_id'] ?? 0);
        if ($notificationId > 0) {
            $stmt = $pdo->prepare(
                "UPDATE app_notifications SET is_read = 1 WHERE id = ? AND user_id = ?"
            );
            $stmt->execute([$notificationId, $authUser['id']]);
        } else {
            $stmt = $pdo->prepare(
                "UPDATE app_notifications SET is_read = 1 WHERE user_id = ? AND is_read = 0"
            );
            $stmt->execute([$authUser['id']]);
        }
        echo json_encode(["status" => "success"]);
        break;

    case 'delete_notification':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $notificationId = filter_var(
            $data['notification_id'] ?? null,
            FILTER_VALIDATE_INT
        );
        if ($notificationId === false || $notificationId === null || $notificationId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Notification invalide."]);
            break;
        }

        $stmt = $pdo->prepare(
            "DELETE FROM app_notifications WHERE id = ? AND user_id = ?"
        );
        $stmt->execute([$notificationId, $authUser['id']]);
        if ($stmt->rowCount() !== 1) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Notification introuvable."]);
            break;
        }
        echo json_encode(["status" => "success"]);
        break;

    case 'get_public_moments':
        $stmt = $pdo->query(
            "SELECT moments.id, moments.user_id, users.name AS author_name,
                    moments.post_type, moments.content, moments.media_filename,
                    moments.created_at
             FROM public_moments AS moments
             INNER JOIN users ON users.id = moments.user_id
             ORDER BY moments.id DESC
             LIMIT 100"
        );
        echo json_encode([
            "status" => "success",
            "moments" => $stmt->fetchAll(PDO::FETCH_ASSOC)
        ]);
        break;

    case 'delete_public_moment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $momentId = filter_var($data['moment_id'] ?? null, FILTER_VALIDATE_INT);
        if (!$momentId || $momentId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Publication invalide."]);
            break;
        }

        $pdo->beginTransaction();
        try {
            $momentStmt = $pdo->prepare(
                "SELECT user_id, media_filename FROM public_moments
                 WHERE id = ? FOR UPDATE"
            );
            $momentStmt->execute([$momentId]);
            $moment = $momentStmt->fetch(PDO::FETCH_ASSOC);
            if (!$moment) {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Publication introuvable."]);
                break;
            }
            if ((int)$moment['user_id'] !== (int)$authUser['id']) {
                $pdo->rollBack();
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Tu ne peux supprimer que tes propres publications."]);
                break;
            }

            $mediaFilename = $moment['media_filename'];
            $deleteStmt = $pdo->prepare("DELETE FROM public_moments WHERE id = ?");
            $deleteStmt->execute([$momentId]);
            $otherReferences = 0;
            if (is_string($mediaFilename) && $mediaFilename !== '') {
                $referencesStmt = $pdo->prepare(
                    "SELECT COUNT(*) FROM public_moments
                     WHERE media_filename = ? AND id <> ?"
                );
                $referencesStmt->execute([$mediaFilename, $momentId]);
                $otherReferences = (int)$referencesStmt->fetchColumn();
            }
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        if ($otherReferences === 0 && is_string($mediaFilename)
            && preg_match('/^[a-f0-9]{64}\.(jpg|png|webp|mp4|mov|webm|3gp|m4v)$/', $mediaFilename) === 1) {
            $mediaPath = __DIR__ . '/uploads/public_moments/' . $mediaFilename;
            if (is_file($mediaPath) && !unlink($mediaPath)) {
                error_log('Unable to remove public moment media: ' . $mediaPath);
                http_response_code(500);
                echo json_encode([
                    "status" => "error",
                    "message" => "La publication a été supprimée, mais son média n’a pas pu être effacé du stockage."
                ]);
                break;
            }
        }

        echo json_encode(["status" => "success", "id" => (int)$momentId]);
        break;

    case 'publish_public_moment':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $postType = strtoupper(trim((string)($data['post_type'] ?? '')));
        $content = trim((string)($data['content'] ?? ''));
        if (!in_array($postType, ['TEXT', 'IMAGE', 'VIDEO'], true)
            || ($postType === 'TEXT' && $content === '')) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Publication invalide."]);
            break;
        }

        $mediaFilename = null;
        $mediaPath = null;
        if ($postType === 'TEXT') {
            if (isset($_FILES['media'])) {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Un message texte ne doit pas contenir de fichier."]);
                break;
            }
        } else {
            if (!isset($_FILES['media']) || $_FILES['media']['error'] !== UPLOAD_ERR_OK) {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Sélectionnez un média valide et vérifiez les limites d’envoi du serveur."]);
                break;
            }

            $upload = $_FILES['media'];
            $maximumSize = $postType === 'IMAGE' ? 10 * 1024 * 1024 : 30 * 1024 * 1024;
            if ($upload['size'] < 1 || $upload['size'] > $maximumSize) {
                http_response_code(413);
                echo json_encode([
                    "status" => "error",
                    "message" => $postType === 'IMAGE'
                        ? "La photo ne doit pas dépasser 10 Mo."
                        : "La vidéo ne doit pas dépasser 30 Mo."
                ]);
                break;
            }

            $mime = (new finfo(FILEINFO_MIME_TYPE))->file($upload['tmp_name']);
            if ($postType === 'IMAGE') {
                $extensions = [
                    'image/jpeg' => 'jpg',
                    'image/png' => 'png',
                    'image/webp' => 'webp'
                ];
                $dimensions = @getimagesize($upload['tmp_name']);
                if (!isset($extensions[$mime]) || !$dimensions
                    || $dimensions[0] > 6000 || $dimensions[1] > 6000) {
                    http_response_code(415);
                    echo json_encode(["status" => "error", "message" => "Image non prise en charge. Utilisez JPG, PNG ou WebP, jusqu’à 6 000 px."]);
                    break;
                }
            } else {
                $extensions = [
                    'video/mp4' => 'mp4',
                    'video/quicktime' => 'mov',
                    'video/webm' => 'webm',
                    'video/3gpp' => '3gp',
                    'video/x-m4v' => 'm4v'
                ];
                if (!isset($extensions[$mime])) {
                    http_response_code(415);
                    echo json_encode(["status" => "error", "message" => "Format vidéo non pris en charge. Utilisez MP4, MOV, WebM ou 3GP."]);
                    break;
                }
            }

            $uploadDir = __DIR__ . '/uploads/public_moments';
            if (!is_dir($uploadDir) && !mkdir($uploadDir, 0700, true) && !is_dir($uploadDir)) {
                http_response_code(500);
                echo json_encode(["status" => "error", "message" => "Impossible de préparer le stockage des publications."]);
                break;
            }
            $mediaFilename = bin2hex(random_bytes(32)) . '.' . $extensions[$mime];
            $mediaPath = $uploadDir . '/' . $mediaFilename;
            if (!move_uploaded_file($upload['tmp_name'], $mediaPath)) {
                http_response_code(500);
                echo json_encode(["status" => "error", "message" => "Échec de l’enregistrement du média."]);
                break;
            }
        }

        try {
            $stmt = $pdo->prepare(
                "INSERT INTO public_moments
                    (user_id, post_type, content, media_filename)
                 VALUES (?, ?, ?, ?)"
            );
            $stmt->execute([
                $authUser['id'],
                $postType,
                $content === '' ? null : $content,
                $mediaFilename
            ]);
        } catch (Throwable $error) {
            if ($mediaPath !== null && is_file($mediaPath) && !unlink($mediaPath)) {
                error_log('Unable to remove media after failed public moment insert: ' . $mediaPath);
            }
            throw $error;
        }

        echo json_encode([
            "status" => "success",
            "id" => (int)$pdo->lastInsertId()
        ]);
        break;

    case 'get_public_moment_media':
        $filename = (string)($_GET['filename'] ?? '');
        if (!preg_match('/^[a-f0-9]{64}\.(jpg|png|webp|mp4|mov|webm|3gp|m4v)$/', $filename)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Média invalide."]);
            break;
        }

        $mediaStmt = $pdo->prepare(
            "SELECT post_type FROM public_moments WHERE media_filename = ? LIMIT 1"
        );
        $mediaStmt->execute([$filename]);
        $postType = $mediaStmt->fetchColumn();
        $mediaPath = __DIR__ . '/uploads/public_moments/' . $filename;
        if (!$postType || !is_file($mediaPath)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Média introuvable."]);
            break;
        }

        $extensions = [
            'jpg' => 'image/jpeg',
            'png' => 'image/png',
            'webp' => 'image/webp',
            'mp4' => 'video/mp4',
            'mov' => 'video/quicktime',
            'webm' => 'video/webm',
            '3gp' => 'video/3gpp',
            'm4v' => 'video/x-m4v'
        ];
        $extension = strtolower(pathinfo($filename, PATHINFO_EXTENSION));
        $size = filesize($mediaPath);
        $start = 0;
        $end = $size - 1;
        $range = trim((string)($_SERVER['HTTP_RANGE'] ?? ''));
        if ($range !== '') {
            if (!preg_match('/^bytes=(\d*)-(\d*)$/', $range, $matches)
                || ($matches[1] === '' && $matches[2] === '')) {
                http_response_code(416);
                header('Content-Range: bytes */' . $size);
                exit();
            }
            if ($matches[1] === '') {
                $suffixLength = (int)$matches[2];
                $start = max(0, $size - $suffixLength);
            } else {
                $start = (int)$matches[1];
                if ($matches[2] !== '') $end = min((int)$matches[2], $end);
            }
            if ($start >= $size || $end < $start) {
                http_response_code(416);
                header('Content-Range: bytes */' . $size);
                exit();
            }
            http_response_code(206);
            header("Content-Range: bytes $start-$end/$size");
        }

        header('Content-Type: ' . $extensions[$extension]);
        header('Content-Length: ' . ($end - $start + 1));
        header('Accept-Ranges: bytes');
        header('X-Content-Type-Options: nosniff');
        $file = fopen($mediaPath, 'rb');
        if ($file === false || fseek($file, $start) !== 0) {
            if (is_resource($file)) fclose($file);
            http_response_code(500);
            exit();
        }
        $remaining = $end - $start + 1;
        while ($remaining > 0 && !feof($file)) {
            $chunk = fread($file, min(8192, $remaining));
            if ($chunk === false || $chunk === '') break;
            echo $chunk;
            $remaining -= strlen($chunk);
        }
        fclose($file);
        exit();

    case 'upload_network_audio':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($_POST['network_code'] ?? '')));
        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$networkCode, $authUser['id']]);
        if ($networkCode === '' || !$memberStmt->fetch()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Rejoignez ce réseau pour envoyer un vocal."]);
            break;
        }

        if (!isset($_FILES['audio']) || $_FILES['audio']['error'] !== UPLOAD_ERR_OK) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Enregistrement vocal invalide."]);
            break;
        }

        $upload = $_FILES['audio'];
        if ($upload['size'] < 1 || $upload['size'] > 30 * 1024 * 1024) {
            http_response_code(413);
            echo json_encode(["status" => "error", "message" => "Le vocal ne doit pas dépasser 30 Mo."]);
            break;
        }

        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($upload['tmp_name']);
        if (!in_array($mime, ['audio/mp4', 'audio/x-m4a', 'audio/aac', 'video/mp4'], true)) {
            http_response_code(415);
            echo json_encode(["status" => "error", "message" => "Format vocal non pris en charge."]);
            break;
        }

        $uploadDir = __DIR__ . '/uploads/network_audio';
        if (!is_dir($uploadDir) && !mkdir($uploadDir, 0700, true) && !is_dir($uploadDir)) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "Impossible de préparer le stockage des vocaux."]);
            break;
        }

        $filename = bin2hex(random_bytes(32)) . '.m4a';
        if (!move_uploaded_file($upload['tmp_name'], $uploadDir . '/' . $filename)) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => "Échec de l’enregistrement du vocal."]);
            break;
        }
        echo json_encode(["status" => "success", "filename" => $filename]);
        break;

    case 'get_network_audio':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($_GET['network_code'] ?? '')));
        $filename = (string)($_GET['filename'] ?? '');
        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$networkCode, $authUser['id']]);
        if ($networkCode === '' || !$memberStmt->fetch()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Accès réservé aux membres du réseau."]);
            break;
        }
        if (!preg_match('/^[a-f0-9]{64}\.m4a$/', $filename)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Vocal introuvable."]);
            break;
        }

        $audioPath = __DIR__ . '/uploads/network_audio/' . $filename;
        if (!is_file($audioPath)) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Vocal introuvable."]);
            break;
        }
        header('Content-Type: audio/mp4');
        header('Content-Length: ' . filesize($audioPath));
        header('X-Content-Type-Options: nosniff');
        header('Cache-Control: private, max-age=3600');
        readfile($audioPath);
        exit();

    case 'get_networks':
        $authUser = getAuthenticatedUser($pdo);
        $stmt = $pdo->query(
            "SELECT networks.*,
                    (SELECT COUNT(*) FROM network_members
                     WHERE network_members.network_code = networks.network_code) AS member_count,
                    (SELECT COUNT(*) FROM network_followers
                     WHERE network_followers.network_code = networks.network_code) AS follower_count
             FROM networks ORDER BY id DESC"
        );
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $networks = [];
        foreach ($rows as $row) {
            if ($authUser && isNetworkMemberBlocked(
                $pdo,
                $row['network_code'],
                $authUser['id']
            )) {
                continue;
            }
            $row['member_count'] = (int)($row['member_count'] ?? 0);
            $row['follower_count'] = (int)($row['follower_count'] ?? 0);
            $row['is_closed'] = (bool)($row['is_closed'] ?? false);
            $row['is_member'] = false;
            $row['is_following'] = false;
            $row['is_owner'] = $authUser && (int)$row['owner_id'] === (int)$authUser['id'];
            if ($authUser) {
                $memberStmt = $pdo->prepare(
                    "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
                );
                $memberStmt->execute([$row['network_code'], $authUser['id']]);
                $row['is_member'] = (bool)$memberStmt->fetch();
                $followingStmt = $pdo->prepare(
                    "SELECT 1 FROM network_followers WHERE network_code = ? AND user_id = ? LIMIT 1"
                );
                $followingStmt->execute([$row['network_code'], $authUser['id']]);
                $row['is_following'] = (bool)$followingStmt->fetch();
            }
            $networks[] = $row;
        }
        echo json_encode(["status" => "success", "networks" => $networks]);
        break;

    // 4. Publier un nouveau coupon (Contrôle strict des droits d'auteur & VIP/ADMIN)
    case 'add_coupon':
        if (!empty($data['title']) && !empty($data['booking_code'])) {
            $authUser = requireAuthenticatedUser($pdo);
            if (!$authUser) break;

            $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
            if ($networkCode !== '') {
                $networkStmt = $pdo->prepare(
                    "SELECT owner_id FROM networks WHERE network_code = ? LIMIT 1"
                );
                $networkStmt->execute([$networkCode]);
                $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
                if (!$network) {
                    echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
                    break;
                }
                if ((int)$network['owner_id'] !== (int)$authUser['id']) {
                    http_response_code(403);
                    echo json_encode(["status" => "error", "message" => "Seul le créateur du réseau peut y publier des coupons."]);
                    break;
                }
            }

            $photoFilename = trim((string)($data['photo_filename'] ?? ''));
            if (!preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', $photoFilename)
                || !is_file(__DIR__ . '/uploads/coupons/' . $photoFilename)) {
                echo json_encode(["status" => "error", "message" => "La capture du coupon est obligatoire."]);
                break;
            }

            // Détermination sécurisée de l'auteur et des droits
            $requestedType = strtoupper(trim($data['publisher_type'] ?? 'USER'));
            $requestedVip = (int)($data['is_vip'] ?? 0);

            $publisherType = 'USER';
            $publisherName = $authUser['name'];
            $isVip = 0;

            // Seul un Administrateur peut publier sous le type ADMIN
            if ($requestedType === 'ADMIN' && strtoupper($authUser['role']) === 'ADMIN') {
                $publisherType = 'ADMIN';
                $publisherName = 'UKB Admin';
            } else if ($networkCode !== '') {
                $publisherType = 'NETWORK';
            }

            // Seul un membre VIP ou Admin peut créer un coupon marqué VIP
            if ($requestedVip === 1 && ($authUser['is_vip'] == 1 || strtoupper($authUser['role']) === 'ADMIN')) {
                $isVip = 1;
            }

            $price = trim($data['price'] ?? 'Gratuit');
            $freePrice = isFreeCouponPrice($price);
            $isVip = $freePrice ? 0 : $isVip;
            $storedPrice = $freePrice ? 'Gratuit' : $price;

            $photoUri = 'ukb_api.php?action=get_coupon_image&filename=' . rawurlencode($photoFilename);
            $stmt = $pdo->prepare("INSERT INTO coupons (author_user_id, publisher_type, network_code, publisher_name, title, sport, booking_code, bookmaker, odds, is_vip, price, status, match_details, description, photo_uri) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
            $stmt->execute([
                $authUser['id'],
                $publisherType,
                $networkCode !== '' ? $networkCode : null,
                $publisherName,
                $data['title'],
                $data['sport'] ?? 'Football',
                $data['booking_code'],
                $data['bookmaker'] ?? '1xBet',
                $data['odds'] ?? 2.0,
                $isVip,
                $storedPrice,
                $data['status'] ?? 'PENDING',
                $data['match_details'] ?? '',
                $data['description'] ?? '',
                $photoUri
            ]);
            $couponId = (int)$pdo->lastInsertId();
            $notificationBody = $authUser['name'] . ' a publié le coupon « ' . $data['title'] . ' ».';
            if ($networkCode !== '') {
                notifyNetworkMembers(
                    $pdo,
                    $networkCode,
                    $authUser['id'],
                    'coupon_published',
                    'Nouveau coupon dans le réseau',
                    $notificationBody,
                    $couponId
                );
            } else {
                notifyAllUsers(
                    $pdo,
                    $authUser['id'],
                    'coupon_published',
                    'Nouveau coupon',
                    $notificationBody,
                    $couponId
                );
            }
            echo json_encode(["status" => "success", "message" => "Coupon publié avec succès !", "id" => $couponId]);
        } else {
            echo json_encode(["status" => "error", "message" => "Titre et code de pari obligatoires"]);
        }
        break;

    case 'delete_coupon':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $couponId = (int)($data['coupon_id'] ?? 0);
        if ($couponId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Identifiant de coupon invalide."]);
            break;
        }

        $couponStmt = $pdo->prepare("SELECT author_user_id, photo_uri FROM coupons WHERE id = ? LIMIT 1");
        $couponStmt->execute([$couponId]);
        $coupon = $couponStmt->fetch(PDO::FETCH_ASSOC);
        if (!$coupon) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Coupon introuvable."]);
            break;
        }
        if ((int)($coupon['author_user_id'] ?? 0) !== (int)$authUser['id']) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Seul l’auteur peut supprimer ce coupon."]);
            break;
        }

        $pendingPaymentStmt = $pdo->prepare(
            "SELECT 1 FROM coupon_payments
             WHERE coupon_id = ? AND status = 'PENDING' LIMIT 1"
        );
        $pendingPaymentStmt->execute([$couponId]);
        if ($pendingPaymentStmt->fetch()) {
            http_response_code(409);
            echo json_encode(["status" => "error", "message" => "Ce coupon ne peut pas être supprimé pendant un paiement en cours."]);
            break;
        }

        $deleteStmt = $pdo->prepare("DELETE FROM coupons WHERE id = ? AND author_user_id = ?");
        $deleteStmt->execute([$couponId, $authUser['id']]);
        if ($deleteStmt->rowCount() !== 1) {
            http_response_code(409);
            echo json_encode(["status" => "error", "message" => "Le coupon n’a pas pu être supprimé."]);
            break;
        }

        $deleteComments = $pdo->prepare("DELETE FROM coupon_comments WHERE coupon_id = ?");
        $deleteComments->execute([$couponId]);

        $photoUri = (string)($coupon['photo_uri'] ?? '');
        if ($photoUri !== '') {
            $referencesStmt = $pdo->prepare("SELECT COUNT(*) FROM coupons WHERE photo_uri = ?");
            $referencesStmt->execute([$photoUri]);
            if ((int)$referencesStmt->fetchColumn() === 0
                && preg_match('/filename=([a-f0-9]{64}\.(?:jpg|png|webp))/', $photoUri, $matches) === 1) {
                $imagePath = __DIR__ . '/uploads/coupons/' . $matches[1];
                if (is_file($imagePath) && !unlink($imagePath)) {
                    error_log('Unable to remove coupon image after coupon deletion: ' . $imagePath);
                }
            }
        }

        echo json_encode(["status" => "success", "message" => "Coupon supprimé."]);
        break;

    // 5. Publier une preuve de gain (Contrôle d'identité)
    case 'add_proof':
        if (!empty($data['comment'])) {
            $authUser = requireAuthenticatedUser($pdo);
            if (!$authUser) break;
            $userName = $authUser['name'];

            $stmt = $pdo->prepare("INSERT INTO winning_proofs (user_id, user_name, coupon_title, odds, profit_amount, photo_uri, comment) VALUES (?, ?, ?, ?, ?, ?, ?)");
            $stmt->execute([
                $authUser['id'],
                $userName,
                $data['coupon_title'] ?? '',
                $data['odds'] ?? 2.0,
                $data['profit_amount'] ?? '50 000 FCFA',
                $data['photo_uri'] ?? null,
                $data['comment']
            ]);
            $proofId = (int)$pdo->lastInsertId();
            notifyAllUsers(
                $pdo,
                $authUser['id'],
                'proof_published',
                'Nouvelle preuve de gain',
                $userName . ' a publié une preuve de gain.',
                $proofId
            );
            echo json_encode(["status" => "success", "message" => "Preuve de gain ajoutée avec succès !", "id" => $proofId]);
        } else {
            echo json_encode(["status" => "error", "message" => "Commentaire obligatoire"]);
        }
        break;

    // 6. Créer un réseau de Tipster (Vérification du propriétaire)
    case 'add_network':
        if (!empty($data['network_name'])) {
            $authUser = requireAuthenticatedUser($pdo);
            if (!$authUser) break;

            $networkName = trim((string)$data['network_name']);
            if ($networkName === '') {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Le nom du réseau est obligatoire."]);
                break;
            }

            $maxMembers = null;
            $requestedLimit = $data['max_members'] ?? null;
            if ($requestedLimit !== null && $requestedLimit !== '') {
                $maxMembers = filter_var($requestedLimit, FILTER_VALIDATE_INT);
                if ($maxMembers === false || $maxMembers < 1) {
                    http_response_code(400);
                    echo json_encode(["status" => "error", "message" => "La limite doit être un nombre positif de membres."]);
                    break;
                }
            }

            $networkCode = generateUniqueNetworkCode($pdo);
            $stmt = $pdo->prepare(
                "INSERT INTO networks
                    (owner_id, owner_name, network_name, network_code, description, share_link, max_members)
                 VALUES (?, ?, ?, ?, ?, ?, ?)"
            );
            $stmt->execute([
                $authUser['id'],
                $authUser['name'],
                $networkName,
                $networkCode,
                $data['description'] ?? '',
                null,
                $maxMembers
            ]);
            $networkId = $pdo->lastInsertId();

            // Ajouter automatiquement l'auteur comme membre
            $memberStmt = $pdo->prepare("INSERT IGNORE INTO network_members (network_code, user_id) VALUES (?, ?)");
            $memberStmt->execute([$networkCode, $authUser['id']]);

            notifyAllUsers(
                $pdo,
                $authUser['id'],
                'network_created',
                'Nouveau réseau',
                $authUser['name'] . ' a créé le réseau « ' . $networkName . ' ».'
            );

            echo json_encode([
                "status" => "success",
                "message" => "Réseau créé avec succès !",
                "id" => $networkId,
                "network_code" => $networkCode,
                "max_members" => $maxMembers
            ]);
        } else {
            echo json_encode(["status" => "error", "message" => "Le nom du réseau est obligatoire."]);
        }
        break;

    // 7. Rejoindre un réseau (Vérification préalable d'existence)
    case 'join_network':
        if (!empty($data['network_code'])) {
            $authUser = requireAuthenticatedUser($pdo);
            if (!$authUser) break;
            if (normalizeAccountPhone($authUser['phone'] ?? '') === null) {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Un numéro international valide doit être enregistré sur ton compte pour rejoindre un réseau."]);
                break;
            }

            $networkCode = strtoupper(trim((string)$data['network_code']));
            $joined = false;
            try {
                $pdo->beginTransaction();
                $networkStmt = $pdo->prepare(
                    "SELECT id, max_members, is_closed
                     FROM networks WHERE network_code = ? FOR UPDATE"
                );
                $networkStmt->execute([$networkCode]);
                $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
                if (!$network) {
                    $pdo->rollBack();
                    http_response_code(404);
                    echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
                    break;
                }

                if (isNetworkMemberBlocked($pdo, $networkCode, $authUser['id'])) {
                    $pdo->rollBack();
                    http_response_code(403);
                    echo json_encode(["status" => "error", "message" => "Le créateur de ce réseau vous a bloqué."]);
                    break;
                }

                $memberStmt = $pdo->prepare(
                    "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
                );
                $memberStmt->execute([$networkCode, $authUser['id']]);
                if ($memberStmt->fetch()) {
                    $pdo->commit();
                    echo json_encode(["status" => "info", "message" => "Déjà membre de ce réseau."]);
                    break;
                }

                if ((int)($network['is_closed'] ?? 0) === 1) {
                    $pdo->rollBack();
                    http_response_code(409);
                    echo json_encode(["status" => "error", "message" => "Ce réseau est fermé aux nouveaux membres."]);
                    break;
                }

                $countStmt = $pdo->prepare(
                    "SELECT COUNT(*) FROM network_members WHERE network_code = ?"
                );
                $countStmt->execute([$networkCode]);
                $memberCount = (int)$countStmt->fetchColumn();
                if ($network['max_members'] !== null
                    && $memberCount >= (int)$network['max_members']) {
                    $pdo->rollBack();
                    http_response_code(409);
                    echo json_encode(["status" => "error", "message" => "Ce réseau a atteint sa limite de membres."]);
                    break;
                }

                $insertStmt = $pdo->prepare(
                    "INSERT INTO network_members (network_code, user_id) VALUES (?, ?)"
                );
                $insertStmt->execute([$networkCode, $authUser['id']]);
                $updateStmt = $pdo->prepare(
                    "UPDATE networks SET subscribers_count = subscribers_count + 1 WHERE network_code = ?"
                );
                $updateStmt->execute([$networkCode]);
                $pdo->commit();
                $joined = true;
            } catch (Throwable $error) {
                if ($pdo->inTransaction()) $pdo->rollBack();
                throw $error;
            }

            if ($joined) {
                notifyNetworkMembers(
                    $pdo,
                    $networkCode,
                    $authUser['id'],
                    'member_joined',
                    'Nouveau membre',
                    $authUser['name'] . ' a rejoint votre réseau.'
                );
                echo json_encode(["status" => "success", "message" => "Réseau rejoint avec succès !"]);
            }
        } else {
            echo json_encode(["status" => "error", "message" => "Code réseau requis."]);
        }
        break;

    case 'update_network_settings':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        $requestedLimit = $data['max_members'] ?? null;
        $maxMembers = null;
        if ($requestedLimit !== null && $requestedLimit !== '') {
            $maxMembers = filter_var($requestedLimit, FILTER_VALIDATE_INT);
            if ($maxMembers === false || $maxMembers < 1) {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "La limite doit être un nombre positif de membres."]);
                break;
            }
        }

        try {
            $pdo->beginTransaction();
            $networkStmt = $pdo->prepare(
                "SELECT owner_id FROM networks WHERE network_code = ? FOR UPDATE"
            );
            $networkStmt->execute([$networkCode]);
            $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
            if (!$network) {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
                break;
            }
            if ((int)$network['owner_id'] !== (int)$authUser['id']) {
                $pdo->rollBack();
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Seul le créateur peut modifier les paramètres du réseau."]);
                break;
            }

            $countStmt = $pdo->prepare(
                "SELECT COUNT(*) FROM network_members WHERE network_code = ?"
            );
            $countStmt->execute([$networkCode]);
            $memberCount = (int)$countStmt->fetchColumn();
            if ($maxMembers !== null && $maxMembers < $memberCount) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode([
                    "status" => "error",
                    "message" => "La limite ne peut pas être inférieure aux $memberCount membres actuels."
                ]);
                break;
            }

            $updateStmt = $pdo->prepare(
                "UPDATE networks SET max_members = ? WHERE network_code = ?"
            );
            $updateStmt->execute([$maxMembers, $networkCode]);
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        echo json_encode([
            "status" => "success",
            "max_members" => $maxMembers
        ]);
        break;

    case 'set_network_closed':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        $isClosed = filter_var(
            $data['is_closed'] ?? null,
            FILTER_VALIDATE_BOOLEAN,
            FILTER_NULL_ON_FAILURE
        );
        if ($networkCode === '' || $isClosed === null) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "État du réseau invalide."]);
            break;
        }

        $networkStmt = $pdo->prepare(
            "SELECT owner_id FROM networks WHERE network_code = ? LIMIT 1"
        );
        $networkStmt->execute([$networkCode]);
        $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
        if (!$network) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
            break;
        }
        if ((int)$network['owner_id'] !== (int)$authUser['id']) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Seul le créateur peut fermer ou rouvrir le réseau."]);
            break;
        }

        $updateStmt = $pdo->prepare(
            "UPDATE networks SET is_closed = ? WHERE network_code = ?"
        );
        $updateStmt->execute([$isClosed ? 1 : 0, $networkCode]);
        echo json_encode([
            "status" => "success",
            "is_closed" => $isClosed
        ]);
        break;

    case 'follow_network':
    case 'unfollow_network':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        $networkStmt = $pdo->prepare("SELECT owner_id, network_name FROM networks WHERE network_code = ? LIMIT 1");
        $networkStmt->execute([$networkCode]);
        $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
        if (!$network) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
            break;
        }
        if (isNetworkMemberBlocked($pdo, $networkCode, $authUser['id'])) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Le créateur de ce réseau vous a bloqué."]);
            break;
        }
        if ((int)$network['owner_id'] === (int)$authUser['id']) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Le créateur ne peut pas suivre son propre réseau."]);
            break;
        }

        if ($action === 'follow_network') {
            $followStmt = $pdo->prepare(
                "INSERT IGNORE INTO network_followers (network_code, user_id) VALUES (?, ?)"
            );
            $followStmt->execute([$networkCode, $authUser['id']]);
            if ($followStmt->rowCount() > 0) {
                notifyNetworkMembers(
                    $pdo,
                    $networkCode,
                    $authUser['id'],
                    'network_followed',
                    'Nouvel abonné',
                    $authUser['name'] . ' suit maintenant le réseau « ' . $network['network_name'] . ' ».'
                );
            }
        } else {
            $unfollowStmt = $pdo->prepare(
                "DELETE FROM network_followers WHERE network_code = ? AND user_id = ?"
            );
            $unfollowStmt->execute([$networkCode, $authUser['id']]);
        }

        $countStmt = $pdo->prepare("SELECT COUNT(*) FROM network_followers WHERE network_code = ?");
        $countStmt->execute([$networkCode]);
        echo json_encode([
            "status" => "success",
            "is_following" => $action === 'follow_network',
            "follower_count" => (int)$countStmt->fetchColumn()
        ]);
        break;

    case 'get_network_followers':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($_GET['network_code'] ?? $data['network_code'] ?? '')));
        $networkStmt = $pdo->prepare("SELECT owner_id FROM networks WHERE network_code = ? LIMIT 1");
        $networkStmt->execute([$networkCode]);
        $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
        if (!$network) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
            break;
        }
        if ((int)$network['owner_id'] !== (int)$authUser['id']) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Seul le créateur peut consulter ses abonnés."]);
            break;
        }

        $followersStmt = $pdo->prepare(
            "SELECT users.id AS user_id, users.name, network_followers.followed_at
             FROM network_followers
             INNER JOIN users ON users.id = network_followers.user_id
             WHERE network_followers.network_code = ?
             ORDER BY network_followers.followed_at DESC"
        );
        $followersStmt->execute([$networkCode]);
        $followers = $followersStmt->fetchAll(PDO::FETCH_ASSOC);
        echo json_encode([
            "status" => "success",
            "follower_count" => count($followers),
            "followers" => $followers
        ]);
        break;

    case 'get_network_members':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($_GET['network_code'] ?? $data['network_code'] ?? '')));
        $networkStmt = $pdo->prepare(
            "SELECT owner_id FROM networks WHERE network_code = ? LIMIT 1"
        );
        $networkStmt->execute([$networkCode]);
        $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
        if (!$network) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
            break;
        }
        if ((int)$network['owner_id'] !== (int)$authUser['id']) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Seul le créateur peut gérer les membres."]);
            break;
        }

        $membersStmt = $pdo->prepare(
            "SELECT users.id AS user_id, users.name, users.profile_photo_uri,
                    (users.id = ?) AS is_owner
             FROM network_members
             INNER JOIN users ON users.id = network_members.user_id
             WHERE network_members.network_code = ?
             ORDER BY is_owner DESC, users.name ASC"
        );
        $membersStmt->execute([$network['owner_id'], $networkCode]);
        $members = $membersStmt->fetchAll(PDO::FETCH_ASSOC);
        foreach ($members as &$member) {
            $member['user_id'] = (int)$member['user_id'];
            $member['is_owner'] = (bool)$member['is_owner'];
            $member['profile_photo_uri'] = publicProfilePhotoUri(
                $member['user_id'],
                $member['profile_photo_uri'] ?? null
            );
        }
        unset($member);
        echo json_encode(["status" => "success", "members" => $members]);
        break;

    case 'block_network_member':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        $memberId = filter_var($data['user_id'] ?? null, FILTER_VALIDATE_INT);
        if ($networkCode === '' || !$memberId || $memberId < 1
            || (int)$memberId === (int)$authUser['id']) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Membre ou réseau invalide."]);
            break;
        }

        try {
            $pdo->beginTransaction();
            $networkStmt = $pdo->prepare(
                "SELECT owner_id FROM networks WHERE network_code = ? FOR UPDATE"
            );
            $networkStmt->execute([$networkCode]);
            $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
            if (!$network) {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
                break;
            }
            if ((int)$network['owner_id'] !== (int)$authUser['id']) {
                $pdo->rollBack();
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Seul le créateur peut bloquer un membre."]);
                break;
            }
            if ((int)$network['owner_id'] === (int)$memberId) {
                $pdo->rollBack();
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Le créateur ne peut pas se bloquer lui-même."]);
                break;
            }

            $memberStmt = $pdo->prepare(
                "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
            );
            $memberStmt->execute([$networkCode, $memberId]);
            if (!$memberStmt->fetch()) {
                if (isNetworkMemberBlocked($pdo, $networkCode, $memberId)) {
                    $pdo->commit();
                    echo json_encode(["status" => "success", "is_blocked" => true]);
                    break;
                }
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Ce membre ne fait pas partie du réseau."]);
                break;
            }

            $blockStmt = $pdo->prepare(
                "INSERT IGNORE INTO network_member_blocks (network_code, user_id, blocked_by)
                 VALUES (?, ?, ?)"
            );
            $blockStmt->execute([$networkCode, $memberId, $authUser['id']]);
            $deleteMember = $pdo->prepare(
                "DELETE FROM network_members WHERE network_code = ? AND user_id = ?"
            );
            $deleteMember->execute([$networkCode, $memberId]);
            $deleteFollower = $pdo->prepare(
                "DELETE FROM network_followers WHERE network_code = ? AND user_id = ?"
            );
            $deleteFollower->execute([$networkCode, $memberId]);
            $decrementCount = $pdo->prepare(
                "UPDATE networks SET subscribers_count = GREATEST(subscribers_count - 1, 0)
                 WHERE network_code = ?"
            );
            $decrementCount->execute([$networkCode]);
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        echo json_encode(["status" => "success", "is_blocked" => true]);
        break;

    case 'delete_network':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        if ($networkCode === '') {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Code réseau requis."]);
            break;
        }

        $photoUris = [];
        $audioFilenames = [];
        try {
            $pdo->beginTransaction();
            $networkStmt = $pdo->prepare(
                "SELECT owner_id FROM networks WHERE network_code = ? FOR UPDATE"
            );
            $networkStmt->execute([$networkCode]);
            $network = $networkStmt->fetch(PDO::FETCH_ASSOC);
            if (!$network) {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Réseau introuvable."]);
                break;
            }
            if ((int)$network['owner_id'] !== (int)$authUser['id']) {
                $pdo->rollBack();
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Seul le créateur peut supprimer le réseau."]);
                break;
            }

            $pendingPaymentStmt = $pdo->prepare(
                "SELECT 1 FROM coupon_payments
                 INNER JOIN coupons ON coupons.id = coupon_payments.coupon_id
                 WHERE coupons.network_code = ? AND coupon_payments.status = 'PENDING'
                 LIMIT 1"
            );
            $pendingPaymentStmt->execute([$networkCode]);
            if ($pendingPaymentStmt->fetch()) {
                $pdo->rollBack();
                http_response_code(409);
                echo json_encode(["status" => "error", "message" => "Le réseau contient un paiement en cours. Réessayez après sa confirmation ou son échec."]);
                break;
            }

            $photoStmt = $pdo->prepare(
                "SELECT photo_uri FROM coupons WHERE network_code = ? AND photo_uri IS NOT NULL"
            );
            $photoStmt->execute([$networkCode]);
            $photoUris = $photoStmt->fetchAll(PDO::FETCH_COLUMN);
            $audioStmt = $pdo->prepare(
                "SELECT audio_filename FROM network_messages
                 WHERE network_code = ? AND audio_filename IS NOT NULL"
            );
            $audioStmt->execute([$networkCode]);
            $audioFilenames = $audioStmt->fetchAll(PDO::FETCH_COLUMN);

            $deleteComments = $pdo->prepare(
                "DELETE comments FROM coupon_comments AS comments
                 INNER JOIN coupons ON coupons.id = comments.coupon_id
                 WHERE coupons.network_code = ?"
            );
            $deleteComments->execute([$networkCode]);
            $deleteCoupons = $pdo->prepare("DELETE FROM coupons WHERE network_code = ?");
            $deleteCoupons->execute([$networkCode]);
            $deleteHiddenMessages = $pdo->prepare(
                "DELETE hidden FROM network_message_hidden AS hidden
                 INNER JOIN network_messages AS messages
                    ON messages.id = hidden.network_message_id
                 WHERE messages.network_code = ?"
            );
            $deleteHiddenMessages->execute([$networkCode]);
            $deleteMessages = $pdo->prepare(
                "DELETE FROM network_messages WHERE network_code = ?"
            );
            $deleteMessages->execute([$networkCode]);
            $deleteFollowers = $pdo->prepare(
                "DELETE FROM network_followers WHERE network_code = ?"
            );
            $deleteFollowers->execute([$networkCode]);
            $deleteNotifications = $pdo->prepare(
                "DELETE FROM app_notifications WHERE network_code = ?"
            );
            $deleteNotifications->execute([$networkCode]);
            $deleteBlocks = $pdo->prepare(
                "DELETE FROM network_member_blocks WHERE network_code = ?"
            );
            $deleteBlocks->execute([$networkCode]);
            $deleteMembers = $pdo->prepare(
                "DELETE FROM network_members WHERE network_code = ?"
            );
            $deleteMembers->execute([$networkCode]);
            $deleteNetwork = $pdo->prepare(
                "DELETE FROM networks WHERE network_code = ? AND owner_id = ?"
            );
            $deleteNetwork->execute([$networkCode, $authUser['id']]);
            if ($deleteNetwork->rowCount() !== 1) {
                throw new RuntimeException('Le réseau n’a pas pu être supprimé.');
            }
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        foreach ($photoUris as $photoUri) {
            if (preg_match('/filename=([a-f0-9]{64}\.(?:jpg|png|webp))/', (string)$photoUri, $matches) !== 1) {
                continue;
            }
            $referencesStmt = $pdo->prepare("SELECT COUNT(*) FROM coupons WHERE photo_uri = ?");
            $referencesStmt->execute([$photoUri]);
            $imagePath = __DIR__ . '/uploads/coupons/' . $matches[1];
            if ((int)$referencesStmt->fetchColumn() === 0 && is_file($imagePath)
                && !unlink($imagePath)) {
                error_log('Unable to remove coupon image after network deletion: ' . $imagePath);
            }
        }
        foreach (array_unique($audioFilenames) as $audioFilename) {
            if (!preg_match('/^[a-f0-9]{64}\.m4a$/', (string)$audioFilename)) {
                continue;
            }
            $audioPath = __DIR__ . '/uploads/network_audio/' . $audioFilename;
            if (is_file($audioPath) && !unlink($audioPath)) {
                error_log('Unable to remove network audio after network deletion: ' . $audioPath);
            }
        }

        echo json_encode(["status" => "success", "message" => "Réseau supprimé."]);
        break;

    case 'get_network_messages':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($_GET['network_code'] ?? '')));
        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$networkCode, $authUser['id']]);
        if ($networkCode === '' || !$memberStmt->fetch()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Discussion réservée aux membres du réseau."]);
            break;
        }

        $stmt = $pdo->prepare(
            "SELECT recent.* FROM (
                SELECT messages.id, messages.network_code, messages.user_id,
                       users.name AS sender_name, messages.message_type,
                       messages.content, messages.audio_filename,
                       messages.duration_seconds, messages.created_at
                FROM network_messages AS messages
                INNER JOIN users ON users.id = messages.user_id
                WHERE messages.network_code = ?
                  AND NOT EXISTS (
                      SELECT 1
                      FROM network_message_hidden AS hidden
                      WHERE hidden.network_message_id = messages.id
                        AND hidden.user_id = ?
                  )
                ORDER BY messages.id DESC
                LIMIT 100
             ) AS recent
             ORDER BY recent.id ASC"
        );
        $stmt->execute([$networkCode, $authUser['id']]);
        echo json_encode(["status" => "success", "messages" => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
        break;

    case 'delete_network_message':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $messageId = filter_var(
            $data['message_id'] ?? null,
            FILTER_VALIDATE_INT
        );
        if ($messageId === false || $messageId === null || $messageId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Identifiant de message invalide."]);
            break;
        }

        $messageStmt = $pdo->prepare(
            "SELECT id, network_code, user_id, message_type, audio_filename
             FROM network_messages WHERE id = ? LIMIT 1"
        );
        $messageStmt->execute([$messageId]);
        $message = $messageStmt->fetch(PDO::FETCH_ASSOC);
        if (!$message) {
            http_response_code(404);
            echo json_encode(["status" => "error", "message" => "Message introuvable."]);
            break;
        }

        $networkCode = (string)$message['network_code'];
        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$networkCode, $authUser['id']]);
        if (!$memberStmt->fetch()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Discussion réservée aux membres du réseau."]);
            break;
        }

        if ((int)$message['user_id'] !== (int)$authUser['id']) {
            $hideStmt = $pdo->prepare(
                "INSERT INTO network_message_hidden (network_message_id, user_id)
                 VALUES (?, ?)
                 ON DUPLICATE KEY UPDATE network_message_id = VALUES(network_message_id)"
            );
            $hideStmt->execute([$messageId, $authUser['id']]);
            echo json_encode(["status" => "success", "scope" => "self"]);
            break;
        }

        try {
            $pdo->beginTransaction();
            $deleteStmt = $pdo->prepare(
                "DELETE FROM network_messages WHERE id = ? AND user_id = ?"
            );
            $deleteStmt->execute([$messageId, $authUser['id']]);
            if ($deleteStmt->rowCount() !== 1) {
                $pdo->rollBack();
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Message introuvable."]);
                break;
            }
            $hiddenStmt = $pdo->prepare(
                "DELETE FROM network_message_hidden WHERE network_message_id = ?"
            );
            $hiddenStmt->execute([$messageId]);
            $notificationStmt = $pdo->prepare(
                "DELETE FROM app_notifications
                 WHERE event_type = 'network_message' AND related_id = ?"
            );
            $notificationStmt->execute([$messageId]);
            $pdo->commit();
        } catch (Throwable $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $error;
        }

        $audioFilename = (string)($message['audio_filename'] ?? '');
        $audioRemoved = true;
        if ($audioFilename !== '' && preg_match('/^[a-f0-9]{64}\.m4a$/', $audioFilename)) {
            $audioPath = __DIR__ . '/uploads/network_audio/' . $audioFilename;
            if (is_file($audioPath) && !unlink($audioPath)) {
                error_log('Unable to remove network audio after message deletion: ' . $audioPath);
                $audioRemoved = false;
            }
        }
        echo json_encode([
            "status" => "success",
            "scope" => "everyone",
            "audio_removed" => $audioRemoved
        ]);
        break;

    case 'send_network_message':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$networkCode, $authUser['id']]);
        if ($networkCode === '' || !$memberStmt->fetch()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Discussion réservée aux membres du réseau."]);
            break;
        }

        $messageType = strtoupper(trim((string)($data['message_type'] ?? 'TEXT')));
        $content = trim((string)($data['content'] ?? ''));
        $audioFilename = trim((string)($data['audio_filename'] ?? ''));
        $durationSeconds = filter_var(
            $data['duration_seconds'] ?? null,
            FILTER_VALIDATE_INT
        );
        if ($messageType === 'TEXT' && ($content === '' || strlen($content) > 4000)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Le message est vide ou trop long."]);
            break;
        }
        if ($messageType === 'AUDIO' && (
            !preg_match('/^[a-f0-9]{64}\.m4a$/', $audioFilename)
            || !is_file(__DIR__ . '/uploads/network_audio/' . $audioFilename)
            || $durationSeconds === false
            || $durationSeconds === null
            || $durationSeconds < 0
        )) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Le fichier vocal est introuvable."]);
            break;
        }
        if (!in_array($messageType, ['TEXT', 'AUDIO'], true)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Type de message non pris en charge."]);
            break;
        }

        $stmt = $pdo->prepare(
            "INSERT INTO network_messages
                (network_code, user_id, message_type, content, audio_filename, duration_seconds)
             VALUES (?, ?, ?, ?, ?, ?)"
        );
        $stmt->execute([
            $networkCode,
            $authUser['id'],
            $messageType,
            $messageType === 'TEXT' ? $content : null,
            $messageType === 'AUDIO' ? $audioFilename : null,
            $messageType === 'AUDIO' ? $durationSeconds : null
        ]);
        $messageId = (int)$pdo->lastInsertId();
        $notificationBody = $messageType === 'AUDIO'
            ? $authUser['name'] . ' a envoyé un message vocal.'
            : $authUser['name'] . ' : ' . substr($content, 0, 120);
        notifyNetworkMembers(
            $pdo,
            $networkCode,
            $authUser['id'],
            'network_message',
            'Nouveau message dans le réseau',
            $notificationBody,
            $messageId
        );
        echo json_encode(["status" => "success", "id" => $messageId]);
        break;

    case 'start_network_call':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        $callType = strtolower(trim((string)($data['call_type'] ?? 'video')));
        if (!in_array($callType, ['audio', 'video'], true)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Type d’appel non valide."]);
            break;
        }
        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$networkCode, $authUser['id']]);
        if ($networkCode === '' || !$memberStmt->fetch()) {
            http_response_code(403);
            echo json_encode(["status" => "error", "message" => "Appel réservé aux membres du réseau."]);
            break;
        }

        $callRoom = bin2hex(random_bytes(24));
        try {
            $liveKitCredentials = createLiveKitCallCredentials(
                $authUser,
                $callRoom,
                $callType
            );
        } catch (RuntimeException $error) {
            error_log('LiveKit call token unavailable: ' . $error->getMessage());
            http_response_code(503);
            echo json_encode([
                "status" => "error",
                "message" => "Les appels LiveKit ne sont pas configurés sur le serveur."
            ]);
            break;
        }
        $roomStmt = $pdo->prepare(
            "UPDATE networks SET call_room = ? WHERE network_code = ?"
        );
        $roomStmt->execute([$callRoom, $networkCode]);

        $callLabel = $callType === 'audio' ? 'audio' : 'vidéo';
        notifyNetworkMembers(
            $pdo,
            $networkCode,
            $authUser['id'],
            'network_call',
            'Appel ' . $callLabel . ' lancé',
            $authUser['name'] . ' a lancé un appel ' . $callLabel
                . ' dans le réseau. Appuie sur « Rejoindre l’appel » pour participer.',
            null,
            $callRoom,
            $callType,
            true
        );
        echo json_encode([
            "status" => "success",
            "room" => $callRoom,
            "call_type" => $callType
        ] + $liveKitCredentials);
        break;

    // 8. Récupérer les coupons d'un réseau spécifique
    case 'get_network_coupons':
        $networkCode = $_GET['network_code'] ?? ($data['network_code'] ?? '');
        if (!empty($networkCode)) {
            $authUser = requireAuthenticatedUser($pdo);
            if (!$authUser) break;

            $memberStmt = $pdo->prepare(
                "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
            );
            $memberStmt->execute([$networkCode, $authUser['id']]);
            if (!$memberStmt->fetch()) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Rejoignez ce réseau pour consulter ses coupons."]);
                break;
            }

            $stmt = $pdo->prepare("SELECT * FROM coupons WHERE network_code = ? ORDER BY id DESC");
            $stmt->execute([$networkCode]);
            $coupons = hidePaidCouponCodes($stmt->fetchAll(PDO::FETCH_ASSOC));
            echo json_encode(["status" => "success", "coupons" => $coupons]);
        } else {
            echo json_encode(["status" => "error", "message" => "Code réseau manquant."]);
        }
        break;

    case 'get_network_coupon_wins':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? $_GET['network_code'] ?? '')));
        $memberStmt = $pdo->prepare(
            "SELECT 1 FROM network_members WHERE network_code = ? AND user_id = ? LIMIT 1"
        );
        $memberStmt->execute([$networkCode, $authUser['id']]);
        if ($networkCode === '' || !$memberStmt->fetchColumn()) {
            http_response_code(403);
            echo json_encode([
                "status" => "error",
                "message" => "Ces publications sont réservées aux membres du réseau."
            ]);
            break;
        }

        $winsStmt = $pdo->prepare(
            "SELECT wins.id, wins.network_code, wins.owner_user_id,
                    wins.coupon_title, wins.comment, wins.image_filename,
                    wins.created_at, users.name AS publisher_name
             FROM network_coupon_wins AS wins
             INNER JOIN users ON users.id = wins.owner_user_id
             WHERE wins.network_code = ?
             ORDER BY wins.id DESC
             LIMIT 100"
        );
        $winsStmt->execute([$networkCode]);
        $wins = $winsStmt->fetchAll(PDO::FETCH_ASSOC);
        $winIds = array_map(static fn($win) => (int)$win['id'], $wins);
        $countsByWin = [];
        $mineByWin = [];
        if ($winIds) {
            $placeholders = implode(',', array_fill(0, count($winIds), '?'));
            $countsStmt = $pdo->prepare(
                "SELECT win_id, emoji, COUNT(*) AS reaction_count
                 FROM network_coupon_win_reactions
                 WHERE win_id IN ($placeholders)
                 GROUP BY win_id, emoji"
            );
            $countsStmt->execute($winIds);
            foreach ($countsStmt->fetchAll(PDO::FETCH_ASSOC) as $reaction) {
                $winId = (int)$reaction['win_id'];
                $countsByWin[$winId][$reaction['emoji']] =
                    (int)$reaction['reaction_count'];
            }

            $mineStmt = $pdo->prepare(
                "SELECT win_id, emoji
                 FROM network_coupon_win_reactions
                 WHERE user_id = ? AND win_id IN ($placeholders)"
            );
            $mineStmt->execute(array_merge([$authUser['id']], $winIds));
            foreach ($mineStmt->fetchAll(PDO::FETCH_ASSOC) as $reaction) {
                $mineByWin[(int)$reaction['win_id']] = $reaction['emoji'];
            }
        }
        foreach ($wins as &$win) {
            $winId = (int)$win['id'];
            $win['id'] = $winId;
            $win['reaction_counts'] = $countsByWin[$winId] ?? (object)[];
            $win['my_reaction'] = $mineByWin[$winId] ?? null;
        }
        unset($win);
        echo json_encode(["status" => "success", "wins" => $wins]);
        break;

    case 'publish_network_coupon_win':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $networkCode = strtoupper(trim((string)($data['network_code'] ?? '')));
        $couponTitle = trim((string)($data['coupon_title'] ?? ''));
        $comment = trim((string)($data['comment'] ?? ''));
        $filename = trim((string)($data['image_filename'] ?? ''));
        $ownerStmt = $pdo->prepare(
            "SELECT network_name FROM networks
             WHERE network_code = ? AND owner_id = ? LIMIT 1"
        );
        $ownerStmt->execute([$networkCode, $authUser['id']]);
        $networkName = $ownerStmt->fetchColumn();
        if ($networkCode === '' || !$networkName) {
            http_response_code(403);
            echo json_encode([
                "status" => "error",
                "message" => "Seul le créateur du réseau peut publier un gain."
            ]);
            break;
        }
        if ($couponTitle === '' || strlen($couponTitle) > 255) {
            http_response_code(400);
            echo json_encode([
                "status" => "error",
                "message" => "Indique le nom du coupon gagné (255 caractères maximum)."
            ]);
            break;
        }
        if (!preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', $filename)
            || !is_file(__DIR__ . '/uploads/network_wins/' . $filename)) {
            http_response_code(400);
            echo json_encode([
                "status" => "error",
                "message" => "La capture du coupon gagné est obligatoire."
            ]);
            break;
        }
        $insertWin = $pdo->prepare(
            "INSERT INTO network_coupon_wins
                (network_code, owner_user_id, coupon_title, comment, image_filename)
             VALUES (?, ?, ?, ?, ?)"
        );
        $insertWin->execute([
            $networkCode,
            $authUser['id'],
            $couponTitle,
            $comment !== '' ? $comment : null,
            $filename
        ]);
        $winId = (int)$pdo->lastInsertId();
        notifyNetworkMembers(
            $pdo,
            $networkCode,
            $authUser['id'],
            'network_win_published',
            'Coupon gagné publié',
            $authUser['name'] . ' a publié un coupon gagné dans « '
                . $networkName . ' ».',
            $winId,
            null,
            null,
            true
        );
        echo json_encode(["status" => "success", "id" => $winId]);
        break;

    case 'react_to_network_coupon_win':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $winId = filter_var($data['win_id'] ?? null, FILTER_VALIDATE_INT);
        $emoji = trim((string)($data['emoji'] ?? ''));
        $allowedEmojis = ['👍', '❤️', '😂', '😮', '🔥', '👏'];
        if ($winId === false || $winId === null || $winId < 1
            || !in_array($emoji, $allowedEmojis, true)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Réaction invalide."]);
            break;
        }
        $winAccessStmt = $pdo->prepare(
            "SELECT wins.network_code
             FROM network_coupon_wins AS wins
             INNER JOIN network_members AS members
                 ON members.network_code = wins.network_code
             WHERE wins.id = ? AND members.user_id = ?
             LIMIT 1"
        );
        $winAccessStmt->execute([$winId, $authUser['id']]);
        $networkCode = $winAccessStmt->fetchColumn();
        if (!$networkCode) {
            http_response_code(403);
            echo json_encode([
                "status" => "error",
                "message" => "Cette publication est réservée aux membres du réseau."
            ]);
            break;
        }

        $existingReaction = $pdo->prepare(
            "SELECT emoji FROM network_coupon_win_reactions
             WHERE win_id = ? AND user_id = ? LIMIT 1"
        );
        $existingReaction->execute([$winId, $authUser['id']]);
        $currentEmoji = $existingReaction->fetchColumn();
        if ($currentEmoji === $emoji) {
            $deleteReaction = $pdo->prepare(
                "DELETE FROM network_coupon_win_reactions
                 WHERE win_id = ? AND user_id = ?"
            );
            $deleteReaction->execute([$winId, $authUser['id']]);
            $savedEmoji = null;
        } else {
            $saveReaction = $pdo->prepare(
                "INSERT INTO network_coupon_win_reactions (win_id, user_id, emoji)
                 VALUES (?, ?, ?)
                 ON DUPLICATE KEY UPDATE emoji = VALUES(emoji)"
            );
            $saveReaction->execute([$winId, $authUser['id'], $emoji]);
            $savedEmoji = $emoji;
        }
        echo json_encode(["status" => "success", "my_reaction" => $savedEmoji]);
        break;

    case 'delete_network_coupon_win':
        $authUser = requireAuthenticatedUser($pdo);
        if (!$authUser) break;

        $winId = filter_var($data['win_id'] ?? null, FILTER_VALIDATE_INT);
        if ($winId === false || $winId === null || $winId < 1) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Publication invalide."]);
            break;
        }
        $winStmt = $pdo->prepare(
            "SELECT image_filename FROM network_coupon_wins
             WHERE id = ? AND owner_user_id = ? LIMIT 1"
        );
        $winStmt->execute([$winId, $authUser['id']]);
        $filename = $winStmt->fetchColumn();
        if (!is_string($filename)) {
            http_response_code(404);
            echo json_encode([
                "status" => "error",
                "message" => "Publication introuvable ou vous n’en êtes pas l’auteur."
            ]);
            break;
        }
        if (!preg_match('/^[a-f0-9]{64}\.(jpg|png|webp)$/', $filename)) {
            http_response_code(500);
            echo json_encode([
                "status" => "error",
                "message" => "Le fichier associé à cette publication est invalide."
            ]);
            break;
        }

        try {
            $pdo->beginTransaction();
            $deleteReactions = $pdo->prepare(
                "DELETE FROM network_coupon_win_reactions WHERE win_id = ?"
            );
            $deleteReactions->execute([$winId]);
            $deleteWin = $pdo->prepare(
                "DELETE FROM network_coupon_wins
                 WHERE id = ? AND owner_user_id = ?"
            );
            $deleteWin->execute([$winId, $authUser['id']]);
            if ($deleteWin->rowCount() !== 1) {
                throw new RuntimeException("La publication a changé pendant sa suppression.");
            }
            $pdo->commit();
        } catch (PDOException $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            error_log('Network coupon win deletion failed: ' . $error->getMessage());
            http_response_code(500);
            echo json_encode([
                "status" => "error",
                "message" => "Impossible de supprimer cette publication."
            ]);
            break;
        } catch (RuntimeException $error) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            http_response_code(409);
            echo json_encode([
                "status" => "error",
                "message" => "La publication a changé. Actualisez puis réessayez."
            ]);
            break;
        }

        $imagePath = __DIR__ . '/uploads/network_wins/' . $filename;
        $imageRemoved = !is_file($imagePath) || @unlink($imagePath);
        if (!$imageRemoved) {
            error_log('Could not remove network coupon win image: ' . $imagePath);
        }
        echo json_encode([
            "status" => "success",
            "image_removed" => $imageRemoved
        ]);
        break;

    default:
        echo json_encode(["status" => "error", "message" => "Action non valide"]);
        break;
}
?>