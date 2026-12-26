$net_ping_sequence = 0

def buf::ip($out $[number], $address $[number]) :: {
    for $i in 0 to 4 :: {
        if $i > 0 :: {
            buf::put($out, 46)
        }
        buf::num($out, ipv4::octet($address, $i))
    }
}

def buf::mac($out $[number], $mac $[number]) :: {
    for $i in 0 to 6 :: {
        if $i > 0 :: {
            buf::put($out, 58)
        }
        cmd::hex($out, $mac % 256, 2)
        $mac = $mac // 256
    }
}

def net::hosts($name $[number]) -> $[number] :: {
    $path = buf::new()
    buf::lit($path, raw::static(->text:"/etc/hosts"))
    $n = vfs::resolve(buf::data($path))
    buf::free($path)
    if $n ~ 0 or vfs::is_dir($n) :: {
        return 0
    }
    $text = cs::dup(vfs::data($n), vfs::size($n))
    $length = vfs::size($n)
    $found = 0
    $address = 0
    $word = 0
    $start = 0
    for $i in 0 to $length + 1 :: {
        $c = mem::u8($text + $i)
        if $c ~ 32 or $c ~ 9 or $c ~ 10 or $c ~ 0 :: {
            mem::put8($text + $i, 0)
            if $i > $start :: {
                if $word ~ 0 :: {
                    $address = http::parse_ipv4($text + $start)
                } else if $found ~ 0 and cs::eq($text + $start, $name) :: {
                    $found = $address
                }
                $word += 1
            }
            if $c ~ 10 :: {
                $word = 0
            }
            $start = $i + 1
        }
    }
    heap::free($text)
    return $found
}

def net::lookup($name $[number]) -> $[number] :: {
    $address = http::parse_ipv4($name)
    if $address !~ 0 :: {
        return $address
    }
    $address = net::hosts($name)
    if $address !~ 0 :: {
        return $address
    }
    return dns::resolve($name, 6000)
}

def net::up() -> $[bool] :: {
    if dhcp::init() :: {
        return true
    }
    $state = net::state()
    if $state ~ 6 :: {
        sh::warn(cs::z(raw::static(->text:"network\u{0}")), 0, raw::static(->text:"no DHCP reply"))
    } else :: {
        sh::warn(cs::z(raw::static(->text:"network\u{0}")), 0, raw::static(->text:"no legacy virtio-net device"))
    }
    return false
}

def net::prefix($mask $[number]) -> $[number] :: {
    $bits = 0
    for $i in 0 to 4 :: {
        $octet = ipv4::octet($mask, $i)
        while $octet > 0 :: {
            $bits += $octet % 2
            $octet = $octet // 2
        }
    }
    return $bits
}

def net::interface($out $[number]) :: {
    buf::lit($out, raw::static(->text:"eth0: virtio-net  state UP\n    ether "))
    buf::mac($out, net::mac())
    buf::lit($out, raw::static(->text:"\n    inet "))
    buf::ip($out, ipv4::local())
    buf::put($out, 47)
    buf::num($out, net::prefix(ipv4::mask()))
    buf::lit($out, raw::static(->text:"  gateway "))
    buf::ip($out, ipv4::gateway())
    buf::lit($out, raw::static(->text:"\n    dns "))
    buf::ip($out, ipv4::dns())
    buf::line($out)
}

def net::neighbours($out $[number]) :: {
    for $i in 0 to 8 :: {
        if arp::entry_ip($i) !~ 0 :: {
            buf::ip($out, arp::entry_ip($i))
            buf::lit($out, raw::static(->text:" dev eth0 lladdr "))
            buf::mac($out, arp::entry_mac($i))
            buf::line($out)
        }
    }
}

