^ DHCP client for IPv4 address, subnet, default gateway and DNS options.

$dhcp_transaction = 1297704241
$dhcp_message_type = 0
$dhcp_offered_ip = 0
$dhcp_server_ip = 0
$dhcp_subnet = 0
$dhcp_router = 0
$dhcp_dns_server = 0

def dhcp::message_type() -> $[number] :: {
    return $dhcp_message_type
}

@unsafe
def dhcp::build($address $[number], $kind $[number], $requested_ip $[number], $server $[number]) :: {
    $packet $[raw::Block] >> raw::map(->address:$address, ->length:300)
    raw::fill(->block:$packet, ->offset:0, ->length:300, ->value:0)
    raw::store(->block:$packet, ->offset:0, ->type:"u8", ->value:1)
    raw::store(->block:$packet, ->offset:1, ->type:"u8", ->value:1)
    raw::store(->block:$packet, ->offset:2, ->type:"u8", ->value:6)
    raw::store(->block:$packet, ->offset:4, ->type:"u32", ->endian:"big", ->value:$dhcp_transaction)
    raw::store(->block:$packet, ->offset:10, ->type:"u16", ->endian:"big", ->value:32768)
    $i = 0
    while $i < 6 :: {
        raw::store(->block:$packet, ->offset:28 + $i, ->type:"u8", ->value:ethernet::mac_byte($i))
        $i += 1
    }
    raw::store(->block:$packet, ->offset:236, ->type:"u32", ->endian:"big", ->value:1669485411)
    raw::store(->block:$packet, ->offset:240, ->type:"u8", ->value:53)
    raw::store(->block:$packet, ->offset:241, ->type:"u8", ->value:1)
    raw::store(->block:$packet, ->offset:242, ->type:"u8", ->value:$kind)
    $offset = 243
    if $kind ~ 1 :: {
        raw::store(->block:$packet, ->offset:$offset, ->type:"u8", ->value:55)
        raw::store(->block:$packet, ->offset:$offset + 1, ->type:"u8", ->value:4)
        raw::store(->block:$packet, ->offset:$offset + 2, ->type:"u8", ->value:1)
        raw::store(->block:$packet, ->offset:$offset + 3, ->type:"u8", ->value:3)
        raw::store(->block:$packet, ->offset:$offset + 4, ->type:"u8", ->value:6)
        raw::store(->block:$packet, ->offset:$offset + 5, ->type:"u8", ->value:51)
        $offset += 6
    } else :: {
        raw::store(->block:$packet, ->offset:$offset, ->type:"u8", ->value:50)
        raw::store(->block:$packet, ->offset:$offset + 1, ->type:"u8", ->value:4)
        raw::store(->block:$packet, ->offset:$offset + 2, ->type:"u32", ->endian:"big", ->value:$requested_ip)
        $offset += 6
        if $server !~ 0 :: {
            raw::store(->block:$packet, ->offset:$offset, ->type:"u8", ->value:54)
            raw::store(->block:$packet, ->offset:$offset + 1, ->type:"u8", ->value:4)
            raw::store(->block:$packet, ->offset:$offset + 2, ->type:"u32", ->endian:"big", ->value:$server)
            $offset += 6
        }
    }
    raw::store(->block:$packet, ->offset:$offset, ->type:"u8", ->value:255)
}

