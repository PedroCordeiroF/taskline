# nome|argumentos. Cada linha vira captura em claro e escuro. Só dados Demo.
D=projects/kuroe/atualizacao-mac-e-iphone.md
R=projects/kuroe/diagrama-de-release.md
V=projects/kuroe/notas-de-versao.md
common_shots() {
cat <<L
01-ajustes|-smokeTab aparencia
02-abas|-smokeTabs $R,$V,$D -smokeGroup YES -smokeDoc $D
03-autocomplete|-smokeDoc $V -smokeType [[D
04-selecao|-smokeDoc $D -smokeSelect assinado
05-virar-tarefa|-smokeDoc $D -smokeCursor passo
06-propriedades|-smokeDoc $D -smokeProps YES
07-projeto-favoritas|-smokeFolder projects/kuroe
08-tabela|-smokeDoc projects/kuroe/smoke-tabela.md -smokeCell 1.2
09-imagem-sumiu|-smokeDoc projects/kuroe/smoke-sumiu.md
10-imagens-vao-junto|-smokeDoc human/smoke-privada.md -smokeSheet expose
11-prints-para-tras|-smokeDoc $V -smokeBanner YES
12-guardar-print|-smokeDoc $V -smokeSheet print
L
}
