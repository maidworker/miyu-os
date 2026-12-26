^ UDP packet construction, checksum validation and bounded polling receive.

$udp_rx_source_ip = 0
$udp_rx_source_port = 0

def udp::source_ip() -> $[number] :: {
    return $udp_rx_source_ip
}

def udp::source_port() -> $[number] :: {
    return $udp_rx_source_port
}

@unsafe
def udp::checksum($source $[number], $destination $[number], $packet $[number], $length $[number]) -> $[number] :: {
    $sum = ipv4::octet($source, 0) * 256 + ipv4::octet($source, 1)
    $sum += ipv4::octet($source, 2) * 256 + ipv4::octet($source, 3)
    $sum += ipv4::octet($destination, 0) * 256 + ipv4::octet($destination, 1)
    $sum += ipv4::octet($destination, 2) * 256 + ipv4::octet($destination, 3)
    $sum += 17 + $length
    $index = 0
    while $index + 1 < $length :: {
        $sum += mem::u8($packet + $index) * 256 + mem::u8($packet + $index + 1)
        $index += 2
    }
    if $index < $length :: {
        $sum += mem::u8($packet + $index) * 256
    }
    while $sum > 65535 :: {
        $sum = ($sum % 65536) + ($sum // 65536)
    }
    return 65535 - $sum
}

@unsafe
def udp::send_to($destination $[number], $source_port $[number], $destination_port $[number], $payload $[number], $length $[number]) -> $[number] :: {
    if $source_port < 1 or $source_port > 65535 or $destination_port < 1 or $destination_port > 65535 or $length < 0 or $length > 1472 :: {
        return -1
    }
    $packet_length = $length + 8
    $packet_address = heap::alloc($packet_length)
    if $packet_address ~ 0 :: {
        return -1
    }
    $packet $[raw::Block] >> raw::map(->address:$packet_address, ->length:$packet_length)
    raw::store(->block:$packet, ->offset:0, ->type:"u16", ->endian:"big", ->value:$source_port)
    raw::store(->block:$packet, ->offset:2, ->type:"u16", ->endian:"big", ->value:$destination_port)
    raw::store(->block:$packet, ->offset:4, ->type:"u16", ->endian:"big", ->value:$packet_length)
    raw::store(->block:$packet, ->offset:6, ->type:"u16", ->endian:"big", ->value:0)
    if $length > 0 :: {
        $data $[raw::Block] >> raw::map(->address:$payload, ->length:$length)
        raw::copy(->from:$data, ->from_offset:0, ->to:$packet, ->to_offset:8, ->length:$length)
    }
    $checksum = udp::checksum(ipv4::local(), $destination, $packet_address, $packet_length)
    if $checksum ~ 0 :: {
        $checksum = 65535
    }
    raw::store(->block:$packet, ->offset:6, ->type:"u16", ->endian:"big", ->value:$checksum)
    $sent = ipv4::send($destination, 17, $packet_address, $packet_length)
    heap::free($packet_address)
    return $sent
}

@unsafe
def udp::receive($destination_port $[number], $output $[number], $capacity $[number], $timeout $[number]) -> $[number] :: {
    if $destination_port < 1 or $destination_port > 65535 or $capacity < 0 :: {
        return -1
    }
    $deadline = os::ms() + $timeout
    while os::ms() < $deadline :: {
        if ipv4::poll() :: {
            if $ip_rx_protocol ~ 17 and $ip_rx_length >= 8 :: {
                $packet = $ip_rx_payload
                $source_port = mem::u8($packet) * 256 + mem::u8($packet + 1)
                $target_port = mem::u8($packet + 2) * 256 + mem::u8($packet + 3)
                $length = mem::u8($packet + 4) * 256 + mem::u8($packet + 5)
                $checksum = mem::u8($packet + 6) * 256 + mem::u8($packet + 7)
                if $target_port ~ $destination_port and $length >= 8 and $length <= $ip_rx_length and ($checksum ~ 0 or udp::checksum($ip_rx_source, $ip_rx_destination, $packet, $length) ~ 0) :: {
                    $payload_length = $length - 8
                    if $payload_length > $capacity :: {
                        return -1
                    }
                    if $payload_length > 0 :: {
                        mem::copy($output, $packet + 8, $payload_length)
                    }
                    $udp_rx_source_ip = $ip_rx_source
                    $udp_rx_source_port = $source_port
                    return $payload_length
                }
            }
        } else :: {
            asm::pause()
        }
    }
    return 0
}
