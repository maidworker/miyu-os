^ DNS A-record resolver over the configured IPv4 DNS server.

$dns_identifier = 19801
$dns_answered = false

@unsafe
def dns::skip_name($packet $[number], $length $[number], $offset $[number]) -> $[number] :: {
    while $offset < $length :: {
        $size = mem::u8($packet + $offset)
        if $size ~ 0 :: {
            return $offset + 1
        }
        if $size >= 192 :: {
            if $offset + 1 >= $length :: {
                return -1
            }
            return $offset + 2
        }
        if $size > 63 or $offset + $size + 1 >= $length :: {
            return -1
        }
        $offset += $size + 1
    }
    return -1
}

@unsafe
def dns::build_query($packet_address $[number], $name $[number]) -> $[number] :: {
    $packet $[raw::Block] >> raw::map(->address:$packet_address, ->length:512)
    raw::fill(->block:$packet, ->offset:0, ->length:512, ->value:0)
    raw::store(->block:$packet, ->offset:0, ->type:"u16", ->endian:"big", ->value:$dns_identifier)
    raw::store(->block:$packet, ->offset:2, ->type:"u16", ->endian:"big", ->value:256)
    raw::store(->block:$packet, ->offset:4, ->type:"u16", ->endian:"big", ->value:1)
    $offset = 12
    $index = 0
    $label_start = $offset
    $label_length = 0
    while mem::u8($name + $index) !~ 0 :: {
        $character = mem::u8($name + $index)
        if $character ~ 46 :: {
            if $label_length ~ 0 or $label_length > 63 :: {
                return -1
            }
            raw::store(->block:$packet, ->offset:$label_start, ->type:"u8", ->value:$label_length)
            $offset = $label_start + $label_length + 1
            $label_start = $offset
            $label_length = 0
        } else :: {
            if $label_length >= 63 or $offset >= 480 :: {
                return -1
            }
            raw::store(->block:$packet, ->offset:$label_start + $label_length + 1, ->type:"u8", ->value:$character)
            $label_length += 1
        }
        $index += 1
    }
    if $label_length ~ 0 or $offset + $label_length + 5 > 512 :: {
        return -1
    }
    raw::store(->block:$packet, ->offset:$label_start, ->type:"u8", ->value:$label_length)
    $offset = $label_start + $label_length + 1
    raw::store(->block:$packet, ->offset:$offset, ->type:"u8", ->value:0)
    raw::store(->block:$packet, ->offset:$offset + 1, ->type:"u16", ->endian:"big", ->value:1)
    raw::store(->block:$packet, ->offset:$offset + 3, ->type:"u16", ->endian:"big", ->value:1)
    return $offset + 5
}

@unsafe
def dns::query($name $[number], $timeout $[number]) -> $[number] :: {
    if dhcp::init() == false or ipv4::dns() ~ 0 :: {
        return 0
    }
    $query = heap::alloc(512)
    $response = heap::alloc(512)
    if $query ~ 0 or $response ~ 0 :: {
        if $query !~ 0 :: {
            heap::free($query)
        }
        if $response !~ 0 :: {
            heap::free($response)
        }
        return 0
    }
    $query_length = dns::build_query($query, $name)
    if $query_length < 0 :: {
        heap::free($query)
        heap::free($response)
        return 0
    }
    $dns_identifier = ($dns_identifier + 1) % 65536
    mem::put8($query, $dns_identifier // 256)
    mem::put8($query + 1, $dns_identifier % 256)
    if udp::send_to(ipv4::dns(), 53000, 53, $query, $query_length) < 0 :: {
        heap::free($query)
        heap::free($response)
        return 0
    }
    $answer = 0
    $length = udp::receive(53000, $response, 512, $timeout)
    if $length >= 12 and udp::source_port() ~ 53 and udp::source_ip() ~ ipv4::dns() :: {
        $dns_answered = true
        $packet $[raw::Block] >> raw::map(->address:$response, ->length:$length)
        $flags = raw::load(->block:$packet, ->offset:2, ->type:"u16", ->endian:"big")
        $questions = raw::load(->block:$packet, ->offset:4, ->type:"u16", ->endian:"big")
        $answers = raw::load(->block:$packet, ->offset:6, ->type:"u16", ->endian:"big")
        if raw::load(->block:$packet, ->offset:0, ->type:"u16", ->endian:"big") ~ $dns_identifier and ($flags // 32768) % 2 ~ 1 and $flags % 16 ~ 0 and $questions ~ 1 and $answers > 0 :: {
            $offset = dns::skip_name($response, $length, 12)
            if $offset >= 0 and $offset + 4 <= $length :: {
                $offset += 4
                $record = 0
                while $record < $answers and $offset >= 0 and $offset + 10 <= $length :: {
                    $offset = dns::skip_name($response, $length, $offset)
                    if $offset < 0 or $offset + 10 > $length :: {
                        $offset = -1
                    } else :: {
                        $kind = raw::load(->block:$packet, ->offset:$offset, ->type:"u16", ->endian:"big")
                        $class = raw::load(->block:$packet, ->offset:$offset + 2, ->type:"u16", ->endian:"big")
                        $data_length = raw::load(->block:$packet, ->offset:$offset + 8, ->type:"u16", ->endian:"big")
                        $offset += 10
                        if $offset + $data_length > $length :: {
                            $offset = -1
                        } else :: {
                            if $kind ~ 1 and $class ~ 1 and $data_length ~ 4 :: {
                                $answer = mem::u8($response + $offset) * 16777216 + mem::u8($response + $offset + 1) * 65536 + mem::u8($response + $offset + 2) * 256 + mem::u8($response + $offset + 3)
                                $record = $answers
                            } else :: {
                                $offset += $data_length
                            }
                        }
                    }
                    $record += 1
                }
            }
        }
    }
    heap::free($query)
    heap::free($response)
    return $answer
}

@unsafe
def dns::resolve($name $[number], $timeout $[number]) -> $[number] :: {
    $dns_answered = false
    for $attempt in 0 to 3 :: {
        if $dns_answered == false :: {
            $answer = dns::query($name, $timeout // 3)
            if $answer !~ 0 :: {
                return $answer
            }
        }
    }
    return 0
}