@unsafe
def dhcp::parse($address $[number], $length $[number], $expected_type $[number]) -> $[bool] :: {
    if $length < 240 :: {
        return false
    }
    $packet $[raw::Block] >> raw::map(->address:$address, ->length:$length)
    if raw::load(->block:$packet, ->offset:0, ->type:"u8") !~ 2 or raw::load(->block:$packet, ->offset:4, ->type:"u32", ->endian:"big") !~ $dhcp_transaction or raw::load(->block:$packet, ->offset:236, ->type:"u32", ->endian:"big") !~ 1669485411 :: {
        return false
    }
    $matches = true
    $i = 0
    while $i < 6 :: {
        if raw::load(->block:$packet, ->offset:28 + $i, ->type:"u8") !~ ethernet::mac_byte($i) :: {
            $matches = false
        }
        $i += 1
    }
    if $matches == false :: {
        return false
    }
    $yiaddr = raw::load(->block:$packet, ->offset:16, ->type:"u32", ->endian:"big")
    $kind = 0
    $subnet = 0
    $router = 0
    $dns = 0
    $server = udp::source_ip()
    $offset = 240
    while $offset < $length :: {
        $option = raw::load(->block:$packet, ->offset:$offset, ->type:"u8")
        if $option ~ 255 :: {
            $offset = $length
        } else if $option ~ 0 :: {
            $offset += 1
        } else :: {
            if $offset + 1 >= $length :: {
                return false
            }
            $size = raw::load(->block:$packet, ->offset:$offset + 1, ->type:"u8")
            if $offset + 2 + $size > $length :: {
                return false
            }
            if $option ~ 53 and $size ~ 1 :: {
                $kind = raw::load(->block:$packet, ->offset:$offset + 2, ->type:"u8")
            } else if $option ~ 1 and $size >= 4 :: {
                $subnet = raw::load(->block:$packet, ->offset:$offset + 2, ->type:"u32", ->endian:"big")
            } else if $option ~ 3 and $size >= 4 :: {
                $router = raw::load(->block:$packet, ->offset:$offset + 2, ->type:"u32", ->endian:"big")
            } else if $option ~ 6 and $size >= 4 :: {
                $dns = raw::load(->block:$packet, ->offset:$offset + 2, ->type:"u32", ->endian:"big")
            } else if $option ~ 54 and $size ~ 4 :: {
                $server = raw::load(->block:$packet, ->offset:$offset + 2, ->type:"u32", ->endian:"big")
            }
            $offset += $size + 2
        }
    }
    if $kind !~ $expected_type :: {
        return false
    }
    if $expected_type ~ 2 :: {
        $dhcp_offered_ip = $yiaddr
        $dhcp_server_ip = $server
        $dhcp_subnet = $subnet
        $dhcp_router = $router
        $dhcp_dns_server = $dns
        return $yiaddr !~ 0 and $server !~ 0
    }
    if $yiaddr ~ 0 :: {
        $yiaddr = $dhcp_offered_ip
    }
    if $subnet ~ 0 :: {
        $subnet = $dhcp_subnet
    }
    if $router ~ 0 :: {
        $router = $dhcp_router
    }
    if $dns ~ 0 :: {
        $dns = $dhcp_dns_server
    }
    if $server ~ 0 :: {
        $server = $dhcp_server_ip
    }
    if $yiaddr ~ 0 or $subnet ~ 0 or $router ~ 0 or $dns ~ 0 or $server ~ 0 :: {
        return false
    }
    $dhcp_offered_ip = $yiaddr
    $dhcp_server_ip = $server
    $dhcp_subnet = $subnet
    $dhcp_router = $router
    $dhcp_dns_server = $dns
    return true
}

@unsafe
def dhcp::receive($buffer $[number], $expected_type $[number], $timeout $[number]) -> $[bool] :: {
    $deadline = os::ms() + $timeout
    while os::ms() < $deadline :: {
        $length = udp::receive(68, $buffer, 1500, 100)
        if $length > 0 and udp::source_port() ~ 67 :: {
            if dhcp::parse($buffer, $length, $expected_type) :: {
                return true
            }
        }
    }
    return false
}

@unsafe
def dhcp::init() -> $[bool] :: {
    if ipv4::local() !~ 0 :: {
        return true
    }
    if ethernet::init() == false :: {
        return false
    }
    $buffer = heap::alloc(1500)
    $packet = heap::alloc(300)
    if $buffer ~ 0 or $packet ~ 0 :: {
        if $buffer !~ 0 :: {
            heap::free($buffer)
        }
        if $packet !~ 0 :: {
            heap::free($packet)
        }
        return false
    }
    ipv4::configure(0, 0, 0, 0)
    dhcp::build($packet, 1, 0, 0)
    if udp::send_to(4294967295, 68, 67, $packet, 300) < 0 or dhcp::receive($buffer, 2, 3000) == false :: {
        heap::free($packet)
        heap::free($buffer)
        return false
    }
    $offered = $dhcp_offered_ip
    $server = $dhcp_server_ip
    dhcp::build($packet, 3, $offered, $server)
    $accepted = false
    $attempt = 0
    while $attempt < 2 and $accepted == false :: {
        if udp::send_to(4294967295, 68, 67, $packet, 300) >= 0 :: {
            $accepted = dhcp::receive($buffer, 5, 3000)
        }
        $attempt += 1
    }
    heap::free($packet)
    heap::free($buffer)
    if $accepted == false :: {
        return false
    }
    ipv4::configure($dhcp_offered_ip, $dhcp_subnet, $dhcp_router, $dhcp_dns_server)
    return true
}
