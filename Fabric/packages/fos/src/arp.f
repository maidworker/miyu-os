^ Address resolution and request/reply handling for IPv4.

$arp_table = 0
$arp_next = 0

def arp::entry_ip($i $[number]) -> $[number] :: {
    if $arp_table ~ 0 :: {
        return 0
    }
    return mem::u64($arp_table + $i * 16)
}

def arp::entry_mac($i $[number]) -> $[number] :: {
    if $arp_table ~ 0 :: {
        return 0
    }
    return mem::u64($arp_table + $i * 16 + 8)
}

def arp::lookup($address $[number]) -> $[number] :: {
    for $i in 0 to 8 :: {
        if arp::entry_ip($i) ~ $address :: {
            return arp::entry_mac($i)
        }
    }
    return 0
}

def arp::cache($address $[number], $mac $[number]) :: {
    if $arp_table ~ 0 :: {
        $arp_table = mem::new(128)
        if $arp_table ~ 0 :: {
            return
        }
    }
    $slot = -1
    for $i in 0 to 8 :: {
        if arp::entry_ip($i) ~ $address :: {
            $slot = $i
        }
    }
    if $slot < 0 :: {
        $slot = $arp_next
        $arp_next = ($arp_next + 1) % 8
    }
    mem::put64($arp_table + $slot * 16, $address)
    mem::put64($arp_table + $slot * 16 + 8, $mac)
}

@unsafe
def arp::process() -> $[bool] :: {
    if ethernet::type() !~ 2054 or ethernet::length() < 28 :: {
        return false
    }
    $packet = ethernet::payload()
    if mem::u8($packet) ~ 0 and mem::u8($packet + 1) ~ 1 and mem::u8($packet + 2) ~ 8 and mem::u8($packet + 3) ~ 0 and mem::u8($packet + 4) ~ 6 and mem::u8($packet + 5) ~ 4 :: {
        $operation = mem::u8($packet + 6) * 256 + mem::u8($packet + 7)
        $sender_mac = 0
        $factor = 1
        $i = 0
        while $i < 6 :: {
            $sender_mac += mem::u8($packet + 8 + $i) * $factor
            $factor *= 256
            $i += 1
        }
        $sender_ip = mem::u8($packet + 14) * 16777216 + mem::u8($packet + 15) * 65536 + mem::u8($packet + 16) * 256 + mem::u8($packet + 17)
        if $sender_ip !~ 0 :: {
            arp::cache($sender_ip, $sender_mac)
        }
        $target_ip = mem::u8($packet + 24) * 16777216 + mem::u8($packet + 25) * 65536 + mem::u8($packet + 26) * 256 + mem::u8($packet + 27)
        if $operation ~ 1 and $target_ip ~ ipv4::local() :: {
            $reply_address = heap::alloc(28)
            if $reply_address ~ 0 :: {
                return false
            }
            $reply $[raw::Block] >> raw::map(->address:$reply_address, ->length:28)
            raw::store(->block:$reply, ->offset:0, ->type:"u16", ->endian:"big", ->value:1)
            raw::store(->block:$reply, ->offset:2, ->type:"u16", ->endian:"big", ->value:2048)
            raw::store(->block:$reply, ->offset:4, ->type:"u8", ->value:6)
            raw::store(->block:$reply, ->offset:5, ->type:"u8", ->value:4)
            raw::store(->block:$reply, ->offset:6, ->type:"u16", ->endian:"big", ->value:2)
            $i = 0
            $factor = 1
            while $i < 6 :: {
                raw::store(->block:$reply, ->offset:8 + $i, ->type:"u8", ->value:ethernet::mac_byte($i))
                raw::store(->block:$reply, ->offset:18 + $i, ->type:"u8", ->value:($sender_mac // $factor) % 256)
                $factor *= 256
                $i += 1
            }
            raw::store(->block:$reply, ->offset:14, ->type:"u32", ->endian:"big", ->value:ipv4::local())
            raw::store(->block:$reply, ->offset:24, ->type:"u32", ->endian:"big", ->value:$sender_ip)
            ethernet::send($sender_mac, 2054, $reply_address, 28)
            heap::free($reply_address)
            return true
        }
        return $operation ~ 2 and $target_ip ~ ipv4::local()
    }
    return false
}

@unsafe
def arp::resolve($address $[number], $timeout $[number]) -> $[number] :: {
    if $address ~ 0 or ethernet::init() == false :: {
        return 0
    }
    if arp::lookup($address) !~ 0 :: {
        return arp::lookup($address)
    }
    $request_address = heap::alloc(28)
    if $request_address ~ 0 :: {
        return 0
    }
    $request $[raw::Block] >> raw::map(->address:$request_address, ->length:28)
    raw::fill(->block:$request, ->offset:0, ->length:28, ->value:0)
    raw::store(->block:$request, ->offset:0, ->type:"u16", ->endian:"big", ->value:1)
    raw::store(->block:$request, ->offset:2, ->type:"u16", ->endian:"big", ->value:2048)
    raw::store(->block:$request, ->offset:4, ->type:"u8", ->value:6)
    raw::store(->block:$request, ->offset:5, ->type:"u8", ->value:4)
    raw::store(->block:$request, ->offset:6, ->type:"u16", ->endian:"big", ->value:1)
    $i = 0
    while $i < 6 :: {
        raw::store(->block:$request, ->offset:8 + $i, ->type:"u8", ->value:ethernet::mac_byte($i))
        $i += 1
    }
    raw::store(->block:$request, ->offset:14, ->type:"u32", ->endian:"big", ->value:ipv4::local())
    raw::store(->block:$request, ->offset:24, ->type:"u32", ->endian:"big", ->value:$address)
    ethernet::send(281474976710655, 2054, $request_address, 28)
    heap::free($request_address)
    $deadline = os::ms() + $timeout
    while os::ms() < $deadline :: {
        $length = ethernet::poll()
        if $length > 0 and ethernet::type() ~ 2054 :: {
            arp::process()
            if arp::lookup($address) !~ 0 :: {
                return arp::lookup($address)
            }
        } else :: {
            asm::pause()
        }
    }
    return 0
}
