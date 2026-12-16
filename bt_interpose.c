extern long write(int fd, const void *buf, unsigned long len);

static void put_str(const char *s) {
    unsigned long n = 0;
    while (s[n]) n++;
    write(2, s, n);
}

static int str_eq(const char *a, const char *b) {
    while (*a && *b) { if (*a != *b) return 0; a++; b++; }
    return *a == *b;
}

typedef void *id;
typedef void *SEL;
typedef void *Class;
typedef void *IMP;

extern Class objc_getClass(const char *name);
extern Class objc_lookUpClass(const char *name);
extern Class objc_allocateClassPair(Class superclass, const char *name, unsigned long extraBytes);
extern void  objc_registerClassPair(Class cls);
extern Class object_getClass(id obj);
extern SEL   sel_registerName(const char *name);
extern int   class_addMethod(Class cls, SEL name, IMP imp, const char *types);

static Class g_bt_class = 0;

static id registerForConnectNotifications(id self, SEL _cmd, id observer, SEL inSelector) {
    (void)self; (void)_cmd; (void)observer; (void)inSelector;
    return (id)0;
}

static int resolveClassMethod(id self, SEL _cmd, SEL sel) {
    if (sel == sel_registerName("registerForConnectNotifications:selector:")) {
        class_addMethod(object_getClass((id)self), sel, (IMP)registerForConnectNotifications, "@@:@:@");
        return 1;
    }
    return 0;
}

static Class my_objc_getClass(const char *name) {
    if (name && str_eq(name, "IOBluetoothDevice") && g_bt_class) {
        put_str("[bt-ip] getClass intercepted -> dummy\n");
        return g_bt_class;
    }
    return objc_getClass(name);
}

static Class my_objc_lookUpClass(const char *name) {
    if (name && str_eq(name, "IOBluetoothDevice") && g_bt_class) {
        put_str("[bt-ip] lookUpClass intercepted -> dummy\n");
        return g_bt_class;
    }
    return objc_lookUpClass(name);
}

#define DYLD_INTERPOSE(_replacement,_replacee) \
   __attribute__((used)) static struct{ const void* replacement; const void* replacee; } _interpose_##_replacee __attribute__ ((section ("__DATA,__interpose"))) = { (const void*)(unsigned long)&_replacement, (const void*)(unsigned long)&_replacee };

DYLD_INTERPOSE(my_objc_getClass, objc_getClass)
DYLD_INTERPOSE(my_objc_lookUpClass, objc_lookUpClass)

__attribute__((constructor))
static void bt_interpose_init(void) {
    put_str("[bt-ip] start\n");

    Class cls = objc_getClass("IOBluetoothDevice");
    if (!cls) {
        Class ns = objc_getClass("NSObject");
        cls = objc_allocateClassPair(ns, "IOBluetoothDevice", 0);
        if (!cls) { put_str("[bt-ip] allocate FAIL\n"); return; }

        Class meta = object_getClass((id)cls);
        class_addMethod(meta, sel_registerName("registerForConnectNotifications:selector:"),
                        (IMP)registerForConnectNotifications, "@@:@:@");
        class_addMethod(meta, sel_registerName("resolveClassMethod:"),
                        (IMP)resolveClassMethod, "c@::");

        objc_registerClassPair(cls);
        put_str("[bt-ip] class created & registered\n");
    } else {
        put_str("[bt-ip] class already existed\n");
    }

    g_bt_class = cls;
}
