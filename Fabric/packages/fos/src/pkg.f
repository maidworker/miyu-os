def pkg::path($prefix $[raw::Block], $name $[number]) -> $[number] :: {
    $p = buf::new()
    buf::lit($p, $prefix)
    if $name !~ 0 :: {
        buf::str($p, $name)
    }
    return $p
}

@unsafe
def pkg::node($prefix $[raw::Block], $name $[number]) -> $[number] :: {
    $p = pkg::path($prefix, $name)
    $n = vfs::resolve(buf::data($p))
    buf::free($p)
    return $n
}

def pkg::valid($name $[number]) -> $[bool] :: {
    $i = 0
    while mem::u8($name + $i) !~ 0 :: {
        $c = mem::u8($name + $i)
        if sh::is_name($c) == false and $c !~ 45 and $c !~ 46 :: {
            return false
        }
        $i += 1
    }
    return $i > 0 and $i < 64 and mem::u8($name) !~ 46
}

def pkg::line_end($text $[number], $at $[number]) -> $[number] :: {
    while mem::u8($text + $at) !~ 0 and mem::u8($text + $at) !~ 10 :: {
        $at += 1
    }
    return $at
}

def pkg::next_line($text $[number], $at $[number]) -> $[number] :: {
    $at = pkg::line_end($text, $at)
    if mem::u8($text + $at) ~ 10 :: {
        $at += 1
    }
    return $at
}

def pkg::catalog($which $[number]) -> $[number] :: {
    if $which ~ 0 :: {
        return pkg::node(raw::static(->text:"/var/lib/pkg/remote/catalog.repo"), 0)
    }
    return pkg::node(raw::static(->text:"/boot/packages/catalog.repo"), 0)
}

def pkg::entries($out $[number]) :: {
    for $which in 1 to 2 :: {
        $n = pkg::catalog($which)
        if $n !~ 0 and vfs::is_dir($n) == false :: {
            buf::write($out, vfs::data($n), vfs::size($n))
            buf::line($out)
        }
    }
}

def pkg::is_header($text $[number], $at $[number]) -> $[bool] :: {
    return cs::starts($text + $at, cs::z(raw::static(->text:"@package \u{0}")))
}

def pkg::entry_end($text $[number], $at $[number]) -> $[number] :: {
    $at = pkg::next_line($text, $at)
    while mem::u8($text + $at) !~ 0 and pkg::is_header($text, $at) == false :: {
        $at = pkg::next_line($text, $at)
    }
    return $at
}

@unsafe
def pkg::field($entry $[number], $key $[raw::Block]) -> $[number] :: {
    $length = raw::size(->block:$key)
    $at = 0
    while mem::u8($entry + $at) !~ 0 and cs::starts($entry + $at, cs::z(raw::static(->text:"--- \u{0}"))) == false :: {
        $i = 0
        while $i < $length and mem::u8($entry + $at + $i) ~ raw::load(->block:$key, ->offset:$i, ->type:"u8") :: {
            $i += 1
        }
        if $i ~ $length and mem::u8($entry + $at + $i) ~ 58 :: {
            $from = $at + $i + 1
            while mem::u8($entry + $from) ~ 32 :: {
                $from += 1
            }
            return cs::dup($entry + $from, pkg::line_end($entry, $from) - $from)
        }
        $at = pkg::next_line($entry, $at)
    }
    return cs::dup($entry, 0)
}

def pkg::find($name $[number]) -> $[number] :: {
    $all = buf::new()
    pkg::entries($all)
    $text = buf::data($all)
    $at = 0
    $result = 0
    while mem::u8($text + $at) !~ 0 and $result ~ 0 :: {
        if pkg::is_header($text, $at) :: {
            $end = pkg::entry_end($text, $at)
            $entry = cs::dup($text + $at, $end - $at)
            $short = pkg::name_of($entry)
            $id = pkg::field($entry, raw::static(->text:"id"))
            if cs::eq($short, $name) or cs::eq($id, $name) :: {
                $result = $entry
            } else :: {
                heap::free($entry)
            }
            heap::free($short)
            heap::free($id)
            $at = $end
        } else :: {
            $at = pkg::next_line($text, $at)
        }
    }
    buf::free($all)
    return $result
}

def pkg::name_of($entry $[number]) -> $[number] :: {
    return cs::dup($entry + 9, pkg::line_end($entry, 9) - 9)
}

