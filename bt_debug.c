extern long write(int fd, const void *buf, unsigned long len);

static void put_str(const char *s) {
    unsigned long n = 0;
    while (s[n]) n++;
    write(2, s, n);
}

static void put_hex(unsigned long v) {
    char buf[18];
    buf[0] = '0'; buf[1] = 'x';
    for (int i = 0; i < 16; i++) {
        int shift = (15 - i) * 4;
        int d = (int)((v >> shift) & 0xF);
        buf[2 + i] = (char)(d < 10 ? ('0' + d) : ('a' + d - 10));
    }
    write(2, buf, 18);
}

typedef void *id;
typedef void *SEL;
typedef void *Class;
typedef void *IMP;

extern Class objc_getClass(const char *name);
extern Class object_getClass(id obj);
extern SEL   sel_registerName(const char *name);
extern int   class_addMethod(Class cls, SEL name, IMP imp, const char *types);
extern void *class_getInstanceMethod(Class cls, SEL name);

static id registerForConnectNotifications(id self, SEL _cmd, id observer, SEL inSelector) {
    (void)self; (void)_cmd; (void)observer; (void)inSelector;
    return (id)0;
}

__attribute__((constructor))
static void bluetooth_shim_init(void) {
    put_str("[bt-shim] start\n");

    Class cls = objc_getClass("IOBluetoothDevice");
    put_str("[bt-shim] cls=");
    put_hex((unsigned long)cls);
    put_str("\n");

    if (!cls) {
        put_str("[bt-shim] cls NULL, abort\n");
        return;
    }

    Class meta = object_getClass((id)cls);
    put_str("[bt-shim] meta=");
    put_hex((unsigned long)meta);
    put_str("\n");

    SEL sel = sel_registerName("registerForConnectNotifications:selector:");
    put_str("[bt-shim] sel=");
    put_hex((unsigned long)sel);
    put_str("\n");

    int ok = class_addMethod(meta, sel, (IMP)registerForConnectNotifications, "@@:@:@");
    unsigned long ok_bit = (ok != 0) ? 1UL : 0UL;
    put_str("[bt-shim] addMethod=");
    put_hex(ok_bit);
    put_str("\n");

    void *m = class_getInstanceMethod(meta, sel);
    put_str("[bt-shim] find_on_meta=");
    put_hex((unsigned long)m);
    put_str("\n");
}
