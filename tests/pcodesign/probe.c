#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
int main(int argc, char **argv) {
	char cwd[1024]; char b[1024];
	printf("HOME=%s\nCFFIXED_USER_HOME=%s\nAPP_SANDBOX_CONTAINER_ID=%s\nTMPDIR=%s\nCWD=%s\n", getenv("HOME"), getenv("CFFIXED_USER_HOME"), getenv("APP_SANDBOX_CONTAINER_ID"), getenv("TMPDIR"), getcwd(cwd, sizeof cwd));
	snprintf(b, sizeof b, "%s/Library/Preferences/x.plist", getenv("HOME"));
	int fd = open(b, O_CREAT|O_WRONLY, 0600); printf("write in container: fd=%d\n", fd);
	fd = open("/Users/alex/.zshrc", O_RDONLY); printf("read ~/.zshrc outside: fd=%d\n", fd);
	fd = open("/etc/hosts", O_RDONLY); printf("read /etc/hosts: fd=%d\n", fd);
	if (argc > 1) sleep(atoi(argv[1]));
	return 0;
}
