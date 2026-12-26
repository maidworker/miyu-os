$sh_status = 0
$sh_depth = 0
$sh_pos_argv = 0
$sh_pos_argc = 0
$sh_manual = 0
$sh_tty = false
$sh_missing = false

def sh::arg($argv $[number], $i $[number]) -> $[number] :: {
    return mem::u64($argv + $i * 8)
}

def sh::say($color $[number], $text $[number]) :: {
    $line = mem::new(128)
    $width = calc::min(->a:calc::max(->a:$app_term_cols, ->b:20), ->b:118)
    $length = cs::len($text)
    $at = 0
    while $at < $length :: {
        $take = $length - $at
        if $take > $width :: {
            $take = $width
            while $take > 1 and mem::u8($text + $at + $take) !~ 32 :: {
                $take -= 1
            }
            if $take ~ 1 :: {
                $take = $width
            }
        }
        mem::copy($line, $text + $at, $take)
        mem::put8($line + $take, 0)
        app::tprint($color, $line)
        $at += $take
        while mem::u8($text + $at) ~ 32 :: {
            $at += 1
        }
    }
    heap::free($line)
}

def sh::warn($name $[number], $subject $[number], $reason $[raw::Block]) :: {
    $b = buf::new()
    buf::str($b, $name)
    buf::lit($b, raw::static(->text:": "))
    if $subject !~ 0 :: {
        buf::str($b, $subject)
        buf::lit($b, raw::static(->text:": "))
    }
    buf::lit($b, $reason)
    sh::say(3, buf::data($b))
    buf::free($b)
}

def sh::has_flag($argc $[number], $argv $[number], $flag $[number]) -> $[bool] :: {
    for $i in 1 to $argc :: {
        $a = sh::arg($argv, $i)
        if mem::u8($a) ~ 45 and mem::u8($a + 1) !~ 45 :: {
            $j = 1
            while mem::u8($a + $j) !~ 0 :: {
                if mem::u8($a + $j) ~ $flag :: {
                    return true
                }
                $j += 1
            }
        }
    }
    return false
}

def sh::value($argc $[number], $argv $[number], $flag $[number]) -> $[number] :: {
    for $i in 1 to $argc :: {
        $a = sh::arg($argv, $i)
        if mem::u8($a) ~ 45 and mem::u8($a + 1) ~ $flag :: {
            if mem::u8($a + 2) !~ 0 :: {
                return $a + 2
            }
            if $i + 1 < $argc :: {
                return sh::arg($argv, $i + 1)
            }
        }
    }
    return 0
}

def sh::operand($argc $[number], $argv $[number], $n $[number], $valued $[raw::Block]) -> $[number] :: {
    $seen = 0
    $skip = false
    for $i in 1 to $argc :: {
        $a = sh::arg($argv, $i)
        if $skip :: {
            $skip = false
        } else if mem::u8($a) ~ 45 and mem::u8($a + 1) !~ 0 :: {
            if mem::u8($a + 2) ~ 0 and sh::in_set($valued, mem::u8($a + 1)) :: {
                $skip = true
            }
        } else :: {
            if $seen ~ $n :: {
                return $a
            }
            $seen += 1
        }
    }
    return 0
}

@unsafe
def sh::in_set($set $[raw::Block], $c $[number]) -> $[bool] :: {
    $i = 0
    while $i < raw::size(->block:$set) :: {
        if raw::load(->block:$set, ->offset:$i, ->type:"u8") ~ $c :: {
            return true
        }
        $i += 1
    }
    return false
}

def sh::is_name($c $[number]) -> $[bool] :: {
    return ($c >= 48 and $c <= 57) or ($c >= 65 and $c <= 90) or ($c >= 97 and $c <= 122) or $c ~ 95
}

def sh::env_path($name $[number]) -> $[number] :: {
    $p = buf::new()
    buf::lit($p, raw::static(->text:"/run/env/"))
    buf::str($p, $name)
    return $p
}

def sh::getenv($name $[number], $out $[number]) :: {
    $p = sh::env_path($name)
    $n = vfs::resolve(buf::data($p))
    if $n !~ 0 and vfs::is_dir($n) == false :: {
        buf::write($out, vfs::data($n), vfs::size($n))
    }
    buf::free($p)
}

def sh::setenv($name $[number], $value $[number]) :: {
    $p = sh::env_path($name)
    $saved = $fs_elevated
    $fs_elevated = true
    vfs::save(buf::data($p), $value, cs::len($value), false)
    $fs_elevated = $saved
    buf::free($p)
}

def sh::assignment($word $[number]) -> $[bool] :: {
    $i = 0
    while sh::is_name(mem::u8($word + $i)) :: {
        $i += 1
    }
    if $i ~ 0 or mem::u8($word + $i) !~ 61 :: {
        return false
    }
    mem::put8($word + $i, 0)
    sh::setenv($word, $word + $i + 1)
    mem::put8($word + $i, 61)
    return true
}

def sh::expand($text $[number], $i $[number], $word $[number]) -> $[number] :: {
    $c = mem::u8($text + $i + 1)
    if $c ~ 63 :: {
        buf::num($word, $sh_status)
        return $i + 2
    }
    if $c ~ 64 :: {
        for $k in 1 to $sh_pos_argc :: {
            if $k > 1 :: {
                buf::put($word, 32)
            }
            buf::str($word, sh::arg($sh_pos_argv, $k))
        }
        return $i + 2
    }
    if $c >= 48 and $c <= 57 :: {
        if $c - 48 < $sh_pos_argc :: {
            buf::str($word, sh::arg($sh_pos_argv, $c - 48))
        }
        return $i + 2
    }
    $length = 0
    while sh::is_name(mem::u8($text + $i + 1 + $length)) :: {
        $length += 1
    }
    if $length ~ 0 :: {
        buf::put($word, 36)
        return $i + 1
    }
    $name = cs::dup($text + $i + 1, $length)
    sh::getenv($name, $word)
    heap::free($name)
    return $i + 1 + $length
}

