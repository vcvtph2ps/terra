#include <lunar/common/driver/metadata.h>
#include <lunar/common/lunar_build_info.h>

#define DRIVER_NAME "drivertest"
#define DRIVER_VERSION "1.0.0"
#define DRIVER_AUTHORS "Luna <3"
#define DRIVER_LICENSE "MIT"

LUNAR_DRIVER_METADATA(DRIVER_NAME, DRIVER_VERSION, DRIVER_AUTHORS,
                      DRIVER_LICENSE, LUNAR_BUILD_INFO_VERSION);

void print(const char *);

#if defined(__x86_64__)
#define ISA_NAME "x86_64"
#elif defined(__riscv) && __riscv_xlen == 64
#define ISA_NAME "RISC-V"
#elif defined(__ia64__)
#define ISA_NAME "Itanium"
#endif

void driver_main(void) { print("Hello, world. (" ISA_NAME ")\n"); }
