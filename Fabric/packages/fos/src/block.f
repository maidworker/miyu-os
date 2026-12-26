^ Generic single-sector block-device API. Sector buffers are 512 bytes.
^ This first implementation is backed by the legacy virtio-blk PCI transport.

def block::init() -> $[bool] :: {
    return virtio_blk::init()
}

def block::ready() -> $[bool] :: {
    return virtio_blk::ready()
}

def block::capacity() -> $[number] :: {
    return virtio_blk::capacity()
}

def block::read($sector $[number], $buffer $[number]) -> $[number] :: {
    return virtio_blk::read($sector, $buffer)
}

def block::write($sector $[number], $buffer $[number]) -> $[number] :: {
    return virtio_blk::write($sector, $buffer)
}

def block::flush() -> $[number] :: {
    return virtio_blk::flush()
}

def block::state() -> $[number] :: {
    return virtio_blk::state()
}
