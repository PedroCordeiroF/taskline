# Área humana: o que não sai do aparelho

Regra única em `TasklineKit/Sources/TasklineCore/Studio/Area.swift`. É privado:

- tudo em `human/`;
- nota com `visibility: private`;
- tudo de um projeto cuja ficha é privada, inclusive as tarefas dele;
- imagem em `assets/` usada por uma nota privada;
- o texto das revisões do dia (`.aelira/reviews.json`).

Privado nunca vai para o repositório dos agentes. Mac e iPhone trocam esses arquivos pelo segundo
repositório, cifrado (ver `cofre.md`).

## Antes de remover do repositório

1. Atualize o Kuroe no Mac **e** no iPhone. Uma versão antiga apaga a cópia dela ao ver a remoção.
2. Faça um backup da pasta do Kuroe nos dois.
3. Troque senhas, chaves e tokens que estejam em notas privadas.

O botão "Remover do repositório" faz um commit comum. **O histórico continua com os arquivos.**

## Apagar o histórico (só quem é dono do repositório, à mão)

O mais simples e seguro é criar um repositório privado novo, ligar o Kuroe nele e, depois de
conferir os dois aparelhos e o backup, excluir o antigo no GitHub.

Para manter o repositório, use o [git filter-repo](https://github.com/newren/git-filter-repo),
numa cópia nova:

```sh
git clone --mirror git@github.com:DONO/REPOSITORIO.git limpeza.git
cd limpeza.git
git filter-repo --invert-paths --path human/ --path caminho/de/cada/arquivo-privado.md
git remote add origin git@github.com:DONO/REPOSITORIO.git
git push --force --mirror origin
```

Depois: apague as cópias antigas do repositório em outras máquinas, peça ao suporte do GitHub para
limpar o cache e troque os segredos mesmo assim. Nenhum agente deve rodar esses comandos.

## O que ainda pode aparecer para os agentes

- o **nome** ou o caminho de uma nota privada citado numa tarefa, hábito ou nota aberta;
- texto que você copiar de uma nota privada para uma aberta;
- o que já está no histórico do repositório;
- o que estiver em disco numa máquina onde um agente roda com a pasta inteira.

O app avisa ao ligar, pelas sugestões do `[[`, uma nota aberta a uma privada.

## Testar no aparelho

Mac e iPhone:

1. Criar nota em "Minha área", enviar e conferir no GitHub que ela não está lá.
2. Em Alterações, ler o aviso dos arquivos privados antigos. Não tocar em remover antes de atualizar os dois.
3. Marcar como privada uma nota já enviada e depois voltar: o envio deve pedir confirmação.
4. Escrever o texto da revisão do dia, fechar e abrir o app: o texto continua lá.
5. Siri/Atalhos: capturar sem projeto continua gravando em "Minha área".
