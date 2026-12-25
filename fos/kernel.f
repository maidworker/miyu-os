
$free_pages = 0
$next_page = 4096
$vmm_ready = 0

^ FOS - Fabric Operating System
^ x86-64, Multiboot v1, graphical framebuffer desktop with VGA fallback.

@extern("fos_desktop_run")
def desktop_run($address $[number], $pitch $[number], $width $[number], $height $[number], $bpp $[number]) -> $[number] :: {
    return 0
}

@extern("fos_boot_init")
def boot_init($info $[number]) -> $[number] :: {
    return 0
}

@extern("fos_vmm_init")
def vmm_init() -> $[number] :: {
    return 0
}

@extern("fos_vmm_map")
def vmm_map($virtual $[number], $physical $[number], $flags $[number]) -> $[number] :: {
    return 0
}

@extern("fos_vmm_unmap")
def vmm_unmap($virtual $[number]) -> $[number] :: {
    return 0
}

@extern("fos_vmm_translate")
def vmm_translate($virtual $[number]) -> $[number] :: {
    return 0
}

@entry
@unsafe

def kmain() :: {
    asm::cli()
    vga_init()
    keyboard_init()
    framebuffer_init()
    $fos_boot_info = asm::boot_info()
    boot_init($fos_boot_info)
    $mouse_ready = mouse_init()

    $bitmap $[raw::Block] >> raw::map(->address:9437184, ->length:131072)
    $free_pages = memory_init($bitmap)
    $vmm_ready = vmm_init()
$vga_attr = 11
say(raw::static(->text:"\nFRAMEBUFFER DIAGNOSTICS\n"))
$vga_attr = 15

say(raw::static(->text:"Address: "))
put_num($fb_address)
say(raw::static(->text:"\nPitch: "))
put_num($fb_pitch)
say(raw::static(->text:"\nWidth: "))
put_num($fb_width)
say(raw::static(->text:"\nHeight: "))
put_num($fb_height)
say(raw::static(->text:"\nBPP: "))
put_num($fb_bpp)
say(raw::static(->text:"\nType: "))
put_num($fb_type)
say(raw::static(->text:"\n"))

say(raw::static(->text:"\nPress any key to continue...\n"))
keyboard_get()

if $fb_address > 0 :: {
    say(raw::static(->text:"Starting graphical desktop...\n"))
    desktop_run($fb_address, $fb_pitch, $fb_width, $fb_height, $fb_bpp)
    say(raw::static(->text:"Desktop returned. Check framebuffer parameters.\n"))
}
    $vga_attr = 8
    say(raw::static(->text:"FOS hardware probe: "))
    if $fb_address > 0 :: {
        $vga_attr = 10
        say(raw::static(->text:"framebuffer online\n"))
    } else :: {
        $vga_attr = 12
        say(raw::static(->text:"VGA fallback (no framebuffer)\n"))
    }
    $vga_attr = 8
    say(raw::static(->text:"PS/2 mouse: "))
    if $mouse_ready :: {
        $vga_attr = 10
        say(raw::static(->text:"online\n"))
    } else :: {
        $vga_attr = 12
        say(raw::static(->text:"unavailable\n"))
    }
    $vga_attr = 15

    while true :: {
        $choice = boot_menu()

        if $choice == 1 :: {
            shell_session($bitmap)
        }

        if $choice == 2 :: {
            system_monitor()
        }

        if $choice == 3 :: {
            say(raw::static(->text:"\nFOS is shutting down.\n"))
            asm::cli()
            while true :: {
                asm::hlt()
            }
        }

        if $choice == 4 :: {
            reboot_machine()
        }
    }
}

$shell_exit = 0

