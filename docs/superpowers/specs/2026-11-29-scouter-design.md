# Scouter: design

> Nome definido em 2026-11-29: **Scouter**, o visor do Dragon Ball que mede o poder de luta. Aqui ele mede quem pesa mais na RAM.

## Intenção

Extensão do GNOME Shell que mostra, **só quando clicada**, quanto de RAM o PC está usando e quais programas pesam mais naquele momento. A motivação é a rotina do autor: build pesado, várias sessões do Claude Code, Chrome, Zed, Warp e Docker abertos ao mesmo tempo. A ideia é olhar e entender o que está comendo a RAM.

Inspiração: [rambar](https://github.com/GanzellaLorenzo/rambar), um app de menubar do macOS sem timer e sem polling, que só lê o kernel no clique. Este é o equivalente para GNOME, com ranking por programa. Também é projeto de portfólio no GitHub (Otaviofachin).

## Objetivos

- Ícone fixo e monocromático na barra superior do GNOME.
- Ao abrir o menu: estado "carregando…", leitura assíncrona de `/proc`, menu preenchido. Ao fechar, nada continua rodando.
- Resumo: RAM usada / total (%) e swap usado / total.
- Ranking dos **5 programas que mais pesam**, agrupados por programa, mais uma 6ª linha **"Outros"** com todo o resto. Cada linha mostra % da RAM total e tamanho em GiB.
- Textos em PT-BR e unidades em base 1024 (GiB/MiB).

## Fora do escopo

- Histórico, gráficos e alertas.
- Mostrar % ao lado do ícone (exigiria timer).
- Ações nos itens (fechar programa, abrir Monitor do Sistema). Os itens são só para ver.
- Suportar outras áreas de trabalho além do GNOME.

## Anti-objetivos (falha mesmo funcionando)

- Qualquer timer, polling ou trabalho com o menu fechado.
- Travar a barra superior durante a leitura. Toda leitura de arquivo é assíncrona, nunca síncrona na thread do Shell.
- Deixar sinais, fontes ou widgets vivos depois de `disable()`.
- Rodar comandos externos (`ps`, `free`, `top`): tudo é lido direto de `/proc`.

## Restrições

- Ambiente alvo: Ubuntu, **GNOME Shell 49, Wayland**. `metadata.json` declara `"shell-version": ["49"]`.
- Formato moderno de extensão: módulos ES (`import`), classe que estende `Extension` de `resource:///org/gnome/shell/extensions/extension.js`.
- Sem dependências além do que o GNOME Shell já traz (GJS, Gio, GLib, St, PanelMenu, PopupMenu).
- O código deve seguir as [regras de revisão do extensions.gnome.org](https://gjs.guide/extensions/review-guidelines/review-guidelines.html), para que publicar lá seja opcional e possível depois. **Publicar não faz parte desta entrega.**

## Abordagens consideradas

| Abordagem | Troca | Decisão |
|---|---|---|
| **Extensão GNOME (GJS)** | Nenhum processo extra, menu nativo e visual livre. Só funciona no GNOME e pode quebrar entre versões grandes. | **Escolhida** pelo autor: JS, visual mais livre e zero processo. |
| Binário Rust com ícone de bandeja (StatusNotifierItem via `ksni`) | 1 processo de ~3-5 MB parado, portátil, robusto. Menu só em texto. | Boa alternativa, preterida. |
| Python/GTK, Electron, Tauri | Runtime de 30 a 100+ MB parado. | Descartada: contraria o "não pesar nada". |

## Como medir

**Resumo (topo):** de `/proc/meminfo`.
- Usada = `MemTotal − MemAvailable` (o mesmo critério do `free` e do Monitor do Sistema).
- Swap usada = `SwapTotal − SwapFree`.

**Ranking:** para cada PID em `/proc` legível pelo usuário:
- Memória do processo = `Pss` de `/proc/<pid>/smaps_rollup`. O PSS divide a memória compartilhada entre os processos que a usam, então os ~20 processos do Chrome não contam a mesma memória várias vezes. Se `smaps_rollup` não puder ser lido, o processo é ignorado (os processos de root não são legíveis, e isso é esperado).
- % = memória do grupo / `MemTotal`.

**Agrupamento (genérico, vale para qualquer máquina):**
- Nome do processo = basename de `/proc/<pid>/exe`. Usa o `comm` quando não há exe ou quando o executável tem nome de versão (por exemplo `~/.local/share/claude/versions/2.1.332`).
- Nome bonito: a extensão pergunta ao GNOME quais apps estão abertos (`Shell.AppSystem.get_running()`, os PIDs das janelas), lê o executável desses PIDs e todo processo com o mesmo executável recebe o nome do app ("Google Chrome", "Zed", "Warp"). Os processos filhos do Chrome compartilham o executável e entram juntos.
- Processos sem app (CLI, builds) ficam com o próprio nome e mostram o contador quando há mais de um: `claude (4)`, `node (3)`.
- **Única exceção: Docker.** Docker Desktop, `com.docker.*` e a VM `qemu-system-*` com `docker-desktop` no cmdline viram uma linha "Docker", para a VM não aparecer como `qemu-system-x86_64`.
- *(Revisão de 2026-11-29: a tabela fixa de apelidos foi trocada por esta regra genérica, a pedido do autor, para o projeto servir a qualquer usuário.)*

**Ordenação e corte:** decrescente por memória, top 5.

**Outros (6ª linha, sempre por último):** `Outros = RAM usada (do resumo) − soma do top 5`, com mínimo de 0. Assim as 6 linhas somam o número de RAM usada do topo, e "Outros" junta tudo o que não entrou no top 5: os seus processos menores, os processos do sistema/root que não são legíveis e a memória do kernel. *(Decisão tomada aqui: a alternativa seria somar só os processos legíveis que sobraram, mas aí a lista não bateria com o total.)* O PSS e o critério do `MemAvailable` não são exatamente a mesma medida, então a soma é aproximada, e por isso o mínimo de 0.

## Comportamento do menu

```
┌─────────────────────────────────┐
│  RAM  9,2 / 14 GiB   66%        │
│  Swap 0 B / 4 GiB               │
├─────────────────────────────────┤
│  Docker               13,1% 1,9G│
│  Google Chrome        18,4% 2,6G│
│  claude (4)            9,1% 1,3G│
│  Warp                  4,2% 0,6G│
│  Zed                   3,0% 0,4G│
│  Outros               18,2% 2,6G│
└─────────────────────────────────┘
```

1. Menu fechado: nada roda.
2. `open-state-changed(true)`: mostra "carregando…" e dispara a leitura assíncrona.
3. Leitura termina: substitui o conteúdo pelo resumo e pelo ranking.
4. Menu fechado antes de a leitura terminar: o resultado é descartado (via `Gio.Cancellable` ou um token de geração) e não toca nos widgets.
5. Erro de leitura geral (por exemplo `/proc/meminfo` ilegível): mostra uma linha "não foi possível ler a memória" no lugar do conteúdo.

Os itens do menu não são clicáveis (`reactive: false` ou equivalente).

## Estrutura do repo

```
scouter/
  scouter@otaviofachin/
    metadata.json
    extension.js        # ciclo de vida (enable/disable), indicador e menu
    memory.js           # leitura de /proc (assíncrona) e agrupamento: sem dependência de St/UI
    stylesheet.css
    icons/scouter-symbolic.svg
  docs/superpowers/specs/
  install.sh            # copia para ~/.local/share/gnome-shell/extensions/ e ativa
  uninstall.sh
  README.md             # PT-BR: o que é, print, instalar, custo real, como medir
  LICENSE               # MIT
```

O `memory.js` separado deixa o agrupamento e o parse testáveis fora do Shell.

## Instalação e teste

- Instalar: `install.sh` copia a pasta e roda `gnome-extensions enable`. No Wayland, uma extensão **nova** só é carregada depois de sair e entrar na sessão. O README avisa isso.
- Desenvolver sem relogar: no GNOME 49, `dbus-run-session gnome-shell --devkit` abre um Shell aninhado (precisa do pacote `mutter-dev-bin`/devkit). *(O builder confirma o nome do pacote no Ubuntu.)*
- Testes: as funções puras de `memory.js` (parse de `meminfo` e `smaps_rollup`, agrupamento, ordenação, formatação em GiB) rodam com `gjs -m` a partir de textos de exemplo, sem precisar do Shell.

## Para o builder decidir

- Ícone SVG simbólico (um chip de memória simples).
- Formatação exata (vírgula decimal, alinhamento das colunas via CSS).
- Detalhes de leitura assíncrona (`Gio.File.load_contents_async` por arquivo e enumeração de `/proc` com `enumerate_children_async`).
- README com uma seção "custo real", medida de forma honesta como no rambar.
