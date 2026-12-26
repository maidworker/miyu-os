^ Payload entry and the platform calls, made through the FosApi function pointer table.

$g_api = 0

@indirect
@abi("->u64")
def call::long($target $[number]) -> $[number] :: {
    return 0
}

@indirect
@abi("->i32")
def call::int($target $[number]) -> $[number] :: {
    return 0
}

@indirect
def call::none($target $[number]) :: {
}

@indirect
@abi("ptr->")
def call::fill($target $[number], $dest $[number]) :: {
}

@indirect
@abi("ptr,ptr->")
def call::outs($target $[number], $first $[number], $second $[number]) :: {
}

@indirect
@abi("i32->ptr")
def call::at($target $[number], $index $[number]) -> $[number] :: {
    return 0
}

@indirect
@abi("ptr->ptr")
def call::find($target $[number], $name $[number]) -> $[number] :: {
    return 0
}

@indirect
@abi("ptr,i32,i32,i32,i32,i32->")
def call::blit($target $[number], $source $[number], $stride $[number], $x $[number], $y $[number], $w $[number], $h $[number]) :: {
}

@indirect
@abi("ptr,u64->i32")
def call::run_elf($target $[number], $image $[number], $size $[number]) -> $[number] :: {
    return -1
}

@indirect
@abi("ptr,u64->i32")
def call::spawn_elf($target $[number], $image $[number], $size $[number]) -> $[number] :: {
    return -1
}

def os::ms() -> $[number] :: {
    return call::long(mem::u64($g_api + 8))
}

def os::ticks() -> $[number] :: {
    return call::long(mem::u64($g_api + 16))
}

def os::key() -> $[number] :: {
    return call::int(mem::u64($g_api + 24))
}

def os::mouse() -> $[number] :: {
    return call::int(mem::u64($g_api + 32))
}

def os::idle() :: {
    call::none(mem::u64($g_api + 40))
}

def os::rtc($dest $[number]) :: {
    call::fill(mem::u64($g_api + 48), $dest)
}

def os::reboot() :: {
    call::none(mem::u64($g_api + 56))
}

def os::poweroff() :: {
    call::none(mem::u64($g_api + 64))
}

def os::crash() :: {
    call::none(mem::u64($g_api + 72))
}

def os::module_count() -> $[number] :: {
    return call::int(mem::u64($g_api + 80))
}

def os::module_at($index $[number]) -> $[number] :: {
    return call::at(mem::u64($g_api + 88), $index)
}

def os::module_find($name $[number]) -> $[number] :: {
    return call::find(mem::u64($g_api + 96), $name)
}

def os::sysinfo($dest $[number]) :: {
    call::fill(mem::u64($g_api + 104), $dest)
}

def os::display_size($width $[number], $height $[number]) :: {
    call::outs(mem::u64($g_api + 112), $width, $height)
}

def os::blit($source $[number], $stride $[number], $x $[number], $y $[number], $w $[number], $h $[number]) :: {
    call::blit(mem::u64($g_api + 120), $source, $stride, $x, $y, $w, $h)
}

@panic_handler
def os::panic($code $[number], $function $[number], $counter $[number]) :: {
    if $g_api !~ 0 :: {
        os::crash()
    }
}

@export("payload_entry")
@abi("ptr->")
def os::entry($api $[number]) :: {
    $g_api = $api
    if mem::u32($api) !~ 2 :: {
        return
    }
    heap::init(mem::u64($api + 128), mem::u64($api + 136))
    desk::main()
}

^ Run a static ELF64 image through the kernel's ring-3 loader.
def os::run_elf($image $[number], $size $[number]) -> $[number] :: {
    return call::run_elf(mem::u64($g_api + 144), $image, $size)
}

^ Queue an ELF64 image as a runnable user process. It is scheduled when os::run_elf starts the process set.
def os::spawn_elf($image $[number], $size $[number]) -> $[number] :: {
    return call::spawn_elf(mem::u64($g_api + 152), $image, $size)
}
