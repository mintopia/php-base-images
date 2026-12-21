<?php
// FastCGI GET to 127.0.0.1:9000, printing the response like cgi-fcgi. Usage: php fcgi.php SCRIPT_NAME SCRIPT_FILENAME
$record = fn (int $type, string $body = '') => pack('CCnnCx', 1, $type, 1, strlen($body), 0) . $body;
$len = fn (string $s) => strlen($s) < 128 ? chr(strlen($s)) : pack('N', strlen($s) | 0x80000000);
$params = '';
foreach (['SCRIPT_NAME' => $argv[1], 'SCRIPT_FILENAME' => $argv[2], 'REQUEST_METHOD' => 'GET'] as $k => $v) {
    $params .= $len($k) . $len($v) . $k . $v;
}
$sock = @stream_socket_client('tcp://127.0.0.1:9000', $errno, $errstr, 5);
if (!$sock) {
    exit(1);
}
fwrite($sock, $record(1, pack('nCx5', 1, 0)) . $record(4, $params) . $record(4) . $record(5));
$buf = stream_get_contents($sock);
for ($i = 0; $i + 8 <= strlen($buf); $i += 8 + $h['len'] + $h['pad']) {
    $h = unpack('Cver/Ctype/nid/nlen/Cpad', $buf, $i);
    if ($h['type'] === 6) {
        echo substr($buf, $i + 8, $h['len']);
    } elseif ($h['type'] === 3) {
        exit(0);
    }
}
exit(1);
