#include "fos.h"

static uint32_t pci_read32(uint8_t bus, uint8_t device, uint8_t function, uint8_t offset) {
    uint32_t address = 0x80000000u | ((uint32_t)bus << 16) | ((uint32_t)device << 11)
        | ((uint32_t)function << 8) | (offset & 0xfcu);
    __asm__ volatile("outl %%eax, %%dx" : : "d"(0xcf8u), "a"(address));
    uint32_t value;
    __asm__ volatile("inl %%dx, %%eax" : "=a"(value) : "d"(0xcfcu));
    return value;
}

static void pci_copy(uint8_t bus, uint8_t device, uint8_t function, FosNetInfo *status) {
    status->vendor = pci_read32(bus, device, function, 0) & 0xffffu;
    status->device = pci_read32(bus, device, function, 0) >> 16;
}

void fos_network_status(FosNetInfo *status) {
    if (!status) return;
    *status = (FosNetInfo){0};
    status->ready = 1;
    status->nic_count = 0;
    for (uint16_t bus = 0; bus < 256 && status->nic_count == 0; ++bus) {
        for (uint8_t device = 0; device < 32 && status->nic_count == 0; ++device) {
            for (uint8_t function = 0; function < 8 && status->nic_count == 0; ++function) {
                uint32_t id = pci_read32((uint8_t)bus, device, function, 0);
                if (id == 0xffffffffu || id == 0u) continue;
                uint32_t class = pci_read32((uint8_t)bus, device, function, 8);
                if ((class >> 24) != 0x02u) continue;
                pci_copy((uint8_t)bus, device, function, status);
                status->nic_count = 1;
                if (status->vendor == 0x1af4u) {
                    __builtin_memcpy(status->model, "virtio-net", 11);
                } else if (status->vendor == 0x8086u) {
                    __builtin_memcpy(status->model, "Intel network", 14);
                } else if (status->vendor == 0x10ecu) {
                    __builtin_memcpy(status->model, "RTL8139", 8);
                } else {
                    __builtin_memcpy(status->model, "PCI Ethernet", 13);
                }
            }
        }
    }
    if (status->nic_count == 0) {
        __builtin_memcpy(status->model, "loopback", 9);
    }
}
