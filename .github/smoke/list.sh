# nome|argumentos extras. Cada linha vira uma captura em claro e escuro. Só dados Demo.
D=projects/kuroe/atualizacao-mac-e-iphone.md
P="-smokeFolder projects/kuroe -smokeExpand YES"
common_shots() {
cat <<L
config-fontes|-smokeTab aparencia -smokeFonts YES
changes|-smokeSection changes
fonte-opendyslexic|-smokeDoc $D -note.font opendyslexic
vim|-smokeTabs projects/kuroe/diagrama-de-release.md,$D -smokeDoc $D -editor.vim YES
tarefa-notas-ligadas|-smokeTask apple-developer
vim-insert|-smokeTabs projects/kuroe/diagrama-de-release.md,$D -smokeDoc $D -editor.vim YES -smokeVimInsert YES
L
}
