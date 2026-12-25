# taskline

Tarefas e agenda num só lugar, em SwiftUI nativo para macOS 14+ (núcleo pronto para iOS 17+). Interface em português.

Hoje com briefing e agenda (conflitos lado a lado), Semana com sugestão de encaixe, Lista com inspetor, Métricas, captura rápida em português e leitura do Calendário do Mac.

## Instalar no Mac (Apple Silicon)

1. No GitHub, abra **Actions > macOS**, entre na execução mais recente e baixe o artifact **taskline-macos**.
2. Descompacte (há um `taskline-macos.zip` dentro do download) e arraste `taskline.app` para **Aplicativos**.
3. O app tem assinatura *ad-hoc* (sem conta paga da Apple), então o macOS bloqueia a primeira abertura. Libere em **Ajustes do Sistema > Privacidade e Segurança > Abrir Mesmo Assim**, ou rode:

   ```sh
   xattr -dr com.apple.quarantine /Applications/taskline.app
   ```

A cada nova versão o macOS pode pedir de novo acesso ao Calendário e às Chaves.

## Modo Demo

Sem configuração, o app abre com dados fictícios guardados só no Mac. Dá para testar todas as telas.

## Conectar ao Supabase

1. Crie um projeto em [supabase.com](https://supabase.com) e rode `supabase/migrations/001_initial.sql` no SQL Editor (ou `supabase db push`).
2. Em **Authentication**, crie o seu usuário (e-mail e senha) e **desligue o cadastro público**.
3. Diga ao banco quem é o dono, trocando pelo ID do usuário criado:

   ```sql
   insert into public.app_owner (user_id) values ('<id do usuário>');
   ```

4. No app, abra **Ajustes > Conexão** e informe o endereço do projeto, a chave **publicável**, o e-mail e a senha.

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

- Sem mapa em miniatura: o cartão mostra o local e o botão **Abrir no Mapas**.
- A repetição de tarefas no modo Demo é simplificada; a completa roda no banco.
- Anexos são apenas links.
- Ainda não há app para iPhone.