^ The first FOS boot manager. Arrow keys move; Enter selects; number keys are shortcuts.
def boot_menu() -> $[number] :: {
    $selected = 1
    $redraw = true

    while true :: {
        if $redraw :: {
            vga_clear()
            $vga_attr = 11
            say(raw::static(->text:"FOS / FABRIC OPERATING SYSTEM\n"))
            $vga_attr = 8
            say(raw::static(->text:"----------------------------------------\n\n"))
            $vga_attr = 15
            say(raw::static(->text:"Boot manager\n"))
            say(raw::static(->text:"Choose a system environment:\n\n"))

            if $selected == 1 :: {
                $vga_attr = 14
                say(raw::static(->text:"  >  1. FOS Terminal\n"))
            } else :: {
                $vga_attr = 7
                say(raw::static(->text:"     1. FOS Terminal\n"))
            }

            if $selected == 2 :: {
                $vga_attr = 14
                say(raw::static(->text:"  >  2. System Monitor\n"))
            } else :: {
                $vga_attr = 7
                say(raw::static(->text:"     2. System Monitor\n"))
            }

            if $selected == 3 :: {
                $vga_attr = 14
                say(raw::static(->text:"  >  3. Power Off\n"))
            } else :: {
                $vga_attr = 7
                say(raw::static(->text:"     3. Power Off\n"))
            }

            if $selected == 4 :: {
                $vga_attr = 14
                say(raw::static(->text:"  >  4. Reboot\n"))
            } else :: {
                $vga_attr = 7
                say(raw::static(->text:"     4. Reboot\n"))
            }

            $vga_attr = 8
            say(raw::static(->text:"\nUse Up/Down and Enter, or press 1-4.\n"))
            say(raw::static(->text:"FOS 0.5.0-dev | x86-64 | GRUB / Multiboot v1\n"))
            $vga_attr = 15
            $redraw = false
        }

        $key = keyboard_get()

        if $key == 256 :: {
            $selected--
            if $selected < 1 :: {
                $selected = 4
            }
            $redraw = true
        }

        if $key == 257 :: {
            $selected++
            if $selected > 4 :: {
                $selected = 1
            }
            $redraw = true
        }

        if $key == 49 :: {
            return 1
        }
        if $key == 50 :: {
            return 2
        }
        if $key == 51 :: {
            return 3
        }
        if $key == 52 :: {
            return 4
        }
        if $key == 13 :: {
            return $selected
        }
    }
    return 1
}

def system_monitor() :: {
    vga_clear()
    $vga_attr = 11
    say(raw::static(->text:"FOS SYSTEM MONITOR\n"))
    $vga_attr = 8
    say(raw::static(->text:"----------------------------------------\n\n"))
    $vga_attr = 15
    say(raw::static(->text:"Kernel:       FOS 0.5.0-dev\n"))
    say(raw::static(->text:"Architecture: x86-64\n"))
    say(raw::static(->text:"Boot:         Multiboot v1\n"))
    say(raw::static(->text:"Display:      VGA text 80x25 (framebuffer probe enabled)\n"))
    say(raw::static(->text:"Input:        PS/2 keyboard + mouse\n"))
    say(raw::static(->text:"Interrupts:   IRQ/PIT driver initialized by desktop\n"))
    say(raw::static(->text:"Virtual mem:  "))
    if $vmm_ready > 0 :: {
        $vga_attr = 10
        say(raw::static(->text:"paging active\n"))
    } else :: {
        $vga_attr = 12
        say(raw::static(->text:"unavailable\n"))
    }
    $vga_attr = 15
    say(raw::static(->text:"Framebuffer: "))
    if $fb_address > 0 :: {
        $vga_attr = 10
        say(raw::static(->text:"available\n"))
    } else :: {
        $vga_attr = 8
        say(raw::static(->text:"not supplied by bootloader\n"))
    }
    $vga_attr = 15
    say(raw::static(->text:"Memory manager: "))
    if $free_pages > 0 :: {
        $vga_attr = 10
        say(raw::static(->text:"online\n"))
    } else :: {
        $vga_attr = 12
        say(raw::static(->text:"unavailable\n"))
    }
    $vga_attr = 15
    say(raw::static(->text:"Free 4 KiB pages: "))
    put_num($free_pages)
    say(raw::static(->text:"\nFree memory (KiB): "))
    put_num($free_pages * 4)
    say(raw::static(->text:"\n\nPress any key to return to the boot manager.\n"))
    keyboard_get()
}

