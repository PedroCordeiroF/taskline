---
name: Auditoria de design e UX
description: Auditoria crítica de um app ou site inteiro (fluxos de UX, campos, medidas, cor, estados, telas e textos), com evidência em código e prints, severidade, régua de tokens, ordem de ataque e relatório único. Use quando pedirem para analisar o design, achar despadronização, criticar UI/UX ou revisar a aplicação toda.
example-prompt: Faz uma análise crítica do app inteiro. Acho que o design está despadronizado e os campos funcionam de jeitos diferentes.
---

# Auditoria de design e UX

Objetivo: um relatório que a pessoa dona do produto lê e decide o que entra. Crítica franca, com prova. Não alterar código nem publicar nada.

## 1. Preparar
- Fixar versão (commit) e plataformas. Ler o código da branch principal e usar capturas dessa versão (CI, modo demo). Print de versão antiga só com a versão na legenda.
- Dados de demonstração apenas. Não ler áreas marcadas como privadas.
- Olhar todas as capturas antes de citar uma: o nome do arquivo pode não bater com a tela.
- Se houver auditoria anterior, ler e não repetir: fundir.

## 2. Passar três vezes (não parar na primeira)
**A. Consistência.** O mesmo dado ou ação em cada lugar: campo de data, projeto, responsável, status; salvar (automático ou botão); excluir (confirma, desfazer, nada); botões; abrir e fechar folhas; busca. Montar tabela "onde x como se comporta".

**B. Visual e medidas.** Rodar os scripts abaixo. Conferir grade e margens por tela, alturas de controle, raios aninhados, alvos de toque (iPhone 44, Mac cerca de 32), contraste (texto 4,5:1; controle e foco 3:1), desenhos de "selecionado", hierarquia, ação principal por tela, claro e escuro, cada plataforma.

**C. Fluxos (UX).** Seguir o que a pessoa tenta fazer, no código. Perguntas que mais acham problema:
- O app interpreta o texto digitado? Testar palavras comuns (pt-BR: "ter", "segunda", "sexta").
- Fechar sem querer perde o que foi digitado?
- Tudo que se grava aparece depois em alguma tela? Procurar toda leitura do campo.
- Existe botão que promete algo simulado ou incompleto?
- Dá para desfazer? O aviso some, se sobrepõe, fica atrás de folha?
- Erro de sincronização, rede ou validação aparece onde a pessoa está?
- Busca sem resultado tem saída? Algum termo é capturado como comando?
- Primeira abertura e telas vazias levam à próxima ação?
- Clique direito, teclado e leitor de tela nas ações principais.
- Textos: "toque" no desktop, frases de arquitetura antiga, jargão.

## 3. Prova e honestidade
- Cada item: o que acontece, arquivo:linha ou captura, proposta.
- "Não aparece em lugar nenhum" só depois de procurar todos os usos, e dizer que procurou.
- Separar o que foi medido, calculado, lido no código e simulado de cabeça. Não rodou, dizer.
- Contagens por busca de texto são ordem de grandeza; avisar.
- Anotar também o que está bom e deve ficar.

## 4. Severidade
- **P0** perde ou altera o que a pessoa escreveu, ou ação sem volta.
- **P1** atrapalha o uso.
- **P2** inconsistência visível.
- **P3** acabamento.

## 5. Relatório (um só)
Veredito em 2 a 3 linhas; os 5 a consertar primeiro; itens numerados em seções (fluxos; campos; botões e medidas; cor e estado; telas; nomes e datas); tabela no lugar de parágrafo para comparações; régua de tokens (espaço, raio, altura, tipo, botão, campo, estado, movimento); ondas de ataque citando números de itens, com tamanho; o que está bom; como foi feito e o que falta.

Linguagem simples, direta, sem encher. Conferir se os números citados na ordem de ataque batem com a numeração.

## 6. Entregar
- Salvar fontes e PDF em pasta compartilhada, sem sobrescrever relatórios anteriores; anexar o PDF.
- Se o projeto tem docs ou tasks próprias e as instruções mandam, registrar lá, com as imagens que o formato aceitar (conferir no código como a nota renderiza imagem).
- Abrir o PDF e olhar todas as páginas: recorte errado, texto cortado e imagem faltando só aparecem assim.
- Resposta curta: onde está, contagem por severidade, sua opinião, os achados mais graves e os limites.

## Scripts
Rodar com `python3 -I`, a partir desta pasta, passando o código ou as capturas como argumento.
- `scripts/medidas.py <pasta>`: valores distintos de raio, espaçamento, fonte, tamanho e opacidade (SwiftUI e CSS).
- `scripts/contraste.py '#texto' '#fundo' [...]`: razão WCAG por par.
- `scripts/recortar.py <plano.json> <saida.png>`: recorta capturas lado a lado com legenda (precisa de Chrome ou Chromium). Formato no topo do script.