def net::ip_command($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $what = sh::operand($argc, $argv, 0, raw::static(->text:""))
    if $what ~ 0 :: {
        buf::lit($out, raw::static(->text:"usage: ip addr | route | neigh\n"))
        return 1
    }
    if net::up() == false :: {
        return 1
    }
    if cs::is($what, raw::static(->text:"a")) or cs::is($what, raw::static(->text:"addr")) or cs::is($what, raw::static(->text:"address")) or cs::is($what, raw::static(->text:"link")) :: {
        buf::lit($out, raw::static(->text:"lo: inet 127.0.0.1/8\n"))
        net::interface($out)
    } else if cs::is($what, raw::static(->text:"r")) or cs::is($what, raw::static(->text:"route")) :: {
        buf::lit($out, raw::static(->text:"default via "))
        buf::ip($out, ipv4::gateway())
        buf::lit($out, raw::static(->text:" dev eth0\n"))
        $network = 0
        for $i in 0 to 4 :: {
            $mask = ipv4::octet(ipv4::mask(), $i)
            $block = 256 - $mask
            $network = $network * 256 + (ipv4::octet(ipv4::local(), $i) // $block) * $block
        }
        buf::ip($out, $network)
        buf::put($out, 47)
        buf::num($out, net::prefix(ipv4::mask()))
        buf::lit($out, raw::static(->text:" dev eth0 src "))
        buf::ip($out, ipv4::local())
        buf::line($out)
    } else if cs::is($what, raw::static(->text:"n")) or cs::is($what, raw::static(->text:"neigh")) :: {
        net::neighbours($out)
    } else :: {
        sh::warn(cs::z(raw::static(->text:"ip\u{0}")), $what, raw::static(->text:"unknown object"))
        return 1
    }
    return 0
}

@unsafe
def net::echo($address $[number], $sequence $[number]) -> $[number] :: {
    $packet = mem::new(40)
    if $packet ~ 0 :: {
        return -1
    }
    mem::put8($packet, 8)
    mem::put8($packet + 4, 70)
    mem::put8($packet + 5, 80)
    mem::put8($packet + 6, $sequence // 256)
    mem::put8($packet + 7, $sequence % 256)
    for $i in 8 to 40 :: {
        mem::put8($packet + $i, 89 + $i)
    }
    $sum = ipv4::checksum($packet, 40)
    mem::put8($packet + 2, $sum // 256)
    mem::put8($packet + 3, $sum % 256)
    $icmp_reply_source = 0
    $started = os::ms()
    $sent = ipv4::send($address, 1, $packet, 40)
    heap::free($packet)
    if $sent < 0 :: {
        return -1
    }
    while os::ms() < $started + 1000 :: {
        ipv4::poll()
        if $icmp_reply_source ~ $address and $icmp_reply_sequence ~ $sequence :: {
            return os::ms() - $started
        }
        asm::pause()
    }
    return -2
}

@unsafe
def net::ping($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $host = sh::operand($argc, $argv, 0, raw::static(->text:"c"))
    if $host ~ 0 :: {
        buf::lit($out, raw::static(->text:"usage: ping [-c count] host\n"))
        return 2
    }
    $count = 4
    $value = sh::value($argc, $argv, 99)
    if $value !~ 0 :: {
        $count = calc::max(->a:calc::min(->a:cs::num($value), ->b:20), ->b:1)
    }
    $local = cs::is($host, raw::static(->text:"localhost")) or cs::is($host, raw::static(->text:"127.0.0.1"))
    $address = 2130706433
    if $local == false :: {
        if net::up() == false :: {
            return 2
        }
        if cs::is($host, raw::static(->text:"gateway")) :: {
            $address = ipv4::gateway()
        } else :: {
            $address = net::lookup($host)
        }
        if $address ~ 0 :: {
            sh::warn(sh::arg($argv, 0), $host, raw::static(->text:"cannot resolve name"))
            return 2
        }
        $local = $address ~ ipv4::local()
    }
    buf::lit($out, raw::static(->text:"PING "))
    buf::str($out, $host)
    buf::lit($out, raw::static(->text:" ("))
    buf::ip($out, $address)
    buf::lit($out, raw::static(->text:")\n"))
    $received = 0
    for $n in 1 to $count + 1 :: {
        $net_ping_sequence = ($net_ping_sequence + 1) % 65536
        $time = 0
        if $local == false :: {
            $time = net::echo($address, $net_ping_sequence)
        }
        if $time >= 0 :: {
            $received += 1
            buf::lit($out, raw::static(->text:"reply from "))
            buf::ip($out, $address)
            buf::lit($out, raw::static(->text:": seq="))
            buf::num($out, $n)
            buf::lit($out, raw::static(->text:" time="))
            buf::num($out, $time)
            buf::lit($out, raw::static(->text:" ms\n"))
        } else if $time ~ -1 :: {
            buf::lit($out, raw::static(->text:"destination unreachable\n"))
        } else :: {
            buf::lit($out, raw::static(->text:"request timed out\n"))
        }
        if $n < $count and $local == false :: {
            $until = os::ms() + 200
            while os::ms() < $until :: {
                ipv4::poll()
                asm::pause()
            }
        }
    }
    buf::num($out, $count)
    buf::lit($out, raw::static(->text:" sent, "))
    buf::num($out, $received)
    buf::lit($out, raw::static(->text:" received, "))
    buf::num($out, ($count - $received) * 100 // $count)
    buf::lit($out, raw::static(->text:"% loss\n"))
    if $received ~ 0 :: {
        return 1
    }
    return 0
}

def net::resolve_command($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $host = sh::operand($argc, $argv, 0, raw::static(->text:""))
    if $host ~ 0 :: {
        sh::warn(sh::arg($argv, 0), 0, raw::static(->text:"usage: name to look up is missing"))
        return 1
    }
    $address = net::hosts($host)
    if $address ~ 0 :: {
        if net::up() == false :: {
            return 1
        }
        $address = net::lookup($host)
    }
    if $address ~ 0 :: {
        sh::warn(sh::arg($argv, 0), $host, raw::static(->text:"no address found"))
        return 1
    }
    buf::str($out, $host)
    buf::lit($out, raw::static(->text:" has address "))
    buf::ip($out, $address)
    buf::line($out)
    return 0
}

def net::download($url $[number], $response $[number], $capacity $[number], $tool $[number]) -> $[number] :: {
    if cs::starts($url, cs::z(raw::static(->text:"https://\u{0}"))) :: {
        sh::warn($tool, $url, raw::static(->text:"HTTPS is not supported, use http://"))
        return -1
    }
    if cs::starts($url, cs::z(raw::static(->text:"http://\u{0}"))) :: {
        $url += 7
    }
    $length = 0
    while mem::u8($url + $length) !~ 0 and mem::u8($url + $length) !~ 47 and mem::u8($url + $length) !~ 58 :: {
        $length += 1
    }
    if $length < 1 or $length > 127 :: {
        sh::warn($tool, $url, raw::static(->text:"invalid host"))
        return -1
    }
    $host = cs::dup($url, $length)
    $at = $url + $length
    $port = 80
    if mem::u8($at) ~ 58 :: {
        $at += 1
        $port = 0
        while mem::u8($at) >= 48 and mem::u8($at) <= 57 and $port <= 65535 :: {
            $port = $port * 10 + mem::u8($at) - 48
            $at += 1
        }
    }
    $path = buf::new()
    if mem::u8($at) !~ 47 :: {
        buf::put($path, 47)
    }
    buf::str($path, $at)
    $count = -1
    if net::up() :: {
        $count = http::get($host, buf::data($path), $port, $response, $capacity)
        if $count < 0 :: {
            if $http_error ~ 1 :: {
                sh::warn($tool, $host, raw::static(->text:"cannot resolve host"))
            } else if $http_error ~ 2 :: {
                sh::warn($tool, $host, raw::static(->text:"connection failed"))
            } else :: {
                sh::warn($tool, $host, raw::static(->text:"request failed"))
            }
        }
    }
    heap::free($host)
    buf::free($path)
    return $count
}

def net::status($response $[number], $length $[number]) -> $[number] :: {
    if $length < 12 or cs::starts($response, cs::z(raw::static(->text:"HTTP/\u{0}"))) == false :: {
        return 0
    }
    return (mem::u8($response + 9) - 48) * 100 + (mem::u8($response + 10) - 48) * 10 + mem::u8($response + 11) - 48
}

def net::fetch($url $[number], $body $[number], $head $[number], $tool $[number]) -> $[number] :: {
    $response = heap::alloc(1048576)
    if $response ~ 0 :: {
        sh::warn($tool, 0, raw::static(->text:"out of memory"))
        return -1
    }
    $length = net::download($url, $response, 1048576, $tool)
    $status = -1
    if $length >= 0 :: {
        $offset = http::body_offset($response, $length)
        if $offset < 0 :: {
            sh::warn($tool, 0, raw::static(->text:"incomplete response headers"))
        } else :: {
            $status = net::status($response, $length)
            if $head !~ 0 :: {
                for $i in 0 to $offset :: {
                    if mem::u8($response + $i) !~ 13 :: {
                        buf::put($head, mem::u8($response + $i))
                    }
                }
            }
            if $body !~ 0 :: {
                buf::write($body, $response + $offset, $length - $offset)
                if $http_complete == false :: {
                    sh::warn($tool, 0, raw::static(->text:"warning: response truncated (1 MiB limit or timeout)"))
                }
            }
        }
    }
    heap::free($response)
    return $status
}

def net::curl($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $tool = sh::arg($argv, 0)
    $url = sh::operand($argc, $argv, 0, raw::static(->text:"o"))
    if $url ~ 0 :: {
        sh::warn($tool, 0, raw::static(->text:"usage: curl [-s] [-i] [-I] [-f] [-o file] url"))
        return 2
    }
    $body = buf::new()
    $head = buf::new()
    $status = net::fetch($url, $body, $head, $tool)
    $result = 0
    if $status < 0 :: {
        $result = 7
    } else if sh::has_flag($argc, $argv, 102) and $status >= 400 :: {
        sh::warn($tool, $url, raw::static(->text:"server returned an error status"))
        $result = 22
    } else :: {
        if sh::has_flag($argc, $argv, 73) or sh::has_flag($argc, $argv, 105) :: {
            buf::write($out, buf::data($head), buf::len($head))
        }
        if sh::has_flag($argc, $argv, 73) == false :: {
            $file = sh::value($argc, $argv, 111)
            if $file ~ 0 :: {
                buf::write($out, buf::data($body), buf::len($body))
            } else if vfs::save($file, buf::data($body), buf::len($body), false) == false :: {
                sh::warn($tool, $file, raw::static(->text:"cannot write"))
                $result = 23
            }
        }
    }
    buf::free($body)
    buf::free($head)
    return $result
}

def net::wget($argc $[number], $argv $[number], $out $[number]) -> $[number] :: {
    $tool = sh::arg($argv, 0)
    $url = sh::operand($argc, $argv, 0, raw::static(->text:"O"))
    if $url ~ 0 :: {
        sh::warn($tool, 0, raw::static(->text:"usage: wget [-O file] url"))
        return 2
    }
    $file = sh::value($argc, $argv, 79)
    if $file ~ 0 :: {
        $rest = $url
        if cs::starts($rest, cs::z(raw::static(->text:"http://\u{0}"))) :: {
            $rest += 7
        }
        $last = 0
        $i = 0
        while mem::u8($rest + $i) !~ 0 :: {
            if mem::u8($rest + $i) ~ 47 :: {
                $last = $i + 1
            }
            $i += 1
        }
        $file = $rest + $last
        if $last ~ 0 or mem::u8($file) ~ 0 :: {
            $file = cs::z(raw::static(->text:"index.html\u{0}"))
        }
    }
    $body = buf::new()
    $status = net::fetch($url, $body, 0, $tool)
    $result = 0
    if $status < 0 :: {
        $result = 4
    } else if $status !~ 200 :: {
        sh::warn($tool, $url, raw::static(->text:"server did not return 200 OK"))
        $result = 8
    } else if cs::is($file, raw::static(->text:"-")) :: {
        buf::write($out, buf::data($body), buf::len($body))
    } else if vfs::save($file, buf::data($body), buf::len($body), false) == false :: {
        sh::warn($tool, $file, raw::static(->text:"cannot write"))
        $result = 1
    } else :: {
        buf::lit($out, raw::static(->text:"saved "))
        buf::num($out, buf::len($body))
        buf::lit($out, raw::static(->text:" bytes to "))
        buf::str($out, $file)
        buf::line($out)
    }
    buf::free($body)
    return $result
}

def net::pci_class($class $[number], $out $[number]) :: {
    if $class ~ 1 :: {
        buf::lit($out, raw::static(->text:"Storage"))
    } else if $class ~ 2 :: {
        buf::lit($out, raw::static(->text:"Network"))
    } else if $class ~ 3 :: {
        buf::lit($out, raw::static(->text:"Display"))
    } else if $class ~ 4 :: {
        buf::lit($out, raw::static(->text:"Multimedia"))
    } else if $class ~ 6 :: {
        buf::lit($out, raw::static(->text:"Bridge"))
    } else if $class ~ 12 :: {
        buf::lit($out, raw::static(->text:"Serial bus"))
    } else :: {
        buf::lit($out, raw::static(->text:"Device"))
    }
}

def net::lspci($out $[number]) :: {
    for $bus in 0 to 256 :: {
        for $device in 0 to 32 :: {
            $functions = 1
            if (net::config_read($bus, $device, 0, 12) // 8388608) % 2 ~ 1 :: {
                $functions = 8
            }
            for $function in 0 to $functions :: {
                $id = net::config_read($bus, $device, $function, 0)
                if $id % 65536 !~ 65535 :: {
                    cmd::hex($out, $bus, 2)
                    buf::put($out, 58)
                    cmd::hex($out, $device, 2)
                    buf::put($out, 46)
                    buf::num($out, $function)
                    buf::put($out, 32)
                    net::pci_class(net::config_read($bus, $device, $function, 8) // 16777216, $out)
                    buf::put($out, 32)
                    cmd::hex($out, $id % 65536, 4)
                    buf::put($out, 58)
                    cmd::hex($out, $id // 65536, 4)
                    buf::line($out)
                }
            }
        }
    }
}

def net::command($argc $[number], $argv $[number], $input $[number], $out $[number]) -> $[number] :: {
    $name = sh::arg($argv, 0)
    if cs::is($name, raw::static(->text:"ifconfig")) or cs::is($name, raw::static(->text:"network")) :: {
        if net::up() == false :: {
            return 1
        }
        net::interface($out)
        return 0
    }
    if cs::is($name, raw::static(->text:"ip")) :: {
        return net::ip_command($argc, $argv, $out)
    }
    if cs::is($name, raw::static(->text:"arp")) :: {
        net::neighbours($out)
        return 0
    }
    if cs::is($name, raw::static(->text:"ping")) :: {
        return net::ping($argc, $argv, $out)
    }
    if cs::is($name, raw::static(->text:"nslookup")) or cs::is($name, raw::static(->text:"host")) or cs::is($name, raw::static(->text:"dig")) :: {
        return net::resolve_command($argc, $argv, $out)
    }
    if cs::is($name, raw::static(->text:"curl")) or cs::is($name, raw::static(->text:"fetch")) :: {
        return net::curl($argc, $argv, $out)
    }
    if cs::is($name, raw::static(->text:"wget")) :: {
        return net::wget($argc, $argv, $out)
    }
    if cs::is($name, raw::static(->text:"lspci")) :: {
        net::lspci($out)
        return 0
    }
    return -1
}