def sh::match($pattern $[number], $name $[number]) -> $[bool] :: {
    $p = mem::u8($pattern)
    if $p ~ 0 :: {
        return mem::u8($name) ~ 0
    }
    if $p ~ 42 :: {
        if sh::match($pattern + 1, $name) :: {
            return true
        }
        return mem::u8($name) !~ 0 and sh::match($pattern, $name + 1)
    }
    if mem::u8($name) ~ 0 :: {
        return false
    }
    if $p !~ 63 and $p !~ mem::u8($name) :: {
        return false
    }
    return sh::match($pattern + 1, $name + 1)
}

def sh::push($tokens $[number], $count $[number], $value $[number], $kind $[number]) -> $[number] :: {
    if $count >= 64 :: {
        heap::free($value)
        return $count
    }
    mem::put64($tokens + $count * 16, $value)
    mem::put32($tokens + $count * 16 + 8, $kind)
    return $count + 1
}

def sh::glob($tokens $[number], $count $[number], $word $[number]) -> $[number] :: {
    $path = buf::data($word)
    $slash = buf::len($word) - 1
    while $slash >= 0 and mem::u8($path + $slash) !~ 47 :: {
        $slash -= 1
    }
    $dir = $fs_cwd
    if $slash ~ 0 :: {
        $dir = $fs_root
    } else if $slash > 0 :: {
        mem::put8($path + $slash, 0)
        $dir = vfs::resolve($path)
        mem::put8($path + $slash, 47)
    }
    $pattern = $path + $slash + 1
    $found = 0
    if $dir !~ 0 and vfs::is_dir($dir) :: {
        $n = vfs::child($dir)
        while $n !~ 0 :: {
            if (mem::u8(vfs::name($n)) !~ 46 or mem::u8($pattern) ~ 46) and sh::match($pattern, vfs::name($n)) :: {
                $full = buf::new()
                buf::write($full, $path, $slash + 1)
                buf::str($full, vfs::name($n))
                $count = sh::push($tokens, $count, cs::dup(buf::data($full), buf::len($full)), 0)
                buf::free($full)
                $found += 1
            }
            $n = vfs::next($n)
        }
    }
    if $found ~ 0 :: {
        $count = sh::push($tokens, $count, cs::dup($path, buf::len($word)), 0)
    }
    return $count
}

def sh::tokenize($text $[number], $tokens $[number]) -> $[number] :: {
    $count = 0
    $word = buf::new()
    $active = false
    $wild = false
    $i = 0
    $done = false
    while $done == false :: {
        $c = mem::u8($text + $i)
        if $c ~ 0 or $c ~ 32 or $c ~ 9 or $c ~ 124 or $c ~ 60 or $c ~ 62 :: {
            if $active or buf::len($word) > 0 :: {
                if $wild :: {
                    $count = sh::glob($tokens, $count, $word)
                } else :: {
                    $count = sh::push($tokens, $count, cs::dup(buf::data($word), buf::len($word)), 0)
                }
            }
            buf::clear($word)
            $active = false
            $wild = false
            if $c ~ 0 :: {
                $done = true
            } else if $c ~ 124 :: {
                $count = sh::push($tokens, $count, 0, 1)
                $i += 1
            } else if $c ~ 60 :: {
                $count = sh::push($tokens, $count, 0, 4)
                $i += 1
            } else if $c ~ 62 :: {
                if mem::u8($text + $i + 1) ~ 62 :: {
                    $count = sh::push($tokens, $count, 0, 3)
                    $i += 2
                } else :: {
                    $count = sh::push($tokens, $count, 0, 2)
                    $i += 1
                }
            } else :: {
                $i += 1
            }
        } else if $c ~ 39 :: {
            $active = true
            $i += 1
            while mem::u8($text + $i) !~ 0 and mem::u8($text + $i) !~ 39 :: {
                buf::put($word, mem::u8($text + $i))
                $i += 1
            }
            if mem::u8($text + $i) ~ 39 :: {
                $i += 1
            }
        } else if $c ~ 34 :: {
            $active = true
            $i += 1
            while mem::u8($text + $i) !~ 0 and mem::u8($text + $i) !~ 34 :: {
                $q = mem::u8($text + $i)
                $following = mem::u8($text + $i + 1)
                if $q ~ 92 and ($following ~ 34 or $following ~ 92 or $following ~ 36) :: {
                    buf::put($word, $following)
                    $i += 2
                } else if $q ~ 36 :: {
                    $i = sh::expand($text, $i, $word)
                } else :: {
                    buf::put($word, $q)
                    $i += 1
                }
            }
            if mem::u8($text + $i) ~ 34 :: {
                $i += 1
            }
        } else if $c ~ 92 and mem::u8($text + $i + 1) !~ 0 :: {
            buf::put($word, mem::u8($text + $i + 1))
            $active = true
            $i += 2
        } else if $c ~ 36 :: {
            $i = sh::expand($text, $i, $word)
        } else if $c ~ 35 and $active == false and buf::len($word) ~ 0 :: {
            $i += cs::len($text + $i)
        } else if $c ~ 126 and buf::len($word) ~ 0 and (mem::u8($text + $i + 1) ~ 0 or mem::u8($text + $i + 1) ~ 47 or mem::u8($text + $i + 1) ~ 32) :: {
            buf::lit($word, raw::static(->text:"/home/fos"))
            $i += 1
        } else :: {
            if $c ~ 42 or $c ~ 63 :: {
                $wild = true
            }
            buf::put($word, $c)
            $i += 1
        }
    }
    buf::free($word)
    return $count
}

