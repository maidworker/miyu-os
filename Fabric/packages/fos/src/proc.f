^ Ring-3 process entry point. The kernel ELF loader enforces user mappings and permissions.

def proc::run_image($image $[number], $size $[number]) -> $[number] :: {
    return os::run_elf($image, $size)
}

def proc::spawn_image($image $[number], $size $[number]) -> $[number] :: {
    return os::spawn_elf($image, $size)
}

def proc::command($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $command = sh::arg($argv, 0)
    $is_run = cs::is($command, raw::static(->text:"run"))
    $is_spawn = cs::is($command, raw::static(->text:"spawn"))
    if $is_run == false and $is_spawn == false :: {
        return -1
    }
    if $argc < 2 :: {
        buf::lit($out, raw::static(->text:"usage: run|spawn /path/to/static-elf64\n"))
        return 2
    }
    $path = sh::arg($argv, 1)
    $node = vfs::resolve($path)
    if $node ~ 0 or vfs::is_dir($node) :: {
        sh::warn($command, $path, raw::static(->text:"not a regular executable file"))
        return 2
    }
    if $is_spawn :: {
        $pid = proc::spawn_image(vfs::data($node), vfs::size($node))
        if $pid < 0 :: {
            buf::lit($out, raw::static(->text:"process could not be queued\n"))
            return 126
        }
        buf::lit($out, raw::static(->text:"queued process "))
        buf::num($out, $pid)
        buf::line($out)
        return 0
    }
    $status = proc::run_image(vfs::data($node), vfs::size($node))
    if $status < 0 :: {
        buf::lit($out, raw::static(->text:"process could not be loaded or exited with a kernel error\n"))
        return 126
    }
    return $status
}
