// Exercise the same allocation boundary as the AppKit editor without loading it.
#include "Bridge.h"
#include <mach/mach.h>
#include <stdio.h>
#include <string.h>

static void footprint(int n) {
    task_vm_info_data_t vm;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm, &count) == KERN_SUCCESS)
        printf("%d evaluations footprint %llu KiB\n", n, vm.phys_footprint / 1024);
}

int main(void) {
    const char *input = "price = €120\n20% off price\n$250 in EUR\n2 hours 45 min in minutes\n"
                        "today + 14 days\nКредиты 300 000 + 500 000 RUB\n"
                        "car credit 50 000 EUR at 2,5% for 5 years monthly\n1/0";
    for (int i = 1; i <= 100000; ++i) {
        char *result = sumlet_eval(input, "USD=1.25 RUB=95", "2026-12-18", 12345);
        int ok = strstr(result, "887,37") && strstr(result, "800 000,00") && strstr(result, "!");
        sumlet_free(result);
        if (!ok) {
            fprintf(stderr, "Bridge verification failed\n");
            return 2;
        }
        if (i == 1000 || i == 50000 || i == 100000) footprint(i);
    }
    return 0;
}
