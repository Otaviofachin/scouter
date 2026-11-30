# Scouter para macOS: design

> Complementa o [design original](2026-11-29-scouter-design.md), que deixava "outras áreas de trabalho além do GNOME" fora do escopo. Esta spec revoga esse ponto só para o macOS.

## Intenção

Levar o Scouter para a barra de menus do macOS com o mesmo comportamento da extensão GNOME: um ícone parado, sem timer, que só lê a memória quando você clica e mostra RAM, swap, os 5 programas que mais pesam e "Outros".

Para quem é:

- **Colegas de trabalho que usam Mac** (devs que rodam Docker Desktop). Precisam instalar sem atrito e confiar nos números.
- **Portfólio no GitHub**: README com as duas plataformas, CI verde compilando e testando a versão Mac.

## Objetivos

- App nativo de barra de menus (sem ícone no Dock), em Swift + AppKit, sem dependências externas.
- Mesmo menu da versão GNOME: resumo (RAM usada / total e %, swap usada / total), top 5 agrupado por programa e "Outros" fechando a conta. Textos em PT-BR, unidades em base 1024 (MiB/GiB) e vírgula decimal, iguais ao Linux.
- Instalação pelo mesmo comando do Linux: `git clone` + `./install.sh`, que detecta o macOS e compila na máquina.
- Abrir sozinho ao entrar na sessão.
- Lógica pura (agrupamento, ranking, formatação, conta da RAM usada) testável no Linux e no CI.

## Fora do escopo

- Notarização / assinatura com Developer ID (US$ 99/ano). Ver "Distribuição".
- Release com o `.app` anexado nesta entrega. O CI gera o artefato; publicar fica para depois.
- Tudo que já era fora do escopo no Linux: histórico, gráfico, alertas, % ao lado do ícone, ações nos itens.

## Anti-objetivos

- Timer, polling ou trabalho com o menu fechado.
- Rodar comandos externos (`top`, `ps`, `vm_stat`). Tudo vem de chamadas do kernel (`sysctl`, Mach, `libproc`). *(O rambar chama `top` para ler o WindowServer; aqui não: processos de outros usuários vão para "Outros", como no Linux.)*
- Pedir senha de administrador ou permissões de privacidade para instalar ou rodar.

## Abordagens consideradas

| Abordagem | Troca | Decisão |
|---|---|---|
| **App Swift + AppKit (`NSStatusItem` + `NSMenu`), pacote SwiftPM** | Nativo, ~1 MB, nenhum runtime. Exige reescrever a lógica em Swift (~200 linhas). | **Escolhida.** Mesma linha do rambar e do "não pesar nada". |
| Reaproveitar `memory.js` rodando no JavaScriptCore dentro do app Swift | Uma lógica só para as duas plataformas, mas ponte JS ↔ Swift para meia dúzia de funções puras. | Descartada: complexidade maior que a reescrita. |
| Plugin do SwiftBar/xbar | Script curto, mas exige instalar outro app e roda por intervalo (polling). | Descartada: fere o "sem timer" e o "sem dependência". |
| Electron/Tauri | Runtime pesado parado. | Descartada. |

## Como medir

**Resumo (topo):**
- Total = `sysctl hw.memsize`.
- Usada = (`internal_page_count − purgeable_count` + `wire_count` + `compressor_page_count`) × tamanho da página, de `host_statistics64(HOST_VM_INFO64)`. É o "Memória usada" do Monitor de Atividade (memória de apps + residente + comprimida).
- Swap = `sysctl vm.swapusage` (`xsu_total`, `xsu_used`).

**Por processo:** `proc_pid_rusage(RUSAGE_INFO_V4).ri_phys_footprint`, a coluna "Memória" do Monitor de Atividade. O macOS não tem PSS. O footprint já não conta páginas compartilhadas limpas (bibliotecas do sistema), então o efeito de contar a mesma memória várias vezes é pequeno. Processos de outros usuários (root, `_windowserver`) não são legíveis sem root e são ignorados: entram em "Outros".

**Agrupamento (genérico):**
1. Processo dentro de um bundle `.app` → agrupa pelo **`.app` mais externo** do caminho do executável. Os helpers do Chrome (`Google Chrome.app/Contents/Frameworks/.../Google Chrome Helper.app/...`) entram em "Google Chrome" sem regra especial. Nome = `localizedName` do app aberto em `NSWorkspace.runningApplications` cujo bundle é esse; senão, o nome do arquivo sem `.app`. Sem contador.
2. Fora de bundle (CLI, builds) → basename do executável; `proc_name` quando não há caminho ou o executável tem nome de versão (`~/.local/share/claude/versions/2.1.332`). Com contador quando há mais de um: `node (17)`.
3. **Única exceção: a VM do Docker.** O Docker Desktop atual roda a VM pelo Virtualization.framework, num processo `com.apple.Virtualization.VirtualMachine` fora do `Docker.app`. Se algum processo do `Docker.app` estiver rodando, esse processo de VM entra no grupo do Docker. Senão vira "Máquina virtual". *(Limitação aceita: com Docker e outra VM abertos ao mesmo tempo, as duas VMs vão para "Docker". O macOS não expõe publicamente qual app é responsável por um serviço XPC.)* Versões antigas do Docker com QEMU/HyperKit ficam dentro do `Docker.app` e já caem na regra 1.

