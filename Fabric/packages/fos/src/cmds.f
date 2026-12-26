$cmd_seed = 0

def cmd::base($path $[number]) -> $[number] :: {
    $n = vfs::resolve($path)
    if $n !~ 0 :: {
        return vfs::name($n)
    }
    return $path
}

def cmd::vital_path($n $[number], $path $[raw::Block]) -> $[bool] :: {
    $copy = cs::dup(cs::z($path), raw::size(->block:$path))
    $top = vfs::resolve($copy)
    heap::free($copy)
    return $top !~ 0 and vfs::within($top, $n)
}

def cmd::vital($n $[number]) -> $[bool] :: {
    return vfs::within($fs_home, $n) or vfs::within($fs_tmp, $n) or cmd::vital_path($n, raw::static(->text:"/run/env")) or cmd::vital_path($n, raw::static(->text:"/var/lib/pkg/installed")) or cmd::vital_path($n, raw::static(->text:"/var/lib/pkg/remote")) or cmd::vital_path($n, raw::static(->text:"/boot"))
}

def cmd::removable($n $[number]) -> $[bool] :: {
    if cmd::vital($n) or vfs::is_static($n) :: {
        return false
    }
    return vfs::writable(vfs::parent($n))
}

def cmd::copy($source $[number], $dir $[number], $name $[number]) -> $[bool] :: {
    $target = vfs::lookup($dir, $name)
    if $target ~ $source :: {
        return false
    }
    if vfs::is_dir($source) :: {
        if vfs::within($dir, $source) :: {
            return false
        }
        if $target ~ 0 :: {
            $target = vfs::create($dir, $name, true)
        }
        if $target ~ 0 or vfs::is_dir($target) == false :: {
            return false
        }
        $ok = true
        $n = vfs::child($source)
        while $n !~ 0 :: {
            if cmd::copy($n, $target, vfs::name($n)) == false :: {
                $ok = false
            }
            $n = vfs::next($n)
        }
        return $ok
    }
    if $target ~ 0 :: {
        $target = vfs::create($dir, $name, false)
    }
    if $target ~ 0 or vfs::writable($target) == false :: {
        return false
    }
    return vfs::set($target, vfs::data($source), vfs::size($source), false)
}

def cmd::total($n $[number]) -> $[number] :: {
    if vfs::is_dir($n) == false :: {
        return vfs::size($n)
    }
    $sum = 0
    $at = vfs::child($n)
    while $at !~ 0 :: {
        $sum += cmd::total($at)
        $at = vfs::next($at)
    }
    return $sum
}

def cmd::entry($n $[number], $name $[number], $long $[bool], $out $[number]) :: {
    if $long :: {
        if vfs::is_dir($n) :: {
            buf::put($out, 100)
        } else :: {
            buf::put($out, 45)
        }
        if vfs::is_static($n) :: {
            buf::lit($out, raw::static(->text:"r-"))
        } else :: {
            buf::lit($out, raw::static(->text:"rw"))
        }
        buf::pad_num($out, vfs::size($n), 10, 32)
        buf::put($out, 32)
    }
    buf::str($out, $name)
    if vfs::is_dir($n) :: {
        buf::put($out, 47)
    }
}

def cmd::list($n $[number], $long $[bool], $all $[bool], $rows $[bool], $out $[number]) :: {
    $at = vfs::child($n)
    $any = false
    while $at !~ 0 :: {
        if $all or mem::u8(vfs::name($at)) !~ 46 :: {
            cmd::entry($at, vfs::name($at), $long, $out)
            if $rows :: {
                buf::line($out)
            } else :: {
                buf::lit($out, raw::static(->text:"  "))
            }
            $any = true
        }
        $at = vfs::next($at)
    }
    if $any and $rows == false :: {
        buf::line($out)
    }
}

def cmd::ls($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $long = sh::has_flag($argc, $argv, 108)
    $all = sh::has_flag($argc, $argv, 97)
    $rows = $long or sh::has_flag($argc, $argv, 49) or $sh_tty == false
    $count = 0
    while sh::operand($argc, $argv, $count, raw::static(->text:"")) !~ 0 :: {
        $count += 1
    }
    $status = 0
    $i = 0
    while $i < $count or ($i ~ 0 and $count ~ 0) :: {
        $path = cs::z(raw::static(->text:".\u{0}"))
        if $count > 0 :: {
            $path = sh::operand($argc, $argv, $i, raw::static(->text:""))
        }
        $n = vfs::resolve($path)
        if $n ~ 0 :: {
            sh::warn(sh::arg($argv, 0), $path, raw::static(->text:"no such file or directory"))
            $status = 2
        } else if vfs::is_dir($n) :: {
            if $count > 1 :: {
                buf::str($out, $path)
                buf::lit($out, raw::static(->text:":\n"))
            }
            cmd::list($n, $long, $all, $rows, $out)
        } else :: {
            cmd::entry($n, $path, $long, $out)
            buf::line($out)
        }
        $i += 1
    }
    return $status
}