@unsafe

def reboot_machine() :: {
    vga_clear()
    say(raw::static(->text:"Restarting FOS...\n"))
    while (asm::inb(->port:100) // 2) % 2 !~ 0 :: {
        asm::pause()
    }
    asm::outb(->port:100, ->value:254)
    while true :: {
        asm::hlt()
    }
}

@unsafe

def shell_session($bitmap $[raw::Block]) :: {
    $buffer $[raw::Block] >> raw::map(->address:9568256, ->length:128)
    $length = 0
    $shell_exit = 0

    vga_clear()
    $vga_attr = 11
    say(raw::static(->text:"FOS TERMINAL\n"))
    $vga_attr = 8
    say(raw::static(->text:"----------------------------------------\n"))
    $vga_attr = 15
    say(raw::static(->text:"Type 'help' for commands. Type 'exit' to return.\n\n"))
    prompt()

    while $shell_exit == 0 :: {
        $char = keyboard_get()

        if $char == 13 or $char == 10 :: {
            vga_put(10)
            if $length > 0 :: {
                shell_command($buffer, $length, $bitmap)
            }
            $length = 0
            if $shell_exit == 0 :: {
                prompt()
            }
        } else :: {
            if $char == 8 :: {
                if $length > 0 :: {
                    $length--
                    vga_backspace()
                }
            } else :: {
                if $char >= 32 and $char <= 126 and $length < 127 :: {
                    raw::store(->block:$buffer, ->offset:$length, ->type:"u8", ->value:$char)
                    $length++
                    vga_put($char)
                }
            }
        }
    }
}

$vga_x = 0
$vga_y = 0
$vga_attr = 15
$key_shift = 0
$key_caps = 0

@unsafe

def vga_init() :: {
    $screen $[raw::Block] >> raw::map(->address:753664, ->length:4000)

    $index = 0
    while $index < 2000 :: {
        raw::volatile_store(->block:$screen, ->offset:$index * 2, ->type:"u16", ->value:3872)
        $index++
    }

    $vga_x = 0
    $vga_y = 0
    vga_cursor()
}

@unsafe

