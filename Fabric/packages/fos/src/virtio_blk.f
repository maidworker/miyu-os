^ Legacy virtio-blk (PCI I/O transport) for QEMU and compatible devices.
^ One synchronous request is in flight at a time; callers must serialize access.
^ DMA buffers are allocated from the identity-mapped kernel heap.

$vblk_ready = false
$vblk_attempted = false
$vblk_port = 0
$vblk_state = 0
$vblk_capacity = 0
$vblk_queue_size = 0
$vblk_avail_offset = 0
$vblk_used_offset = 0
$vblk_queue_alloc = 0
$vblk_queue = 0
$vblk_header = 0
$vblk_data = 0
$vblk_status = 0
$vblk_avail_index = 0
$vblk_used_index = 0
$vblk_flush_supported = false

@unsafe
def virtio_blk::config_address($bus $[number], $device $[number], $function $[number], $offset $[number]) -> $[number] :: {
    return 2147483648 + $bus * 65536 + $device * 2048 + $function * 256 + $offset - $offset % 4
}

@unsafe
def virtio_blk::config_read($bus $[number], $device $[number], $function $[number], $offset $[number]) -> $[number] :: {
    asm::outl(->port:3320, ->value:virtio_blk::config_address($bus, $device, $function, $offset))
    return asm::inl(->port:3324)
}

@unsafe
def virtio_blk::config_write($bus $[number], $device $[number], $function $[number], $offset $[number], $value $[number]) :: {
    asm::outl(->port:3320, ->value:virtio_blk::config_address($bus, $device, $function, $offset))
    asm::outl(->port:3324, ->value:$value)
}

@unsafe
def virtio_blk::find_device() -> $[bool] :: {
    $bus = 0
    while $bus < 256 :: {
        $device = 0
        while $device < 32 :: {
            $function = 0
            while $function < 8 :: {
                $id = virtio_blk::config_read($bus, $device, $function, 0)
                if $id % 65536 ~ 6900 and $id // 65536 ~ 4097 :: {
                    $bar = virtio_blk::config_read($bus, $device, $function, 16)
                    if $bar % 2 ~ 1 :: {
                        $vblk_port = ($bar % 65536) - ($bar % 65536) % 4
                        $command = virtio_blk::config_read($bus, $device, $function, 4)
                        $command = $command % 65536
                        if $command % 2 ~ 0 :: {
                            $command += 1
                        }
                        if ($command // 4) % 2 ~ 0 :: {
                            $command += 4
                        }
                        virtio_blk::config_write($bus, $device, $function, 4, $command)
                        return $vblk_port !~ 0
                    }
                }
                $function += 1
            }
            $device += 1
        }
        $bus += 1
    }
    return false
}

