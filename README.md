# Scouter

Mostra, **só quando você clica**, quanto de RAM o computador está usando e quais programas pesam mais naquele momento. Roda como extensão do GNOME no Linux e como app de barra de menus no macOS.

```
┌─────────────────────────────────────┐
│  RAM   7,0 GiB / 14,8 GiB    47,3%  │
│  Swap  0 B / 4,0 GiB                │
├─────────────────────────────────────┤
│  Docker              14,4%  2,1 GiB │
│  node (17)            8,9%  1,3 GiB │
│  Google Chrome        7,3%  1,1 GiB │
│  Warp                 3,7%  559 MiB │
│  claude (2)           2,5%  384 MiB │
│  Outros              14,8%  2,2 GiB │
└─────────────────────────────────────┘
```

Feita para a rotina de dev com build pesado, várias sessões do Claude Code, navegador, IDE e Docker abertos ao mesmo tempo: bate o olho e vê quem está comendo a RAM.

Inspirada no [rambar](https://github.com/GanzellaLorenzo/rambar), que faz algo parecido na menubar do macOS.

## Leve de verdade

- **Nenhum timer, nenhum polling:** com o menu fechado, não faz nada.
- **Lê só no clique:** ao abrir o menu, lê a memória, mostra o resultado e volta a dormir.
- **Não roda comandos** (`ps`, `free`, `top`): lê direto do kernel.
- **Linux:** nenhum processo extra, roda dentro do próprio GNOME Shell. Lê `/proc` de forma assíncrona (cerca de 80 ms numa máquina com ~400 processos).
- **macOS:** um app nativo em Swift, sem dependências e sem ícone no Dock. Lê com chamadas do sistema (`sysctl`, Mach, `libproc`), sem abrir arquivo nenhum.

## Instalar

O mesmo comando nos dois sistemas: o `install.sh` detecta se é Linux ou macOS.

```sh
git clone https://github.com/Otaviofachin/scouter.git
cd scouter
./install.sh
```

Para remover: `./uninstall.sh`.

### Linux (GNOME)

Requer GNOME Shell 49. Depois de instalar, **saia e entre na sessão**: no Wayland, o GNOME só carrega uma extensão nova depois de relogar. O ícone aparece na barra superior.

### macOS

Requer macOS 13 (Ventura) ou mais novo e as Xcode Command Line Tools (`xcode-select --install`), porque o app é compilado na sua máquina. Assim o Gatekeeper não bloqueia nada e não é preciso baixar binário de terceiros.

O `install.sh` compila, copia o app para `~/Applications/Scouter.app` e o deixa abrindo sozinho a cada login. O ícone aparece na barra de menus na hora. Para fechar, use "Sair do Scouter" no menu.

## Como os números são calculados

O ranking é o mesmo nas duas plataformas: os 5 programas que mais pesam e uma linha **Outros** = RAM usada − soma dos 5 primeiros. "Outros" junta os processos menores, os processos do sistema (que um usuário comum não consegue ler) e a memória do kernel, de forma que as 6 linhas somam a RAM usada.

| | Linux | macOS |
|---|---|---|
| **RAM usada** | `MemTotal − MemAvailable` de `/proc/meminfo`, o critério do `free` e do Monitor do Sistema | memória de apps + residente + comprimida (`host_statistics64`), o "Memória usada" do Monitor de Atividade |
| **Por processo** | **PSS** (`/proc/<pid>/smaps_rollup`): divide a memória compartilhada, então os processos do Chrome não contam a mesma memória várias vezes | **footprint** (`proc_pid_rusage`), a coluna "Memória" do Monitor de Atividade |
| **Agrupamento** | mesmo executável vira uma linha; executável de app aberto usa o nome do dock ("Google Chrome") | tudo o que está dentro do mesmo `.app` vira uma linha, inclusive os helpers ("Google Chrome") |
| **Exceção** | Docker Desktop inclui a VM `qemu` dele numa linha "Docker" | a VM do Docker Desktop (Virtualization.framework) entra na linha "Docker" |

Programas de terminal ficam com o próprio nome e o número de processos: `claude (2)`, `node (17)`.

## Desenvolver

### Linux

A lógica fica separada do Shell e roda com `gjs` puro:

```sh
gjs -m gnome/tests/memory.test.js       # parse, agrupamento, ranking, formatação
gjs -m gnome/tests/procReader.test.js   # leitura real de /proc
```

| Arquivo | Papel |
|---|---|
| `gnome/memory.js` | lógica pura, sem dependência do GNOME |
| `gnome/procReader.js` | leitura assíncrona de `/proc` com Gio |
| `gnome/extension.js` | ícone, menu e ciclo de vida |

Para ver os logs da extensão: `journalctl --user -b -g scouter`.

### macOS

O núcleo (agrupamento, ranking, formatação) não depende do AppKit e os testes rodam também no Linux:

```sh
swift test --package-path macos
macos/build.sh               # só no macOS: monta macos/build/Scouter.app
macos/build.sh --universal   # arm64 + x86_64
```

| Pasta | Papel |
|---|---|
| `macos/Sources/ScouterCore/` | lógica pura, sem AppKit |
| `macos/Sources/Scouter/` | leitura do kernel, ícone e menu |

O CI compila o app universal e roda os testes em cada pull request.

## Licença

MIT