def pkg::installed($name $[number]) -> $[number] :: {
    return pkg::node(raw::static(->text:"/var/lib/pkg/installed/"), $name)
}

def pkg::installed_field($node $[number], $key $[raw::Block]) -> $[number] :: {
    $text = cs::dup(vfs::data($node), vfs::size($node))
    $value = pkg::field($text, $key)
    heap::free($text)
    return $value
}

def pkg::is_flatpak($value $[number]) -> $[bool] :: {
    return cs::is($value, raw::static(->text:"flatpak"))
}

def pkg::error($name $[number], $reason $[raw::Block]) :: {
    sh::warn(cs::z(raw::static(->text:"pkg\u{0}")), $name, $reason)
}

def pkg::safe_path($path $[number]) -> $[bool] :: {
    if cs::starts($path, cs::z(raw::static(->text:"/usr/\u{0}"))) == false and cs::starts($path, cs::z(raw::static(->text:"/opt/\u{0}"))) == false :: {
        return false
    }
    $i = 0
    while mem::u8($path + $i) !~ 0 :: {
        if mem::u8($path + $i) ~ 46 and mem::u8($path + $i + 1) ~ 46 :: {
            return false
        }
        $i += 1
    }
    return mem::u8($path + $i - 1) !~ 47
}

def pkg::files($entry $[number], $manifest $[number], $write $[bool]) -> $[bool] :: {
    $at = 0
    $marker = cs::z(raw::static(->text:"--- \u{0}"))
    $ok = true
    while mem::u8($entry + $at) !~ 0 and $ok :: {
        if cs::starts($entry + $at, $marker) :: {
            $from = $at + 4
            $path = cs::dup($entry + $from, pkg::line_end($entry, $from) - $from)
            $start = pkg::next_line($entry, $at)
            $end = $start
            while mem::u8($entry + $end) !~ 0 and cs::starts($entry + $end, $marker) == false :: {
                $end = pkg::next_line($entry, $end)
            }
            if $write == false :: {
                if pkg::safe_path($path) == false :: {
                    pkg::error($path, raw::static(->text:"unsafe path in package, not installed"))
                    $ok = false
                } else if vfs::resolve($path) !~ 0 :: {
                    pkg::error($path, raw::static(->text:"file already exists, not installed"))
                    $ok = false
                }
            } else :: {
                $slash = cs::len($path) - 1
                while mem::u8($path + $slash) !~ 47 :: {
                    $slash -= 1
                }
                mem::put8($path + $slash, 0)
                vfs::make_path($path)
                mem::put8($path + $slash, 47)
                if vfs::save($path, $entry + $start, $end - $start, false) :: {
                    buf::lit($manifest, raw::static(->text:"file: "))
                    buf::str($manifest, $path)
                    buf::line($manifest)
                } else :: {
                    pkg::error($path, raw::static(->text:"cannot write"))
                    $ok = false
                }
            }
            heap::free($path)
            $at = $end
        } else :: {
            $at = pkg::next_line($entry, $at)
        }
    }
    return $ok
}

def pkg::copy_field($entry $[number], $manifest $[number], $key $[raw::Block]) :: {
    $value = pkg::field($entry, $key)
    buf::lit($manifest, $key)
    buf::lit($manifest, raw::static(->text:": "))
    buf::str($manifest, $value)
    buf::line($manifest)
    heap::free($value)
}

