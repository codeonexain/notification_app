<?php
declare(strict_types=1);

use Kreait\Firebase\Factory;
use Kreait\Firebase\Messaging\CloudMessage;
use Kreait\Firebase\Messaging\Notification;

require __DIR__ . '/../vendor/autoload.php';

if (file_exists(__DIR__ . '/../.env')) {
    (Dotenv\Dotenv::createImmutable(__DIR__ . '/..'))->load();
}

header('Content-Type: application/json');

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?? '/';

// Health
if ($method === 'GET' && $path === '/') {
    echo json_encode(['ok' => true, 'ts' => date(DATE_ATOM)]);
    exit;
}

// Auth (skip for health)
$apiKey = $_SERVER['HTTP_X_API_KEY'] ?? '';
$requiredKey = $_ENV['API_SECRET'] ?? getenv('API_SECRET') ?: '';
if ($requiredKey && hash_equals($requiredKey, $apiKey) === false) {
    http_response_code(401);
    echo json_encode(['success' => false, 'error' => 'Unauthorized']);
    echo json_encode(['success'=>false,'error'=>'Unauthorized']);
    exit;
}

// JSON payload
$body = file_get_contents('php://input');
$data = json_decode($body ?: '{}', true) ?: [];

function messaging(): \Kreait\Firebase\Contract\Messaging {
    $json = $_ENV['GOOGLE_APPLICATION_CREDENTIALS_JSON'] ?? getenv('GOOGLE_APPLICATION_CREDENTIALS_JSON') ?: '';
    if ($json === '') {
        http_response_code(500);
        echo json_encode(['success' => false, 'error' => 'Missing GOOGLE_APPLICATION_CREDENTIALS_JSON']);
        exit;
    }
    $serviceAccount = json_decode($json, true);
    if (!is_array($serviceAccount)) {
        http_response_code(500);
        echo json_encode(['success' => false, 'error' => 'Invalid service account JSON']);
        exit;
    }
    $factory = (new Factory())->withServiceAccount($serviceAccount);
    return $factory->createMessaging();
}

if ($method === 'POST' && $path === '/send') {
    $title = trim((string)($data['title'] ?? ''));
    $bodyText = trim((string)($data['body'] ?? ''));
    $token = trim((string)($data['token'] ?? ''));

    if ($title === '' || $bodyText === '' || $token === '') {
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => 'title, body, token required']);
        exit;
    }

    $messaging = messaging();

    $message = CloudMessage::withTarget('token', $token)
        ->withNotification(Notification::create($title, $bodyText))
        ->withData([
            'title' => $title,
            'body' => $bodyText,
            'click_action' => 'FLUTTER_NOTIFICATION_CLICK',
        ])
        ->withAndroidConfig([
            'priority' => 'high',
            'notification' => [
                'channel_id' => 'high_importance_channel',
                'sound' => 'default',
            ],
        ])
        ->withApnsConfig([
            'payload' => [
                'aps' => [
                    'sound' => 'default',
                    'content-available' => 1,
                ],
            ],
        ]);

    try {
        $messageId = $messaging->send($message);
        echo json_encode(['success' => true, 'messageId' => $messageId]);
    } catch (\Throwable $e) {
        http_response_code(500);
        echo json_encode(['success' => false, 'error' => $e->getMessage()]);
    }
    exit;
}

if ($method === 'POST' && $path === '/send-multiple') {
    $title = trim((string)($data['title'] ?? ''));
    $bodyText = trim((string)($data['body'] ?? ''));
    $tokens = $data['tokens'] ?? [];

    if ($title === '' || $bodyText === '' || !is_array($tokens) || count($tokens) === 0) {
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => 'title, body, tokens[] required']);
        exit;
    }

    $messaging = messaging();

    $results = [];
    $successCount = 0;

    foreach ($tokens as $token) {
        $token = trim((string)$token);
        if ($token === '') {
            $results[$token] = ['success' => false, 'error' => 'Empty token'];
            continue;
        }

        $message = CloudMessage::withTarget('token', $token)
            ->withNotification(Notification::create($title, $bodyText))
            ->withData([
                'title' => $title,
                'body' => $bodyText,
                'click_action' => 'FLUTTER_NOTIFICATION_CLICK',
            ])
            ->withAndroidConfig([
                'priority' => 'high',
                'notification' => [
                    'channel_id' => 'high_importance_channel',
                    'sound' => 'default',
                ],
            ])
            ->withApnsConfig([
                'payload' => [
                    'aps' => [
                        'sound' => 'default',
                        'content-available' => 1,
                    ],
                ],
            ]);

        try {
            $messageId = $messaging->send($message);
            $results[$token] = ['success' => true, 'messageId' => $messageId];
            $successCount++;
        } catch (\Throwable $e) {
            $results[$token] = ['success' => false, 'error' => $e->getMessage()];
        }
    }

    echo json_encode([
        'success' => $successCount > 0,
        'successCount' => $successCount,
        'totalCount' => count($tokens),
        'results' => $results,
    ]);
    exit;
}

http_response_code(404);
echo json_encode(['success' => false, 'error' => 'Not found']);


