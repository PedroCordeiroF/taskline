# nome|argumentos extras. Cada linha vira uma captura em claro e escuro. Só dados Demo.
D=projects/kuroe/atualizacao-mac-e-iphone.md
P="-smokeFolder projects/kuroe -smokeExpand YES"
common_shots() {
cat <<L
inicio|-smokeExpand YES
agenda-hoje|-smokeAgenda Hoje
tarefas|-smokeSection tasks
projeto-tarefas|$P -smokeLens Tarefas
pasta-lista|$P -smokeLens Lista
nota|-smokeDoc $D
nota-diagrama|-smokeDoc projects/kuroe/diagrama-de-release.md
nota-propriedades|-smokeDoc $D -smokeProps YES
mapa|-smokeSection map -smokeGraph xray
busca|-smokePalette YES
temas|-smokeThemes YES
captura|-smokeCapture YES -smokeCaptureText #ku
config-aparencia|-smokeTab aparencia
config-fontes|-smokeTab aparencia -smokeFonts YES
imagem-na-nota|-smokeDoc $D -smokeImage YES
abas|-smokeTabs projects/kuroe/diagrama-de-release.md,$D -smokeDoc $D
changes|-smokeSection changes
fonte-atkinson|-smokeDoc $D -note.font atkinson
fonte-opendyslexic|-smokeDoc $D -note.font opendyslexic
fonte-jetbrains|-smokeDoc $D -note.font jetbrains
vim|-smokeDoc $D -editor.vim YES
atalhos|-smokeTab atalhos
config-sync|-smokeTab sync
changes|-smokeSection changes
abas|-smokeTabs YES
imagem|-smokeImage YES
fonte-jetbrains|-smokeDoc $D -note.font jetbrains
fonte-dislexia|-smokeDoc $D -note.font opendyslexic
vim|-smokeDoc $D -editor.vim YES
onboarding-1|-aelira.onboarded NO -smokeStep 0
onboarding-2|-aelira.onboarded NO -smokeStep 1
onboarding-3|-aelira.onboarded NO -smokeStep 2
L
}