def pkg::install($name $[number], $flatpak $[bool], $depth $[number], $out $[number]) -> $[number] :: {
    if $depth > 4 :: {
        pkg::error($name, raw::static(->text:"dependency chain is too deep"))
        return 1
    }
    $entry = pkg::find($name)
    if $entry ~ 0 :: {
        pkg::error($name, raw::static(->text:"no such package, try search"))
        return 1
    }
    $short = pkg::name_of($entry)
    $kind = pkg::field($entry, raw::static(->text:"kind"))
    $reason = pkg::field($entry, raw::static(->text:"unavailable"))
    $depends = pkg::field($entry, raw::static(->text:"depends"))
    $status = 0
    if pkg::valid($short) == false :: {
        pkg::error($short, raw::static(->text:"invalid package name"))
        $status = 1
    } else if mem::u8($reason) !~ 0 :: {
        pkg::error($short, raw::static(->text:"cannot be installed on FOS"))
        sh::say(2, $reason)
        $status = 1
    } else if $depth ~ 0 and pkg::is_flatpak($kind) !~ $flatpak :: {
        if $flatpak :: {
            pkg::error($short, raw::static(->text:"is a formula, use brew"))
        } else :: {
            pkg::error($short, raw::static(->text:"is a flatpak, use flatpak"))
        }
        $status = 1
    } else if pkg::installed($short) !~ 0 :: {
        if $depth ~ 0 :: {
            buf::str($out, $short)
            buf::lit($out, raw::static(->text:" is already installed\n"))
        }
    } else :: {
        $i = 0
        while mem::u8($depends + $i) !~ 0 and $status ~ 0 :: {
            $from = $i
            while mem::u8($depends + $i) !~ 0 and mem::u8($depends + $i) !~ 32 :: {
                $i += 1
            }
            if $i > $from :: {
                $dependency = cs::dup($depends + $from, $i - $from)
                $status = pkg::install($dependency, $flatpak, $depth + 1, $out)
                heap::free($dependency)
            }
            while mem::u8($depends + $i) ~ 32 :: {
                $i += 1
            }
        }
        if $status ~ 0 :: {
            $manifest = buf::new()
            pkg::copy_field($entry, $manifest, raw::static(->text:"version"))
            pkg::copy_field($entry, $manifest, raw::static(->text:"kind"))
            pkg::copy_field($entry, $manifest, raw::static(->text:"id"))
            pkg::copy_field($entry, $manifest, raw::static(->text:"depends"))
            pkg::copy_field($entry, $manifest, raw::static(->text:"exec"))
            $saved = $fs_elevated
            $fs_elevated = true
            if pkg::files($entry, $manifest, false) and pkg::files($entry, $manifest, true) :: {
                $record = pkg::path(raw::static(->text:"/var/lib/pkg/installed/"), $short)
                vfs::save(buf::data($record), buf::data($manifest), buf::len($manifest), false)
                buf::free($record)
                buf::lit($out, raw::static(->text:"installed "))
                buf::str($out, $short)
                buf::line($out)
            } else :: {
                $status = 1
            }
            $fs_elevated = $saved
            buf::free($manifest)
        }
    }
    heap::free($short)
    heap::free($kind)
    heap::free($reason)
    heap::free($depends)
    heap::free($entry)
    return $status
}

def pkg::resolve_installed($name $[number]) -> $[number] :: {
    $n = 0
    if pkg::valid($name) :: {
        $n = pkg::installed($name)
    }
    if $n !~ 0 :: {
        return $n
    }
    $n = vfs::child(pkg::node(raw::static(->text:"/var/lib/pkg/installed"), 0))
    while $n !~ 0 :: {
        $id = pkg::installed_field($n, raw::static(->text:"id"))
        $match = cs::eq($id, $name)
        heap::free($id)
        if $match :: {
            return $n
        }
        $n = vfs::next($n)
    }
    return 0
}

def pkg::has_word($list $[number], $word $[number]) -> $[bool] :: {
    $i = 0
    $length = cs::len($word)
    while mem::u8($list + $i) !~ 0 :: {
        $from = $i
        while mem::u8($list + $i) !~ 0 and mem::u8($list + $i) !~ 32 :: {
            $i += 1
        }
        if $i - $from ~ $length and cs::starts($list + $from, $word) :: {
            return true
        }
        while mem::u8($list + $i) ~ 32 :: {
            $i += 1
        }
    }
    return false
}

def pkg::dependent($name $[number]) -> $[number] :: {
    $n = vfs::child(pkg::node(raw::static(->text:"/var/lib/pkg/installed"), 0))
    while $n !~ 0 :: {
        $depends = pkg::installed_field($n, raw::static(->text:"depends"))
        $found = pkg::has_word($depends, $name)
        heap::free($depends)
        if $found :: {
            return vfs::name($n)
        }
        $n = vfs::next($n)
    }
    return 0
}