def sh::pipeline($text $[number], $out $[number]) -> $[number] :: {
    $tokens = mem::new(1024)
    $argv = mem::new(520)
    $count = sh::tokenize($text, $tokens)
    $input = buf::new()
    $status = 0
    $i = 0
    while $i < $count :: {
        $argc = 0
        $target = 0
        $source = 0
        $append = false
        $broken = false
        $piped = false
        while $i < $count and $piped == false :: {
            $kind = mem::u32($tokens + $i * 16 + 8)
            if $kind ~ 0 :: {
                if $argc < 64 :: {
                    mem::put64($argv + $argc * 8, mem::u64($tokens + $i * 16))
                    $argc += 1
                }
            } else if $kind ~ 1 :: {
                $piped = true
            } else if $i + 1 < $count and mem::u32($tokens + ($i + 1) * 16 + 8) ~ 0 :: {
                $i += 1
                if $kind ~ 4 :: {
                    $source = mem::u64($tokens + $i * 16)
                } else :: {
                    $target = mem::u64($tokens + $i * 16)
                    $append = $kind ~ 3
                }
            } else :: {
                $broken = true
            }
            $i += 1
        }
        $result = buf::new()
        if $source !~ 0 :: {
            $file = vfs::resolve($source)
            buf::clear($input)
            if $file ~ 0 or vfs::is_dir($file) :: {
                sh::warn(cs::z(raw::static(->text:"fsh\u{0}")), $source, raw::static(->text:"no such file"))
                $broken = true
            } else :: {
                buf::write($input, vfs::data($file), vfs::size($file))
            }
        }
        if $broken :: {
            if $source ~ 0 :: {
                sh::warn(cs::z(raw::static(->text:"fsh\u{0}")), 0, raw::static(->text:"syntax error near redirection"))
            }
            $status = 2
            $i = $count
        } else :: {
            $sh_tty = $piped == false and $target ~ 0
            $status = sh::command($argc, $argv, $input, $result)
            buf::clear($input)
            if $target !~ 0 :: {
                if cs::is($target, raw::static(->text:"/dev/null")) == false and vfs::save($target, buf::data($result), buf::len($result), $append) == false :: {
                    sh::warn(cs::z(raw::static(->text:"fsh\u{0}")), $target, raw::static(->text:"cannot write (try sudo tee)"))
                    $status = 1
                }
            } else if $piped :: {
                buf::write($input, buf::data($result), buf::len($result))
            } else :: {
                buf::write($out, buf::data($result), buf::len($result))
            }
        }
        buf::free($result)
    }
    for $k in 0 to $count :: {
        heap::free(mem::u64($tokens + $k * 16))
    }
    buf::free($input)
    heap::free($tokens)
    heap::free($argv)
    return $status
}

def sh::line($text $[number], $out $[number]) :: {
    $start = 0
    $i = 0
    $quote = 0
    $gate = 0
    $done = false
    while $done == false :: {
        $c = mem::u8($text + $i)
        $width = 0
        $next_gate = 0
        if $c ~ 0 :: {
            $done = true
            $width = 1
        } else if $quote !~ 0 :: {
            if $c ~ $quote :: {
                $quote = 0
            }
        } else if $c ~ 34 or $c ~ 39 :: {
            $quote = $c
        } else if $c ~ 92 and mem::u8($text + $i + 1) !~ 0 :: {
            $i += 1
        } else if $c ~ 59 :: {
            $width = 1
        } else if $c ~ 38 and mem::u8($text + $i + 1) ~ 38 :: {
            $width = 2
            $next_gate = 1
        } else if $c ~ 124 and mem::u8($text + $i + 1) ~ 124 :: {
            $width = 2
            $next_gate = 2
        }
        if $width > 0 :: {
            if $gate ~ 0 or ($gate ~ 1 and $sh_status ~ 0) or ($gate ~ 2 and $sh_status !~ 0) :: {
                $segment = cs::dup($text + $start, $i - $start)
                if cs::len($segment) > 0 :: {
                    $sh_status = sh::pipeline($segment, $out)
                }
                heap::free($segment)
            }
            $gate = $next_gate
            $i += $width
            $start = $i
        } else :: {
            $i += 1
        }
    }
}

def sh::script($node $[number], $argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    if $sh_depth >= 6 :: {
        sh::warn(sh::arg($argv, 0), 0, raw::static(->text:"scripts nested too deeply"))
        return 1
    }
    $saved_argv = $sh_pos_argv
    $saved_argc = $sh_pos_argc
    $sh_pos_argv = $argv
    $sh_pos_argc = $argc
    $sh_depth += 1
    $text = cs::dup(vfs::data($node), vfs::size($node))
    $length = vfs::size($node)
    $start = 0
    $sh_status = 0
    for $i in 0 to $length + 1 :: {
        if mem::u8($text + $i) ~ 10 or $i ~ $length :: {
            mem::put8($text + $i, 0)
            if $i > $start :: {
                sh::line($text + $start, $out)
            }
            $start = $i + 1
        }
    }
    heap::free($text)
    $sh_depth -= 1
    $sh_pos_argv = $saved_argv
    $sh_pos_argc = $saved_argc
    return $sh_status
}

def sh::installed($name $[number]) -> $[number] :: {
    $p = buf::new()
    buf::lit($p, raw::static(->text:"/usr/bin/"))
    buf::str($p, $name)
    $n = vfs::resolve(buf::data($p))
    buf::free($p)
    if $n !~ 0 and vfs::is_dir($n) :: {
        return 0
    }
    return $n
}

def sh::command($argc $[number], $argv $[number], $input $[number], $out $[number]) -> $[number] :: {
    if $argc ~ 0 :: {
        return 0
    }
    $name = sh::arg($argv, 0)
    if $argc ~ 1 and sh::assignment($name) :: {
        return 0
    }
    $status = sh::builtin($argc, $argv, $input, $out)
    if $status >= 0 :: {
        return $status
    }
    $status = cmd::files($argc, $argv, $input, $out)
    if $status >= 0 :: {
        return $status
    }
    $status = cmd::text($argc, $argv, $input, $out)
    if $status >= 0 :: {
        return $status
    }
    $status = net::command($argc, $argv, $input, $out)
    if $status >= 0 :: {
        return $status
    }
    $status = proc::command($argc, $argv, $out)
    if $status >= 0 :: {
        return $status
    }
    $status = pkg::command($argc, $argv, $out)
    if $status >= 0 :: {
        return $status
    }
    $program = sh::installed($name)
    if $program !~ 0 :: {
        if vfs::size($program) >= 9 and cs::starts(vfs::data($program), cs::z(raw::static(->text:"#!builtin\u{0}"))) :: {
            $status = cmd::extra($argc, $argv, $input, $out)
            if $status >= 0 :: {
                return $status
            }
        }
        return sh::script($program, $argc, $argv, $out)
    }
    pkg::suggest($name)
    return 127
}

