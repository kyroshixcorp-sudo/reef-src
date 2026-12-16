extern long write(int fd, const void *buf, unsigned long len);

static void put_str(const char *s) {
    unsigned long n = 0;
    while (s[n]) n++;
    write(2, s, n);
}

typedef void *id;
typedef void *SEL;
typedef void *Class;
typedef void *IMP;

extern Class objc_getClass(const char *name);
extern Class objc_allocateClassPair(Class superclass, const char *name, unsigned long extraBytes);
extern void  objc_registerClassPair(Class cls);
extern Class object_getClass(id obj);
extern SEL   sel_registerName(const char *name);
extern int   class_addMethod(Class cls, SEL name, IMP imp, const char *types);

static id registerForConnectNotifications(id self, SEL _cmd, id observer, SEL inSelector) {
    (void)self; (void)_cmd; (void)observer; (void)inSelector;
    return (id)0;
}

__attribute__((constructor))
static void bluetooth_create_init(void) {
    put_str("[bt-create] start\n");

    Class cls = objc_getClass("IOBluetoothDevice");
    put_str("[bt-create] existing cls=");
    put_str(cls ? "FOUND\n" : "NULL\n");

    if (!cls) {
        // Cria a classe dummy herdando de NSObject (se existir)
        Class superclass = objc_getClass("NSObject");
        put_str("[bt-create] superclass=");
        put_str(superclass ? "NSObject\n" : "NULL\n");

        cls = objc_allocateClassPair(superclass, "IOBluetoothDevice", 0);
        put_str("[bt-create] allocate=");
        put_str(cls ? "OK\n" : "FAIL\n");

        if (cls) {
            Class meta = object_getClass((id)cls);
            SEL sel = sel_registerName("registerForConnectNotifications:selector:");
            int ok = class_addMethod(meta, sel, (IMP)registerForConnectNotifications, "@@:@:@");
            put_str("[bt-create] addMethod=");
            put_str(ok ? "OK\n" : "FAIL\n");

            objc_registerClassPair(cls);
            put_str("[bt-create] registered\n");
        }
    }

    put_str("[bt-create] done\n");
}