@unsafe
def virtio_blk::init() -> $[bool] :: {
    if $vblk_attempted :: {
        return $vblk_ready
    }
    $vblk_attempted = true
    if virtio_blk::find_device() == false :: {
        $vblk_state = 1
        return false
    }

    asm::outb(->port:$vblk_port + 18, ->value:0)
    asm::outb(->port:$vblk_port + 18, ->value:1)
    asm::outb(->port:$vblk_port + 18, ->value:3)

    $host_features = asm::inl(->port:$vblk_port)
    $guest_features = 0
    if ($host_features // 512) % 2 ~ 1 :: {
        $guest_features = 512
        $vblk_flush_supported = true
    }
    asm::outl(->port:$vblk_port + 4, ->value:$guest_features)

    asm::outw(->port:$vblk_port + 14, ->value:0)
    $vblk_queue_size = asm::inw(->port:$vblk_port + 12)
    if $vblk_queue_size < 3 or $vblk_queue_size > 256 :: {
        $vblk_state = 2
        asm::outb(->port:$vblk_port + 18, ->value:128)
        return false
    }

    $vblk_queue_alloc = heap::alloc(16383)
    $vblk_header = heap::alloc(16)
    $vblk_data = heap::alloc(512)
    $vblk_status = heap::alloc(1)
    if $vblk_queue_alloc ~ 0 or $vblk_header ~ 0 or $vblk_data ~ 0 or $vblk_status ~ 0 :: {
        $vblk_state = 3
        asm::outb(->port:$vblk_port + 18, ->value:128)
        return false
    }
    $vblk_queue = $vblk_queue_alloc + (4096 - $vblk_queue_alloc % 4096) % 4096
    $vblk_avail_offset = $vblk_queue_size * 16
    $vblk_used_offset = (($vblk_avail_offset + 4 + $vblk_queue_size * 2 + 4095) // 4096) * 4096
    $queue_memory $[raw::Block] >> raw::map(->address:$vblk_queue, ->length:12288)
    raw::fill(->block:$queue_memory, ->offset:0, ->length:12288, ->value:0)
    mem::fill($vblk_header, 0, 16)
    mem::fill($vblk_data, 0, 512)
    mem::put8($vblk_status, 255)

    $descriptors $[raw::Block] >> raw::map(->address:$vblk_queue, ->length:4096)
    $avail $[raw::Block] >> raw::map(->address:$vblk_queue + $vblk_avail_offset, ->length:4096)
    $used $[raw::Block] >> raw::map(->address:$vblk_queue + $vblk_used_offset, ->length:4096)

    raw::store(->block:$descriptors, ->offset:0, ->type:"u64", ->value:$vblk_header)
    raw::store(->block:$descriptors, ->offset:8, ->type:"u32", ->value:16)
    raw::store(->block:$descriptors, ->offset:12, ->type:"u16", ->value:1)
    raw::store(->block:$descriptors, ->offset:14, ->type:"u16", ->value:1)

    raw::store(->block:$descriptors, ->offset:16, ->type:"u64", ->value:$vblk_data)
    raw::store(->block:$descriptors, ->offset:24, ->type:"u32", ->value:512)
    raw::store(->block:$descriptors, ->offset:28, ->type:"u16", ->value:3)
    raw::store(->block:$descriptors, ->offset:30, ->type:"u16", ->value:2)

    raw::store(->block:$descriptors, ->offset:32, ->type:"u64", ->value:$vblk_status)
    raw::store(->block:$descriptors, ->offset:40, ->type:"u32", ->value:1)
    raw::store(->block:$descriptors, ->offset:44, ->type:"u16", ->value:2)
    raw::store(->block:$descriptors, ->offset:46, ->type:"u16", ->value:0)

    asm::outl(->port:$vblk_port + 8, ->value:$vblk_queue // 4096)
    asm::outb(->port:$vblk_port + 18, ->value:7)

    $capacity_low = asm::inl(->port:$vblk_port + 20)
    $capacity_high = asm::inl(->port:$vblk_port + 24)
    $vblk_capacity = $capacity_low + $capacity_high * 4294967296
    if $vblk_capacity ~ 0 :: {
        $vblk_state = 4
        return false
    }
    $vblk_ready = true
    $vblk_state = 5
    return true
}

@unsafe
def virtio_blk::request($kind $[number], $sector $[number], $buffer $[number], $write_data $[bool]) -> $[number] :: {
    if $vblk_ready == false or $sector < 0 or $sector >= $vblk_capacity :: {
        return -1
    }
    if $kind !~ 4 and ($sector + 1 > $vblk_capacity or $buffer ~ 0) :: {
        return -1
    }
    if $kind ~ 4 and $vblk_flush_supported == false :: {
        return -1
    }

    mem::put32($vblk_header, $kind)
    mem::put32($vblk_header + 4, 0)
    mem::put64($vblk_header + 8, $sector)
    mem::put8($vblk_status, 255)

    $descriptors $[raw::Block] >> raw::map(->address:$vblk_queue, ->length:4096)
    $avail $[raw::Block] >> raw::map(->address:$vblk_queue + $vblk_avail_offset, ->length:4096)
    $used $[raw::Block] >> raw::map(->address:$vblk_queue + $vblk_used_offset, ->length:4096)

    if $kind ~ 4 :: {
        raw::store(->block:$descriptors, ->offset:16, ->type:"u64", ->value:$vblk_status)
        raw::store(->block:$descriptors, ->offset:24, ->type:"u32", ->value:1)
        raw::store(->block:$descriptors, ->offset:28, ->type:"u16", ->value:2)
        raw::store(->block:$descriptors, ->offset:30, ->type:"u16", ->value:0)
        raw::store(->block:$descriptors, ->offset:12, ->type:"u16", ->value:1)
    } else :: {
        if $kind ~ 0 :: {
            mem::fill($vblk_data, 0, 512)
        } else if $write_data :: {
            $source $[raw::Block] >> raw::map(->address:$buffer, ->length:512)
            $target $[raw::Block] >> raw::map(->address:$vblk_data, ->length:512)
            raw::copy(->from:$source, ->from_offset:0, ->to:$target, ->to_offset:0, ->length:512)
        }
        raw::store(->block:$descriptors, ->offset:16, ->type:"u64", ->value:$vblk_data)
        raw::store(->block:$descriptors, ->offset:24, ->type:"u32", ->value:512)
        if $kind ~ 0 :: {
            raw::store(->block:$descriptors, ->offset:28, ->type:"u16", ->value:3)
        } else :: {
            raw::store(->block:$descriptors, ->offset:28, ->type:"u16", ->value:1)
        }
        raw::store(->block:$descriptors, ->offset:30, ->type:"u16", ->value:2)
        raw::store(->block:$descriptors, ->offset:12, ->type:"u16", ->value:1)
        raw::store(->block:$descriptors, ->offset:32, ->type:"u64", ->value:$vblk_status)
        raw::store(->block:$descriptors, ->offset:40, ->type:"u32", ->value:1)
        raw::store(->block:$descriptors, ->offset:44, ->type:"u16", ->value:2)
        raw::store(->block:$descriptors, ->offset:46, ->type:"u16", ->value:0)
    }

    $slot = $vblk_avail_index % $vblk_queue_size
    raw::store(->block:$avail, ->offset:4 + $slot * 2, ->type:"u16", ->value:0)
    $vblk_avail_index = ($vblk_avail_index + 1) % 65536
    raw::store(->block:$avail, ->offset:2, ->type:"u16", ->value:$vblk_avail_index)
    asm::outw(->port:$vblk_port + 16, ->value:0)

    $spins = 0
    $completed = false
    while $completed == false and $spins < 20000000 :: {
        $device_index = raw::load(->block:$used, ->offset:2, ->type:"u16")
        if $device_index !~ $vblk_used_index :: {
            $vblk_used_index = $device_index
            $completed = true
        } else :: {
            asm::pause()
            $spins += 1
        }
    }
    if $completed == false :: {
        $vblk_state = 6
        $vblk_ready = false
        return -1
    }
    if mem::u8($vblk_status) !~ 0 :: {
        $vblk_state = 7
        return -1
    }
    if $kind ~ 0 :: {
        $target $[raw::Block] >> raw::map(->address:$buffer, ->length:512)
        $source $[raw::Block] >> raw::map(->address:$vblk_data, ->length:512)
        raw::copy(->from:$source, ->from_offset:0, ->to:$target, ->to_offset:0, ->length:512)
    }
    return 0
}

def virtio_blk::read($sector $[number], $buffer $[number]) -> $[number] :: {
    return virtio_blk::request(0, $sector, $buffer, false)
}

def virtio_blk::write($sector $[number], $buffer $[number]) -> $[number] :: {
    return virtio_blk::request(1, $sector, $buffer, true)
}

def virtio_blk::flush() -> $[number] :: {
    return virtio_blk::request(4, 0, 0, false)
}

def virtio_blk::ready() -> $[bool] :: {
    return $vblk_ready
}

def virtio_blk::capacity() -> $[number] :: {
    return $vblk_capacity
}

def virtio_blk::state() -> $[number] :: {
    return $vblk_state
}
