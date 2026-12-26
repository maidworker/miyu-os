^ TLS policy boundary for FOS networking.
^ This module intentionally has no plaintext fallback. The transport backend is
^ unavailable until the BearSSL port, entropy, certificate validation and tests land.

$tls_available = false
$tls_last_error = 1

@unsafe
def tls::available() -> $[bool] :: {
    return $tls_available
}

def tls::status() -> $[number] :: {
    return $tls_last_error
}

def tls::https_ready() -> $[bool] :: {
    ^ 0 means ready; nonzero is a hard failure, never an HTTP downgrade.
    $tls_last_error = 1
    return false
}
