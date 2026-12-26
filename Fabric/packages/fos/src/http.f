^ Synchronous HTTP/1.0 fetch over Fabric DNS, IPv4 and TCP.

$http_error = 0
$http_complete = false

@unsafe
def http::append($destination $[number], $offset $[number], $capacity $[number], $source $[number]) -> $[number] :: {
    $index = 0
    while mem::u8($source + $index) !~ 0 and $offset + $index + 1 < $capacity :: {
        mem::put8($destination + $offset + $index, mem::u8($source + $index))
        $index += 1
    }
    if mem::u8($source + $index) !~ 0 :: {
        return -1
    }
    mem::put8($destination + $offset + $index, 0)
    return $offset + $index
}

@unsafe
def http::parse_ipv4($host $[number]) -> $[number] :: {
    $address = 0
    $index = 0
    $octet = 0
    $digits = 0
    $parts = 0
    while mem::u8($host + $index) !~ 0 :: {
        $character = mem::u8($host + $index)
        if $character >= 48 and $character <= 57 :: {
            $octet = $octet * 10 + $character - 48
            $digits += 1
            if $octet > 255 or $digits > 3 :: {
                return 0
            }
        } else if ($character ~ 46 or $character ~ 0) and $digits > 0 :: {
            $address = $address * 256 + $octet
            $parts += 1
            $octet = 0
            $digits = 0
        } else :: {
            return 0
        }
        $index += 1
    }
    if $digits > 0 :: {
        $address = $address * 256 + $octet
        $parts += 1
    }
    if $parts ~ 4 :: {
        return $address
    }
    return 0
}

@unsafe
def http::body_offset($response $[number], $length $[number]) -> $[number] :: {
    $index = 0
    while $index + 3 < $length :: {
        if mem::u8($response + $index) ~ 13 and mem::u8($response + $index + 1) ~ 10 and mem::u8($response + $index + 2) ~ 13 and mem::u8($response + $index + 3) ~ 10 :: {
            return $index + 4
        }
        $index += 1
    }
    return -1
}

@unsafe
def http::get($host $[number], $path $[number], $port $[number], $output $[number], $capacity $[number]) -> $[number] :: {
    $http_error = 3
    $http_complete = false
    if $port < 1 or $port > 65535 or $capacity < 2 :: {
        return -1
    }
    $address = net::lookup($host)
    if $address ~ 0 :: {
        $http_error = 1
        return -1
    }
    if tcp::connect($address, $port, 5000) == false :: {
        $http_error = 2
        return -1
    }
    $request = heap::alloc(1200)
    if $request ~ 0 :: {
        tcp::close()
        return -1
    }
    mem::fill($request, 0, 1200)
    $offset = http::append($request, 0, 1200, cs::z(raw::static(->text:"GET \u{0}")))
    if $offset >= 0 :: {
        $offset = http::append($request, $offset, 1200, $path)
    }
    if $offset >= 0 :: {
        $offset = http::append($request, $offset, 1200, cs::z(raw::static(->text:" HTTP/1.0\r\nHost: \u{0}")))
    }
    if $offset >= 0 :: {
        $offset = http::append($request, $offset, 1200, $host)
    }
    if $offset >= 0 and $port !~ 80 :: {
        $port_text = heap::alloc(8)
        if $port_text ~ 0 :: {
            $offset = -1
        } else :: {
            $port_address $[raw::Block] >> raw::map(->address:$port_text, ->length:8)
            $digit_count = 0
            $value = $port
            while $value > 0 :: {
                raw::store(->block:$port_address, ->offset:$digit_count, ->type:"u8", ->value:48 + $value % 10)
                $value = $value // 10
                $digit_count += 1
            }
            $i = 0
            while $i < $digit_count // 2 :: {
                $left = mem::u8($port_text + $i)
                $right = mem::u8($port_text + $digit_count - 1 - $i)
                mem::put8($port_text + $i, $right)
                mem::put8($port_text + $digit_count - 1 - $i, $left)
                $i += 1
            }
            mem::put8($port_text + $digit_count, 0)
            $offset = http::append($request, $offset, 1200, cs::z(raw::static(->text:":\u{0}")))
            if $offset >= 0 :: {
                $offset = http::append($request, $offset, 1200, $port_text)
            }
            heap::free($port_text)
        }
    }
    if $offset >= 0 :: {
        $offset = http::append($request, $offset, 1200, cs::z(raw::static(->text:"\r\nConnection: close\r\nUser-Agent: FOS-Fabric/0.7\r\n\r\n\u{0}")))
    }
    if $offset < 0 or tcp::write($request, $offset, 5000) !~ $offset :: {
        heap::free($request)
        tcp::close()
        return -1
    }
    heap::free($request)
    $received = 0
    $keep_reading = true
    while $received + 1 < $capacity and $keep_reading :: {
        $count = tcp::read($output + $received, $capacity - $received - 1, 4000)
        if $count < 0 :: {
            $http_complete = true
        }
        if $count < 0 or $count ~ 0 :: {
            $keep_reading = false
        } else :: {
            $received += $count
        }
    }
    mem::put8($output + $received, 0)
    tcp::close()
    $http_error = 0
    return $received
}
