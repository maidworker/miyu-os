$fs_root = 0
$fs_cwd = 0
$fs_home = 0
$fs_tmp = 0
$fs_leaf = 0
$fs_elevated = false

def buf::new() -> $[number] :: {
    $b = mem::new(24)
    if $b !~ 0 :: {
        $data = mem::new(64)
        mem::put64($b, $data)
        if $data !~ 0 :: {
            mem::put32($b + 12, 64)
        }
    }
    return $b
}

def buf::data($b $[number]) -> $[number] :: {
    return mem::u64($b)
}

def buf::len($b $[number]) -> $[number] :: {
    return mem::u32($b + 8)
}

def buf::clear($b $[number]) :: {
    mem::put32($b + 8, 0)
    if mem::u64($b) !~ 0 :: {
        mem::put8(mem::u64($b), 0)
    }
}

def buf::free($b $[number]) :: {
    if $b !~ 0 :: {
        heap::free(mem::u64($b))
        heap::free($b)
    }
}

def buf::reserve($b $[number], $extra $[number]) -> $[bool] :: {
    $len = buf::len($b)
    $cap = mem::u32($b + 12)
    if $len + $extra + 1 <= $cap :: {
        return true
    }
    $next = $cap
    if $next < 64 :: {
        $next = 64
    }
    while $next < $len + $extra + 1 :: {
        $next *= 2
    }
    if $next > 4194304 :: {
        return false
    }
    $data = heap::alloc($next)
    if $data ~ 0 :: {
        return false
    }
    mem::copy($data, mem::u64($b), $len)
    mem::put8($data + $len, 0)
    heap::free(mem::u64($b))
    mem::put64($b, $data)
    mem::put32($b + 12, $next)
    return true
}

def buf::put($b $[number], $c $[number]) :: {
    if buf::reserve($b, 1) :: {
        $len = buf::len($b)
        mem::put8(mem::u64($b) + $len, $c)
        mem::put8(mem::u64($b) + $len + 1, 0)
        mem::put32($b + 8, $len + 1)
    }
}

def buf::write($b $[number], $source $[number], $length $[number]) :: {
    if $length > 0 and buf::reserve($b, $length) :: {
        $len = buf::len($b)
        mem::copy(mem::u64($b) + $len, $source, $length)
        mem::put8(mem::u64($b) + $len + $length, 0)
        mem::put32($b + 8, $len + $length)
    }
}

def buf::str($b $[number], $value $[number]) :: {
    buf::write($b, $value, cs::len($value))
}

@unsafe
def buf::lit($b $[number], $value $[raw::Block]) :: {
    buf::write($b, raw::address(->block:$value), raw::size(->block:$value))
}

