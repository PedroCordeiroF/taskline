# Design tokens do Kuroe

Estado: **proposta**. O app ainda não lê estes tokens. Base: `main` `1c8f46b` (v0.8.1).
`kuroe.tokens.json` é gerado por `gerar.py` a partir de `ThemeData.swift`; não editar à mão.

## Conjuntos

| Conjunto | O que tem |
|---|---|
| `core` | espaço, raio, traço, ícone, opacidade, movimento, famílias e pesos, cores de projeto |
| `platform/mac`, `platform/iphone` | alturas, área de toque, margem de tela, tamanhos de texto |
| `typography` | cinco estilos: página, seção, corpo, secundário, legenda |
| `color/<tema>-<modo>` | 19 temas em claro e escuro, mesmos nomes em todos |
| `component` | botão, campo, estados, interruptor, cartão, modal, linha, aviso |

No Penpot, escolher um tema do grupo `plataforma` e um do grupo `cor`.

## O que muda em relação ao código

- `color.border.control`: token novo, 3:1, para borda do que se clica ou digita.
- `color.accent.ui`: traço, foco e interruptor. É o `accEdge` do tema; corrige o destaque do Volt claro.
- Poucas cores de estado e de destaque foram aproximadas do preto ou do branco para passar também sobre o fundo e a lateral. `gerar.py` lista quantas.

## Regras de uso

Os números são os itens do relatório 47 (`aelira-vault`, `projects/kuroe/`).

1. Nada de valor solto: espaço, raio, altura, cor, opacidade e fonte saem de um token (25, 27).
2. Raio: 8 campo, 12 cartão, 24 modal, cápsula em botão e chip. Sem cartão dentro de cartão (14, 27).
3. Uma ação principal por tela. Botões: principal, secundário, fantasma, perigo. Um componente só (23, 34).
4. Perigo é texto vermelho; fundo sólido só na confirmação (24).
5. Área de toque 44 no iPhone e 32 no Mac, mesmo com desenho menor (25).
6. Campo de formulário tem rótulo. Variações: formulário, busca, inline. No Mac o inline mostra que edita (14, 18, 19).
7. Mesmo dado, mesmo componente: data, projeto, responsável e status na tarefa e na nota. Opção vazia no fim (16, 17).
8. Editar salva sozinho e mostra "Salvo". Criar tem "Criar" e "Cancelar" (4, 19).
9. Exclusão pequena: apaga e oferece Desfazer. Confirmar só o que leva muita coisa junto (2, 5).
10. Selecionado: `state.selected`. Escolha entre opções: segmentado. Contorno: só foco (31).
11. Cor própria e cor de projeto só em ponto e barra de 3 pt (28).
12. Liga e desliga é sempre interruptor (20).
13. Estado nunca só por cor: junto vai texto ou ícone.
14. Toda tela: título no mesmo lugar, `layout.screen-margin`, controles de cabeçalho em `size.control.md` (21, 22).
15. Movimento: 150 ms e uma mola; respeitar Reduzir Movimento.
16. Vazio tem uma frase e uma ação (12).
17. Datas: Hoje, Amanhã, Ontem; "6 jan" em lista; "6 jan 2027" em campo. Contagem "Título 7" (39).
18. Um nome por coisa, em português; "clique" no Mac, "toque" no iPhone (13, 38).

Tokens não resolvem os itens de comportamento (1, 3, 6 a 11): esses são correção no código.
