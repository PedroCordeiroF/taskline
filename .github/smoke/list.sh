# nome|argumentos. Cada linha vira captura em claro e escuro. Só dados Demo.
D=projects/kuroe/atualizacao-mac-e-iphone.md
R=projects/kuroe/diagrama-de-release.md
V=projects/kuroe/notas-de-versao.md
common_shots() {
cat <<L
03-autocomplete|-smokeDoc $V -smokeType [[D
L
}
