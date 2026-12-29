# nome|argumentos extras. Cada linha vira uma captura em claro e escuro.
D=projects/aelira/atualizacao-mac-e-iphone.md
P="-smokeFolder projects/aelira -smokeExpand YES"
common_shots() {
cat <<L
inicio|-smokeExpand YES
agenda-hoje|-smokeAgenda Hoje
agenda-semana|-smokeAgenda Semana
agenda-mes|-smokeAgenda Mês
habitos|-smokeAgenda Hábitos
tarefas|-smokeSection tasks
pasta-lista|$P -smokeLens Lista
pasta-tabela|$P -smokeLens Tabela
pasta-board|$P -smokeLens Board
pasta-grafo|$P -smokeLens Grafo
nota-diff|-smokeDoc $D
nota-propriedades|-smokeDoc $D -smokeProps YES
mapa-raio-x|-smokeSection map -smokeGraph xray
mapa-impacto|-smokeSection map -smokeGraph impact -smokeSelect $D
mapa-pulso|-smokeSection map -smokeGraph pulse
busca|-smokePalette YES
busca-resultado|-smokePalette YES -smokeQuery atual
config-aparencia|-smokeTab aparencia
config-sync-avancado|-smokeTab sync -smokeAdvanced YES
config-agentes|-smokeTab agentes
config-calendario|-smokeTab calendarios
config-atalhos|-smokeTab atalhos
onboarding-1|-aelira.onboarded NO -smokeStep 0
onboarding-2|-aelira.onboarded NO -smokeStep 1
onboarding-3|-aelira.onboarded NO -smokeStep 2
L
}