def pkg::remove($name $[number], $flatpak $[bool], $force $[bool], $out $[number]) -> $[number] :: {
    $record = pkg::resolve_installed($name)
    if $record ~ 0 :: {
        pkg::error($name, raw::static(->text:"not installed"))
        return 1
    }
    $kind = pkg::installed_field($record, raw::static(->text:"kind"))
    $wrong = pkg::is_flatpak($kind) !~ $flatpak
    heap::free($kind)
    if $wrong :: {
        pkg::error($name, raw::static(->text:"belongs to the other package manager"))
        return 1
    }
    $short = vfs::name($record)
    if $force == false and pkg::dependent($short) !~ 0 :: {
        sh::warn(cs::z(raw::static(->text:"still required by\u{0}")), pkg::dependent($short), raw::static(->text:"remove that first"))
        return 1
    }
    $text = cs::dup(vfs::data($record), vfs::size($record))
    $saved = $fs_elevated
    $fs_elevated = true
    $at = 0
    while mem::u8($text + $at) !~ 0 :: {
        if cs::starts($text + $at, cs::z(raw::static(->text:"file: \u{0}"))) :: {
            $from = $at + 6
            $path = cs::dup($text + $from, pkg::line_end($text, $from) - $from)
            $file = vfs::resolve($path)
            if $file !~ 0 and pkg::safe_path($path) :: {
                $dir = vfs::parent($file)
                vfs::remove($file)
                if vfs::child($dir) ~ 0 and cs::is(vfs::name($dir), raw::static(->text:"bin")) == false and cs::is(vfs::name($dir), raw::static(->text:"share")) == false and cs::is(vfs::name($dir), raw::static(->text:"opt")) == false :: {
                    vfs::remove($dir)
                }
            }
            heap::free($path)
        }
        $at = pkg::next_line($text, $at)
    }
    buf::lit($out, raw::static(->text:"removed "))
    buf::str($out, $short)
    buf::line($out)
    vfs::remove($record)
    $fs_elevated = $saved
    heap::free($text)
    return 0
}

def pkg::search($term $[number], $flatpak $[bool], $out $[number]) :: {
    $all = buf::new()
    pkg::entries($all)
    $text = buf::data($all)
    $seen = buf::new()
    buf::put($seen, 32)
    $at = 0
    while mem::u8($text + $at) !~ 0 :: {
        if pkg::is_header($text, $at) :: {
            $end = pkg::entry_end($text, $at)
            $entry = cs::dup($text + $at, $end - $at)
            $short = pkg::name_of($entry)
            $kind = pkg::field($entry, raw::static(->text:"kind"))
            $desc = pkg::field($entry, raw::static(->text:"desc"))
            $id = pkg::field($entry, raw::static(->text:"id"))
            $key = buf::new()
            buf::put($key, 32)
            buf::str($key, $short)
            buf::put($key, 32)
            if pkg::is_flatpak($kind) ~ $flatpak and cs::contains(buf::data($seen), buf::data($key)) == false :: {
                buf::str($seen, buf::data($key) + 1)
                if $term ~ 0 or cs::contains($short, $term) or cs::contains($desc, $term) or cs::contains($id, $term) :: {
                    if $flatpak :: {
                        buf::column($out, $id, 25)
                    } else :: {
                        buf::column($out, $short, 14)
                    }
                    if pkg::installed($short) !~ 0 :: {
                        buf::lit($out, raw::static(->text:"* "))
                    } else :: {
                        buf::lit($out, raw::static(->text:"  "))
                    }
                    buf::str($out, $desc)
                    buf::line($out)
                }
            }
            buf::free($key)
            heap::free($entry)
            heap::free($short)
            heap::free($kind)
            heap::free($desc)
            heap::free($id)
            $at = $end
        } else :: {
            $at = pkg::next_line($text, $at)
        }
    }
    buf::free($seen)
    buf::free($all)
}

def pkg::info($name $[number], $out $[number]) -> $[number] :: {
    $entry = pkg::find($name)
    if $entry ~ 0 :: {
        pkg::error($name, raw::static(->text:"no such package"))
        return 1
    }
    $at = pkg::next_line($entry, 0)
    while mem::u8($entry + $at) !~ 0 and cs::starts($entry + $at, cs::z(raw::static(->text:"--- \u{0}"))) == false :: {
        sh::put_line($out, $entry + $at)
        $at = pkg::next_line($entry, $at)
    }
    $short = pkg::name_of($entry)
    if pkg::installed($short) !~ 0 :: {
        buf::lit($out, raw::static(->text:"status: installed\n"))
    } else :: {
        buf::lit($out, raw::static(->text:"status: not installed\n"))
    }
    heap::free($short)
    heap::free($entry)
    return 0
}

