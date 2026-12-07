// #include <lunar/driver/kernel_build_info.h>
// #include <lunar/driver/metadata.h>
#include <lunar/common/driver/metadata.h>
#include <lunar/common/lunar_build_info.h>

#define DRIVER_NAME "drivertest"
#define DRIVER_VERSION "1.0.0"
#define DRIVER_AUTHORS "Luna <3"
#define DRIVER_LICENSE "MIT"

LUNAR_DRIVER_METADATA(DRIVER_NAME, DRIVER_VERSION, DRIVER_AUTHORS,
                      DRIVER_LICENSE, LUNAR_BUILD_INFO_VERSION);

void print(const char *);

void driver_main(void) { print("hello, world\n"); }