def cmd::transfer($argc $[number], $argv $[number], $moving $[bool]) -> $[number] :: {
    $name = sh::arg($argv, 0)
    $count = 0
    while sh::operand($argc, $argv, $count, raw::static(->text:"")) !~ 0 :: {
        $count += 1
    }
    if $count < 2 :: {
        sh::warn($name, 0, raw::static(->text:"need a source and a destination"))
        return 1
    }
    $destination = sh::operand($argc, $argv, $count - 1, raw::static(->text:""))
    $into = vfs::resolve($destination)
    $is_dir = $into !~ 0 and vfs::is_dir($into)
    if $count > 2 and $is_dir == false :: {
        sh::warn($name, $destination, raw::static(->text:"not a directory"))
        return 1
    }
    $status = 0
    for $i in 0 to $count - 1 :: {
        $path = sh::operand($argc, $argv, $i, raw::static(->text:""))
        $source = vfs::resolve($path)
        $dir = 0
        $leaf = 0
        if $source !~ 0 :: {
            if $is_dir :: {
                $dir = $into
                $leaf = cs::dup(vfs::name($source), cs::len(vfs::name($source)))
            } else :: {
                $dir = vfs::walk($destination, true)
                $leaf = cs::dup($fs_leaf, cs::len($fs_leaf))
            }
        }
        if $source ~ 0 :: {
            sh::warn($name, $path, raw::static(->text:"no such file or directory"))
            $status = 1
        } else if $dir ~ 0 or vfs::writable($dir) == false :: {
            sh::warn($name, $destination, raw::static(->text:"permission denied or missing directory"))
            $status = 1
        } else if cs::is($leaf, raw::static(->text:".")) or cs::is($leaf, raw::static(->text:"..")) or cs::len($leaf) ~ 0 :: {
            sh::warn($name, $destination, raw::static(->text:"invalid destination"))
            $status = 1
        } else if $moving :: {
            $existing = vfs::lookup($dir, $leaf)
            if $existing ~ $source :: {
                sh::warn($name, $path, raw::static(->text:"source and destination are the same"))
                $status = 1
            } else if cmd::removable($source) == false :: {
                sh::warn($name, $path, raw::static(->text:"permission denied"))
                $status = 1
            } else if vfs::within($dir, $source) :: {
                sh::warn($name, $path, raw::static(->text:"cannot move a directory into itself"))
                $status = 1
            } else if $existing !~ 0 and (vfs::is_dir($existing) or vfs::is_dir($source) or vfs::writable($existing) == false) :: {
                sh::warn($name, $destination, raw::static(->text:"destination already exists"))
                $status = 1
            } else :: {
                if $existing !~ 0 :: {
                    vfs::remove($existing)
                }
                vfs::rename($source, $dir, $leaf)
            }
        } else if vfs::is_dir($source) and sh::has_flag($argc, $argv, 114) == false and sh::has_flag($argc, $argv, 82) == false :: {
            sh::warn($name, $path, raw::static(->text:"is a directory (use -r)"))
            $status = 1
        } else if cmd::copy($source, $dir, $leaf) == false :: {
            sh::warn($name, $path, raw::static(->text:"could not copy"))
            $status = 1
        }
        heap::free($leaf)
    }
    return $status
}

def cmd::find($n $[number], $prefix $[number], $pattern $[number], $out $[number]) :: {
    if $pattern ~ 0 or sh::match($pattern, cmd::leaf($prefix)) :: {
        buf::str($out, $prefix)
        buf::line($out)
    }
    if vfs::is_dir($n) == false :: {
        return
    }
    $at = vfs::child($n)
    while $at !~ 0 :: {
        $path = buf::new()
        buf::str($path, $prefix)
        if mem::u8($prefix + cs::len($prefix) - 1) !~ 47 :: {
            buf::put($path, 47)
        }
        buf::str($path, vfs::name($at))
        cmd::find($at, buf::data($path), $pattern, $out)
        buf::free($path)
        $at = vfs::next($at)
    }
}

def cmd::leaf($path $[number]) -> $[number] :: {
    $i = cs::len($path) - 1
    while $i >= 0 and mem::u8($path + $i) !~ 47 :: {
        $i -= 1
    }
    return $path + $i + 1
}

