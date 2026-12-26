^ Single-connection, IPv4 TCP client for FOS's synchronous networking APIs.

$tcp_state = 0
$tcp_local_port = 0
$tcp_remote_port = 0
$tcp_remote_ip = 0
$tcp_next_sequence = 0
$tcp_next_ack = 0
$tcp_last_ack = 0
$tcp_rx_buffer = 0
$tcp_rx_length = 0
$tcp_peer_closed = false

def tcp::connected() -> $[bool] :: {
    return $tcp_state ~ 2
}

@unsafe
def tcp::checksum($source $[number], $destination $[number], $segment $[number], $length $[number]) -> $[number] :: {
    $sum = ipv4::octet($source, 0) * 256 + ipv4::octet($source, 1)
    $sum += ipv4::octet($source, 2) * 256 + ipv4::octet($source, 3)
    $sum += ipv4::octet($destination, 0) * 256 + ipv4::octet($destination, 1)
    $sum += ipv4::octet($destination, 2) * 256 + ipv4::octet($destination, 3)
    $sum += 6 + $length
    $index = 0
    while $index + 1 < $length :: {
        $sum += mem::u8($segment + $index) * 256 + mem::u8($segment + $index + 1)
        $index += 2
    }
    if $index < $length :: {
        $sum += mem::u8($segment + $index) * 256
    }
    while $sum > 65535 :: {
        $sum = ($sum % 65536) + ($sum // 65536)
    }
    return 65535 - $sum
}

@unsafe
def tcp::send_segment($flags $[number], $payload $[number], $length $[number]) -> $[bool] :: {
    if $length < 0 or $length > 1200 :: {
        return false
    }
    $segment_length = 20 + $length
    $segment_address = heap::alloc($segment_length)
    if $segment_address ~ 0 :: {
        return false
    }
    $segment $[raw::Block] >> raw::map(->address:$segment_address, ->length:$segment_length)
    raw::fill(->block:$segment, ->offset:0, ->length:$segment_length, ->value:0)
    raw::store(->block:$segment, ->offset:0, ->type:"u16", ->endian:"big", ->value:$tcp_local_port)
    raw::store(->block:$segment, ->offset:2, ->type:"u16", ->endian:"big", ->value:$tcp_remote_port)
    raw::store(->block:$segment, ->offset:4, ->type:"u32", ->endian:"big", ->value:$tcp_next_sequence)
    raw::store(->block:$segment, ->offset:8, ->type:"u32", ->endian:"big", ->value:$tcp_next_ack)
    raw::store(->block:$segment, ->offset:12, ->type:"u8", ->value:80)
    raw::store(->block:$segment, ->offset:13, ->type:"u8", ->value:$flags)
    raw::store(->block:$segment, ->offset:14, ->type:"u16", ->endian:"big", ->value:32768 - $tcp_rx_length)
    if $length > 0 :: {
        $data $[raw::Block] >> raw::map(->address:$payload, ->length:$length)
        raw::copy(->from:$data, ->from_offset:0, ->to:$segment, ->to_offset:20, ->length:$length)
    }
    $checksum = tcp::checksum(ipv4::local(), $tcp_remote_ip, $segment_address, $segment_length)
    raw::store(->block:$segment, ->offset:16, ->type:"u16", ->endian:"big", ->value:$checksum)
    $sent = ipv4::send($tcp_remote_ip, 6, $segment_address, $segment_length)
    heap::free($segment_address)
    if $sent < 0 :: {
        return false
    }
    if $length > 0 or $flags % 2 ~ 1 or ($flags // 2) % 2 ~ 1 :: {
        $tcp_next_sequence = ($tcp_next_sequence + $length + $flags % 2 + ($flags // 2) % 2) % 4294967296
    }
    return true
}

@unsafe
def tcp::process() -> $[bool] :: {
    if ipv4::poll() == false or $ip_rx_protocol !~ 6 or $ip_rx_length < 20 :: {
        return false
    }
    $segment = $ip_rx_payload
    $source_port = mem::u8($segment) * 256 + mem::u8($segment + 1)
    $destination_port = mem::u8($segment + 2) * 256 + mem::u8($segment + 3)
    if $ip_rx_source !~ $tcp_remote_ip or $source_port !~ $tcp_remote_port or $destination_port !~ $tcp_local_port :: {
        return false
    }
    $header_length = (mem::u8($segment + 12) // 16) * 4
    if $header_length < 20 or $header_length > $ip_rx_length or tcp::checksum($ip_rx_source, $ip_rx_destination, $segment, $ip_rx_length) !~ 0 :: {
        return false
    }
    $sequence = mem::u8($segment + 4) * 16777216 + mem::u8($segment + 5) * 65536 + mem::u8($segment + 6) * 256 + mem::u8($segment + 7)
    $acknowledgment = mem::u8($segment + 8) * 16777216 + mem::u8($segment + 9) * 65536 + mem::u8($segment + 10) * 256 + mem::u8($segment + 11)
    $flags = mem::u8($segment + 13)
    $syn = ($flags // 2) % 2
    $ack = ($flags // 16) % 2
    $fin = $flags % 2
    $rst = ($flags // 4) % 2
    $data_length = $ip_rx_length - $header_length
    if $rst ~ 1 :: {
        $tcp_state = 0
        $tcp_peer_closed = true
        return true
    }
    if $tcp_state ~ 1 and $syn ~ 1 and $ack ~ 1 and $acknowledgment ~ $tcp_next_sequence :: {
        $tcp_next_ack = ($sequence + 1) % 4294967296
        $tcp_last_ack = $acknowledgment
        $tcp_state = 2
        tcp::send_segment(16, 0, 0)
        return true
    }
    if $tcp_state !~ 2 and $tcp_state !~ 3 :: {
        return false
    }
    if $ack ~ 1 :: {
        $tcp_last_ack = $acknowledgment
    }
    if $sequence ~ $tcp_next_ack :: {
        $accepted = 32768 - $tcp_rx_length
        if $accepted > $data_length :: {
            $accepted = $data_length
        }
        if $accepted > 0 :: {
            mem::copy($tcp_rx_buffer + $tcp_rx_length, $segment + $header_length, $accepted)
            $tcp_rx_length += $accepted
            $tcp_next_ack = ($tcp_next_ack + $accepted) % 4294967296
        }
        if $fin ~ 1 and $accepted ~ $data_length and $tcp_state ~ 2 :: {
            $tcp_next_ack = ($tcp_next_ack + 1) % 4294967296
            $tcp_peer_closed = true
            $tcp_state = 3
        }
        if $data_length > 0 or $fin ~ 1 :: {
            tcp::send_segment(16, 0, 0)
        }
    } else if $data_length > 0 or $fin ~ 1 :: {
        tcp::send_segment(16, 0, 0)
    }
    return true
}

@unsafe
def tcp::connect($address $[number], $port $[number], $timeout $[number]) -> $[bool] :: {
    if dhcp::init() == false or $port < 1 or $port > 65535 or $tcp_state ~ 2 :: {
        return false
    }
    $tcp_remote_ip = $address
    $tcp_remote_port = $port
    $tcp_local_port = 49152 + os::ms() % 16384
    $tcp_next_sequence = os::ms() % 4294967296
    $tcp_next_ack = 0
    $tcp_last_ack = $tcp_next_sequence
    $tcp_rx_length = 0
    $tcp_peer_closed = false
    if $tcp_rx_buffer ~ 0 :: {
        $tcp_rx_buffer = heap::alloc(32768)
        if $tcp_rx_buffer ~ 0 :: {
            return false
        }
    }
    $tcp_state = 1
    $initial = $tcp_next_sequence
    if tcp::send_segment(2, 0, 0) == false :: {
        $tcp_state = 0
        return false
    }
    $deadline = os::ms() + $timeout
    $retry = os::ms() + 1000
    while os::ms() < $deadline and $tcp_state ~ 1 :: {
        if os::ms() >= $retry :: {
            $tcp_next_sequence = $initial
            tcp::send_segment(2, 0, 0)
            $retry = os::ms() + 1000
        }
        tcp::process()
        if $tcp_state ~ 1 :: {
            asm::pause()
        }
    }
    if $tcp_state !~ 2 :: {
        $tcp_state = 0
        return false
    }
    return true
}

@unsafe
def tcp::write($data $[number], $length $[number], $timeout $[number]) -> $[number] :: {
    if $tcp_state !~ 2 or $length < 0 or $length > 1200 :: {
        return -1
    }
    $initial = $tcp_next_sequence
    $target_ack = ($tcp_next_sequence + $length) % 4294967296
    if tcp::send_segment(24, $data, $length) == false :: {
        return -1
    }
    $deadline = os::ms() + $timeout
    $retry = os::ms() + 1000
    while os::ms() < $deadline and $tcp_last_ack !~ $target_ack :: {
        if os::ms() >= $retry :: {
            $tcp_next_sequence = $initial
            tcp::send_segment(24, $data, $length)
            $retry = os::ms() + 1000
        }
        tcp::process()
        if $tcp_state ~ 0 :: {
            return -1
        }
        if $tcp_last_ack !~ $target_ack :: {
            asm::pause()
        }
    }
    if $tcp_last_ack !~ $target_ack :: {
        return -1
    }
    return $length
}

@unsafe
def tcp::take($output $[number], $capacity $[number]) -> $[number] :: {
    $length = $tcp_rx_length
    if $length > $capacity :: {
        $length = $capacity
    }
    $was = $tcp_rx_length
    mem::copy($output, $tcp_rx_buffer, $length)
    $rest = $tcp_rx_length - $length
    $i = 0
    while $i < $rest :: {
        mem::put8($tcp_rx_buffer + $i, mem::u8($tcp_rx_buffer + $length + $i))
        $i += 1
    }
    $tcp_rx_length = $rest
    if $was > 16384 and $rest <= 16384 and $tcp_state ~ 2 :: {
        tcp::send_segment(16, 0, 0)
    }
    return $length
}

@unsafe
def tcp::read($output $[number], $capacity $[number], $timeout $[number]) -> $[number] :: {
    if ($tcp_state !~ 2 and $tcp_state !~ 3) or $capacity < 1 :: {
        return -1
    }
    $deadline = os::ms() + $timeout
    while true :: {
        if $tcp_rx_length > 0 :: {
            return tcp::take($output, $capacity)
        }
        if $tcp_peer_closed :: {
            return -1
        }
        if os::ms() >= $deadline :: {
            return 0
        }
        tcp::process()
        if $tcp_rx_length ~ 0 :: {
            asm::pause()
        }
    }
    return 0
}

@unsafe
def tcp::close() :: {
    if $tcp_state ~ 2 or $tcp_state ~ 3 :: {
        tcp::send_segment(17, 0, 0)
    }
    $tcp_state = 0
    $tcp_peer_closed = true
}
