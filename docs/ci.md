# Processo de CI e métricas (Kuroe)

Guia operacional dos workflows do GitHub Actions em `PedroCordeiroF/taskline`.

## Workflows ativos

| Workflow | Arquivo | Runner padrão | Gatilho | O que faz |
| --- | --- | --- | --- | --- |
| **TasklineKit (Linux)** | `.github/workflows/kit-tests.yml` | `ubuntu-latest` (`swift:6.1-jammy`) | push/PR em `TasklineKit/**` | Roda **todos** os testes (`TasklineCoreTests`) com cache de `TasklineKit/.build`. |
| **macOS** | `.github/workflows/macos.yml` | `macos-15-intel` *(input `runner` p/ ARM)* | push/PR (ignora `tmp/**`, `ci-metrics`, `*.md`, `supabase/**`) | Compila `Kuroe.app` (`arm64`) + DMG com cache de `TasklineMac/.build` e sobe os artifacts `taskline-macos` e `taskline-macos-dmg`. |
| **iOS** | `.github/workflows/ios.yml` | `macos-15` *(input `runner` p/ Intel)* | push/PR (ignora `tmp/**`, `ci-metrics`, `*.md`, `supabase/**`) | Baixa binário do `XcodeGen 2.49.1` via `curl` (~1 s), gera `TasklineIOS.xcodeproj`, compila para simulador e sobe `taskline-ios-simulator`. |
| **Fumaca** | `.github/workflows/smoke.yml` | `macos-15` *(inputs `mac_runner`/`ios_runner`)* | `workflow_dispatch` | Tira capturas Demo (Mac e iPhone). Reaproveita os artifacts `taskline-macos` e `taskline-ios-simulator` em ARM (zero recompilação; fallback de build se faltar). Usa `-smokeMode YES` e sinal `-smokeReady` em vez de `sleep 12`/`sleep 30`. |
| **Release** | `.github/workflows/release.yml` | `macos-15` *(fallback: `macos-15-intel`)* | tag `v*.*.*` / manual | Roda `swift test --package-path TasklineKit`, compila `Kuroe.app` + DMG, gera `SHA256SUMS.txt` e publica a Release no GitHub. |
| **Banco e scripts** | `.github/workflows/sql-test.yml` | `ubuntu-latest` | push/PR em `supabase/**` ou `scripts/migrate_notion.mjs` | Testes legados do Supabase + script de migração do Notion. |
| **Registrar tempos do CI** | `.github/workflows/ci-metrics.yml` | `ubuntu-latest` | `workflow_run` (`completed`) de qualquer workflow acima | Calcula **fila**, **execução**, **total** e **3 etapas mais lentas**; publica no Summary do run e grava na branch órfã **`ci-metrics`**. |

## Onde ver o histórico de tempos

Todo run concluído é logado automaticamente na branch órfã **`ci-metrics`** (sem poluir o histórico de código e sem disparar novos builds):

- **Tabela legível:** `ci-log.md` na branch `ci-metrics`
- **Dados estruturados:** `ci-log.jsonl` na branch `ci-metrics` (um objeto JSON por run, deduplicado por `run_id`)
- **Resumo no próprio run:** aba **Summary** do run `Registrar tempos do CI`

## Como rodar capturas (`Fumaca`)

Dispare **Actions → Fumaca → Run workflow** na branch desejada (ex.: `feat/kuroe-v060`):

| Input | Valor |
| --- | --- |
| `only` | Cenas separadas por vírgula (ex.: `03-autocomplete,10-imagens-vao-junto`). Vazio = todas. Falha se nenhuma cena bater. |
| `platforms` | `all` (padrão), `mac` ou `ios`. |
| `mac_runner` / `ios_runner` | `macos-15` (reaproveita artifact `arm64` sem compilar) ou `macos-15-intel` (fallback se fila ARM encher; faz build local com cache). |
| `mac_run_id` / `ios_run_id` | Opcional: força download do artifact de um run específico. |

Os ganchos de captura ficam em `TasklineKit/Sources/TasklineCore/UI/SmokeHarness.swift` e são **completamente inertes sem `-smokeMode YES`** (inclusive para usuários reais em Modo Demo; `Notifications` e `Calendar` permanecem intactos).

## Regras de runner e segurança

1. **Testes nunca são alterados ou pulados** para acelerar CI: `TasklineCoreTests` roda inteiro no Linux (`kit-tests.yml`) e na tag (`release.yml`).
2. **Fila ARM (`macos-15`) vs Intel (`macos-15-intel`):** em 30/12/2026 a fila ARM recusou jobs simultâneos por falta de capacidade; por isso `macOS` usa Intel por padrão e `iOS` usa ARM (ambos aceitam troca via `workflow_dispatch`).
3. **Self-hosted runner (futuro Nível 2):** o repositório é **público**. **Nunca** conectar runner próprio antes de tornar o repositório **privado**.

## Baseline medido (30/12/2026)

| Fluxo | Antes (Intel + `brew`) | Depois (Nível 1) | Ganho |
| --- | --- | --- | --- |
| `TasklineKit` testes | `3m25s` (dentro do job Mac/iOS Intel) | **`52s–59s`** (`ubuntu-latest`, `swift:6.1-jammy`) | **~3,5×–4×** |
| `iOS` build | `15m41s` (`e669904`) | **`2m38s–3m14s`** (`36f8aeb` / `8d883d8`, ARM + `XcodeGen` binário) | **~5×–6×** |
| `macOS` build | `6m50s–8m59s` (com `swift test`) | **`5m58s`** (`771dade`, sem `swift test`, cache frio) | **~1,5×** *(cai mais com cache quente)* |
| `Fumaca` | `42m53s` completa / `1h15m` falha (`8902360`) | **`5m39s–9m06s`** (filtrado com `XcodeGen` binário) | **~5×–8×** *(caindo mais c/ `-smokeReady` + artifact)* |
