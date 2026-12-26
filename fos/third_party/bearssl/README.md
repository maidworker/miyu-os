# BearSSL integration status

BearSSL is the intended TLS implementation for FOS. It is **not vendored or
linked in this revision**. The TLS policy module therefore reports HTTPS as
unavailable and remote package catalogs are disabled. Do not replace this
fail-closed behavior with an HTTP fallback.

Before enabling the backend, vendor a pinned BearSSL release and its license
here, then add freestanding build rules for the required `br_ssl_client_*`,
X.509 validation and hash/PRNG sources. FOS must supply an entropy callback
backed by a health-checked RDRAND/virtio-rng source, a bounded certificate
store, hostname verification against the requested DNS name, chain validation,
validity-time checks, and TLS 1.2-only cipher policy. Verify the port with
known-answer crypto tests and negative certificate/hostname/expiry tests.

No certificate validation bypass, trust-on-first-use, self-signed acceptance,
or plaintext downgrade is permitted.
