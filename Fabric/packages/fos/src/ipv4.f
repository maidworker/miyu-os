^ IPv4 packet construction, validation and routing.

$ip_local = 0
$ip_mask = 0
$ip_gateway = 0
$ip_dns = 0
$ip_identification = 1
$ip_rx_source = 0
$ip_rx_destination = 0
$ip_rx_protocol = 0
$ip_rx_payload = 0
$ip_rx_length = 0
$icmp_reply_source = 0
$icmp_reply_sequence = 0
$icmp_reply_ttl = 0

def ipv4::configure($local $[number], $mask $[number], $gateway $[number], $dns $[number]) :: {
    $ip_local = $local
    $ip_mask = $mask
    $ip_gateway = $gateway
    $ip_dns = $dns
}

def ipv4::local() -> $[number] :: {
    return $ip_local
}

def ipv4::mask() -> $[number] :: {
    return $ip_mask
}

def ipv4::gateway() -> $[number] :: {
    return $ip_gateway
}

def ipv4::dns() -> $[number] :: {
    return $ip_dns
}

def ipv4::octet($address $[number], $index $[number]) -> $[number] :: {
    if $index < 0 or $index > 3 :: {
        return 0
    }
    $divisor = 1
    $i = 0
    while $i < 3 - $index :: {
        $divisor *= 256
        $i += 1
    }
    return ($address // $divisor) % 256
}

def ipv4::same_subnet($left $[number], $right $[number]) -> $[bool] :: {
    $i = 0
    while $i < 4 :: {
        $mask_byte = ipv4::octet($ip_mask, $i)
        $block = 256 - $mask_byte
        if (ipv4::octet($left, $i) // $block) !~ (ipv4::octet($right, $i) // $block) :: {
            return false
        }
        $i += 1
    }
    return true
}

@unsafe
def ipv4::checksum($address $[number], $length $[number]) -> $[number] :: {
    $sum = 0
    $index = 0
    while $index + 1 < $length :: {
        $sum += mem::u8($address + $index) * 256 + mem::u8($address + $index + 1)
        $index += 2
    }
    if $index < $length :: {
        $sum += mem::u8($address + $index) * 256
    }
    while $sum > 65535 :: {
        $sum = ($sum % 65536) + ($sum // 65536)
    }
    return 65535 - $sum
}

@unsafe
def ipv4::send($destination $[number], $protocol $[number], $payload $[number], $length $[number]) -> $[number] :: {
    if ethernet::init() == false or $length < 0 or $length > 1480 :: {
        return -1
    }
    $destination_mac = 281474976710655
    if $destination !~ 4294967295 :: {
        $next_hop = $destination
        if ipv4::same_subnet($ip_local, $destination) == false :: {
            $next_hop = $ip_gateway
        }
        $destination_mac = arp::resolve($next_hop, 1500)
        if $destination_mac ~ 0 :: {
            return -1
        }
    }
    $packet_address = heap::alloc($length + 20)
    if $packet_address ~ 0 :: {
        return -1
    }
    $packet $[raw::Block] >> raw::map(->address:$packet_address, ->length:$length + 20)
    raw::fill(->block:$packet, ->offset:0, ->length:20, ->value:0)
    raw::store(->block:$packet, ->offset:0, ->type:"u8", ->value:69)
    raw::store(->block:$packet, ->offset:2, ->type:"u16", ->endian:"big", ->value:$length + 20)
    raw::store(->block:$packet, ->offset:4, ->type:"u16", ->endian:"big", ->value:$ip_identification)
    raw::store(->block:$packet, ->offset:6, ->type:"u16", ->endian:"big", ->value:16384)
    raw::store(->block:$packet, ->offset:8, ->type:"u8", ->value:64)
    raw::store(->block:$packet, ->offset:9, ->type:"u8", ->value:$protocol)
    raw::store(->block:$packet, ->offset:12, ->type:"u32", ->endian:"big", ->value:$ip_local)
    raw::store(->block:$packet, ->offset:16, ->type:"u32", ->endian:"big", ->value:$destination)
    $checksum = ipv4::checksum($packet_address, 20)
    raw::store(->block:$packet, ->offset:10, ->type:"u16", ->endian:"big", ->value:$checksum)
    if $length > 0 :: {
        $data $[raw::Block] >> raw::map(->address:$payload, ->length:$length)
        raw::copy(->from:$data, ->from_offset:0, ->to:$packet, ->to_offset:20, ->length:$length)
    }
    $ip_identification = ($ip_identification + 1) % 65536
    $result = ethernet::send($destination_mac, 2048, $packet_address, $length + 20)
    heap::free($packet_address)
    return $result
}

@unsafe
def ipv4::icmp($source $[number], $ttl $[number], $payload $[number], $length $[number]) :: {
    if $length < 8 or $length > 1480 or ipv4::checksum($payload, $length) !~ 0 :: {
        return
    }
    $kind = mem::u8($payload)
    if $kind ~ 0 and mem::u8($payload + 4) ~ 70 and mem::u8($payload + 5) ~ 80 :: {
        $icmp_reply_source = $source
        $icmp_reply_sequence = mem::u8($payload + 6) * 256 + mem::u8($payload + 7)
        $icmp_reply_ttl = $ttl
    } else if $kind ~ 8 :: {
        $reply = heap::alloc($length)
        if $reply ~ 0 :: {
            return
        }
        mem::copy($reply, $payload, $length)
        mem::put8($reply, 0)
        mem::put8($reply + 2, 0)
        mem::put8($reply + 3, 0)
        $sum = ipv4::checksum($reply, $length)
        mem::put8($reply + 2, $sum // 256)
        mem::put8($reply + 3, $sum % 256)
        ipv4::send($source, 1, $reply, $length)
        heap::free($reply)
    }
}

@unsafe
def ipv4::poll() -> $[bool] :: {
    while true :: {
        $frame_length = ethernet::poll()
        if $frame_length <= 0 :: {
            return false
        }
        if ethernet::type() ~ 2054 :: {
            arp::process()
        } else if ethernet::type() ~ 2048 and ethernet::length() >= 20 :: {
            $packet = ethernet::payload()
            $version = mem::u8($packet) // 16
            $header_length = (mem::u8($packet) % 16) * 4
            $total_length = mem::u8($packet + 2) * 256 + mem::u8($packet + 3)
            $fragment = mem::u8($packet + 6) * 256 + mem::u8($packet + 7)
            if $version ~ 4 and $header_length >= 20 and $header_length <= 60 and $total_length >= $header_length and $total_length <= ethernet::length() and mem::u8($packet + 8) > 0 and ($fragment // 32768) % 2 ~ 0 and ($fragment // 8192) % 2 ~ 0 and $fragment % 8192 ~ 0 and ipv4::checksum($packet, $header_length) ~ 0 :: {
                $destination = mem::u8($packet + 16) * 16777216 + mem::u8($packet + 17) * 65536 + mem::u8($packet + 18) * 256 + mem::u8($packet + 19)
                if $destination ~ $ip_local or $destination ~ 4294967295 or $ip_local ~ 0 :: {
                    $ip_rx_source = mem::u8($packet + 12) * 16777216 + mem::u8($packet + 13) * 65536 + mem::u8($packet + 14) * 256 + mem::u8($packet + 15)
                    $ip_rx_destination = $destination
                    $ip_rx_protocol = mem::u8($packet + 9)
                    $ip_rx_payload = $packet + $header_length
                    $ip_rx_length = $total_length - $header_length
                    if $ip_rx_protocol ~ 1 :: {
                        if $destination ~ $ip_local and $ip_local !~ 0 :: {
                            ipv4::icmp($ip_rx_source, mem::u8($packet + 8), $ip_rx_payload, $ip_rx_length)
                        }
                    } else :: {
                        return true
                    }
                }
            }
        }
    }
    return false
}