def sh::manual() -> $[number] :: {
    if $sh_manual !~ 0 :: {
        return buf::data($sh_manual)
    }
    $sh_manual = buf::new()
    $m = $sh_manual
    buf::lit($m, raw::static(->text:"spawn /path/to/elf           queue a trusted static ELF64 process
run /path/to/elf             start queued processes and run this ELF64 program in ring 3\nsync                        save persistent files to disk\nls [-la] [path...]          list directory contents\ncd [dir]                    change directory\npwd                         print working directory\nmkdir [-p] dir...           create directories\nrmdir dir...                remove empty directories\nrm [-rf] path...            remove files or directories\ncp [-r] source... dest      copy files\nmv source... dest           move or rename\ntouch file...               create empty files\nstat path...                show file details\ndu [path...]                show disk usage\ndf                          show filesystem usage\nfind [dir] [-name pattern]  search for files\n"))
    buf::lit($m, raw::static(->text:"cat [-n] [file...]          print files\nhead [-n N] [file...]       first lines\ntail [-n N] [file...]       last lines\nless [file]                 print a file, PgUp scrolls\nmore [file]                 same as less\nwc [-lwc] [file...]         count lines, words, bytes\ngrep [-ivnc] text [file...] print matching lines (plain text)\nsort [-rnu] [file...]       sort lines\nuniq [-c] [file]            collapse repeated lines\ncut -d C -f N [file...]     select a field\ntr [-d] set1 [set2]         translate or delete characters\ntee [-a] file...            copy input to files\nrev [file...]               reverse each line\nnl [file...]                number lines\nhexdump [file]              show bytes\nshuf [-n N] [file]          pick random lines\n"))
    buf::lit($m, raw::static(->text:"seq [first] last            print a number range\necho [-n] text              print text\nsh file [args]              run a script\nsource file                 run a script\nhistory                     recent commands\nenv                         list variables\nexport NAME=value           set a variable\nunset NAME                  remove a variable\ntest -e|-f|-d|-n|-z value   check a condition, also [ ]\nbasename path               last part of a path\ndirname path                directory of a path\nwhich command               locate a command\ntype command                describe a command\nman command                 show usage\nhelp                        list commands\nclear                       clear the terminal\nsudo [command]              run as root\nsu                          start a root session\nexit                        leave root session or close terminal\n"))
    buf::lit($m, raw::static(->text:"whoami                      current user\nid                          user identity\nhostname                    system name\nuname [-a]                  kernel information\ndate                        date and time\ncal                         this month\nuptime                      time since start\nfree                        memory usage\nps                          open windows\nkill pid                    close a window\nsleep seconds               pause, 10 seconds maximum\nlscpu                       processor details\nlspci                       PCI devices\ninfo                        system summary\n"))
    buf::lit($m, raw::static(->text:"ifconfig                    network interface\nip addr|route|neigh         addresses, routes, ARP table\nping [-c N] host            ICMP echo\nnslookup host               resolve a name\nhost host                   resolve a name\ndig host                    resolve a name\narp                         ARP table\ncurl [-sI] [-o file] url    fetch over HTTP\nwget [-O file] url          download over HTTP\nfetch url                   same as curl\nnetwork                     same as ifconfig\n"))
    buf::lit($m, raw::static(->text:"brew command                package manager, brew help\nflatpak command             app packages, flatpak help\ntheme light|dark            desktop theme\naccent color                blue teal green orange red purple\nwallpaper                   next wallpaper\nopen app                    terminal files monitor tasks settings about\nreboot                      restart\npoweroff                    shut down\nshutdown                    shut down\npanic                       test the crash screen\n"))
    return buf::data($m)
}

def sh::manual_line($name $[number]) -> $[number] :: {
    $m = sh::manual()
    $length = cs::len($name)
    while mem::u8($m) !~ 0 :: {
        $i = 0
        while $i < $length and mem::u8($m + $i) ~ mem::u8($name + $i) :: {
            $i += 1
        }
        if $i ~ $length and mem::u8($m + $i) ~ 32 :: {
            return $m
        }
        while mem::u8($m) !~ 0 and mem::u8($m) !~ 10 :: {
            $m += 1
        }
        if mem::u8($m) ~ 10 :: {
            $m += 1
        }
    }
    return 0
}

def sh::put_line($out $[number], $from $[number]) :: {
    while mem::u8($from) !~ 0 and mem::u8($from) !~ 10 :: {
        buf::put($out, mem::u8($from))
        $from += 1
    }
    buf::line($out)
}

def sh::help($out $[number]) :: {
    buf::lit($out, raw::static(->text:"Files    ls cd pwd mkdir rmdir rm cp mv touch stat du df find\n"))
    buf::lit($out, raw::static(->text:"Text     cat head tail less wc grep sort uniq cut tr tee rev nl hexdump shuf\n"))
    buf::lit($out, raw::static(->text:"Shell    echo seq sh source history env export unset which type man clear test\n         basename dirname\n"))
    buf::lit($out, raw::static(->text:"System   sudo su exit whoami id hostname uname date cal uptime free ps kill run\n"))
    buf::lit($out, raw::static(->text:"         sleep lscpu lspci info reboot poweroff shutdown panic\n"))
    buf::lit($out, raw::static(->text:"Network  ifconfig ip ping nslookup host dig arp curl wget\n"))
    buf::lit($out, raw::static(->text:"Packages brew flatpak\n"))
    buf::lit($out, raw::static(->text:"Desktop  theme accent wallpaper open\n"))
    buf::lit($out, raw::static(->text:"Operators | > >> < ; && ||   wildcards * ?   Tab completes, man NAME explains\n"))
}

def sh::date($out $[number]) :: {
    os::rtc($app_time)
    buf::pad_num($out, mem::i32($app_time + 20), 4, 48)
    buf::put($out, 45)
    buf::pad_num($out, mem::i32($app_time + 16), 2, 48)
    buf::put($out, 45)
    buf::pad_num($out, mem::i32($app_time + 12), 2, 48)
    buf::put($out, 32)
    buf::pad_num($out, mem::i32($app_time), 2, 48)
    buf::put($out, 58)
    buf::pad_num($out, mem::i32($app_time + 4), 2, 48)
    buf::put($out, 58)
    buf::pad_num($out, mem::i32($app_time + 8), 2, 48)
    buf::lit($out, raw::static(->text:" UTC\n"))
}

def sh::cal($out $[number]) :: {
    os::rtc($app_time)
    $month = mem::i32($app_time + 16)
    $year = mem::i32($app_time + 20)
    $today = mem::i32($app_time + 12)
    $y = $year
    if $month < 3 :: {
        $y -= 1
    }
    $first = ((23 * $month) // 9 + 1 + 4 + $y + $y // 4 - $y // 100 + $y // 400) % 7
    if $month >= 3 :: {
        $first = ($first + 5) % 7
    } else :: {
        $first = ($first + 1) % 7
    }
    $days = 31
    if $month ~ 4 or $month ~ 6 or $month ~ 9 or $month ~ 11 :: {
        $days = 30
    }
    if $month ~ 2 :: {
        $days = 28
        if $year % 4 ~ 0 and ($year % 100 !~ 0 or $year % 400 ~ 0) :: {
            $days = 29
        }
    }
    buf::lit($out, raw::static(->text:"      "))
    buf::pad_num($out, $year, 4, 48)
    buf::put($out, 45)
    buf::pad_num($out, $month, 2, 48)
    buf::lit($out, raw::static(->text:"\nSu Mo Tu We Th Fr Sa\n"))
    for $i in 0 to $first :: {
        buf::lit($out, raw::static(->text:"   "))
    }
    for $d in 1 to $days + 1 :: {
        buf::pad_num($out, $d, 2, 32)
        if ($first + $d) % 7 ~ 0 or $d ~ $days :: {
            buf::line($out)
        } else if $d ~ $today :: {
            buf::put($out, 42)
        } else :: {
            buf::put($out, 32)
        }
    }
}

def sh::uptime($out $[number]) :: {
    $seconds = app::seconds_up()
    buf::lit($out, raw::static(->text:"up "))
    buf::num($out, $seconds // 60)
    buf::lit($out, raw::static(->text:" min "))
    buf::num($out, $seconds % 60)
    buf::lit($out, raw::static(->text:" s\n"))
}

def sh::kib($out $[number], $kib $[number]) :: {
    $b = mem::new(32)
    txt::begin($b, 32)
    txt::kib($kib)
    buf::str($out, $b)
    heap::free($b)
}

def sh::free($out $[number]) :: {
    os::sysinfo($app_si)
    buf::lit($out, raw::static(->text:"usable RAM   "))
    sh::kib($out, mem::u64($app_si + 72))
    buf::lit($out, raw::static(->text:"\nheap total   "))
    sh::kib($out, heap::size() // 1024)
    buf::lit($out, raw::static(->text:"\nheap used    "))
    sh::kib($out, heap::used() // 1024)
    buf::lit($out, raw::static(->text:"\nheap free    "))
    sh::kib($out, (heap::size() - heap::used()) // 1024)
    buf::line($out)
}

def sh::lscpu($out $[number]) :: {
    os::sysinfo($app_si)
    buf::lit($out, raw::static(->text:"Architecture  x86_64\nModel         "))
    buf::str($out, app::brand(cs::z(raw::static(->text:"unknown\u{0}"))))
    buf::lit($out, raw::static(->text:"\nVendor        "))
    buf::str($out, $app_si)
    buf::lit($out, raw::static(->text:"\nTSC MHz       "))
    buf::num($out, mem::u64($app_si + 120) // 1000)
    buf::lit($out, raw::static(->text:"\nFlags        "))
    txt::begin($app_out, 110)
    app::feature(1, raw::static(->text:" sse2"))
    app::feature(2, raw::static(->text:" sse4.1"))
    app::feature(4, raw::static(->text:" sse4.2"))
    app::feature(8, raw::static(->text:" avx"))
    app::feature(16, raw::static(->text:" avx2"))
    app::feature(32, raw::static(->text:" nx"))
    app::feature(64, raw::static(->text:" pat"))
    app::feature(512, raw::static(->text:" 1gb-pages"))
    buf::str($out, $app_out)
    buf::line($out)
}

def sh::info($out $[number]) :: {
    os::sysinfo($app_si)
    buf::lit($out, raw::static(->text:"FOS "))
    buf::str($out, app::version())
    buf::lit($out, raw::static(->text:" on "))
    buf::str($out, app::brand(cs::z(raw::static(->text:"unknown CPU\u{0}"))))
    buf::lit($out, raw::static(->text:"\nMemory   "))
    sh::kib($out, mem::u64($app_si + 72))
    buf::lit($out, raw::static(->text:" usable\nDisplay  "))
    buf::num($out, mem::i32($app_si + 96))
    buf::put($out, 120)
    buf::num($out, mem::i32($app_si + 100))
    buf::put($out, 32)
    buf::num($out, mem::i32($app_si + 108))
    buf::lit($out, raw::static(->text:"bpp"))
    if mem::i32($app_si + 112) !~ 0 :: {
        buf::lit($out, raw::static(->text:" write-combining"))
    }
    buf::lit($out, raw::static(->text:"\nAssets   "))
    buf::num($out, os::module_count())
    buf::lit($out, raw::static(->text:" boot modules\n"))
}

def sh::ps($out $[number]) :: {
    buf::lit($out, raw::static(->text:"PID  NAME\n"))
    for $i in 0 to 6 :: {
        $w = win::at($i)
        if win::open($w) :: {
            buf::pad_num($out, $i + 1, 3, 32)
            buf::lit($out, raw::static(->text:"  "))
            buf::str($out, app::name(win::app($w)))
            buf::line($out)
        }
    }
}

def sh::history($out $[number]) :: {
    $count = mem::i32($app_state + 8)
    $i = $count - 1
    while $i >= 0 :: {
        buf::pad_num($out, $count - $i, 4, 32)
        buf::lit($out, raw::static(->text:"  "))
        buf::str($out, $app_hist + $i * 256)
        buf::line($out)
        $i -= 1
    }
}

def sh::env($out $[number]) :: {
    $n = vfs::child(vfs::resolve(cs::z(raw::static(->text:"/run/env\u{0}"))))
    while $n !~ 0 :: {
        buf::str($out, vfs::name($n))
        buf::put($out, 61)
        buf::write($out, vfs::data($n), vfs::size($n))
        buf::line($out)
        $n = vfs::next($n)
    }
}

def sh::which($name $[number], $describe $[bool], $out $[number]) -> $[number] :: {
    if sh::installed($name) !~ 0 :: {
        if $describe :: {
            buf::str($out, $name)
            buf::lit($out, raw::static(->text:" is "))
        }
        buf::lit($out, raw::static(->text:"/usr/bin/"))
        buf::str($out, $name)
        buf::line($out)
        return 0
    }
    if sh::manual_line($name) !~ 0 :: {
        buf::str($out, $name)
        if $describe :: {
            buf::lit($out, raw::static(->text:" is a shell builtin\n"))
        } else :: {
            buf::lit($out, raw::static(->text:": shell builtin\n"))
        }
        return 0
    }
    return 1
}

def sh::test($argc $[number], $argv $[number]) -> $[number] :: {
    $end = $argc
    if cs::is(sh::arg($argv, 0), raw::static(->text:"[")) :: {
        if $argc < 2 or cs::is(sh::arg($argv, $argc - 1), raw::static(->text:"]")) == false :: {
            sh::warn(sh::arg($argv, 0), 0, raw::static(->text:"missing ]"))
            return 2
        }
        $end = $argc - 1
    }
    $result = false
    if $end ~ 2 :: {
        $result = mem::u8(sh::arg($argv, 1)) !~ 0
    } else if $end ~ 3 :: {
        $op = sh::arg($argv, 1)
        $value = sh::arg($argv, 2)
        $node = vfs::resolve($value)
        if cs::is($op, raw::static(->text:"-n")) :: {
            $result = mem::u8($value) !~ 0
        } else if cs::is($op, raw::static(->text:"-z")) :: {
            $result = mem::u8($value) ~ 0
        } else if cs::is($op, raw::static(->text:"-e")) :: {
            $result = $node !~ 0
        } else if cs::is($op, raw::static(->text:"-f")) :: {
            $result = $node !~ 0 and vfs::is_dir($node) == false
        } else if cs::is($op, raw::static(->text:"-d")) :: {
            $result = $node !~ 0 and vfs::is_dir($node)
        } else if cs::is($op, raw::static(->text:"!")) :: {
            $result = mem::u8($value) ~ 0
        } else :: {
            return 2
        }
    } else if $end ~ 4 :: {
        $op = sh::arg($argv, 2)
        if cs::is($op, raw::static(->text:"=")) :: {
            $result = cs::eq(sh::arg($argv, 1), sh::arg($argv, 3))
        } else if cs::is($op, raw::static(->text:"!=")) :: {
            $result = cs::eq(sh::arg($argv, 1), sh::arg($argv, 3)) == false
        } else :: {
            return 2
        }
    }
    if $result :: {
        return 0
    }
    return 1
}

def sh::base($path $[number], $directory $[bool], $out $[number]) :: {
    $end = cs::len($path)
    while $end > 1 and mem::u8($path + $end - 1) ~ 47 :: {
        $end -= 1
    }
    $start = $end
    while $start > 0 and mem::u8($path + $start - 1) !~ 47 :: {
        $start -= 1
    }
    if $directory :: {
        if $start ~ 0 :: {
            buf::put($out, 46)
        } else if $start ~ 1 :: {
            buf::put($out, 47)
        } else :: {
            buf::write($out, $path, $start - 1)
        }
    } else :: {
        buf::write($out, $path + $start, $end - $start)
    }
    buf::line($out)
}

@unsafe
def sh::builtin($argc $[number], $argv $[number], $input $[number], $out $[number]) -> $[number] :: {
    $name = sh::arg($argv, 0)
    $first = 0
    if $argc > 1 :: {
        $first = sh::arg($argv, 1)
    }
    if cs::is($name, raw::static(->text:"test")) or cs::is($name, raw::static(->text:"[")) :: {
        return sh::test($argc, $argv)
    } else if cs::is($name, raw::static(->text:"basename")) or cs::is($name, raw::static(->text:"dirname")) :: {
        if $first ~ 0 :: {
            sh::warn($name, 0, raw::static(->text:"missing path"))
            return 1
        }
        sh::base($first, cs::is($name, raw::static(->text:"dirname")), $out)
    } else if cs::is($name, raw::static(->text:"help")) :: {
        sh::help($out)
    } else if cs::is($name, raw::static(->text:"man")) :: {
        $line = 0
        if $first !~ 0 :: {
            $line = sh::manual_line($first)
        }
        if $line ~ 0 :: {
            sh::warn($name, $first, raw::static(->text:"no manual entry"))
            return 1
        }
        sh::put_line($out, $line)
    } else if cs::is($name, raw::static(->text:"sync")) :: {
        if persist::sync() :: {
            buf::lit($out, raw::static(->text:"FOS: filesystem snapshot saved.\n"))
            return 0
        }
        buf::lit($out, raw::static(->text:"sync: no writable block device or snapshot failed\n"))
        return 1
    } else if cs::is($name, raw::static(->text:"clear")) :: {
        mem::puti($app_tl_n, 0)
        buf::clear($out)
    } else if cs::is($name, raw::static(->text:"history")) :: {
        sh::history($out)
    } else if cs::is($name, raw::static(->text:"env")) :: {
        sh::env($out)
    } else if cs::is($name, raw::static(->text:"export")) :: {
        if $first ~ 0 :: {
            sh::env($out)
        } else if sh::assignment($first) == false :: {
            sh::warn($name, $first, raw::static(->text:"expected NAME=value"))
            return 1
        }
    } else if cs::is($name, raw::static(->text:"unset")) :: {
        if $first !~ 0 :: {
            $p = sh::env_path($first)
            $n = vfs::resolve(buf::data($p))
            if $n !~ 0 and vfs::is_dir($n) == false :: {
                vfs::remove($n)
            }
            buf::free($p)
        }
    } else if cs::is($name, raw::static(->text:"which")) or cs::is($name, raw::static(->text:"type")) :: {
        if $first ~ 0 :: {
            return 1
        }
        return sh::which($first, cs::is($name, raw::static(->text:"type")), $out)
    } else if cs::is($name, raw::static(->text:"sh")) or cs::is($name, raw::static(->text:"source")) :: {
        $node = 0
        if $first !~ 0 :: {
            $node = vfs::resolve($first)
        }
        if $node ~ 0 or vfs::is_dir($node) :: {
            sh::warn($name, $first, raw::static(->text:"no such script"))
            return 1
        }
        return sh::script($node, $argc - 1, $argv + 8, $out)
    } else if cs::is($name, raw::static(->text:"sudo")) or cs::is($name, raw::static(->text:"su")) :: {
        if $argc ~ 1 or cs::is($first, raw::static(->text:"-s")) or cs::is($first, raw::static(->text:"-i")) :: {
            $fs_elevated = true
            app::tprint(1, cs::z(raw::static(->text:"root session enabled; type exit to leave\u{0}")))
            return 0
        }
        $saved = $fs_elevated
        $fs_elevated = true
        $status = sh::command($argc - 1, $argv + 8, $input, $out)
        $fs_elevated = $saved
        return $status
    } else if cs::is($name, raw::static(->text:"exit")) :: {
        if $fs_elevated :: {
            $fs_elevated = false
        } else :: {
            persist::sync()
            desk::close_window(0)
        }
    } else if cs::is($name, raw::static(->text:"true")) :: {
        return 0
    } else if cs::is($name, raw::static(->text:"false")) :: {
        return 1
    } else if cs::is($name, raw::static(->text:"whoami")) :: {
        if $fs_elevated :: {
            buf::lit($out, raw::static(->text:"root\n"))
        } else :: {
            buf::lit($out, raw::static(->text:"fos\n"))
        }
    } else if cs::is($name, raw::static(->text:"id")) :: {
        if $fs_elevated :: {
            buf::lit($out, raw::static(->text:"uid=0(root) gid=0(root)\n"))
        } else :: {
            buf::lit($out, raw::static(->text:"uid=1000(fos) gid=1000(fos)\n"))
        }
    } else if cs::is($name, raw::static(->text:"hostname")) :: {
        $node = vfs::resolve(cs::z(raw::static(->text:"/etc/hostname\u{0}")))
        if $node !~ 0 :: {
            buf::write($out, vfs::data($node), vfs::size($node))
        }
    } else if cs::is($name, raw::static(->text:"uname")) :: {
        if sh::has_flag($argc, $argv, 97) :: {
            buf::lit($out, raw::static(->text:"FOS fos "))
            buf::str($out, app::version())
            buf::lit($out, raw::static(->text:" x86_64 Fabric\n"))
        } else if sh::has_flag($argc, $argv, 114) :: {
            buf::str($out, app::version())
            buf::line($out)
        } else if sh::has_flag($argc, $argv, 109) :: {
            buf::lit($out, raw::static(->text:"x86_64\n"))
        } else :: {
            buf::lit($out, raw::static(->text:"FOS\n"))
        }
    } else if cs::is($name, raw::static(->text:"date")) :: {
        sh::date($out)
    } else if cs::is($name, raw::static(->text:"cal")) :: {
        sh::cal($out)
    } else if cs::is($name, raw::static(->text:"uptime")) :: {
        sh::uptime($out)
    } else if cs::is($name, raw::static(->text:"free")) or cs::is($name, raw::static(->text:"mem")) :: {
        sh::free($out)
    } else if cs::is($name, raw::static(->text:"lscpu")) or cs::is($name, raw::static(->text:"cpu")) :: {
        sh::lscpu($out)
    } else if cs::is($name, raw::static(->text:"info")) :: {
        sh::info($out)
    } else if cs::is($name, raw::static(->text:"ps")) :: {
        sh::ps($out)
    } else if cs::is($name, raw::static(->text:"kill")) :: {
        $pid = -1
        if $first !~ 0 :: {
            $pid = cs::num($first)
        }
        if $pid < 1 or $pid > 6 :: {
            sh::warn($name, $first, raw::static(->text:"no such process"))
            return 1
        }
        if win::open(win::at($pid - 1)) == false :: {
            sh::warn($name, $first, raw::static(->text:"no such process"))
            return 1
        }
        desk::close_window($pid - 1)
    } else if cs::is($name, raw::static(->text:"sleep")) :: {
        $seconds = 0
        if $first !~ 0 :: {
            $seconds = calc::min(->a:calc::max(->a:cs::num($first), ->b:0), ->b:10)
        }
        $deadline = os::ms() + $seconds * 1000
        while os::ms() < $deadline :: {
            asm::pause()
        }
    } else if cs::is($name, raw::static(->text:"theme")) or cs::is($name, raw::static(->text:"accent")) or cs::is($name, raw::static(->text:"wallpaper")) or cs::is($name, raw::static(->text:"open")) :: {
        $operation = 14
        if cs::is($name, raw::static(->text:"theme")) :: {
            $operation = 11
        } else if cs::is($name, raw::static(->text:"accent")) :: {
            $operation = 12
        } else if cs::is($name, raw::static(->text:"wallpaper")) :: {
            $operation = 13
        }
        if $first ~ 0 :: {
            $first = cs::z(raw::static(->text:"\u{0}"))
        }
        app::cmd_set($operation, $first)
    } else if cs::is($name, raw::static(->text:"reboot")) :: {
        os::reboot()
    } else if cs::is($name, raw::static(->text:"poweroff")) or cs::is($name, raw::static(->text:"shutdown")) :: {
        os::poweroff()
    } else if cs::is($name, raw::static(->text:"panic")) :: {
        os::crash()
    } else :: {
        return -1
    }
    return 0
}

def sh::print($out $[number]) :: {
    $data = buf::data($out)
    $length = buf::len($out)
    $line = mem::new(128)
    $n = 0
    $width = calc::min(->a:calc::max(->a:$app_term_cols, ->b:20), ->b:118)
    for $i in 0 to $length :: {
        $c = mem::u8($data + $i)
        if $c ~ 10 :: {
            mem::put8($line + $n, 0)
            app::tprint(0, $line)
            $n = 0
        } else if $c !~ 13 :: {
            if $c ~ 9 :: {
                $c = 32
            } else if $c < 32 or $c > 126 :: {
                $c = 46
            }
            if $n >= $width :: {
                mem::put8($line + $n, 0)
                app::tprint(0, $line)
                $n = 0
            }
            mem::put8($line + $n, $c)
            $n += 1
        }
    }
    if $n > 0 :: {
        mem::put8($line + $n, 0)
        app::tprint(0, $line)
    }
    heap::free($line)
}

def sh::execute($command $[number]) :: {
    vfs::init()
    $text = cs::dup($command, cs::len($command))
    $out = buf::new()
    sh::line($text, $out)
    sh::print($out)
    buf::free($out)
    heap::free($text)
}

def sh::prompt($out $[number]) :: {
    vfs::init()
    if $fs_elevated :: {
        buf::lit($out, raw::static(->text:"root@fos:"))
    } else :: {
        buf::lit($out, raw::static(->text:"fos@fos:"))
    }
    if vfs::within($fs_cwd, $fs_home) :: {
        buf::put($out, 126)
        $path = buf::new()
        vfs::path($fs_cwd, $path)
        buf::str($out, buf::data($path) + 9)
        buf::free($path)
    } else :: {
        vfs::path($fs_cwd, $out)
    }
    if $fs_elevated :: {
        buf::lit($out, raw::static(->text:"# "))
    } else :: {
        buf::lit($out, raw::static(->text:"$ "))
    }
}

def sh::complete() :: {
    vfs::init()
    $length = mem::i32($app_state)
    if mem::i32($app_state + 4) !~ $length :: {
        return
    }
    $start = $length
    while $start > 0 and mem::u8($app_input + $start - 1) !~ 32 :: {
        $start -= 1
    }
    $slash = $length - 1
    while $slash >= $start and mem::u8($app_input + $slash) !~ 47 :: {
        $slash -= 1
    }
    $stem = $app_input + $slash + 1
    if $slash < $start :: {
        $stem = $app_input + $start
    }
    $stem_length = cs::len($stem)
    $list = buf::new()
    $matches = 0
    $common = 0
    $kind_dir = false
    $best = buf::new()
    $command = $start ~ 0 and $slash < 0
    if $command :: {
        $m = sh::manual()
        while mem::u8($m) !~ 0 :: {
            $n = 0
            while mem::u8($m + $n) !~ 32 and mem::u8($m + $n) !~ 0 :: {
                $n += 1
            }
            $word = cs::dup($m, $n)
            if cs::starts($word, $stem) :: {
                $common = sh::candidate($best, $word, $common, $matches)
                buf::str($list, $word)
                buf::put($list, 32)
                $matches += 1
            }
            heap::free($word)
            while mem::u8($m) !~ 0 and mem::u8($m) !~ 10 :: {
                $m += 1
            }
            if mem::u8($m) ~ 10 :: {
                $m += 1
            }
        }
    } else :: {
        $dir = $fs_cwd
        if $slash >= $start :: {
            $prefix = cs::dup($app_input + $start, $slash - $start + 1)
            $dir = vfs::resolve($prefix)
            heap::free($prefix)
        }
        if $dir !~ 0 and vfs::is_dir($dir) :: {
            $node = vfs::child($dir)
            while $node !~ 0 :: {
                if cs::starts(vfs::name($node), $stem) :: {
                    $common = sh::candidate($best, vfs::name($node), $common, $matches)
                    buf::str($list, vfs::name($node))
                    buf::put($list, 32)
                    $matches += 1
                    $kind_dir = vfs::is_dir($node)
                }
                $node = vfs::next($node)
            }
        }
    }
    if $matches > 0 :: {
        $i = $stem_length
        while $i < $common and $length < 250 :: {
            mem::put8($app_input + $length, mem::u8(buf::data($best) + $i))
            $length += 1
            $i += 1
        }
        if $matches ~ 1 and $length < 250 :: {
            if $kind_dir :: {
                mem::put8($app_input + $length, 47)
            } else :: {
                mem::put8($app_input + $length, 32)
            }
            $length += 1
        } else if $common ~ $stem_length :: {
            sh::print($list)
        }
        mem::put8($app_input + $length, 0)
        mem::puti($app_state, $length)
        mem::puti($app_state + 4, $length)
    }
    buf::free($list)
    buf::free($best)
}

def sh::candidate($best $[number], $word $[number], $common $[number], $matches $[number]) -> $[number] :: {
    if $matches ~ 0 :: {
        buf::str($best, $word)
        return cs::len($word)
    }
    $i = 0
    while $i < $common and mem::u8(buf::data($best) + $i) ~ mem::u8($word + $i) :: {
        $i += 1
    }
    return $i
}
