extern long write(int fd, const void *buf, unsigned long len);
extern int usleep(unsigned int usec);
extern int pthread_create(void **thread, const void *attr, void *(*start_routine)(void *), void *arg);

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
extern Class object_getClass(id obj);
extern SEL   sel_registerName(const char *name);
extern int   class_addMethod(Class cls, SEL name, IMP imp, const char *types);
extern void *class_getClassMethod(Class cls, SEL name);

static id registerForConnectNotifications(id self, SEL _cmd, id observer, SEL inSelector) {
    (void)self; (void)_cmd; (void)observer; (void)inSelector;
    return (id)0;
}

static void *watcher_main(void *arg) {
    (void)arg;
    SEL sel = sel_registerName("registerForConnectNotifications:selector:");
    for (int i = 0; i < 600; i++) {
        Class cls = objc_getClass("IOBluetoothDevice");
        if (cls) {
            Class meta = object_getClass((id)cls);
            void *existing = class_getClassMethod(cls, sel);
            if (!existing) {
                int ok = class_addMethod(meta, sel, (IMP)registerForConnectNotifications, "@@:@:@");
                put_str("[bt-watch] found class, added method ok=");
                put_str(ok ? "1\n" : "0\n");
            }
        }
        usleep(100000);
    }
    return (void*)0;
}

__attribute__((constructor))
static void bt_watch_init(void) {
    put_str("[bt-watch] init\n");
    void *thread = (void*)0;
    int rc = pthread_create(&thread, (void*)0, watcher_main, (void*)0);
    put_str("[bt-watch] pthread_create rc=");
    put_str(rc == 0 ? "0\n" : "fail\n");
}
