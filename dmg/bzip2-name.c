/* udif.cpp of hdiutil opens libbz2 with the name Linux gives it; FreeBSD's is libbz2.so.4 (in the base system).  build.sh compiles udif.cpp with -Ddlopen=pear_dlopen,
 * so that the upstream file stays unchanged.  BSD-2-Clause. */
#include <dlfcn.h>
#include <string.h>

void *
pear_dlopen(const char *name, int mode)
{
#ifdef __FreeBSD__
	if (name != NULL && strncmp(name, "libbz2.", 7) == 0)
		name = "/usr/lib/libbz2.so.4";
#endif
#ifdef __APPLE__
	if (name != NULL && strncmp(name, "libbz2.", 7) == 0)
		name = "/usr/lib/libbz2.dylib";
#endif
	return (dlopen(name, mode));
}