def buf::num($b $[number], $value $[number]) :: {
    if $value < 0 :: {
        buf::put($b, 45)
        $value = -$value
    }
    $divisor = 1
    while $value // $divisor >= 10 :: {
        $divisor *= 10
    }
    while $divisor >= 1 :: {
        buf::put($b, 48 + ($value // $divisor) % 10)
        $divisor = $divisor // 10
    }
}

def buf::pad_num($b $[number], $value $[number], $width $[number], $fill $[number]) :: {
    $digits = 1
    $probe = $value
    while $probe >= 10 :: {
        $probe = $probe // 10
        $digits += 1
    }
    while $digits < $width :: {
        buf::put($b, $fill)
        $digits += 1
    }
    buf::num($b, $value)
}

def buf::column($b $[number], $value $[number], $width $[number]) :: {
    buf::str($b, $value)
    $i = cs::len($value)
    while $i < $width :: {
        buf::put($b, 32)
        $i += 1
    }
}

def buf::line($b $[number]) :: {
    buf::put($b, 10)
}

def cs::dup($source $[number], $length $[number]) -> $[number] :: {
    $copy = heap::alloc($length + 1)
    if $copy !~ 0 :: {
        mem::copy($copy, $source, $length)
        mem::put8($copy + $length, 0)
    }
    return $copy
}

@unsafe
def cs::is($value $[number], $text $[raw::Block]) -> $[bool] :: {
    $length = raw::size(->block:$text)
    $i = 0
    while $i < $length :: {
        if mem::u8($value + $i) !~ raw::load(->block:$text, ->offset:$i, ->type:"u8") :: {
            return false
        }
        $i += 1
    }
    return mem::u8($value + $length) ~ 0
}

def cs::num($value $[number]) -> $[number] :: {
    $n = 0
    $i = 0
    while mem::u8($value + $i) >= 48 and mem::u8($value + $i) <= 57 and $n < 1000000000 :: {
        $n = $n * 10 + mem::u8($value + $i) - 48
        $i += 1
    }
    if $i ~ 0 or mem::u8($value + $i) !~ 0 :: {
        return -1
    }
    return $n
}

def vfs::parent($n $[number]) -> $[number] :: {
    return mem::u64($n)
}

def vfs::child($n $[number]) -> $[number] :: {
    return mem::u64($n + 8)
}

def vfs::next($n $[number]) -> $[number] :: {
    return mem::u64($n + 16)
}

def vfs::name($n $[number]) -> $[number] :: {
    return mem::u64($n + 24)
}

def vfs::data($n $[number]) -> $[number] :: {
    return mem::u64($n + 32)
}

def vfs::size($n $[number]) -> $[number] :: {
    return mem::u64($n + 40)
}

def vfs::is_dir($n $[number]) -> $[bool] :: {
    return mem::u32($n + 56) % 2 ~ 1
}

def vfs::is_static($n $[number]) -> $[bool] :: {
    return (mem::u32($n + 56) // 2) % 2 ~ 1
}

def vfs::lookup($dir $[number], $name $[number]) -> $[number] :: {
    $n = vfs::child($dir)
    while $n !~ 0 :: {
        if cs::eq(vfs::name($n), $name) :: {
            return $n
        }
        $n = vfs::next($n)
    }
    return 0
}

def vfs::less($a $[number], $b $[number]) -> $[bool] :: {
    $i = 0
    while mem::u8($a + $i) !~ 0 and mem::u8($a + $i) ~ mem::u8($b + $i) :: {
        $i += 1
    }
    return mem::u8($a + $i) < mem::u8($b + $i)
}

def vfs::link($dir $[number], $n $[number]) :: {
    $previous = 0
    $at = vfs::child($dir)
    while $at !~ 0 and vfs::less(vfs::name($at), vfs::name($n)) :: {
        $previous = $at
        $at = vfs::next($at)
    }
    mem::put64($n + 16, $at)
    if $previous ~ 0 :: {
        mem::put64($dir + 8, $n)
    } else :: {
        mem::put64($previous + 16, $n)
    }
}

def vfs::create($dir $[number], $name $[number], $directory $[bool]) -> $[number] :: {
    $length = cs::len($name)
    if $length < 1 or $length > 63 or vfs::is_dir($dir) == false or cs::is($name, raw::static(->text:".")) or cs::is($name, raw::static(->text:"..")) :: {
        return 0
    }
    $n = mem::new(64)
    if $n ~ 0 :: {
        return 0
    }
    $copy = cs::dup($name, $length)
    if $copy ~ 0 :: {
        heap::free($n)
        return 0
    }
    mem::put64($n, $dir)
    mem::put64($n + 24, $copy)
    if $directory :: {
        mem::put32($n + 56, 1)
    }
    vfs::link($dir, $n)
    return $n
}

def vfs::rename($n $[number], $dir $[number], $name $[number]) -> $[bool] :: {
    $length = cs::len($name)
    if $length < 1 or $length > 63 or vfs::is_dir($dir) == false or vfs::within($dir, $n) or cs::is($name, raw::static(->text:".")) or cs::is($name, raw::static(->text:"..")) :: {
        return false
    }
    $copy = cs::dup($name, $length)
    if $copy ~ 0 :: {
        return false
    }
    vfs::unlink($n)
    heap::free(vfs::name($n))
    mem::put64($n + 24, $copy)
    mem::put64($n, $dir)
    vfs::link($dir, $n)
    return true
}

def vfs::walk($path $[number], $want_parent $[bool]) -> $[number] :: {
    $at = $fs_cwd
    $i = 0
    if mem::u8($path) ~ 47 :: {
        $at = $fs_root
    }
    mem::put8($fs_leaf, 0)
    while mem::u8($path + $i) !~ 0 :: {
        while mem::u8($path + $i) ~ 47 :: {
            $i += 1
        }
        $length = 0
        while mem::u8($path + $i + $length) !~ 0 and mem::u8($path + $i + $length) !~ 47 :: {
            $length += 1
        }
        if $length > 63 :: {
            return 0
        }
        if $length > 0 :: {
            mem::copy($fs_leaf, $path + $i, $length)
            mem::put8($fs_leaf + $length, 0)
            $i += $length
            $rest = $i
            while mem::u8($path + $rest) ~ 47 :: {
                $rest += 1
            }
            if $want_parent and mem::u8($path + $rest) ~ 0 :: {
                if vfs::is_dir($at) :: {
                    return $at
                }
                return 0
            }
            if vfs::is_dir($at) == false :: {
                return 0
            }
            if cs::is($fs_leaf, raw::static(->text:"..")) :: {
                if vfs::parent($at) !~ 0 :: {
                    $at = vfs::parent($at)
                }
            } else if cs::is($fs_leaf, raw::static(->text:".")) == false :: {
                $at = vfs::lookup($at, $fs_leaf)
                if $at ~ 0 :: {
                    return 0
                }
            }
        }
    }
    if $want_parent :: {
        return 0
    }
    return $at
}

def vfs::resolve($path $[number]) -> $[number] :: {
    if mem::u8($path) ~ 0 :: {
        return 0
    }
    return vfs::walk($path, false)
}

def vfs::within($n $[number], $top $[number]) -> $[bool] :: {
    while $n !~ 0 :: {
        if $n ~ $top :: {
            return true
        }
        $n = vfs::parent($n)
    }
    return false
}

def vfs::writable($n $[number]) -> $[bool] :: {
    if vfs::is_static($n) :: {
        return false
    }
    if $fs_elevated :: {
        return true
    }
    return vfs::within($n, $fs_home) or vfs::within($n, $fs_tmp)
}

def vfs::set($n $[number], $source $[number], $length $[number], $append $[bool]) -> $[bool] :: {
    if vfs::is_dir($n) or vfs::is_static($n) :: {
        return false
    }
    $old = 0
    if $append :: {
        $old = vfs::size($n)
    }
    $total = $old + $length
    if $total > 4194304 :: {
        return false
    }
    $data = heap::alloc($total + 1)
    if $data ~ 0 :: {
        return false
    }
    mem::copy($data, vfs::data($n), $old)
    mem::copy($data + $old, $source, $length)
    mem::put8($data + $total, 0)
    heap::free(vfs::data($n))
    mem::put64($n + 32, $data)
    mem::put64($n + 40, $total)
    return true
}

def vfs::unlink($n $[number]) :: {
    $dir = vfs::parent($n)
    $previous = 0
    $at = vfs::child($dir)
    while $at !~ 0 and $at !~ $n :: {
        $previous = $at
        $at = vfs::next($at)
    }
    if $previous ~ 0 :: {
        mem::put64($dir + 8, vfs::next($n))
    } else :: {
        mem::put64($previous + 16, vfs::next($n))
    }
}

def vfs::release($n $[number]) :: {
    $at = vfs::child($n)
    while $at !~ 0 :: {
        $following = vfs::next($at)
        vfs::release($at)
        $at = $following
    }
    if vfs::is_static($n) == false :: {
        heap::free(vfs::data($n))
    }
    heap::free(vfs::name($n))
    heap::free($n)
}

def vfs::remove($n $[number]) :: {
    if vfs::within($fs_cwd, $n) :: {
        $fs_cwd = vfs::parent($n)
    }
    vfs::unlink($n)
    vfs::release($n)
}

def vfs::path($n $[number], $out $[number]) :: {
    if vfs::parent($n) ~ 0 :: {
        buf::put($out, 47)
        return
    }
    if vfs::parent(vfs::parent($n)) !~ 0 :: {
        vfs::path(vfs::parent($n), $out)
    }
    buf::put($out, 47)
    buf::str($out, vfs::name($n))
}

def vfs::make_path($path $[number]) -> $[number] :: {
    $length = cs::len($path)
    $copy = cs::dup($path, $length)
    if $copy ~ 0 :: {
        return 0
    }
    $i = 1
    $result = 0
    while $i <= $length :: {
        if mem::u8($copy + $i) ~ 47 or mem::u8($copy + $i) ~ 0 :: {
            $saved = mem::u8($copy + $i)
            mem::put8($copy + $i, 0)
            $result = vfs::resolve($copy)
            if $result ~ 0 :: {
                $dir = vfs::walk($copy, true)
                if $dir !~ 0 and vfs::writable($dir) :: {
                    $result = vfs::create($dir, $fs_leaf, true)
                }
            }
            mem::put8($copy + $i, $saved)
            if $result ~ 0 or vfs::is_dir($result) == false :: {
                heap::free($copy)
                return 0
            }
        }
        $i += 1
    }
    heap::free($copy)
    return $result
}

def vfs::open($path $[number]) -> $[number] :: {
    $n = vfs::resolve($path)
    if $n !~ 0 :: {
        if vfs::is_dir($n) or vfs::writable($n) == false :: {
            return 0
        }
        return $n
    }
    $dir = vfs::walk($path, true)
    if $dir ~ 0 or vfs::writable($dir) == false :: {
        return 0
    }
    return vfs::create($dir, $fs_leaf, false)
}

def vfs::save($path $[number], $source $[number], $length $[number], $append $[bool]) -> $[bool] :: {
    $n = vfs::open($path)
    if $n ~ 0 :: {
        return false
    }
    return vfs::set($n, $source, $length, $append)
}

@unsafe
def vfs::seed_dir($path $[raw::Block]) -> $[number] :: {
    $copy = cs::dup(raw::address(->block:$path), raw::size(->block:$path))
    $n = vfs::make_path($copy)
    heap::free($copy)
    return $n
}

@unsafe
def vfs::seed_file($path $[raw::Block], $text $[raw::Block]) :: {
    $copy = cs::dup(raw::address(->block:$path), raw::size(->block:$path))
    vfs::save($copy, raw::address(->block:$text), raw::size(->block:$text), false)
    heap::free($copy)
}

def vfs::mount_module($index $[number]) :: {
    $module = os::module_at($index)
    $name = mem::u64($module)
    $full = buf::new()
    buf::lit($full, raw::static(->text:"/boot/"))
    buf::str($full, $name)
    $path = buf::data($full)
    $i = buf::len($full) - 1
    while $i > 0 and mem::u8($path + $i) !~ 47 :: {
        $i -= 1
    }
    mem::put8($path + $i, 0)
    $dir = vfs::make_path($path)
    mem::put8($path + $i, 47)
    if $dir !~ 0 :: {
        $n = vfs::create($dir, $path + $i + 1, false)
        if $n !~ 0 :: {
            mem::put64($n + 32, mem::u64($module + 8))
            mem::put64($n + 40, mem::u64($module + 16))
            mem::put32($n + 56, 2)
        }
    }
    buf::free($full)
}

def vfs::init() :: {
    if $fs_root !~ 0 :: {
        return
    }
    $fs_leaf = mem::new(64)
    $fs_root = mem::new(64)
    mem::put32($fs_root + 56, 1)
    mem::put64($fs_root + 24, mem::new(1))
    $fs_cwd = $fs_root
    $fs_elevated = true
    vfs::seed_dir(raw::static(->text:"/boot"))
    vfs::seed_dir(raw::static(->text:"/etc"))
    vfs::seed_dir(raw::static(->text:"/root"))
    vfs::seed_dir(raw::static(->text:"/run/env"))
    vfs::seed_dir(raw::static(->text:"/usr/bin"))
    vfs::seed_dir(raw::static(->text:"/usr/share"))
    vfs::seed_dir(raw::static(->text:"/opt"))
    vfs::seed_dir(raw::static(->text:"/var/lib/pkg/installed"))
    vfs::seed_dir(raw::static(->text:"/var/lib/pkg/remote"))
    $fs_tmp = vfs::seed_dir(raw::static(->text:"/tmp"))
    $fs_home = vfs::seed_dir(raw::static(->text:"/home/fos"))
    vfs::seed_file(raw::static(->text:"/etc/hostname"), raw::static(->text:"fos\n"))
    vfs::seed_file(raw::static(->text:"/etc/hosts"), raw::static(->text:"127.0.0.1 localhost\n"))
    vfs::seed_file(raw::static(->text:"/etc/os-release"), raw::static(->text:"NAME=\"Fabric Operating System\"\nID=fos\nVERSION_ID=0.7.0-dev\n"))
    vfs::seed_file(raw::static(->text:"/run/env/HOME"), raw::static(->text:"/home/fos"))
    vfs::seed_file(raw::static(->text:"/run/env/SHELL"), raw::static(->text:"/bin/fsh"))
    vfs::seed_file(raw::static(->text:"/home/fos/welcome.txt"), raw::static(->text:"Welcome to FOS.\nType help for commands, or brew search to browse packages.\nFiles live in RAM and are lost at power off.\n"))
    for $i in 0 to os::module_count() :: {
        vfs::mount_module($i)
    }
    persist::load()
    $fs_elevated = false
    $fs_cwd = $fs_home
}