def pkg::list($flatpak $[bool], $out $[number]) :: {
    $n = vfs::child(pkg::node(raw::static(->text:"/var/lib/pkg/installed"), 0))
    while $n !~ 0 :: {
        $kind = pkg::installed_field($n, raw::static(->text:"kind"))
        if pkg::is_flatpak($kind) ~ $flatpak :: {
            $version = pkg::installed_field($n, raw::static(->text:"version"))
            buf::column($out, vfs::name($n), 16)
            buf::str($out, $version)
            buf::line($out)
            heap::free($version)
        }
        heap::free($kind)
        $n = vfs::next($n)
    }
}

def pkg::upgrade($flatpak $[bool], $out $[number]) -> $[number] :: {
    $n = vfs::child(pkg::node(raw::static(->text:"/var/lib/pkg/installed"), 0))
    $upgraded = 0
    $status = 0
    while $n !~ 0 :: {
        $following = vfs::next($n)
        $kind = pkg::installed_field($n, raw::static(->text:"kind"))
        $entry = pkg::find(vfs::name($n))
        if pkg::is_flatpak($kind) ~ $flatpak and $entry !~ 0 :: {
            $old = pkg::installed_field($n, raw::static(->text:"version"))
            $new = pkg::field($entry, raw::static(->text:"version"))
            $blocked = pkg::field($entry, raw::static(->text:"unavailable"))
            if cs::eq($old, $new) == false and mem::u8($blocked) ~ 0 :: {
                $name = cs::dup(vfs::name($n), cs::len(vfs::name($n)))
                if pkg::remove($name, $flatpak, true, $out) ~ 0 and pkg::install($name, $flatpak, 0, $out) ~ 0 :: {
                    $upgraded += 1
                } else :: {
                    $status = 1
                }
                heap::free($name)
                $following = 0
            }
            heap::free($old)
            heap::free($new)
            heap::free($blocked)
        }
        heap::free($kind)
        if $entry !~ 0 :: {
            heap::free($entry)
        }
        $n = $following
    }
    buf::num($out, $upgraded)
    buf::lit($out, raw::static(->text:" package(s) upgraded\n"))
    return $status
}

def pkg::tap_url() -> $[number] :: {
    return pkg::node(raw::static(->text:"/var/lib/pkg/tap"), 0)
}

def pkg::update($out $[number]) -> $[number] :: {
    ^ Remote repository updates are deliberately disabled until TLS and Ed25519
    ^ verification are available in the kernel. Never fall back to plain HTTP.
    buf::lit($out, raw::static(->text:"remote catalogs are disabled: HTTPS and Ed25519 verification are not active\n"))
    return 1
}

def pkg::tap($url $[number], $out $[number]) -> $[number] :: {
    if $url ~ 0 :: {
        $tap = pkg::tap_url()
        if $tap !~ 0 :: {
            buf::write($out, vfs::data($tap), vfs::size($tap))
            buf::line($out)
        }
        return 0
    }
    pkg::error($url, raw::static(->text:"remote catalogs are fail-closed until TLS 1.2 and Ed25519 verification are integrated"))
    return 1
}

def pkg::untap() :: {
    $saved = $fs_elevated
    $fs_elevated = true
    if pkg::tap_url() !~ 0 :: {
        vfs::remove(pkg::tap_url())
    }
    if pkg::catalog(0) !~ 0 :: {
        vfs::remove(pkg::catalog(0))
    }
    $fs_elevated = $saved
}

def pkg::run($name $[number], $argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $record = pkg::resolve_installed($name)
    if $record ~ 0 :: {
        pkg::error($name, raw::static(->text:"not installed"))
        return 1
    }
    $exec = pkg::installed_field($record, raw::static(->text:"exec"))
    $status = 1
    if mem::u8($exec) ~ 0 :: {
        pkg::error($name, raw::static(->text:"has nothing to run"))
    } else if $sh_depth < 6 :: {
        $sh_depth += 1
        sh::line($exec, $out)
        $sh_depth -= 1
        $status = $sh_status
    }
    heap::free($exec)
    return $status
}

