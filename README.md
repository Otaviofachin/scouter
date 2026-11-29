# Scouter

> *"It's over 9000!"* — o visor do Vegeta media o poder de luta. Este mede quem está pesando na sua RAM.

Extensão do GNOME que mostra, **só quando você clica**, quanto de RAM o PC está usando e quais programas pesam mais naquele momento.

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

- **Nenhum processo extra:** roda dentro do próprio GNOME Shell.
- **Nenhum timer, nenhum polling:** com o menu fechado, não faz nada.
- **Lê só no clique:** ao abrir o menu, lê `/proc` de forma assíncrona (cerca de 80 ms numa máquina com ~400 processos), mostra o resultado e volta a dormir.
- **Não roda comandos** (`ps`, `free`, `top`): lê os arquivos do kernel direto.

## Instalar

Requer GNOME Shell 49.

```sh
git clone https://github.com/Otaviofachin/scouter.git
cd scouter
./install.sh
```

Depois **saia e entre na sessão**. No Wayland, o GNOME só carrega uma extensão nova depois de relogar. O ícone aparece na barra superior.

Para remover:

```sh
./uninstall.sh
```

## Como os números são calculados

- **RAM usada** = `MemTotal − MemAvailable` de `/proc/meminfo`, o mesmo critério do `free` e do Monitor do Sistema.
- **Por programa:** soma o **PSS** (`/proc/<pid>/smaps_rollup`) de todos os processos do programa. O PSS divide a memória compartilhada entre os processos que a usam, então as dezenas de processos do Chrome não contam a mesma memória várias vezes.
- **Agrupamento:** processos com o mesmo executável viram uma linha. Se o executável pertence a um app aberto, a linha usa o nome que o GNOME mostra no dock ("Google Chrome", "Zed"). Programas de terminal ficam com o próprio nome e o número de processos: `claude (2)`, `node (17)`. A única exceção é o Docker Desktop, que inclui a VM dele numa linha "Docker".
- **Outros** = RAM usada − soma dos 5 primeiros. Junta os processos menores, os processos do sistema (que um usuário comum não consegue ler) e a memória do kernel, de forma que as 6 linhas somam a RAM usada.

## Desenvolver

A lógica fica separada do Shell e roda com `gjs` puro:

```sh
gjs -m tests/memory.test.js       # parse, agrupamento, ranking, formatação
gjs -m tests/procReader.test.js   # leitura real de /proc
```

| Arquivo | Papel |
|---|---|
| `scouter@otaviofachin/memory.js` | lógica pura, sem dependência do GNOME |
| `scouter@otaviofachin/procReader.js` | leitura assíncrona de `/proc` com Gio |
| `scouter@otaviofachin/extension.js` | ícone, menu e ciclo de vida |

Para ver os logs da extensão: `journalctl --user -b -g scouter`.

## Licença

MIT
