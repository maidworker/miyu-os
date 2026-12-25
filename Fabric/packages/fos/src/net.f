^ Bare-metal PCI and legacy virtio-net transport. This module moves raw Ethernet
^ frames; protocol layers such as ARP, IPv4, UDP and TCP belong above this API.

$net_ready = false
$net_attempted = false
$net_name = "no network device"
$net_port = 0
$net_rx_size = 0
$net_tx_size = 0
$net_rx_last = 0
$net_tx_last = 0
$net_tx_completed = 0
$net_rx_memory = 0
$net_tx_memory = 0
$net_rx_queue_base = 0
$net_tx_queue_base = 0
$net_rx_buffers = 0
$net_tx_buffers = 0
$net_mac = 0

@unsafe
def net::config_address($bus $[number], $device $[number], $function $[number], $offset $[number]) -> $[number] :: {
    return 2147483648 + $bus * 65536 + $device * 2048 + $function * 256 + $offset - $offset % 4
}

@unsafe
def net::config_read($bus $[number], $device $[number], $function $[number], $offset $[number]) -> $[number] :: {
    asm::outl(->port:3320, ->value:net::config_address($bus, $device, $function, $offset))
    return asm::inl(->port:3324)
}

@unsafe
def net::setup_queue($queue $[number], $size $[number]) -> $[number] :: {
    asm::outw(->port:$net_port + 14, ->value:$queue)
    $actual = asm::inw(->port:$net_port + 12)
    if $actual < 8 :: {
        return 0
    }
    if $actual > $size :: {
        return 0
    }
    return $actual
}

