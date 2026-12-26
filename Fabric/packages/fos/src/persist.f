^ FOS snapshot persistence over the block layer.
^ On-disk format: sector 0 header, then a bounded stream of directory/file records.
^ The snapshot covers /home, /usr, /opt and /var/lib/pkg; /boot and runtime state stay volatile.

$persist_last_status = 0
$persist_loaded = false
$persist_limit = 4194304

def persist::checksum($data $[number], $length $[number]) -> $[number] :: {
    $sum = 216613626
    $i = 0
    while $i < $length :: {
        $sum = ($sum * 31 + mem::u8($data + $i)) % 2147483647
        $i += 1
    }
    return $sum
}

def persist::allowed($path $[number]) -> $[bool] :: {
    return cs::eq($path, cs::z(raw::static(->text:"/home\u{0}"))) or cs::starts($path, cs::z(raw::static(->text:"/home/\u{0}"))) or cs::eq($path, cs::z(raw::static(->text:"/usr\u{0}"))) or cs::starts($path, cs::z(raw::static(->text:"/usr/\u{0}"))) or cs::eq($path, cs::z(raw::static(->text:"/opt\u{0}"))) or cs::starts($path, cs::z(raw::static(->text:"/opt/\u{0}"))) or cs::eq($path, cs::z(raw::static(->text:"/var/lib/pkg\u{0}"))) or cs::starts($path, cs::z(raw::static(->text:"/var/lib/pkg/\u{0}")))
}

def persist::append_node($node $[number], $out $[number], $path $[number], $record $[number]) -> $[bool] :: {
    if $node ~ 0 or vfs::is_static($node) :: {
        return true
    }
    buf::clear($path)
    vfs::path($node, $path)
    $name = buf::data($path)
    $path_length = buf::len($path)
    if $path_length <= 0 or $path_length > 1024 :: {
        return false
    }
    $data_length = 0
    if vfs::is_dir($node) == false :: {
        $data_length = vfs::size($node)
    }
    if buf::len($out) + 12 + $path_length + $data_length > $persist_limit :: {
        return false
    }
    mem::put32($record, $path_length)
    if vfs::is_dir($node) :: {
        mem::put32($record + 4, 0)
        mem::put32($record + 8, 1)
    } else :: {
        mem::put32($record + 4, vfs::size($node))
        mem::put32($record + 8, 0)
    }
    buf::write($out, $record, 12)
    buf::write($out, $name, $path_length)
    if vfs::is_dir($node) == false :: {
        if vfs::size($node) > 0 :: {
            buf::write($out, vfs::data($node), vfs::size($node))
        }
    } else :: {
        $child = vfs::child($node)
        while $child !~ 0 :: {
            if persist::append_node($child, $out, $path, $record) == false :: {
                return false
            }
            $child = vfs::next($child)
        }
    }
    return buf::len($out) <= $persist_limit
}

def persist::append_tree($path_text $[raw::Block], $out $[number], $path $[number], $record $[number]) -> $[bool] :: {
    $path_name = cs::z($path_text)
    $node = vfs::resolve($path_name)
    if $node ~ 0 :: {
        return true
    }
    return persist::append_node($node, $out, $path, $record)
}

def persist::sync() -> $[bool] :: {
    if block::init() == false :: {
        $persist_last_status = 1
        return false
    }
    $out = buf::new()
    $path = buf::new()
    $record = mem::new(12)
    $sector = mem::new(512)
    if $out ~ 0 or $path ~ 0 or $record ~ 0 or $sector ~ 0 :: {
        $persist_last_status = 2
        return false
    }

    $ok = persist::append_tree(raw::static(->text:"/home\u{0}"), $out, $path, $record)
    if $ok :: {
        $ok = persist::append_tree(raw::static(->text:"/usr\u{0}"), $out, $path, $record)
    }
    if $ok :: {
        $ok = persist::append_tree(raw::static(->text:"/opt\u{0}"), $out, $path, $record)
    }
    if $ok :: {
        $ok = persist::append_tree(raw::static(->text:"/var/lib/pkg\u{0}"), $out, $path, $record)
    }
    $length = buf::len($out)
    $sectors = ($length + 511) // 512
    if $ok == false or $length > $persist_limit or $sectors + 1 > block::capacity() :: {
        $persist_last_status = 3
        buf::free($out)
        buf::free($path)
        heap::free($record)
        heap::free($sector)
        return false
    }

    $i = 0
    while $i < $sectors and $ok :: {
        mem::fill($sector, 0, 512)
        $take = $length - $i * 512
        if $take > 512 :: {
            $take = 512
        }
        if $take > 0 :: {
            mem::copy($sector, buf::data($out) + $i * 512, $take)
        }
        if block::write($i + 1, $sector) !~ 0 :: {
            $ok = false
        }
        $i += 1
    }
    if $ok and block::flush() !~ 0 :: {
        $ok = false
    }

    if $ok :: {
        mem::fill($sector, 0, 512)
        mem::put8($sector, 70)
        mem::put8($sector + 1, 79)
        mem::put8($sector + 2, 83)
        mem::put8($sector + 3, 70)
        mem::put8($sector + 4, 83)
        mem::put8($sector + 5, 48)
        mem::put8($sector + 6, 48)
        mem::put8($sector + 7, 49)
        mem::put32($sector + 8, 1)
        mem::put32($sector + 12, $length)
        mem::put32($sector + 16, persist::checksum(buf::data($out), $length))
        if block::write(0, $sector) !~ 0 :: {
            $ok = false
        }
    }
    if $ok and block::flush() !~ 0 :: {
        $ok = false
    }
    if $ok :: {
        $persist_last_status = 0
    } else :: {
        $persist_last_status = 4
    }
    buf::free($out)
    buf::free($path)
    heap::free($record)
    heap::free($sector)
    return $ok
}

