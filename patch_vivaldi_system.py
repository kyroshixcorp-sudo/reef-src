import lief
from pathlib import Path

binary_path = Path("/Applications/Vivaldi.app/Contents/MacOS/Vivaldi")
shim_path = Path("/usr/local/lib/reef-vivaldi/libbt_watch.dylib")
backup_path = binary_path.with_suffix(".orig")

if not binary_path.exists():
    raise SystemExit(f"Binário não encontrado: {binary_path}")
if not shim_path.exists():
    raise SystemExit(f"Shim não encontrado: {shim_path}")

if not backup_path.exists():
    print(f"Fazendo backup em {backup_path}")
    backup_path.write_bytes(binary_path.read_bytes())
else:
    print(f"Backup já existe em {backup_path}, restaurando a partir dele")
    binary_path.write_bytes(backup_path.read_bytes())

macho = lief.MachO.parse(str(binary_path))
if macho is None:
    raise SystemExit("Falha ao parsear o Mach-O")

for binary in macho:
    print(f"Slice: {binary.header.cpu_type}")
    binary.add_library(str(shim_path))
    print(f"  LC_LOAD_DYLIB adicionado: {shim_path}")

output = binary_path.with_suffix(".patched")
macho.write(str(output))
output.replace(binary_path)
print(f"Instalado em: {binary_path}")