@unsafe
def net::init() -> $[bool] :: {
    if $net_attempted :: {
        return $net_ready
    }
    $net_attempted = true
    $found = false
    $bus = 0
    while $bus < 256 and $found == false :: {
        $device = 0
        while $device < 32 and $found == false :: {
            $function = 0
            while $function < 8 and $found == false :: {
                $id = net::config_read($bus, $device, $function, 0)
                $vendor = $id % 65536
                $device_id = $id // 65536
                $class = net::config_read($bus, $device, $function, 8)
                $class_id = $class // 16777216
                $subclass = ($class // 65536) % 256
                if $vendor ~ 6900 and $device_id ~ 4096 and $class_id ~ 2 and $subclass ~ 0 :: {
                    $found = true
                    $net_name = "virtio-net"
                    $bar = net::config_read($bus, $device, $function, 16)
                    if $bar % 2 ~ 1 :: {
                        $net_port = ($bar % 65536) - ($bar % 65536) % 4
                    }
                    $command = net::config_read($bus, $device, $function, 4)
                    $command_word = $command % 65536
                    if $command_word % 2 ~ 0 :: {
                        $command_word += 1
                    }
                    if ($command_word // 4) % 2 ~ 0 :: {
                        $command_word += 4
                    }
                    asm::outl(->port:3320, ->value:net::config_address($bus, $device, $function, 4))
                    asm::outw(->port:3324, ->value:$command_word)
                } else :: {
                    if $function ~ 0 :: {
                        $header = net::config_read($bus, $device, $function, 12)
                        if ($header // 16777216) % 128 ~ 0 :: {
                            $function = 8
                        }
                    }
                }
                $function += 1
            }
            $device += 1
        }
        $bus += 1
    }
    if $found == false or $net_port ~ 0 :: {
        $net_name = "no legacy virtio-net device"
        return false
    }

    asm::outb(->port:$net_port + 18, ->value:0)
    asm::outb(->port:$net_port + 18, ->value:1)
    asm::outb(->port:$net_port + 18, ->value:3)
    $host_features = asm::inl(->port:$net_port)
    $mac_feature = ($host_features // 32) % 2
    if $mac_feature ~ 0 :: {
        $net_name = "virtio-net without MAC feature"
        asm::outb(->port:$net_port + 18, ->value:128)
        return false
    }
    asm::outl(->port:$net_port + 4, ->value:32)

    $net_rx_size = net::setup_queue(0, 256)
    if $net_rx_size ~ 0 :: {
        $net_name = "virtio-net RX queue unavailable"
        asm::outb(->port:$net_port + 18, ->value:128)
        return false
    }
    $net_tx_size = net::setup_queue(1, 256)
    if $net_tx_size ~ 0 :: {
        $net_name = "virtio-net TX queue unavailable"
        asm::outb(->port:$net_port + 18, ->value:128)
        return false
    }

    $rx_bytes = $net_rx_size * 2048
    $tx_bytes = $net_tx_size * 2048
    $net_rx_queue_base = heap::alloc(16383)
    $net_tx_queue_base = heap::alloc(16383)
    $net_rx_buffers = heap::alloc($rx_bytes)
    $net_tx_buffers = heap::alloc($tx_bytes)
    if $net_rx_queue_base ~ 0 or $net_tx_queue_base ~ 0 or $net_rx_buffers ~ 0 or $net_tx_buffers ~ 0 :: {
        if $net_rx_queue_base !~ 0 :: {
            heap::free($net_rx_queue_base)
        }
        if $net_tx_queue_base !~ 0 :: {
            heap::free($net_tx_queue_base)
        }
        if $net_rx_buffers !~ 0 :: {
            heap::free($net_rx_buffers)
        }
        if $net_tx_buffers !~ 0 :: {
            heap::free($net_tx_buffers)
        }
        $net_name = "virtio-net DMA allocation failed"
        asm::outb(->port:$net_port + 18, ->value:128)
        return false
    }
    $net_rx_memory = $net_rx_queue_base + (4096 - $net_rx_queue_base % 4096) % 4096
    $net_tx_memory = $net_tx_queue_base + (4096 - $net_tx_queue_base % 4096) % 4096
    $rx_memory $[raw::Block] >> raw::map(->address:$net_rx_memory, ->length:12288)
    $tx_memory $[raw::Block] >> raw::map(->address:$net_tx_memory, ->length:12288)
    raw::fill(->block:$rx_memory, ->offset:0, ->length:12288, ->value:0)
    raw::fill(->block:$tx_memory, ->offset:0, ->length:12288, ->value:0)
    $net_mac = $net_port + 20
    $i = 0
    $mac = 0
    $factor = 1
    while $i < 6 :: {
        $mac += asm::inb(->port:$net_mac + $i) * $factor
        $factor *= 256
        $i += 1
    }
    $net_mac = $mac

    $rx_desc $[raw::Block] >> raw::map(->address:$net_rx_memory, ->length:4096)
    $rx_avail $[raw::Block] >> raw::map(->address:$net_rx_memory + 4096, ->length:520)
    $tx_desc $[raw::Block] >> raw::map(->address:$net_tx_memory, ->length:4096)
    $tx_avail $[raw::Block] >> raw::map(->address:$net_tx_memory + 4096, ->length:520)
    $rx_i = 0
    while $rx_i < $net_rx_size :: {
        $buffer = $net_rx_buffers + $rx_i * 2048
        raw::store(->block:$rx_desc, ->offset:$rx_i * 16, ->type:"u64", ->value:$buffer)
        raw::store(->block:$rx_desc, ->offset:$rx_i * 16 + 8, ->type:"u32", ->value:2048)
        raw::store(->block:$rx_desc, ->offset:$rx_i * 16 + 12, ->type:"u16", ->value:2)
        raw::store(->block:$rx_desc, ->offset:$rx_i * 16 + 14, ->type:"u16", ->value:0)
        raw::store(->block:$rx_avail, ->offset:4 + $rx_i * 2, ->type:"u16", ->value:$rx_i)
        $rx_i += 1
    }
    raw::store(->block:$rx_avail, ->offset:2, ->type:"u16", ->value:$net_rx_size)
    asm::outw(->port:$net_port + 14, ->value:0)
    asm::outl(->port:$net_port + 8, ->value:$net_rx_memory // 4096)

    $tx_i = 0
    while $tx_i < $net_tx_size :: {
        $buffer = $net_tx_buffers + $tx_i * 2048
        raw::store(->block:$tx_desc, ->offset:$tx_i * 16, ->type:"u64", ->value:$buffer)
        raw::store(->block:$tx_desc, ->offset:$tx_i * 16 + 8, ->type:"u32", ->value:2048)
        raw::store(->block:$tx_desc, ->offset:$tx_i * 16 + 12, ->type:"u16", ->value:0)
        raw::store(->block:$tx_desc, ->offset:$tx_i * 16 + 14, ->type:"u16", ->value:0)
        $tx_i += 1
    }
    asm::outw(->port:$net_port + 14, ->value:1)
    asm::outl(->port:$net_port + 8, ->value:$net_tx_memory // 4096)
    asm::outb(->port:$net_port + 18, ->value:7)
    asm::outw(->port:$net_port + 16, ->value:0)
    $net_ready = true
    $net_name = "virtio-net ready"
    return true
}

@unsafe
def net::send($packet $[raw::Block], $offset $[number], $length $[number]) -> $[number] :: {
    if $net_ready == false :: {
        return -1
    }
    if $length < 14 or $length > 1514 :: {
        return -1
    }
    $used $[raw::Block] >> raw::map(->address:$net_tx_memory + 8192, ->length:2080)
    while ($net_tx_last - $net_tx_completed + 65536) % 65536 >= $net_tx_size :: {
        $used_index = raw::load(->block:$used, ->offset:2, ->type:"u16")
        if $used_index !~ $net_tx_completed % 65536 :: {
            $net_tx_completed = ($net_tx_completed + 1) % 65536
        } else :: {
            asm::pause()
        }
    }
    $slot = $net_tx_last % $net_tx_size
    $buffer = $net_tx_buffers + $slot * 2048
    $destination $[raw::Block] >> raw::map(->address:$buffer + 10, ->length:1514)
    raw::fill(->block:$destination, ->offset:0, ->length:10, ->value:0)
    raw::copy(->from:$packet, ->from_offset:$offset, ->to:$destination, ->to_offset:10, ->length:$length)
    $descriptors $[raw::Block] >> raw::map(->address:$net_tx_memory, ->length:4096)
    raw::store(->block:$descriptors, ->offset:$slot * 16 + 8, ->type:"u32", ->value:$length + 10)
    $available $[raw::Block] >> raw::map(->address:$net_tx_memory + 4096, ->length:520)
    raw::store(->block:$available, ->offset:4 + ($net_tx_last % $net_tx_size) * 2, ->type:"u16", ->value:$slot)
    $net_tx_last = ($net_tx_last + 1) % 65536
    raw::store(->block:$available, ->offset:2, ->type:"u16", ->value:$net_tx_last)
    asm::outw(->port:$net_port + 16, ->value:1)
    return $length
}

@unsafe
def net::receive($destination $[raw::Block], $offset $[number], $capacity $[number]) -> $[number] :: {
    if $net_ready == false :: {
        return -1
    }
    $used $[raw::Block] >> raw::map(->address:$net_rx_memory + 8192, ->length:2080)
    $used_index = raw::load(->block:$used, ->offset:2, ->type:"u16")
    if $net_rx_last == $used_index :: {
        return 0
    }
    $slot = raw::load(->block:$used, ->offset:4 + ($net_rx_last % $net_rx_size) * 8, ->type:"u32")
    if $slot >= $net_rx_size :: {
        return -1
    }
    $length = raw::load(->block:$used, ->offset:8 + ($net_rx_last % $net_rx_size) * 8, ->type:"u32") - 10
    if $length < 0 or $length > 1518 or $length > $capacity :: {
        $length = 0
    }
    if $length > 0 :: {
        $source $[raw::Block] >> raw::map(->address:$net_rx_buffers + $slot * 2048 + 10, ->length:$length)
        raw::copy(->from:$source, ->from_offset:0, ->to:$destination, ->to_offset:$offset, ->length:$length)
    }
    $available $[raw::Block] >> raw::map(->address:$net_rx_memory + 4096, ->length:520)
    raw::store(->block:$available, ->offset:4 + ($net_rx_last % $net_rx_size) * 2, ->type:"u16", ->value:$slot)
    $net_rx_last = ($net_rx_last + 1) % 65536
    raw::store(->block:$available, ->offset:2, ->type:"u16", ->value:$net_rx_last + $net_rx_size)
    asm::outw(->port:$net_port + 16, ->value:0)
    return $length
}

def net::name() -> $[string] :: {
    return $net_name
}

def net::ready() -> $[bool] :: {
    return $net_ready
}

def net::mac() -> $[number] :: {
    return $net_mac
}
