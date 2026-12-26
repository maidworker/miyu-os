^ Ethernet framing for the FOS virtio-net device.

$eth_ready = false
$eth_rx_buffer = 0
$eth_tx_buffer = 0
$eth_rx_length = 0

def ethernet::init() -> $[bool] :: {
    if $eth_ready :: {
        return true
    }
    if net::init() == false :: {
        return false
    }
    $eth_rx_buffer = heap::alloc(2048)
    $eth_tx_buffer = heap::alloc(1514)
    if $eth_rx_buffer ~ 0 or $eth_tx_buffer ~ 0 :: {
        if $eth_rx_buffer !~ 0 :: {
            heap::free($eth_rx_buffer)
        }
        if $eth_tx_buffer !~ 0 :: {
            heap::free($eth_tx_buffer)
        }
        $eth_rx_buffer = 0
        $eth_tx_buffer = 0
        return false
    }
    $eth_ready = true
    return true
}

def ethernet::mac_byte($index $[number]) -> $[number] :: {
    if $index < 0 or $index >= 6 :: {
        return 0
    }
    $divisor = 1
    $i = 0
    while $i < $index :: {
        $divisor *= 256
        $i += 1
    }
    return (net::mac() // $divisor) % 256
}

def ethernet::mac() -> $[number] :: {
    return net::mac()
}

def ethernet::type() -> $[number] :: {
    return mem::u8($eth_rx_buffer + 12) * 256 + mem::u8($eth_rx_buffer + 13)
}

def ethernet::payload() -> $[number] :: {
    return $eth_rx_buffer + 14
}

def ethernet::length() -> $[number] :: {
    return $eth_rx_length - 14
}

@unsafe
def ethernet::send($destination $[number], $kind $[number], $payload $[number], $length $[number]) -> $[number] :: {
    if $eth_ready == false or $length < 0 or $length > 1500 :: {
        return -1
    }
    $frame $[raw::Block] >> raw::map(->address:$eth_tx_buffer, ->length:$length + 14)
    $i = 0
    $divisor = 1
    while $i < 6 :: {
        raw::store(->block:$frame, ->offset:$i, ->type:"u8", ->value:($destination // $divisor) % 256)
        raw::store(->block:$frame, ->offset:$i + 6, ->type:"u8", ->value:ethernet::mac_byte($i))
        $divisor *= 256
        $i += 1
    }
    raw::store(->block:$frame, ->offset:12, ->type:"u16", ->endian:"big", ->value:$kind)
    if $length > 0 :: {
        $source $[raw::Block] >> raw::map(->address:$payload, ->length:$length)
        raw::copy(->from:$source, ->from_offset:0, ->to:$frame, ->to_offset:14, ->length:$length)
    }
    return net::send($frame, 0, $length + 14)
}

@unsafe
def ethernet::poll() -> $[number] :: {
    if ethernet::init() == false :: {
        return -1
    }
    $buffer $[raw::Block] >> raw::map(->address:$eth_rx_buffer, ->length:2048)
    $eth_rx_length = net::receive($buffer, 0, 2048)
    if $eth_rx_length < 14 :: {
        return 0
    }
    return $eth_rx_length
}
