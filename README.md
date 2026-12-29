# Aelira

Tarefas, agenda e notas num só lugar (antes chamado taskline), em SwiftUI nativo para macOS 14+ e iOS 17+. Interface em português.

Início (o dia e o que pede atenção), Agenda (Hoje, Semana, Mês, Hábitos), Tarefas, Estúdio de notas em `.md`, Mapa Geral, busca `⌘K`, 16 temas, captura rápida em português e leitura do Calendário. `⌘⇧L` alterna Claro e Escuro. Agentes, webhooks e envio das notas ao GitHub ainda são simulados.

## Instalar no Mac (Apple Silicon)

1. No GitHub, abra **Releases** e baixe o `taskline-macos.zip` mais recente. Antes da primeira Release, use o artifact **taskline-macos** em **Actions > macOS**.
2. Descompacte e arraste `Aelira.app` para **Aplicativos**. Quem tinha o `taskline.app` pode apagá-lo depois; os dados continuam.
3. O app tem assinatura *ad-hoc* (sem conta paga da Apple), então o macOS bloqueia a primeira abertura. Libere em **Ajustes do Sistema > Privacidade e Segurança > Abrir Mesmo Assim**, ou rode:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Aelira.app
   ```

A cada nova versão o macOS pode pedir de novo acesso ao Calendário e às Chaves.

## Atualizar o app do Mac

Em **Configurações > Sync / GitHub**, aperte **Verificar atualizações** e depois **Atualizar agora**. O app também verifica sozinho ao abrir, no máximo uma vez por dia, e mostra o selo **Atualizar** na barra lateral. A consulta vai só ao GitHub, sem login.

A atualização baixa o pacote da Release, confere o SHA-256, a assinatura e o identificador do app, troca o app, fecha e abre de novo. Se algo falhar, o app anterior é mantido.

- O app precisa estar numa pasta com permissão de escrita, como **Aplicativos**.
- Com a assinatura *ad-hoc*, o macOS pode voltar a pedir **Abrir Mesmo Assim** ou acesso ao **Calendário** e às Chaves.
- O SHA-256 detecta download corrompido ou trocado no caminho. Ele **não** protege contra alguém que consiga publicar Releases neste repositório: proteja a conta do GitHub com verificação em duas etapas.

## Lançar uma versão

1. Atualize `MARKETING_VERSION` em `TasklineIOS/project.yml` (é a versão que o iPhone mostra) e faça o commit.
2. Crie e envie a etiqueta:

   ```sh
   git tag v0.2.0 && git push origin v0.2.0
   ```

O workflow **Release** roda os testes, compila o app do Mac e publica `taskline-macos.zip` e `SHA256SUMS.txt`. As primeiras linhas do texto da Release aparecem no app como novidades; edite a Release no GitHub para escrevê-las em português. Rodar o workflow manualmente (**Run workflow**) só testa a compilação, sem publicar.

## iOS (Fase 2)

O projeto do Xcode não é versionado: ele é gerado em um comando, num Mac com Xcode 16 ou mais novo.

```sh
brew install xcodegen
cd TasklineIOS && xcodegen generate && open TasklineIOS.xcodeproj
```

Para instalar no iPhone:

1. Ligue o iPhone no Mac por cabo, confie no computador e ative o **Modo de Desenvolvedor** (Ajustes > Privacidade e Segurança).
2. No Xcode, em **TasklineIOS > Signing & Capabilities**, escolha o seu **Team**. Se o identificador `app.taskline.ios` for recusado, troque por outro seu.
3. Selecione o iPhone no topo e aperte **Run**.

| Assinatura | Custo | O que esperar |
| --- | --- | --- |
| Apple ID grátis (*Personal Team*) | zero | O app para de abrir em **7 dias**; é preciso instalar de novo pelo Xcode. |
| Apple Developer Program | US$ 99 por ano | Perfis valem 1 ano e dá para distribuir pelo **TestFlight interno**, sem publicar na App Store (cada build expira em 90 dias). |

O artifact **taskline-ios-simulator** (Actions > iOS) serve só para o simulador; não instala em iPhone.

O iPhone não se atualiza sozinho (a Apple não permite). Em **Configurações > Atualizações** o app só avisa que há versão nova; atualize pelo TestFlight ou pelo Xcode.

No iPhone, o Calendário é só leitura e **nada dele é enviado à nuvem**. Para mostrar o mapa, o texto do local é consultado no serviço de mapas da Apple.

## Modo Demo

Sem configuração, o app abre com dados fictícios guardados só no Mac. Dá para testar todas as telas.

## Conectar ao Supabase

1. Crie um projeto em [supabase.com](https://supabase.com) e rode `supabase/migrations/001_initial.sql` no SQL Editor (ou `supabase db push`).
2. Em **Authentication**, crie o seu usuário (e-mail e senha) e **desligue o cadastro público**.
3. Diga ao banco quem é o dono, trocando pelo ID do usuário criado:

   ```sql
   insert into public.app_owner (user_id) values ('<id do usuário>');
   ```

4. Na tela de login do app, informe o endereço do projeto, a chave **publicável** (ou use **Colar**), o e-mail e a senha.

Opcional: os secrets `TASKLINE_SUPABASE_URL` e `TASKLINE_SUPABASE_PUBLISHABLE_KEY` do GitHub Actions deixam o app compilado já configurado (o login pede só e-mail e senha).
Use só valores públicos, **nunca** `sb_secret_`/`service_role`: eles ficam legíveis dentro do app publicado.

Endereço e chave ficam em `~/Library/Application Support/taskline/config.json` (permissão `0600`). A sessão fica nas Chaves do macOS. A chave secreta nunca vai no app.

## O que sobe para a nuvem

Dos calendários marcados em Ajustes, só horário e título (ou "Ocupado"). Local, link e notas das reuniões não saem do Mac.

## API para agentes (opcional)

```sh
supabase functions deploy agent-api
```

Gere um token com `openssl rand -hex 32` e registre só o hash:

```sql
insert into public.agent_tokens (agent, token_hash, scopes)
values ('assistente', encode(sha256('<token>'::bytea), 'hex'), array['read', 'propose']);
```

Escopos: `read`, `create`, `update`, `propose`, `briefing_write`. Envie o token em `Authorization: Bearer <token>`. Para revogar, preencha `revoked_at`.

| Rota (após `/functions/v1/agent-api`) | Escopo |
| --- | --- |
| `GET /v1/briefing`, `/v1/tasks`, `/v1/projects`, `/v1/day-reviews/{data}` | `read` |
| `POST /v1/tasks` (exige `external_ref`) | `create` |
| `PATCH /v1/tasks/{id}` | `update` |
| `POST /v1/proposals` | `propose` |
| `PUT /v1/briefings/{data}` | `briefing_write` |

## Migrar do Notion (opcional)

`scripts/migrate_notion.mjs` (Node 22) só lê o Notion e, por padrão, apenas simula. As variáveis e os nomes de campo esperados estão no começo e nas funções `mapProject` e `mapTask` do arquivo. Passe os segredos por variável de ambiente, nunca em arquivo do repositório.

## Desenvolver

```sh
swift test --package-path TasklineKit     # núcleo (também roda no Linux)
swift run --package-path TasklineMac      # app, sem notificações fora do .app
./scripts/make_app.sh                     # gera dist/taskline-macos.zip
(cd supabase/tests && npm ci && npm test) # banco, API e migração
```

## Limites desta versão

- No Mac não há mapa em miniatura: o cartão mostra o local e o botão **Abrir no Mapas**.
- A repetição de tarefas no modo Demo é simplificada; a completa roda no banco.
- Anexos são apenas links.
- O app do iPhone ainda não sincroniza em segundo plano, e os avisos são locais.
