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
typedef void *Method;

extern Class objc_getClass(const char *name);
extern SEL   sel_registerName(const char *name);
extern Method class_getInstanceMethod(Class cls, SEL name);
extern IMP   method_setImplementation(Method m, IMP imp);
extern int   sel_isEqual(SEL a, SEL b);

static void my_doesNotRecognizeSelector(id self, SEL _cmd) {
    // _cmd é o seletor que não foi reconhecido (o segundo argumento oculto)
    // Na verdade, a assinatura é: - (void)doesNotRecognizeSelector:(SEL)aSelector
    // Então o primeiro argumento visível é o seletor problemático.
    (void)self; (void)_cmd;
    // Não faz nada — retorna silenciosamente.
    put_str("[bt-dnr] swallowed unrecognized selector\n");
}

__attribute__((constructor))
static void bt_doesnot_init(void) {
    Class nsobject = objc_getClass("NSObject");
    if (!nsobject) { put_str("[bt-dnr] no NSObject\n"); return; }

    SEL dnr = sel_registerName("doesNotRecognizeSelector:");
    Method m = class_getInstanceMethod(nsobject, dnr);
    if (!m) {
        put_str("[bt-dnr] method not found\n");
        return;
    }

    IMP old = method_setImplementation(m, (IMP)my_doesNotRecognizeSelector);
    put_str("[bt-dnr] replaced, old=");
    // (imprimir ponteiro seria útil, mas omitimos por brevidade)
    put_str("ok\n");
}
