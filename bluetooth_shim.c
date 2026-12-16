typedef void *id;
typedef void *SEL;
typedef void *Class;
typedef void *IMP;

extern Class objc_getClass(const char *name);
extern Class object_getClass(id obj);
extern SEL   sel_registerName(const char *name);
extern int   class_addMethod(Class cls, SEL name, IMP imp, const char *types);

static id registerForConnectNotifications(id self, SEL _cmd, id observer, SEL inSelector) {
    (void)self; (void)_cmd; (void)observer; (void)inSelector;
    return (id)0;
}

__attribute__((constructor))
static void bluetooth_shim_init(void) {
    Class cls = objc_getClass("IOBluetoothDevice");
    if (!cls) return;
    Class meta = object_getClass((id)cls);
    SEL sel = sel_registerName("registerForConnectNotifications:selector:");
    class_addMethod(meta, sel, (IMP)registerForConnectNotifications, "@@:@:@");
}