def vga_cursor() :: {
    $position = $vga_y * 80 + $vga_x

    asm::outb(->port:980, ->value:14)
    asm::outb(->port:981, ->value:$position // 256)
    asm::outb(->port:980, ->value:15)
    asm::outb(->port:981, ->value:$position % 256)
}

@unsafe

def vga_scroll() :: {
    $screen $[raw::Block] >> raw::map(->address:753664, ->length:4000)

    $index = 0
    while $index < 1920 :: {
        $cell = raw::volatile_load(->block:$screen, ->offset:($index + 80) * 2, ->type:"u16")
        raw::volatile_store(->block:$screen, ->offset:$index * 2, ->type:"u16", ->value:$cell)
        $index++
    }

    while $index < 2000 :: {
        raw::volatile_store(->block:$screen, ->offset:$index * 2, ->type:"u16", ->value:3872)
        $index++
    }

    $vga_y = 24
}

@unsafe

def vga_put($char $[number]) :: {
    if $char == 13 :: {
        $vga_x = 0
    } else :: {
        if $char == 10 :: {
            $vga_x = 0
            $vga_y++
        } else :: {
            if $char == 8 :: {
                vga_backspace()
                return
            }

            $screen $[raw::Block] >> raw::map(->address:753664, ->length:4000)
            $cell = $char + $vga_attr * 256

            raw::volatile_store(->block:$screen, ->offset:($vga_y * 80 + $vga_x) * 2, ->type:"u16", ->value:$cell)

            $vga_x++

            if $vga_x >= 80 :: {
                $vga_x = 0
                $vga_y++
            }
        }
    }

    if $vga_y >= 25 :: {
        vga_scroll()
    }

    vga_cursor()
}

@unsafe

def vga_backspace() :: {
    if $vga_x > 0 :: {
        $vga_x--
    } else :: {
        if $vga_y > 0 :: {
            $vga_y--
            $vga_x = 79
        }
    }

    $screen $[raw::Block] >> raw::map(->address:753664, ->length:4000)

    raw::volatile_store(->block:$screen, ->offset:($vga_y * 80 + $vga_x) * 2, ->type:"u16", ->value:3872)

    vga_cursor()
}

@unsafe

def vga_clear() :: {
    $screen $[raw::Block] >> raw::map(->address:753664, ->length:4000)

    $index = 0
    while $index < 2000 :: {
        raw::volatile_store(->block:$screen, ->offset:$index * 2, ->type:"u16", ->value:3872)
        $index++
    }

    $vga_x = 0
    $vga_y = 0
    vga_cursor()
}

def say($message $[raw::Block]) :: {
    $length = raw::size(->block:$message)
    $index = 0

    while $index < $length :: {
        vga_put(raw::load(->block:$message, ->offset:$index, ->type:"u8"))
        $index++
    }
}

def prompt() :: {
    say(raw::static(->text:"fos> "))
}

def keyboard_init() :: {
    $key_shift = 0
    $key_caps = 0
}

@unsafe

def keyboard_get() -> $[number] :: {
    while true :: {
        while asm::inb(->port:100) % 2 == 0 or (asm::inb(->port:100) // 32) % 2 == 1 :: {
            mouse_poll()
            asm::pause()
        }

        $code = asm::inb(->port:96)

        if $code == 224 :: {
            while asm::inb(->port:100) % 2 == 0 or (asm::inb(->port:100) // 32) % 2 == 1 :: {
                mouse_poll()
                asm::pause()
            }
            $extended = asm::inb(->port:96)
            if $extended == 72 :: {
                return 256
            }
            if $extended == 80 :: {
                return 257
            }
        }

        if $code == 42 or $code == 54 :: {
            $key_shift = 1
        } else :: {
            if $code == 170 or $code == 182 :: {
                $key_shift = 0
            } else :: {
                if $code == 58 :: {
                    if $key_caps == 0 :: {
                        $key_caps = 1
                    } else :: {
                        $key_caps = 0
                    }
                } else :: {
                    if $code < 128 :: {
                        $char = key_ascii($code)

                        if $char > 0 :: {
                            return $char
                        }
                    }
                }
            }
        }
    }

    return 0
}

def key_ascii($code $[number]) -> $[number] :: {
    $char = 0
    $letter = false

    if $code == 30 :: {
        $char = 97
        $letter = true
    }
    if $code == 48 :: {
        $char = 98
        $letter = true
    }
    if $code == 46 :: {
        $char = 99
        $letter = true
    }
    if $code == 32 :: {
        $char = 100
        $letter = true
    }
    if $code == 18 :: {
        $char = 101
        $letter = true
    }
    if $code == 33 :: {
        $char = 102
        $letter = true
    }
    if $code == 34 :: {
        $char = 103
        $letter = true
    }
    if $code == 35 :: {
        $char = 104
        $letter = true
    }
    if $code == 23 :: {
        $char = 105
        $letter = true
    }
    if $code == 36 :: {
        $char = 106
        $letter = true
    }
    if $code == 37 :: {
        $char = 107
        $letter = true
    }
    if $code == 38 :: {
        $char = 108
        $letter = true
    }
    if $code == 50 :: {
        $char = 109
        $letter = true
    }
    if $code == 49 :: {
        $char = 110
        $letter = true
    }
    if $code == 24 :: {
        $char = 111
        $letter = true
    }
    if $code == 25 :: {
        $char = 112
        $letter = true
    }
    if $code == 16 :: {
        $char = 113
        $letter = true
    }
    if $code == 19 :: {
        $char = 114
        $letter = true
    }
    if $code == 31 :: {
        $char = 115
        $letter = true
    }
    if $code == 20 :: {
        $char = 116
        $letter = true
    }
    if $code == 22 :: {
        $char = 117
        $letter = true
    }
    if $code == 47 :: {
        $char = 118
        $letter = true
    }
    if $code == 17 :: {
        $char = 119
        $letter = true
    }
    if $code == 45 :: {
        $char = 120
        $letter = true
    }
    if $code == 21 :: {
        $char = 121
        $letter = true
    }
    if $code == 44 :: {
        $char = 122
        $letter = true
    }

    if $letter :: {
        if ($key_shift + $key_caps) % 2 == 1 :: {
            $char -= 32
        }
        return $char
    }

    if $code == 2 :: {
        $char = 49
    }
    if $code == 3 :: {
        $char = 50
    }
    if $code == 4 :: {
        $char = 51
    }
    if $code == 5 :: {
        $char = 52
    }
    if $code == 6 :: {
        $char = 53
    }
    if $code == 7 :: {
        $char = 54
    }
    if $code == 8 :: {
        $char = 55
    }
    if $code == 9 :: {
        $char = 56
    }
    if $code == 10 :: {
        $char = 57
    }
    if $code == 11 :: {
        $char = 48
    }
    if $code == 57 :: {
        $char = 32
    }
    if $code == 28 :: {
        $char = 13
    }
    if $code == 14 :: {
        $char = 8
    }

    if $key_shift == 1 :: {
        if $code == 2 :: {
            $char = 33
        }
        if $code == 3 :: {
            $char = 64
        }
        if $code == 4 :: {
            $char = 35
        }
        if $code == 5 :: {
            $char = 36
        }
        if $code == 6 :: {
            $char = 37
        }
        if $code == 7 :: {
            $char = 94
        }
        if $code == 8 :: {
            $char = 38
        }
        if $code == 9 :: {
            $char = 42
        }
        if $code == 10 :: {
            $char = 40
        }
        if $code == 11 :: {
            $char = 41
        }
    }

    if $code == 12 :: {
        $char = 45
    }
    if $code == 13 :: {
        $char = 61
    }
    if $code == 26 :: {
        $char = 91
    }
    if $code == 27 :: {
        $char = 93
    }
    if $code == 39 :: {
        $char = 59
    }
    if $code == 40 :: {
        $char = 39
    }
    if $code == 41 :: {
        $char = 96
    }
    if $code == 43 :: {
        $char = 92
    }
    if $code == 51 :: {
        $char = 44
    }
    if $code == 52 :: {
        $char = 46
    }
    if $code == 53 :: {
        $char = 47
    }

    if $key_shift == 1 :: {
        if $code == 12 :: {
            $char = 95
        }
        if $code == 13 :: {
            $char = 43
        }
        if $code == 26 :: {
            $char = 123
        }
        if $code == 27 :: {
            $char = 125
        }
        if $code == 39 :: {
            $char = 58
        }
        if $code == 40 :: {
            $char = 34
        }
        if $code == 41 :: {
            $char = 126
        }
        if $code == 43 :: {
            $char = 124
        }
        if $code == 51 :: {
            $char = 60
        }
        if $code == 52 :: {
            $char = 62
        }
        if $code == 53 :: {
            $char = 63
        }
    }

    return $char
}

def same($buffer $[raw::Block], $length $[number], $word $[raw::Block]) -> $[bool] :: {
    if $length !~ raw::size(->block:$word) :: {
        return false
    }

    $index = 0

    while $index < $length :: {
        $left = raw::load(->block:$buffer, ->offset:$index, ->type:"u8")
        $right = raw::load(->block:$word, ->offset:$index, ->type:"u8")

        if $left !~ $right :: {
            return false
        }

        $index++
    }

    return true
}

@unsafe

def shell_command($buffer $[raw::Block], $length $[number], $bitmap $[raw::Block]) :: {
    $known = false

    if same($buffer, $length, raw::static(->text:"help")) :: {
        $known = true
        say(raw::static(->text:"\nFOS commands\n"))
        say(raw::static(->text:"  help    show this list\n"))
        say(raw::static(->text:"  clear   clear the screen\n"))
        say(raw::static(->text:"  info    kernel and architecture information\n"))
        say(raw::static(->text:"  mem     physical memory statistics\n"))
        say(raw::static(->text:"  alloc   allocate one 4 KiB physical page\n"))
        say(raw::static(->text:"  reboot  restart the machine\n"))
        say(raw::static(->text:"  halt    stop the processor\n"))
    }

    if same($buffer, $length, raw::static(->text:"exit")) :: {
        $known = true
        $shell_exit = 1
    }

    if same($buffer, $length, raw::static(->text:"clear")) :: {
        $known = true
        vga_clear()
    }

    if same($buffer, $length, raw::static(->text:"info")) :: {
        $known = true
        say(raw::static(->text:"\nFOS 0.5.0-dev\n"))
        say(raw::static(->text:"architecture: x86-64\n"))
        say(raw::static(->text:"boot protocol: Multiboot v1\n"))
        say(raw::static(->text:"kernel model: monolithic / freestanding\n"))
        say(raw::static(->text:"display: 80x25 VGA fallback / GRUB framebuffer\n"))
        say(raw::static(->text:"input: PS/2 keyboard + mouse\n"))
    }

    if same($buffer, $length, raw::static(->text:"mem")) :: {
        $known = true
        say(raw::static(->text:"\nphysical memory manager\n"))
        say(raw::static(->text:"free 4 KiB pages: "))
        put_num($free_pages)
        say(raw::static(->text:"\nfree memory (KiB): "))
        put_num($free_pages * 4)
        say(raw::static(->text:"\nallocator range: 16 MiB - 4 GiB\n"))
    }

    if same($buffer, $length, raw::static(->text:"alloc")) :: {
        $known = true
        $address = page_alloc($bitmap)
        say(raw::static(->text:"\n"))

        if $address == 0 :: {
            say(raw::static(->text:"allocation failed: no free page\n"))
        } else :: {
            $free_pages--
            say(raw::static(->text:"allocated physical page at decimal address "))
            put_num($address)
            say(raw::static(->text:"\n"))
            say(raw::static(->text:"\nPress any key to continue...\n"))
            keyboard_get()
        }
    }

    if same($buffer, $length, raw::static(->text:"reboot")) :: {
        $known = true
        say(raw::static(->text:"rebooting...\n"))

        while (asm::inb(->port:100) // 2) % 2 !~ 0 :: {
            asm::pause()
        }

        asm::outb(->port:100, ->value:254)

        while true :: {
            asm::hlt()
        }
    }

    if same($buffer, $length, raw::static(->text:"halt")) :: {
        $known = true
        say(raw::static(->text:"system halted\n"))
        asm::cli()

        while true :: {
            asm::hlt()
        }
    }

    if not $known :: {
        say(raw::static(->text:"unknown command; type 'help'\n"))
    }
}

def put_num($value $[number]) :: {
    if $value < 0 :: {
        vga_put(45)
        put_num(0 - $value)
        return
    }

    if $value >= 10 :: {
        put_num($value // 10)
    }

    vga_put(48 + $value % 10)
}

def mark_page($bitmap $[raw::Block], $page $[number], $free $[bool]) :: {
    $byte_index = $page // 8
    $bit_index = $page % 8
    $mask = 1
    $step = 0

    while $step < $bit_index :: {
        $mask *= 2
        $step++
    }

    $old = raw::load(->block:$bitmap, ->offset:$byte_index, ->type:"u8")
    $set = ($old // $mask) % 2

    if $free and $set == 1 :: {
        $old -= $mask
    }

    if not $free and $set == 0 :: {
        $old += $mask
    }

    raw::store(->block:$bitmap, ->offset:$byte_index, ->type:"u8", ->value:$old)
}

@unsafe

def memory_init($bitmap $[raw::Block]) -> $[number] :: {
    $index = 0

    while $index < 131072 :: {
        raw::store(->block:$bitmap, ->offset:$index, ->type:"u8", ->value:255)
        $index++
    }

    $boot_address = asm::boot_info()

    if $boot_address == 0 :: {
        return 0
    }

    $boot $[raw::Block] >> raw::map(->address:$boot_address, ->length:52)

    $flags = raw::load(->block:$boot, ->offset:0, ->type:"u32")

    if ($flags // 64) % 2 == 0 :: {
        return 0
    }

    $map_length = raw::load(->block:$boot, ->offset:44, ->type:"u32")
    $map_address = raw::load(->block:$boot, ->offset:48, ->type:"u32")

    if $map_length == 0 or $map_address == 0 :: {
        return 0
    }

    $map $[raw::Block] >> raw::map(->address:$map_address, ->length:$map_length)

    $cursor = 0
    $available = 0

    while $cursor + 24 <= $map_length :: {
        $entry_size = raw::load(->block:$map, ->offset:$cursor, ->type:"u32")

        if $entry_size < 20 or $cursor + $entry_size + 4 > $map_length :: {
            return $available
        }

        $base = raw::load(->block:$map, ->offset:$cursor + 4, ->type:"u64")
        $region_length = raw::load(->block:$map, ->offset:$cursor + 12, ->type:"u64")
        $kind = raw::load(->block:$map, ->offset:$cursor + 20, ->type:"u32")

        if $kind == 1 and $region_length > 0 :: {
            $first = ($base + 4095) // 4096
            $last = ($base + $region_length) // 4096

            if $first < 4096 :: {
                $first = 4096
            }

            if $last > 1048576 :: {
                $last = 1048576
            }

            while $first < $last :: {
                mark_page($bitmap, $first, true)
                $available++
                $first++
            }
        }

        $cursor += $entry_size + 4
    }

    return $available
}

def page_alloc($bitmap $[raw::Block]) -> $[number] :: {
    $page = $next_page

    while $page < 1048576 :: {
        $byte_index = $page // 8
        $bit_index = $page % 8
        $mask = 1
        $step = 0

        while $step < $bit_index :: {
            $mask *= 2
            $step++
        }

        $value = raw::load(->block:$bitmap, ->offset:$byte_index, ->type:"u8")

        if ($value // $mask) % 2 == 0 :: {
            mark_page($bitmap, $page, false)
            $next_page = $page + 1
            return $page * 4096
        }

        $page++
    }

    $page = 4096

    while $page < $next_page :: {
        $byte_index = $page // 8
        $bit_index = $page % 8
        $mask = 1
        $step = 0

        while $step < $bit_index :: {
            $mask *= 2
            $step++
        }

        $value = raw::load(->block:$bitmap, ->offset:$byte_index, ->type:"u8")

        if ($value // $mask) % 2 == 0 :: {
            mark_page($bitmap, $page, false)
            return $page * 4096
        }

        $page++
    }

    return 0
}

def page_release($bitmap $[raw::Block], $address $[number]) -> $[bool] :: {
    if $address % 4096 !~ 0 :: {
        return false
    }

    $page = $address // 4096

    if $page < 4096 or $page >= 1048576 :: {
        return false
    }

    $byte_index = $page // 8
    $bit_index = $page % 8
    $mask = 1
    $step = 0

    while $step < $bit_index :: {
        $mask *= 2
        $step++
    }

    $value = raw::load(->block:$bitmap, ->offset:$byte_index, ->type:"u8")

    if ($value // $mask) % 2 == 0 :: {
        return false
    }

    mark_page($bitmap, $page, true)
    $free_pages++

    if $page < $next_page :: {
        $next_page = $page
    }

    return true
}


^ Multiboot v1 framebuffer information. The boot header requests 800x600x32.
$fb_address = 0
$fb_pitch = 0
$fb_width = 0
$fb_height = 0
$fb_bpp = 0
$fb_type = 0

$mouse_x = 0
$mouse_y = 0
$mouse_buttons = 0
$mouse_packet_index = 0
$mouse_packet_0 = 0
$mouse_packet_1 = 0
$mouse_packet_2 = 0
$mouse_ready = false

^ Probe the framebuffer fields in the Multiboot information structure.
@unsafe
def framebuffer_init() :: {
    $info_address = asm::boot_info()
    if $info_address == 0 :: {
        return
    }

    $info $[raw::Block] >> raw::map(->address:$info_address, ->length:116)
    $flags = raw::load(->block:$info, ->offset:0, ->type:"u32")

    if ($flags // 4096) % 2 == 0 :: {
        return
    }

    $fb_address = raw::load(->block:$info, ->offset:88, ->type:"u64")
    $fb_pitch = raw::load(->block:$info, ->offset:96, ->type:"u32")
    $fb_width = raw::load(->block:$info, ->offset:100, ->type:"u32")
    $fb_height = raw::load(->block:$info, ->offset:104, ->type:"u32")
    $fb_bpp = raw::load(->block:$info, ->offset:108, ->type:"u8")
    $fb_type = raw::load(->block:$info, ->offset:109, ->type:"u8")

    if $fb_address == 0 or $fb_pitch == 0 or $fb_width == 0 or $fb_height == 0 :: {
        $fb_address = 0
        return
    }
}

^ PS/2 auxiliary device initialization. Uses bounded waits to avoid hanging boot.
@unsafe
def mouse_wait_write() -> $[bool] :: {
    $tries = 0
    while $tries < 100000 :: {
        if (asm::inb(->port:100) // 2) % 2 == 0 :: {
            return true
        }
        asm::pause()
        $tries++
    }
    return false
}

@unsafe

def mouse_wait_read() -> $[bool] :: {
    $tries = 0
    while $tries < 100000 :: {
        if asm::inb(->port:100) % 2 == 1 :: {
            return true
        }
        asm::pause()
        $tries++
    }
    return false
}

@unsafe

def mouse_send($value $[number]) -> $[bool] :: {
    if not mouse_wait_write() :: {
        return false
    }
    asm::outb(->port:100, ->value:212)
    if not mouse_wait_write() :: {
        return false
    }
    asm::outb(->port:96, ->value:$value)
    if not mouse_wait_read() :: {
        return false
    }
    $ack = asm::inb(->port:96)
    return $ack == 250
}

@unsafe

def mouse_init() -> $[bool] :: {
    $mouse_x = 400
    $mouse_y = 300
    $mouse_buttons = 0
    $mouse_packet_index = 0

    if not mouse_wait_write() :: {
        return false
    }
    asm::outb(->port:100, ->value:168)

    if not mouse_send(246) :: {
        return false
    }
    if not mouse_send(244) :: {
        return false
    }

    $mouse_ready = true
    return true
}

^ Poll one complete three-byte PS/2 mouse packet. Returns true when state changes.
@unsafe
def mouse_poll() -> $[bool] :: {
    if not $mouse_ready :: {
        return false
    }

    $status = asm::inb(->port:100)
    if $status % 2 == 0 or ($status // 32) % 2 == 0 :: {
        return false
    }

    $value = asm::inb(->port:96)
    if $mouse_packet_index == 0 :: {
        if ($value // 8) % 2 == 0 :: {
            return false
        }
        $mouse_packet_0 = $value
        $mouse_packet_index = 1
        return false
    }

    if $mouse_packet_index == 1 :: {
        $mouse_packet_1 = $value
        $mouse_packet_index = 2
        return false
    }

    $mouse_packet_2 = $value
    $mouse_packet_index = 0

    $dx = $mouse_packet_1
    $dy = $mouse_packet_2
    if $dx >= 128 :: {
        $dx -= 256
    }
    if $dy >= 128 :: {
        $dy -= 256
    }

    $mouse_x += $dx
    $mouse_y -= $dy

    $max_x = 799
    $max_y = 599
    if $fb_width > 0 :: {
        $max_x = $fb_width - 1
    }
    if $fb_height > 0 :: {
        $max_y = $fb_height - 1
    }

    if $mouse_x < 0 :: {
        $mouse_x = 0
    }
    if $mouse_y < 0 :: {
        $mouse_y = 0
    }
    if $mouse_x > $max_x :: {
        $mouse_x = $max_x
    }
    if $mouse_y > $max_y :: {
        $mouse_y = $max_y
    }

    $mouse_buttons = $mouse_packet_0 % 8
    return true
}