**Ordenação, corte e Outros:** iguais ao Linux. Top 5 decrescente, `Outros = usada − soma do top 5`, com piso em 0. % sobre o total.

## Comportamento do menu

```
 ▣  ← SF Symbol "memorychip", template (segue o tema claro/escuro)
┌─────────────────────────────────────┐
│ RAM   9,2 GiB / 16,0 GiB     57,5%  │
│ Swap  1,1 GiB / 2,0 GiB             │
├─────────────────────────────────────┤
│ Docker              14,4%   2,3 GiB │
│ Google Chrome        9,3%   1,5 GiB │
│ node (17)            7,0%   1,1 GiB │
│ Visual Studio Code   4,1%   672 MiB │
│ claude (2)           2,4%   393 MiB │
│ Outros              20,3%   3,2 GiB │
├─────────────────────────────────────┤
│ Sair do Scouter                 ⌘Q  │
└─────────────────────────────────────┘
```

1. Menu fechado: o processo fica parado no run loop, sem timer.
2. `menuNeedsUpdate` (chamado pelo AppKit logo antes de mostrar o menu): lê tudo e monta o menu antes de ele aparecer. A leitura é síncrona: são 3 chamadas de sistema por processo, sem I/O de arquivo, e com ~500 processos fica na casa de milissegundos. Isso evita reconstruir o menu já aberto, que no AppKit faz o menu pular de tamanho. *(Diferença consciente em relação ao Linux, onde ler `/proc` é I/O de arquivo e por isso é assíncrono.)*
3. Falha ao ler os contadores do sistema: uma linha "Não foi possível ler a memória".
4. As linhas de dados não fazem nada ao clicar. **"Sair do Scouter"** é a única ação: no Mac não existe o "desativar extensão" do GNOME, e um app de barra sem "Sair" só fecha pelo Monitor de Atividade.
5. Colunas alinhadas com tab stops à direita e números com largura fixa (`monospacedDigitSystemFont`). "Outros" em itálico.

## Distribuição e instalação

- Um único `install.sh` e um único `uninstall.sh` na raiz, que escolhem o fluxo por `uname -s` (Linux → GNOME, Darwin → macOS).
- No macOS, o `install.sh`:
  1. Confere o `swift` (Xcode Command Line Tools). Se faltar, orienta `xcode-select --install` e para.
  2. `macos/build.sh` compila em release para a arquitetura da máquina e monta `Scouter.app` (`Info.plist` com `LSUIElement`, assinatura ad-hoc).
  3. Copia para `~/Applications/Scouter.app`. Não usa `/Applications`, para não pedir senha.
  4. Cria um LaunchAgent em `~/Library/LaunchAgents/io.github.otaviofachin.scouter.plist` (`RunAtLoad`, sem `KeepAlive`) e carrega com `launchctl bootstrap`. O app abre na hora e a cada login. Depois de "Sair", só volta no próximo login ou com `open ~/Applications/Scouter.app`.
- Compilar na máquina evita a quarentena do Gatekeeper sem precisar pagar pela notarização.
- `macos/build.sh --universal` gera o binário arm64 + x86_64 com `lipo` (usado no CI).
- Requisito: macOS 13 (Ventura) ou mais novo.

## Estrutura

Uma pasta por plataforma. A antiga `scouter@otaviofachin/` virou `gnome/`: o uuid `scouter@otaviofachin` continua só no `metadata.json` e no nome da pasta instalada, que é o que o GNOME exige.

```
gnome/                          # extensão do GNOME (antes scouter@otaviofachin/)
  extension.js, memory.js, procReader.js, metadata.json, stylesheet.css, icons/
  tests/                        # não é copiado na instalação
macos/
  Package.swift                 # o target do app só existe quando o host é macOS
  Sources/ScouterCore/          # lógica pura, sem AppKit/Darwin: compila e testa no Linux
    MemoryModel.swift           # tipos + conta da RAM usada a partir das páginas
    ProcessGrouping.swift       # agrupamento e ranking
    Formatting.swift            # MiB/GiB e %
    MenuContent.swift           # linhas do menu já formatadas
  Sources/Scouter/              # só macOS
    main.swift
    StatusMenuController.swift  # NSStatusItem, NSMenu, menuNeedsUpdate
    SystemMemoryReader.swift    # sysctl, host_statistics64, libproc
  Tests/ScouterCoreTests/       # XCTest
  build.sh                      # também usado pelo CI para o binário universal
install.sh                      # único, detecta Linux/macOS
uninstall.sh
.github/workflows/macos.yml     # swift test + build universal no macos-latest, testes do core no ubuntu
```

## Testes e validação

- No Linux e no CI: `swift test` em `macos/` cobre a conta da RAM usada, o agrupamento (bundle externo, helpers, CLI com contador, nome de versão, VM do Docker com e sem Docker aberto), o ranking com "Outros" e a formatação.
- No CI (`macos-latest`): compilar o app em release universal.
- **Precisa de um Mac de verdade** (colega): conferir os números contra o Monitor de Atividade, ver o processo de VM do Docker no grupo certo, testar a abertura no login e o "Sair".

## Para o builder decidir

- Larguras dos tab stops e truncamento de nomes muito longos.
- Mensagens exatas do `install.sh`.
