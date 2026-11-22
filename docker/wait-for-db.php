<?php
// Waits until the database described by an Observium config.php accepts a
// connection. Uses the effective config (mounted or generated), so it checks
// exactly what Observium will use.
//
// Usage: php wait-for-db.php /opt/observium/config.php [timeout_seconds]

if ($argc < 2) {
    fwrite(STDERR, "usage: {$argv[0]} <config.php> [timeout]\n");
    exit(2);
}

$config = [];
require $argv[1];

$timeout = isset($argv[2]) ? (int)$argv[2] : 300;

$host   = $config['db_host'] ?? 'localhost';
$user   = $config['db_user'] ?? '';
$pass   = $config['db_pass'] ?? '';
$name   = $config['db_name'] ?? '';
$port   = !empty($config['db_port']) ? (int)$config['db_port'] : null;
$socket = !empty($config['db_socket']) ? $config['db_socket'] : null;

$flags = 0;
if (!empty($config['db_ssl'])) {
    $flags |= MYSQLI_CLIENT_SSL;
    if (isset($config['db_ssl_verify']) && !$config['db_ssl_verify']) {
        $flags |= MYSQLI_CLIENT_SSL_DONT_VERIFY_SERVER_CERT;
    }
}

mysqli_report(MYSQLI_REPORT_OFF);

$target   = $socket ? "{$host} (socket {$socket})" : $host . ($port ? ":{$port}" : '');
$deadline = time() + $timeout;
$lastErr  = '';
$lastLog  = 0;

while (true) {
    $link = mysqli_init();
    mysqli_options($link, MYSQLI_OPT_CONNECT_TIMEOUT, 5);
    if (@mysqli_real_connect($link, $host, $user, $pass, $name, $port, $socket, $flags)) {
        mysqli_close($link);
        fwrite(STDERR, "database {$name} on {$target} is reachable\n");
        exit(0);
    }

    $err = mysqli_connect_errno() . ': ' . mysqli_connect_error();
    if ($err !== $lastErr || time() - $lastLog >= 30) {
        fwrite(STDERR, "waiting for database {$name} on {$target} ({$err})\n");
        $lastErr = $err;
        $lastLog = time();
    }

    if (time() >= $deadline) {
        fwrite(STDERR, "gave up waiting for the database after {$timeout}s\n");
        exit(1);
    }
    sleep(2);
}