def pkg::usage($flatpak $[bool], $out $[number]) :: {
    if $flatpak :: {
        buf::lit($out, raw::static(->text:"flatpak search [term] | info ID | install ID... | run ID\nflatpak list | uninstall ID... | update | remotes | remote-add URL\n"))
    } else :: {
        buf::lit($out, raw::static(->text:"brew search [term] | info NAME | install NAME... | uninstall NAME...\nbrew list | update | upgrade | tap URL | untap\n"))
    }
    buf::lit($out, raw::static(->text:"Packages are FOS scripts and files. Linux binaries cannot run on FOS.\n"))
}

def pkg::command($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $program = sh::arg($argv, 0)
    $flatpak = cs::is($program, raw::static(->text:"flatpak"))
    if $flatpak == false and cs::is($program, raw::static(->text:"brew")) == false :: {
        return -1
    }
    $verb = sh::operand($argc, $argv, 0, raw::static(->text:""))
    if $verb ~ 0 :: {
        pkg::usage($flatpak, $out)
        return 0
    }
    $first = sh::operand($argc, $argv, 1, raw::static(->text:""))
    $installing = cs::is($verb, raw::static(->text:"install"))
    $removing = cs::is($verb, raw::static(->text:"uninstall")) or cs::is($verb, raw::static(->text:"remove"))
    if $installing or $removing :: {
        if $first ~ 0 :: {
            pkg::usage($flatpak, $out)
            return 1
        }
        $status = 0
        $index = 1
        while sh::operand($argc, $argv, $index, raw::static(->text:"")) !~ 0 :: {
            $name = sh::operand($argc, $argv, $index, raw::static(->text:""))
            if $installing :: {
                if pkg::install($name, $flatpak, 0, $out) !~ 0 :: {
                    $status = 1
                }
            } else if pkg::remove($name, $flatpak, false, $out) !~ 0 :: {
                $status = 1
            }
            $index += 1
        }
        return $status
    }
    if cs::is($verb, raw::static(->text:"search")) or cs::is($verb, raw::static(->text:"remote-ls")) :: {
        pkg::search($first, $flatpak, $out)
        return 0
    }
    if cs::is($verb, raw::static(->text:"list")) :: {
        pkg::list($flatpak, $out)
        return 0
    }
    if cs::is($verb, raw::static(->text:"info")) and $first !~ 0 :: {
        return pkg::info($first, $out)
    }
    if cs::is($verb, raw::static(->text:"run")) and $flatpak and $first !~ 0 :: {
        return pkg::run($first, $argc, $argv, $out)
    }
    if cs::is($verb, raw::static(->text:"upgrade")) :: {
        return pkg::upgrade($flatpak, $out)
    }
    if cs::is($verb, raw::static(->text:"update")) :: {
        $status = pkg::update($out)
        if $flatpak and $status ~ 0 :: {
            return pkg::upgrade(true, $out)
        }
        return $status
    }
    if cs::is($verb, raw::static(->text:"tap")) or cs::is($verb, raw::static(->text:"remote-add")) :: {
        return pkg::tap($first, $out)
    }
    if cs::is($verb, raw::static(->text:"untap")) or cs::is($verb, raw::static(->text:"remote-delete")) :: {
        pkg::untap()
        return 0
    }
    if cs::is($verb, raw::static(->text:"remotes")) :: {
        buf::lit($out, raw::static(->text:"fos-builtin\n"))
        return pkg::tap(0, $out)
    }
    pkg::usage($flatpak, $out)
    return 1
}

def pkg::suggest($name $[number]) :: {
    $entry = pkg::find($name)
    if $entry ~ 0 :: {
        sh::warn($name, 0, raw::static(->text:"command not found"))
        return
    }
    $reason = pkg::field($entry, raw::static(->text:"unavailable"))
    $kind = pkg::field($entry, raw::static(->text:"kind"))
    if mem::u8($reason) !~ 0 :: {
        sh::warn($name, 0, raw::static(->text:"not available on FOS"))
        sh::say(2, $reason)
    } else :: {
        sh::warn($name, 0, raw::static(->text:"command not found"))
        $hint = buf::new()
        if pkg::is_flatpak($kind) :: {
            buf::lit($hint, raw::static(->text:"try: flatpak install "))
        } else :: {
            buf::lit($hint, raw::static(->text:"try: brew install "))
        }
        buf::str($hint, $name)
        app::tprint(2, buf::data($hint))
        buf::free($hint)
    }
    heap::free($reason)
    heap::free($kind)
    heap::free($entry)
}
