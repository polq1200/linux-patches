#!/bin/bash
# Script to add vmware modules into the linux kernel
# to build them into the kernel (=y)

# Check whether we are running in a kernel tree
for d in Documentation arch include drivers fs init ipc kernel lib scripts; do
	[ -d "$d" ] || { echo "Please run this script inside a linux kernel tree" >&2; exit 1; }
done

# Make the vmware directory and copy the module source to it
mkdir -p drivers/misc/vmware

for m in vmnet vmmon; do
	cp -a /usr/src/vmware*/"$m"-only drivers/misc/vmware/"$m" || { echo "Copying vmware modules failed" >&2; exit 1; }
done

# Create all the makefiles and Kconfig

set -e 

rm -f drivers/misc/vmware/vmmon/Makefile.kernel drivers/misc/vmware/vmmon/Makefile.normal drivers/misc/vmware/vmmon/Makefile drivers/misc/vmware/vmnet/Makefile.kernel drivers/misc/vmware/vmnet/Makefile.normal drivers/misc/vmware/vmnet/Makefile

cat > drivers/misc/vmware/Makefile <<'EOF'
obj-$(CONFIG_VMWARE_VMMON) += vmmon/
obj-$(CONFIG_VMWARE_VMNET) += vmnet/
EOF

cat > drivers/misc/vmware/Kconfig <<'EOF'
config VMWARE_VMMON
	tristate "VMware Workstation host driver (vmmon)"
	depends on X86_64
	help
	  In-tree copy of the VMware Workstation vmmon driver.

config VMWARE_VMNET
	tristate "VMware Workstation networking driver (vmnet)"
	depends on X86_64 && NET
	help
	  In-tree copy of the VMware Workstation vmnet driver.
EOF

cat > drivers/misc/vmware/vmmon/Makefile <<'EOF'
# SPDX-License-Identifier: GPL-2.0-only
# In-tree build of VMware vmmon (replaces Makefile/Makefile.kernel)

# Source dir, valid whether $(src) is relative to srctree or absolute
vmw_dir := $(if $(filter /%,$(src)),$(src),$(srctree)/$(src))

# Same probe the original Makefile ran (0 = timer_delete_sync is declared)
vmw_timer := $(shell grep "int timer_delete_sync" $(srctree)/include/linux/timer.h >/dev/null 2>&1; echo $$?)

ccflags-y += -DVMMON -DVMCORE -DVMW_USING_KBUILD -Wall -Wstrict-prototypes
ccflags-y += -I$(vmw_dir)/include -I$(vmw_dir)/include/x86 \
             -I$(vmw_dir)/common -I$(vmw_dir)/linux
ccflags-y += -DTIMER_DELETE_SYNC_MISSING=$(vmw_timer)

obj-$(CONFIG_VMWARE_VMMON) += vmmon.o

vmmon-y := $(patsubst $(vmw_dir)/%.c,%.o,$(wildcard \
		$(vmw_dir)/linux/*.c $(vmw_dir)/common/*.c $(vmw_dir)/bootstrap/*.c))
EOF

cat > drivers/misc/vmware/vmnet/Makefile <<'EOF'
# SPDX-License-Identifier: GPL-2.0-only
# In-tree build of VMware vmnet (replaces Makefile/Makefile.kernel)

vmw_dir := $(if $(filter /%,$(src)),$(src),$(srctree)/$(src))

vmw_timer := $(shell grep "int timer_delete_sync" $(srctree)/include/linux/timer.h >/dev/null 2>&1; echo $$?)

ccflags-y += -DVMW_USING_KBUILD -Wall -Wstrict-prototypes
ccflags-y += -I$(vmw_dir)
ccflags-y += -DTIMER_DELETE_SYNC_MISSING=$(vmw_timer)

obj-$(CONFIG_VMWARE_VMNET) += vmnet.o

vmnet-y := driver.o hub.o userif.o netif.o bridge.o procfs.o smac_compat.o \
           smac.o vnetEvent.o vnetUserListener.o
EOF

sed -i '$ i source "drivers/misc/vmware/Kconfig"' drivers/misc/Kconfig

printf 'obj-y += vmware/' >> drivers/misc/Makefile


# Apply the required patches to the source to fix build

patch -p1 <<'PATCH'
--- a/drivers/misc/vmware/vmmon/linux/driverLog.c
+++ b/drivers/misc/vmware/vmmon/linux/driverLog.c
@@ -178,7 +178,7 @@ Log(const char *fmt, ...)  // IN: log format string
  *
  *----------------------------------------------------------------------
  */
-
+#if 0 /* in-tree: Panic() maps to the kernel's panic() via vm_assert.h */
 void
 Panic(const char *fmt, ...)  // IN: panic format string
 {
@@ -197,3 +197,4 @@ Panic(const char *fmt, ...)  // IN: panic format string
 
    while (1);
 }
+#endif
PATCH

patch -p1 <<'PATCH'
--- a/arch/x86/kernel/vmlinux.lds.S
+++ b/arch/x86/kernel/vmlinux.lds.S
@@ -164,5 +164,8 @@ SECTIONS
		*(.text..__x86.indirect_thunk)
		*(.text..__x86.return_thunk)
 #endif
+		. = ALIGN(PAGE_SIZE);
+		*(.text$cross)
+		. = ALIGN(PAGE_SIZE);
		STATIC_CALL_TEXT
		*(.gnu.warning)
PATCH

patch -p1 <<'PATCH'
--- a/drivers/misc/vmware/vmmon/include/driver-config.h
+++ b/drivers/misc/vmware/vmmon/include/driver-config.h
@@ -37,12 +37,6 @@
 #include "compat_version.h"
 #include "compat_autoconf.h"
 
-/*
- * We rely on Kernel Module support.  Check here.
- */
-#ifndef CONFIG_MODULES
-#   error "No Module support in this kernel.  Please configure with CONFIG_MODULES"
-#endif
 
 /*
  * 2.2 kernels still use __SMP__ (derived from CONFIG_SMP
PATCH

patch -p1 <<'PATCH'
--- a/drivers/misc/vmware/vmnet/driver-config.h
+++ b/drivers/misc/vmware/vmnet/driver-config.h
@@ -37,12 +37,6 @@
 #include "compat_version.h"
 #include "compat_autoconf.h"
 
-/*
- * We rely on Kernel Module support.  Check here.
- */
-#ifndef CONFIG_MODULES
-#   error "No Module support in this kernel.  Please configure with CONFIG_MODULES"
-#endif
 
 /*
  * 2.2 kernels still use __SMP__ (derived from CONFIG_SMP
PATCH


