
param(
    [string]$FabricExe = $env:FABRIC_EXE,
    [string]$FabricRoot = $env:FABRIC_ROOT,
    [switch]$FabricRuntime
)

$ErrorActionPreference = "Stop"
Push-Location $PSScriptRoot

function Require-Command([string]$Name, [string]$Hint) {
    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if (-not $command) {
        throw "$Name was not found. $Hint"
    }
    return $command
}

try {
    if (-not $FabricExe -and -not $FabricRoot) {
        $parent = Split-Path $PSScriptRoot -Parent
        $sourceCandidates = @(
            (Join-Path $parent "Fabric"),
            (Join-Path $parent "Fabric-ink-brew-eng-react (17)\Fabric")
        )

        $FabricRoot = $sourceCandidates |
            Where-Object { Test-Path (Join-Path $_ "Cargo.toml") } |
            Select-Object -First 1
    }

    if (-not $FabricExe -and $FabricRoot) {
        $FabricRoot = (Resolve-Path $FabricRoot).Path

        Require-Command "cargo" "Install Rust and Cargo."

        Write-Host "Building the external Fabric compiler at $FabricRoot..."
        cargo build --release --manifest-path (Join-Path $FabricRoot "Cargo.toml")

        if ($LASTEXITCODE -ne 0) {
            throw "Fabric compiler build failed with exit code $LASTEXITCODE"
        }

        $FabricExe = Join-Path $FabricRoot "target\release\fabric.exe"
    }

    if (-not $FabricExe) {
        $fabricCommand = Get-Command fabric -ErrorAction SilentlyContinue
        if ($fabricCommand) {
            $FabricExe = $fabricCommand.Source
        }
    }

    if (-not $FabricExe) {
        $parent = Split-Path $PSScriptRoot -Parent
        $candidates = @(
            (Join-Path $parent "Fabric\target\release\fabric.exe"),
            (Join-Path $parent "Fabric-ink-brew-eng-react (17)\Fabric\target\release\fabric.exe")
        )

        $FabricExe = $candidates |
            Where-Object { Test-Path $_ } |
            Select-Object -First 1
    }

    if (-not $FabricExe -or -not (Test-Path $FabricExe)) {
        throw "Fabric compiler not found. Pass -FabricExe or -FabricRoot. FOS remains separate from Fabric."
    }

    $FabricExe = (Resolve-Path $FabricExe).Path

    $linker = Require-Command "x86_64-elf-ld" "Install the MSYS2 x86_64-elf binutils package."
    $crossGcc = Get-Command x86_64-elf-gcc -ErrorAction SilentlyContinue
    $clang = Get-Command clang -ErrorAction SilentlyContinue

    if (-not $crossGcc -and -not $clang) {
        throw "Install x86_64-elf-gcc or Clang with x86_64-elf target support."
    }

    $grubRoot = "C:\tools\grub\grub-2.06-for-windows"
    $grubMkimage = Join-Path $grubRoot "grub-mkimage.exe"
    $xorriso = "C:\msys64\usr\bin\xorriso.exe"

    if (-not (Test-Path $grubMkimage)) {
        throw "GRUB grub-mkimage.exe not found: $grubMkimage"
    }

    if (-not (Test-Path $xorriso)) {
        throw "xorriso.exe not found: $xorriso"
    }

    $qemu = Require-Command "qemu-system-x86_64" "Install QEMU and add its bin directory to PATH."

    $linkerShim = Join-Path $env:TEMP "fos-elf-linker"
    New-Item -ItemType Directory -Force -Path $linkerShim | Out-Null
    Copy-Item $linker.Source (Join-Path $linkerShim "ld.exe") -Force
    $env:PATH = "$linkerShim;$env:PATH"

    New-Item -ItemType Directory -Force -Path build | Out-Null
    Remove-Item -Recurse -Force build\obj, build\pobj -ErrorAction SilentlyContinue

    $python = Require-Command "python" "Install Python 3 and add it to PATH."

    if ($crossGcc) {
        $env:ELF_CC = $crossGcc.Source
    }
    else {
        $env:ELF_CC = "`"$($clang.Source)`" --target=x86_64-elf"
    }

    $env:ELF_LD = $linker.Source

    if ($FabricRuntime) {
        if (-not $FabricRoot) {
            $FabricRoot = Split-Path (Split-Path (Split-Path $FabricExe -Parent) -Parent) -Parent
        }
        $env:FABRIC_EXE = $FabricExe
        $env:FABRIC_ROOT = (Resolve-Path $FabricRoot).Path
        Write-Host "Compiling the Fabric FOS runtime and desktop/window-manager services..."
        & $python.Source tools\build.py --fabric-runtime
    }
    else {
        Write-Host "Compiling the kernel glue and the desktop payload..."
        & $python.Source tools\build.py
    }

    if ($LASTEXITCODE -ne 0) {
        throw "Kernel and payload compilation failed."
    }

    Write-Host "Building FOS with Fabric..."

    if ($FabricRuntime) {
        $objects = "boot", "fabric_libc", "fallback_font", "format", "cpu", "platform", "panic", "paging", "interrupts", "interrupt-stubs", "start"
        $kernelSource = "build/kernel_fabric.f"
    }
    else {
        $objects = "boot", "libc", "fallback_font", "format", "cpu", "platform", "panic", "paging", "interrupts", "interrupt-stubs", "start"
        $kernelSource = "kernel.f"
    }
    $asmArgs = @()

    foreach ($object in $objects) {
        $asmArgs += "--asm"
        $asmArgs += "build/obj/$object.o"
    }

    & $FabricExe build --freestanding $kernelSource --boot multiboot @asmArgs -o build/fos.elf

    if ($LASTEXITCODE -ne 0) {
        throw "FOS kernel build failed with exit code $LASTEXITCODE"
    }

    $isoRoot = Join-Path $PSScriptRoot "build\iso"
    $grubBoot = Join-Path $isoRoot "boot\grub"
    $grubModules = Join-Path $grubRoot "i386-pc"

    Remove-Item -Recurse -Force $isoRoot -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $grubBoot | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $isoRoot "boot\assets") | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $grubBoot "i386-pc") | Out-Null

    Copy-Item build\fos.elf (Join-Path $isoRoot "boot\fos.elf") -Force
    Copy-Item build\desktop.bin (Join-Path $isoRoot "boot\desktop.bin") -Force
    Copy-Item (Join-Path $PSScriptRoot "assets\runtime\*") (Join-Path $isoRoot "boot\assets") -Recurse -Force
    & $python.Source tools\make_grub_cfg.py assets\runtime (Join-Path $grubBoot "grub.cfg") 800x600

    if ($LASTEXITCODE -ne 0) {
        throw "grub.cfg generation failed."
    }

    Write-Host "Generating BIOS GRUB boot image..."

    & $grubMkimage `
        --directory="$grubModules" `
        --format=i386-pc-eltorito `
        --prefix=/boot/grub `
        --output="$grubBoot\i386-pc\eltorito.img" `
        biosdisk iso9660 normal multiboot vbe all_video video_bochs video_cirrus

    if ($LASTEXITCODE -ne 0) {
        throw "GRUB boot image generation failed."
    }

    Write-Host "Creating bootable ISO..."

    & $xorriso `
        -as mkisofs `
        -R -J `
        -b boot/grub/i386-pc/eltorito.img `
        -no-emul-boot `
        -boot-load-size 4 `
        -boot-info-table `
        -o build/fos.iso `
        build/iso

    if ($LASTEXITCODE -ne 0) {
        throw "ISO creation failed."
    }

    if (-not (Test-Path build\fos.iso)) {
        throw "ISO file was not created."
    }

    Write-Host "FOS ISO created:"
    Get-Item build\fos.iso | Select-Object FullName, Length

    Write-Host "Launching FOS in QEMU..."
    Write-Host "Click the VM window to capture input. Press Ctrl+Alt+G to release it."

    & $qemu.Source -m 512M -cpu max -cdrom build\fos.iso -boot d -display sdl -vga std -serial none -monitor none -no-reboot

    if ($LASTEXITCODE -ne 0) {
        Write-Host "QEMU exited with code $LASTEXITCODE"
    }
}
catch {
    Write-Host "FOS ERROR: $_" -ForegroundColor Red
    exit 1
}
finally {
    Pop-Location
}