def persist::restore($data $[number], $length $[number]) -> $[bool] :: {
    $offset = 0
    $ok = true
    $saved = $fs_elevated
    $fs_elevated = true
    while $offset < $length and $ok :: {
        if $length - $offset < 12 :: {
            $ok = false
        } else :: {
            $path_length = mem::u32($data + $offset)
            $file_length = mem::u32($data + $offset + 4)
            $flags = mem::u32($data + $offset + 8)
            $offset += 12
            if $path_length < 1 or $path_length > 1024 or $file_length > $persist_limit or $path_length + $file_length > $length - $offset :: {
                $ok = false
            } else :: {
                $path = heap::alloc($path_length + 1)
                if $path ~ 0 :: {
                    $ok = false
                } else :: {
                    mem::copy($path, $data + $offset, $path_length)
                    mem::put8($path + $path_length, 0)
                    $offset += $path_length
                    if persist::allowed($path) == false :: {
                        $ok = false
                    } else if $flags ~ 1 :: {
                        if file_length !~ 0 or vfs::make_path($path) ~ 0 :: {
                            $ok = false
                        }
                    } else if $flags ~ 0 :: {
                        $node = vfs::open($path)
                        if $node ~ 0 or vfs::set($node, $data + $offset, $file_length, false) == false :: {
                            $ok = false
                        }
                    } else :: {
                        $ok = false
                    }
                    $offset += $file_length
                    heap::free($path)
                }
            }
        }
    }
    $fs_elevated = $saved
    if $offset !~ $length :: {
        return false
    }
    return $ok
}

def persist::load() -> $[bool] :: {
    if $persist_loaded :: {
        return true
    }
    $persist_loaded = true
    if block::init() == false :: {
        $persist_last_status = 1
        return false
    }
    $header = mem::new(512)
    $sector = mem::new(512)
    if $header ~ 0 or $sector ~ 0 :: {
        $persist_last_status = 2
        return false
    }
    if block::read(0, $header) !~ 0 :: {
        $persist_last_status = 5
        heap::free($header)
        heap::free($sector)
        return false
    }
    if mem::u8($header) !~ 70 or mem::u8($header + 1) !~ 79 or mem::u8($header + 2) !~ 83 or mem::u8($header + 3) !~ 70 or mem::u8($header + 4) !~ 83 or mem::u8($header + 5) !~ 48 or mem::u8($header + 6) !~ 48 or mem::u8($header + 7) !~ 49 or mem::u32($header + 8) !~ 1 :: {
        $persist_last_status = 6
        heap::free($header)
        heap::free($sector)
        return false
    }
    $length = mem::u32($header + 12)
    $expected = mem::u32($header + 16)
    $sectors = ($length + 511) // 512
    if $length > $persist_limit or $sectors + 1 > block::capacity() :: {
        $persist_last_status = 7
        heap::free($header)
        heap::free($sector)
        return false
    }
    $data = heap::alloc($length + 1)
    if $data ~ 0 :: {
        $persist_last_status = 2
        heap::free($header)
        heap::free($sector)
        return false
    }
    $i = 0
    $ok = true
    while $i < $sectors and $ok :: {
        if block::read($i + 1, $sector) !~ 0 :: {
            $ok = false
        } else :: {
            $take = $length - $i * 512
            if $take > 512 :: {
                $take = 512
            }
            if $take > 0 :: {
                mem::copy($data + $i * 512, $sector, $take)
            }
        }
        $i += 1
    }
    if $ok :: {
        mem::put8($data + $length, 0)
        if persist::checksum($data, $length) !~ $expected :: {
            $ok = false
            $persist_last_status = 8
        } else if persist::restore($data, $length) == false :: {
            $ok = false
            $persist_last_status = 9
        }
    }
    if $ok :: {
        $persist_last_status = 0
    }
    heap::free($data)
    heap::free($header)
    heap::free($sector)
    return $ok
}

def persist::status() -> $[number] :: {
    return $persist_last_status
}
