extern long write(int fd, const void *buf, unsigned long len);

__attribute__((constructor))
static void test_init(void) {
    const char msg[] = "[shim] injected OK\n";
    write(2, msg, sizeof(msg) - 1);
}
