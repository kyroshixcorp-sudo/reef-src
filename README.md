# KYROSHIX-REEF

Shims e scripts para compatibilidade de aplicativos macOS no Cutefish OS (Reef).

## Correção principal
O patch em `cutefish-toolkit` (`fix/iconloader-theme-race`) adiciona um mutex em `IconLoader::m_themes`, resolvendo a data race que causava crash no Vivaldi.

## Aplicando o patch no Vivaldi
1. Ativar o venv: `source venv/bin/activate`
2. Restaurar o binário original: `cp Vivaldi_test.app/Contents/MacOS/Vivaldi.orig Vivaldi_test.app/Contents/MacOS/Vivaldi`
3. Aplicar o patch: `python3 patch_vivaldi.py`
4. Substituir o binário: `cp Vivaldi_test.app/Contents/MacOS/Vivaldi.patched Vivaldi_test.app/Contents/MacOS/Vivaldi`
5. Rodar: `LD_LIBRARY_PATH=$PWD/cutefish-toolkit/build/src:$LD_LIBRARY_PATH reef Vivaldi_test.app`

## Shims incluídos
- `bt_watch.c`: monitora `IOBluetoothDevice` e adiciona `registerForConnectNotifications:selector:` quando a classe aparece.
- Outros shims (`bt_doesnot.c`, etc.) são experimentais e mantidos para referência.
