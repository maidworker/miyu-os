^ Ring-3 process entry point. The kernel ELF loader enforces user mappings and permissions.

def proc::run_image($image $[number], $size $[number]) -> $[number] :: {
    return os::run_elf($image, $size)
}

def proc::command($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    if cs::is(sh::arg($argv, 0), raw::static(->text:"run")) == false :: {
        return -1
    }
    if $argc < 2 :: {
        buf::lit($out, raw::static(->text:"usage: run /path/to/static-elf64\\n"))
        return 2
    }
    $path = sh::arg($argv, 1)
    $node = vfs::resolve($path)
    if $node ~ 0 or vfs::is_dir($node) :: {
        sh::warn(sh::arg($argv, 0), $path, raw::static(->text:"not a regular executable file"))
        return 2
    }
    $status = proc::run_image(vfs::data($node), vfs::size($node))
    if $status < 0 :: {
        buf::lit($out, raw::static(->text:"process could not be loaded or exited with a kernel error\\n"))
        return 126
    }
    return $status
}