def cmd::files($argc $[number], $argv $[number], $input $[number], $out $[number]) -> $[number] :: {
    $name = sh::arg($argv, 0)
    $first = sh::operand($argc, $argv, 0, raw::static(->text:""))
    if cs::is($name, raw::static(->text:"pwd")) :: {
        vfs::path($fs_cwd, $out)
        buf::line($out)
        return 0
    }
    if cs::is($name, raw::static(->text:"cd")) :: {
        $n = $fs_home
        if $first !~ 0 :: {
            $n = vfs::resolve($first)
        }
        if $n ~ 0 or vfs::is_dir($n) == false :: {
            sh::warn($name, $first, raw::static(->text:"no such directory"))
            return 1
        }
        $fs_cwd = $n
        return 0
    }
    if cs::is($name, raw::static(->text:"ls")) :: {
        return cmd::ls($argc, $argv, $out)
    }
    if cs::is($name, raw::static(->text:"cp")) :: {
        return cmd::transfer($argc, $argv, false)
    }
    if cs::is($name, raw::static(->text:"mv")) :: {
        return cmd::transfer($argc, $argv, true)
    }
    if cs::is($name, raw::static(->text:"find")) :: {
        $start = cs::z(raw::static(->text:".\u{0}"))
        $pattern = 0
        $i = 1
        while $i < $argc :: {
            if cs::is(sh::arg($argv, $i), raw::static(->text:"-name")) and $i + 1 < $argc :: {
                $i += 1
                $pattern = sh::arg($argv, $i)
            } else :: {
                $start = sh::arg($argv, $i)
            }
            $i += 1
        }
        $n = vfs::resolve($start)
        if $n ~ 0 :: {
            sh::warn($name, $start, raw::static(->text:"no such file or directory"))
            return 1
        }
        cmd::find($n, $start, $pattern, $out)
        return 0
    }
    if cs::is($name, raw::static(->text:"df")) :: {
        buf::lit($out, raw::static(->text:"ramfs on /\nfiles  "))
        sh::kib($out, (cmd::total($fs_root) - cmd::total(vfs::resolve(cs::z(raw::static(->text:"/boot\u{0}"))))) // 1024)
        buf::lit($out, raw::static(->text:"\nfree   "))
        sh::kib($out, (heap::size() - heap::used()) // 1024)
        buf::line($out)
        return 0
    }
    $mkdir = cs::is($name, raw::static(->text:"mkdir"))
    $rmdir = cs::is($name, raw::static(->text:"rmdir"))
    $rm = cs::is($name, raw::static(->text:"rm"))
    $touch = cs::is($name, raw::static(->text:"touch"))
    $stat = cs::is($name, raw::static(->text:"stat"))
    $du = cs::is($name, raw::static(->text:"du"))
    if not ($mkdir or $rmdir or $rm or $touch or $stat or $du) :: {
        return -1
    }
    if $du and $first ~ 0 :: {
        buf::num($out, (cmd::total($fs_cwd) + 1023) // 1024)
        buf::lit($out, raw::static(->text:" KiB  .\n"))
        return 0
    }
    if $first ~ 0 :: {
        sh::warn($name, 0, raw::static(->text:"missing operand"))
        return 1
    }
    $force = sh::has_flag($argc, $argv, 102)
    $recursive = sh::has_flag($argc, $argv, 114) or sh::has_flag($argc, $argv, 82)
    $status = 0
    $k = 0
    $path = $first
    while $path !~ 0 :: {
        $n = vfs::resolve($path)
        if $mkdir :: {
            $dir = vfs::walk($path, true)
            if sh::has_flag($argc, $argv, 112) :: {
                if vfs::make_path($path) ~ 0 :: {
                    sh::warn($name, $path, raw::static(->text:"cannot create directory"))
                    $status = 1
                }
            } else if $n !~ 0 :: {
                sh::warn($name, $path, raw::static(->text:"already exists"))
                $status = 1
            } else if $dir ~ 0 or vfs::writable($dir) == false or vfs::create($dir, $fs_leaf, true) ~ 0 :: {
                sh::warn($name, $path, raw::static(->text:"cannot create directory"))
                $status = 1
            }
        } else if $touch :: {
            if $n ~ 0 and vfs::open($path) ~ 0 :: {
                sh::warn($name, $path, raw::static(->text:"cannot create file"))
                $status = 1
            }
        } else if $n ~ 0 :: {
            if not ($rm and $force) :: {
                sh::warn($name, $path, raw::static(->text:"no such file or directory"))
                $status = 1
            }
        } else if $du :: {
            buf::num($out, (cmd::total($n) + 1023) // 1024)
            buf::lit($out, raw::static(->text:" KiB  "))
            buf::str($out, $path)
            buf::line($out)
        } else if $stat :: {
            buf::lit($out, raw::static(->text:"path  "))
            vfs::path($n, $out)
            buf::lit($out, raw::static(->text:"\ntype  "))
            if vfs::is_dir($n) :: {
                buf::lit($out, raw::static(->text:"directory"))
            } else :: {
                buf::lit($out, raw::static(->text:"regular file"))
            }
            buf::lit($out, raw::static(->text:"\nsize  "))
            buf::num($out, vfs::size($n))
            if vfs::is_static($n) :: {
                buf::lit($out, raw::static(->text:"\nboot module, read-only"))
            }
            buf::line($out)
        } else if cmd::removable($n) == false :: {
            sh::warn($name, $path, raw::static(->text:"permission denied"))
            $status = 1
        } else if $rmdir :: {
            if vfs::is_dir($n) == false or vfs::child($n) !~ 0 :: {
                sh::warn($name, $path, raw::static(->text:"not an empty directory"))
                $status = 1
            } else :: {
                vfs::remove($n)
            }
        } else if vfs::is_dir($n) and $recursive == false :: {
            sh::warn($name, $path, raw::static(->text:"is a directory (use -r)"))
            $status = 1
        } else :: {
            vfs::remove($n)
        }
        $k += 1
        $path = sh::operand($argc, $argv, $k, raw::static(->text:""))
    }
    return $status
}

def cmd::collect($argc $[number], $argv $[number], $skip $[number], $input $[number], $valued $[raw::Block]) -> $[number] :: {
    $data = buf::new()
    $k = $skip
    $path = sh::operand($argc, $argv, $k, $valued)
    if $path ~ 0 :: {
        buf::write($data, buf::data($input), buf::len($input))
        return $data
    }
    while $path !~ 0 :: {
        $n = vfs::resolve($path)
        if $n ~ 0 or vfs::is_dir($n) :: {
            sh::warn(sh::arg($argv, 0), $path, raw::static(->text:"no such file"))
            $sh_missing = true
        } else :: {
            buf::write($data, vfs::data($n), vfs::size($n))
        }
        $k += 1
        $path = sh::operand($argc, $argv, $k, $valued)
    }
    return $data
}

def cmd::split($data $[number]) -> $[number] :: {
    $text = buf::data($data)
    $length = buf::len($data)
    $count = 0
    for $i in 0 to $length :: {
        if mem::u8($text + $i) ~ 10 :: {
            $count += 1
        }
    }
    $lines = mem::new(($count + 2) * 8)
    $n = 0
    $start = 0
    for $i in 0 to $length :: {
        if mem::u8($text + $i) ~ 10 :: {
            mem::put8($text + $i, 0)
            mem::put64($lines + 8 + $n * 8, $text + $start)
            $n += 1
            $start = $i + 1
        }
    }
    if $start < $length :: {
        mem::put64($lines + 8 + $n * 8, $text + $start)
        $n += 1
    }
    mem::put64($lines, $n)
    return $lines
}

def cmd::line($lines $[number], $i $[number]) -> $[number] :: {
    return mem::u64($lines + 8 + $i * 8)
}

def cmd::put_row($out $[number], $text $[number]) :: {
    buf::str($out, $text)
    buf::line($out)
}

def cmd::found($line $[number], $needle $[number], $fold $[bool]) -> $[bool] :: {
    if $fold :: {
        return cs::contains($line, $needle)
    }
    $i = 0
    while true :: {
        $k = 0
        while mem::u8($needle + $k) !~ 0 and mem::u8($line + $i + $k) ~ mem::u8($needle + $k) :: {
            $k += 1
        }
        if mem::u8($needle + $k) ~ 0 :: {
            return true
        }
        if mem::u8($line + $i) ~ 0 :: {
            return false
        }
        $i += 1
    }
    return false
}

def cmd::leading($text $[number]) -> $[number] :: {
    $i = 0
    while mem::u8($text + $i) ~ 32 :: {
        $i += 1
    }
    $sign = 1
    if mem::u8($text + $i) ~ 45 :: {
        $sign = -1
        $i += 1
    }
    $n = 0
    while mem::u8($text + $i) >= 48 and mem::u8($text + $i) <= 57 :: {
        $n = $n * 10 + mem::u8($text + $i) - 48
        $i += 1
    }
    return $n * $sign
}

def cmd::sort($lines $[number], $numeric $[bool]) :: {
    $n = mem::u64($lines)
    $gap = $n // 2
    while $gap > 0 :: {
        for $i in $gap to $n :: {
            $value = cmd::line($lines, $i)
            $j = $i
            $moving = true
            while $moving and $j >= $gap :: {
                $other = cmd::line($lines, $j - $gap)
                if $numeric :: {
                    $moving = cmd::leading($value) < cmd::leading($other)
                } else :: {
                    $moving = vfs::less($value, $other)
                }
                if $moving :: {
                    mem::put64($lines + 8 + $j * 8, $other)
                    $j -= $gap
                }
            }
            mem::put64($lines + 8 + $j * 8, $value)
        }
        $gap = $gap // 2
    }
}

def cmd::random($limit $[number]) -> $[number] :: {
    if $cmd_seed ~ 0 :: {
        $cmd_seed = os::ms() % 2147483647 + 1
    }
    $cmd_seed = ($cmd_seed * 48271) % 2147483647
    return $cmd_seed % $limit
}

def cmd::set_chars($spec $[number], $out $[number]) :: {
    $i = 0
    while mem::u8($spec + $i) !~ 0 :: {
        $c = mem::u8($spec + $i)
        if mem::u8($spec + $i + 1) ~ 45 and mem::u8($spec + $i + 2) !~ 0 :: {
            $last = mem::u8($spec + $i + 2)
            while $c <= $last :: {
                buf::put($out, $c)
                $c += 1
            }
            $i += 3
        } else :: {
            buf::put($out, $c)
            $i += 1
        }
    }
}

def cmd::translate($argc $[number], $argv $[number], $input $[number], $out $[number]) -> $[number] :: {
    $remove = sh::has_flag($argc, $argv, 100)
    $a = sh::operand($argc, $argv, 0, raw::static(->text:""))
    $b = sh::operand($argc, $argv, 1, raw::static(->text:""))
    if $a ~ 0 or ($remove == false and $b ~ 0) :: {
        sh::warn(sh::arg($argv, 0), 0, raw::static(->text:"missing set"))
        return 1
    }
    $from = buf::new()
    $to = buf::new()
    cmd::set_chars($a, $from)
    if $b !~ 0 :: {
        cmd::set_chars($b, $to)
    }
    $text = buf::data($input)
    for $i in 0 to buf::len($input) :: {
        $c = mem::u8($text + $i)
        $at = -1
        for $k in 0 to buf::len($from) :: {
            if mem::u8(buf::data($from) + $k) ~ $c and $at < 0 :: {
                $at = $k
            }
        }
        if $at < 0 :: {
            buf::put($out, $c)
        } else if $remove == false and buf::len($to) > 0 :: {
            buf::put($out, mem::u8(buf::data($to) + calc::min(->a:$at, ->b:buf::len($to) - 1)))
        }
    }
    buf::free($from)
    buf::free($to)
    return 0
}

def cmd::hex($out $[number], $value $[number], $digits $[number]) :: {
    $divisor = 1
    for $i in 1 to $digits :: {
        $divisor *= 16
    }
    while $divisor >= 1 :: {
        $d = ($value // $divisor) % 16
        if $d < 10 :: {
            buf::put($out, 48 + $d)
        } else :: {
            buf::put($out, 87 + $d)
        }
        $divisor = $divisor // 16
    }
}

def cmd::hexdump($data $[number], $out $[number]) :: {
    $text = buf::data($data)
    $length = calc::min(->a:buf::len($data), ->b:4096)
    $row = 0
    while $row < $length :: {
        cmd::hex($out, $row, 6)
        buf::lit($out, raw::static(->text:"  "))
        for $i in $row to $row + 16 :: {
            if $i < $length :: {
                cmd::hex($out, mem::u8($text + $i), 2)
                buf::put($out, 32)
            } else :: {
                buf::lit($out, raw::static(->text:"   "))
            }
        }
        buf::put($out, 32)
        for $i in $row to calc::min(->a:$row + 16, ->b:$length) :: {
            $c = mem::u8($text + $i)
            if $c < 32 or $c > 126 :: {
                $c = 46
            }
            buf::put($out, $c)
        }
        buf::line($out)
        $row += 16
    }
}

def cmd::count_of($argc $[number], $argv $[number], $fallback $[number]) -> $[number] :: {
    $value = sh::value($argc, $argv, 110)
    if $value !~ 0 :: {
        $n = cs::num($value)
        if $n >= 0 :: {
            return $n
        }
    }
    return $fallback
}

def cmd::seq($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $low = 1
    $high = -1
    if $argc ~ 2 :: {
        $high = cs::num(sh::arg($argv, 1))
    } else if $argc > 2 :: {
        $low = cs::num(sh::arg($argv, 1))
        $high = cs::num(sh::arg($argv, 2))
    }
    if $low < 0 or $high < 0 or $high - $low > 10000 :: {
        sh::warn(sh::arg($argv, 0), 0, raw::static(->text:"usage: seq [first] last (at most 10000 numbers)"))
        return 1
    }
    $i = $low
    while $i <= $high :: {
        buf::num($out, $i)
        buf::line($out)
        $i += 1
    }
    return 0
}

def cmd::wc($argc $[number], $argv $[number], $data $[number], $out $[number]) :: {
    $text = buf::data($data)
    $rows = 0
    $words = 0
    $inside = false
    for $i in 0 to buf::len($data) :: {
        $c = mem::u8($text + $i)
        if $c ~ 10 :: {
            $rows += 1
        }
        if $c ~ 32 or $c ~ 10 or $c ~ 9 or $c ~ 13 :: {
            $inside = false
        } else if $inside == false :: {
            $inside = true
            $words += 1
        }
    }
    $l = sh::has_flag($argc, $argv, 108)
    $w = sh::has_flag($argc, $argv, 119)
    $b = sh::has_flag($argc, $argv, 99)
    $every = not ($l or $w or $b)
    if $l or $every :: {
        buf::num($out, $rows)
        buf::put($out, 32)
    }
    if $w or $every :: {
        buf::num($out, $words)
        buf::put($out, 32)
    }
    if $b or $every :: {
        buf::num($out, buf::len($data))
    }
    buf::line($out)
}

def cmd::grep($argc $[number], $argv $[number], $lines $[number], $needle $[number], $status $[number], $out $[number]) -> $[number] :: {
    $n = mem::u64($lines)
    $fold = sh::has_flag($argc, $argv, 105)
    $invert = sh::has_flag($argc, $argv, 118)
    $numbered = sh::has_flag($argc, $argv, 110)
    $counting = sh::has_flag($argc, $argv, 99)
    $hits = 0
    for $i in 0 to $n :: {
        if cmd::found(cmd::line($lines, $i), $needle, $fold) !~ $invert :: {
            $hits += 1
            if $counting == false :: {
                if $numbered :: {
                    buf::num($out, $i + 1)
                    buf::put($out, 58)
                }
                cmd::put_row($out, cmd::line($lines, $i))
            }
        }
    }
    if $counting :: {
        buf::num($out, $hits)
        buf::line($out)
    }
    if $hits ~ 0 and $status ~ 0 :: {
        $status = 1
    }
    return $status
}

def cmd::uniq($argc $[number], $argv $[number], $lines $[number], $out $[number]) :: {
    $n = mem::u64($lines)
    $counting = sh::has_flag($argc, $argv, 99)
    $i = 0
    while $i < $n :: {
        $line = cmd::line($lines, $i)
        $repeat = 1
        $same = true
        while $same and $i + $repeat < $n :: {
            $same = cs::eq($line, cmd::line($lines, $i + $repeat))
            if $same :: {
                $repeat += 1
            }
        }
        if $counting :: {
            buf::pad_num($out, $repeat, 6, 32)
            buf::put($out, 32)
        }
        cmd::put_row($out, $line)
        $i += $repeat
    }
}

def cmd::cut($argc $[number], $argv $[number], $lines $[number], $out $[number]) -> $[number] :: {
    $n = mem::u64($lines)
    $name = sh::arg($argv, 0)
    $status = 0
    $delimiter = 9
    $value = sh::value($argc, $argv, 100)
    if $value !~ 0 :: {
        $delimiter = mem::u8($value)
    }
    $field = -1
    $value = sh::value($argc, $argv, 102)
    if $value !~ 0 :: {
        $field = cs::num($value)
    }
    if $field < 1 :: {
        sh::warn($name, 0, raw::static(->text:"usage: cut -d C -f N [file...]"))
        $status = 1
    } else :: {
        for $i in 0 to $n :: {
            $line = cmd::line($lines, $i)
            $current = 1
            $k = 0
            while mem::u8($line + $k) !~ 0 :: {
                if mem::u8($line + $k) ~ $delimiter :: {
                    $current += 1
                } else if $current ~ $field :: {
                    buf::put($out, mem::u8($line + $k))
                }
                $k += 1
            }
            buf::line($out)
        }
    }
    return $status
}

def cmd::text($argc $[number], $argv $[number], $input $[number], $out $[number]) -> $[number] :: {
    $name = sh::arg($argv, 0)
    if cs::is($name, raw::static(->text:"echo")) :: {
        $start = 1
        if $argc > 1 and cs::is(sh::arg($argv, 1), raw::static(->text:"-n")) :: {
            $start = 2
        }
        for $i in $start to $argc :: {
            if $i > $start :: {
                buf::put($out, 32)
            }
            buf::str($out, sh::arg($argv, $i))
        }
        if $start ~ 1 :: {
            buf::line($out)
        }
        return 0
    }
    if cs::is($name, raw::static(->text:"seq")) :: {
        return cmd::seq($argc, $argv, $out)
    }
    $cat = cs::is($name, raw::static(->text:"cat")) or cs::is($name, raw::static(->text:"less")) or cs::is($name, raw::static(->text:"more"))
    $head = cs::is($name, raw::static(->text:"head"))
    $tail = cs::is($name, raw::static(->text:"tail"))
    $wc = cs::is($name, raw::static(->text:"wc"))
    $grep = cs::is($name, raw::static(->text:"grep"))
    $sort = cs::is($name, raw::static(->text:"sort"))
    $uniq = cs::is($name, raw::static(->text:"uniq"))
    $cut = cs::is($name, raw::static(->text:"cut"))
    $tr = cs::is($name, raw::static(->text:"tr"))
    $tee = cs::is($name, raw::static(->text:"tee"))
    $rev = cs::is($name, raw::static(->text:"rev"))
    $nl = cs::is($name, raw::static(->text:"nl"))
    $hex = cs::is($name, raw::static(->text:"hexdump"))
    $shuf = cs::is($name, raw::static(->text:"shuf"))
    if not ($cat or $head or $tail or $wc or $grep or $sort or $uniq or $cut or $tr or $tee or $rev or $nl or $hex or $shuf) :: {
        return -1
    }
    $sh_missing = false
    if $tr :: {
        return cmd::translate($argc, $argv, $input, $out)
    }
    if $tee :: {
        buf::write($out, buf::data($input), buf::len($input))
        $k = 0
        $status = 0
        $path = sh::operand($argc, $argv, 0, raw::static(->text:""))
        while $path !~ 0 :: {
            if vfs::save($path, buf::data($input), buf::len($input), sh::has_flag($argc, $argv, 97)) == false :: {
                sh::warn($name, $path, raw::static(->text:"permission denied"))
                $status = 1
            }
            $k += 1
            $path = sh::operand($argc, $argv, $k, raw::static(->text:""))
        }
        return $status
    }
    $skip = 0
    $valued $[raw::Block] >> raw::static(->text:"")
    if $head or $tail or $shuf :: {
        $valued $[raw::Block] >> raw::static(->text:"n")
    }
    if $cut :: {
        $valued $[raw::Block] >> raw::static(->text:"df")
    }
    $needle = 0
    if $grep :: {
        $needle = sh::operand($argc, $argv, 0, $valued)
        $skip = 1
        if $needle ~ 0 :: {
            sh::warn($name, 0, raw::static(->text:"usage: grep [-ivnc] text [file...]"))
            return 2
        }
    }
    $data = cmd::collect($argc, $argv, $skip, $input, $valued)
    $status = 0
    if $sh_missing :: {
        $status = 1
    }
    if $hex :: {
        cmd::hexdump($data, $out)
    } else if $wc :: {
        cmd::wc($argc, $argv, $data, $out)
    } else if $cat and sh::has_flag($argc, $argv, 110) == false :: {
        buf::write($out, buf::data($data), buf::len($data))
    } else :: {
        $lines = cmd::split($data)
        $n = mem::u64($lines)
        if $cat or $nl :: {
            for $i in 0 to $n :: {
                buf::pad_num($out, $i + 1, 6, 32)
                buf::lit($out, raw::static(->text:"  "))
                cmd::put_row($out, cmd::line($lines, $i))
            }
        } else if $head :: {
            for $i in 0 to calc::min(->a:$n, ->b:cmd::count_of($argc, $argv, 10)) :: {
                cmd::put_row($out, cmd::line($lines, $i))
            }
        } else if $tail :: {
            for $i in calc::max(->a:$n - cmd::count_of($argc, $argv, 10), ->b:0) to $n :: {
                cmd::put_row($out, cmd::line($lines, $i))
            }
        } else if $shuf :: {
            for $i in 0 to calc::min(->a:$n, ->b:cmd::count_of($argc, $argv, $n)) :: {
                $pick = $i + cmd::random($n - $i)
                $chosen = cmd::line($lines, $pick)
                mem::put64($lines + 8 + $pick * 8, cmd::line($lines, $i))
                cmd::put_row($out, $chosen)
            }
        } else if $rev :: {
            for $i in 0 to $n :: {
                $line = cmd::line($lines, $i)
                $k = cs::len($line) - 1
                while $k >= 0 :: {
                    buf::put($out, mem::u8($line + $k))
                    $k -= 1
                }
                buf::line($out)
            }
        } else if $grep :: {
            $status = cmd::grep($argc, $argv, $lines, $needle, $status, $out)
        } else if $sort :: {
            cmd::sort($lines, sh::has_flag($argc, $argv, 110))
            $reverse = sh::has_flag($argc, $argv, 114)
            $unique = sh::has_flag($argc, $argv, 117)
            $previous = 0
            for $i in 0 to $n :: {
                $k = $i
                if $reverse :: {
                    $k = $n - 1 - $i
                }
                $line = cmd::line($lines, $k)
                if $unique == false or $previous ~ 0 :: {
                    cmd::put_row($out, $line)
                } else if cs::eq($previous, $line) == false :: {
                    cmd::put_row($out, $line)
                }
                $previous = $line
            }
        } else if $uniq :: {
            cmd::uniq($argc, $argv, $lines, $out)
        } else :: {
            if cmd::cut($argc, $argv, $lines, $out) !~ 0 :: {
                $status = 1
            }
        }
        heap::free($lines)
    }
    buf::free($data)
    return $status
}

def cmd::tree($n $[number], $depth $[number], $out $[number]) :: {
    $at = vfs::child($n)
    while $at !~ 0 :: {
        if mem::u8(vfs::name($at)) !~ 46 :: {
            for $i in 0 to $depth :: {
                buf::lit($out, raw::static(->text:"|   "))
            }
            buf::lit($out, raw::static(->text:"|-- "))
            buf::str($out, vfs::name($at))
            buf::line($out)
            if vfs::is_dir($at) and $depth < 8 :: {
                cmd::tree($at, $depth + 1, $out)
            }
        }
        $at = vfs::next($at)
    }
}

def cmd::extra($argc $[number], $argv $[number], $input $[number], $out $[number]) -> $[number] :: {
    $name = sh::arg($argv, 0)
    if cs::is($name, raw::static(->text:"tree")) :: {
        $path = cs::z(raw::static(->text:".\u{0}"))
        if $argc > 1 :: {
            $path = sh::arg($argv, 1)
        }
        $n = vfs::resolve($path)
        if $n ~ 0 or vfs::is_dir($n) == false :: {
            sh::warn($name, $path, raw::static(->text:"no such directory"))
            return 1
        }
        cmd::put_row($out, $path)
        cmd::tree($n, 0, $out)
        return 0
    }
    if cs::is($name, raw::static(->text:"cowsay")) :: {
        $message = buf::new()
        for $i in 1 to $argc :: {
            if $i > 1 :: {
                buf::put($message, 32)
            }
            buf::str($message, sh::arg($argv, $i))
        }
        if $argc ~ 1 :: {
            buf::write($message, buf::data($input), buf::len($input))
            while buf::len($message) > 0 and mem::u8(buf::data($message) + buf::len($message) - 1) ~ 10 :: {
                mem::put32($message + 8, buf::len($message) - 1)
                mem::put8(buf::data($message) + buf::len($message), 0)
            }
        }
        buf::lit($out, raw::static(->text:"< "))
        buf::str($out, buf::data($message))
        buf::lit($out, raw::static(->text:" >\n        \\   ^__^\n         \\  (oo)\\_______\n            (__)\\       )\\/\\\n                ||----w |\n                ||     ||\n"))
        buf::free($message)
        return 0
    }
    if cs::is($name, raw::static(->text:"neofetch")) :: {
        os::sysinfo($app_si)
        buf::lit($out, raw::static(->text:" ______ ____   _____   fos@fos\n|  ____/ __ \\ / ____|  -------\n| |__ | |  | | (___    OS      FOS "))
        buf::str($out, app::version())
        buf::lit($out, raw::static(->text:" x86_64\n|  __|| |  | |\\___ \\   Shell   fsh\n| |   | |__| |____) |  CPU     "))
        buf::str($out, app::brand(cs::z(raw::static(->text:"unknown\u{0}"))))
        buf::lit($out, raw::static(->text:"\n|_|    \\____/|_____/   Memory  "))
        sh::kib($out, mem::u64($app_si + 72))
        buf::lit($out, raw::static(->text:"\n                       Uptime  "))
        sh::uptime($out)
        return 0
    }
    return -1
}
