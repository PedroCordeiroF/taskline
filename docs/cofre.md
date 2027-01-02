# Cofre com duas gavetas (v0.9.0)

| Gaveta | Repositório | O que vai | Como vai |
|---|---|---|---|
| Agentes | ex.: `kuroe-agentes` | projetos, tarefas, hábitos e notas abertas | texto puro |
| Seu | ex.: `kuroe-meu` | tudo que a regra de `area-humana.md` chama de privado | blocos cifrados |

Cada gaveta tem endereço, token e estado de sincronização próprios. O app recusa o mesmo repositório
nos dois campos e avisa quando o token dos agentes também abre o seu.

## Chave e código de recuperação

- Há um segredo só: o **código de recuperação**, 24 caracteres Crockford Base32 em duas linhas de
  `XXXX-XXXX-XXXX`. São 22 sorteados (110 bits) e 2 de conferência (SHA-256).
- Na digitação vale minúscula, espaço ou sem hífen; `O` vira `0`, `I` e `L` viram `1`.
- Chave de cifra e chave de nomes saem dele por HKDF-SHA256 (sal `app.kuroe.cofre`, informações
  `cifra-v1` e `nomes-v1`). Nada derivado da chave vai para o GitHub.
- Guardado no Chaveiro (`app.kuroe.cofre`), pelo iCloud quando o sistema deixa.
- "Ver código" pede biometria ou a senha do aparelho. É uma trava de tela, não do Chaveiro.

## No disco

- `.aelira/cofre/<HMAC-SHA256 do caminho>`, um bloco por arquivo.
- Bloco: `[4 bytes: tamanho do cabeçalho][caminho cifrado, preso ao nome][conteúdo, preso ao caminho]`,
  AES-256-GCM com nonce aleatório de 12 bytes. Trocar blocos de nome é detectado.
- Não há índice central: o cabeçalho de cada bloco é o índice.
- Também ficam trancados: versões antigas, cópias de conflito, texto das revisões e o estado do envio.
- Ligar o cofre tranca tudo, confere lendo de volta e só então apaga o texto claro.
- Sem a chave, nada privado é mostrado nem gravado.

## No repositório "Seu"

- `manifesto` (cifrado; diz se o código é o certo) e `cofre/<HMAC>`. Mensagens: `Kuroe (Mac): N arquivos`.
- Por arquivo, o estado guarda o sha do texto claro e o do bloco remoto.
- Os dois lados mudaram: fica a do repositório, a daqui vai para "Substituídas recentemente".
- Repositório público ou de outro código: nada é enviado.
- Envio automático, mesmo com "Revisar antes de enviar" ligado (a revisão vale para os agentes).

## Limites

- Não há tela de bloqueio do app: com o aparelho desbloqueado, o Kuroe mostra as notas.
- Quem tem o token do "Seu" não lê nada, mas pode apagar ou trocar arquivos. O histórico do Git permite voltar.
- O repositório mostra quantos arquivos existem, o tamanho e quando mudaram.
- O banco do app (`.aelira/data.json`) continua em texto claro no aparelho.
- O aviso de ligação cobre as sugestões do `[[`, não o nome digitado à mão.
- Gravações anteriores no histórico de um repositório continuam lá (ver `area-humana.md`).

## Agentes numa máquina à parte (VPS)

1. Token fine-grained (ou deploy key) **só** do repositório dos agentes, permissão `Contents`.
2. Nenhuma credencial do repositório "Seu" nem o código de recuperação nessa máquina.
3. Nunca copiar para ela a pasta do Kuroe de um Mac ou iPhone: clonar só o repositório dos agentes.
4. Combinado: escrever apenas em `rascunhos/agents-outputs/`. O GitHub **não** restringe pastas por
   token; isso é regra de trabalho, conferida na revisão.

## Siri, Atalhos e Spotlight

- Atalhos continuam só gravando na área privada, com o aparelho desbloqueado (`requiresAuthentication`).
- Com cofre e sem a chave, o Atalho falha sem gravar texto claro.
- Nenhum Atalho devolve conteúdo privado; Spotlight continua sem indexar o que é privado.

## Testar no aparelho (obrigatório, o CI não cobre)

1. Mac com assinatura local: Touch ID em "Ver código" e se a chave foi para o Chaveiro do iCloud
   (se não foi, Configurações mostra "Chave só neste aparelho" e o iPhone pede o código).
2. iPhone: Face ID em "Ver código"; digitar o código quando a chave não chegar.
3. Fazer backup da pasta do Kuroe, ligar o "Seu", conferir no GitHub que só há nomes sem sentido.
4. Editar a mesma nota privada nos dois e conferir "Substituídas recentemente".
5. Siri: capturar sem projeto e ver a nota em "Minha área".
