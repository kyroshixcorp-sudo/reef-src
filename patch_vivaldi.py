import lief
from pathlib import Path

binary_path = Path("Vivaldi_test.app/Contents/MacOS/Vivaldi")
shim_path = Path.cwd() / "libbt_watch.dylib"

if not binary_path.exists():
    raise SystemExit(f"Binário não encontrado: {binary_path}")
if not shim_path.exists():
    raise SystemExit(f"Shim não encontrado: {shim_path}")

fat = lief.MachO.parse(str(binary_path))
if fat is None:
    raise SystemExit("Falha ao parsear o Mach-O")

for binary in fat:
    cpu = binary.header.cpu_type
    print(f"Slice: {cpu}")
    if hasattr(binary, "add_library"):
        binary.add_library(str(shim_path))
        print(f"  LC_LOAD_DYLIB adicionado: {shim_path}")
    else:
        raise SystemExit("Método add_library não encontrado nesta versão do LIEF")

output = Path("Vivaldi_test.app/Contents/MacOS/Vivaldi.patched")
fat.write(str(output))
print(f"Binário patcheado escrito em: {output}")
