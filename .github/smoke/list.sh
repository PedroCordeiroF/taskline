# nome|argumentos. Cada linha vira captura em claro e escuro. Só dados Demo.
D=projects/kuroe/atualizacao-mac-e-iphone.md
R=projects/kuroe/diagrama-de-release.md
V=projects/kuroe/notas-de-versao.md
# ONLY=03-autocomplete,10-imagens-vao-junto roda só essas cenas (vazio = todas)
if [ -z "$ONLY" ]; then
  ONLY=$(printf '%s\n' "$COMMIT_MSG" | sed -n 's/^ONLY=\([0-9a-zA-Z, _-]*\)$/\1/p' | head -1)
fi
# Remove espaços em torno de vírgulas (ex.: "03-autocomplete, 10-imagens-vao-junto")
ONLY=$(printf '%s' "$ONLY" | tr -d ' \t')
common_shots() {
cat <<L
01-ajustes|-smokeTab aparencia
02-abas|-smokeTabs $R,$V,$D -smokeGroup YES -smokeDoc $D
03-autocomplete|-smokeDoc projects/kuroe/smoke-auto.md -smokeType D
04-selecao|-smokeDoc $D -smokeSelect assinado
05-virar-tarefa|-smokeDoc $D -smokeCursor passo
06-propriedades|-smokeDoc $D -smokeProps YES
07-projeto-favoritas|-smokeFolder projects/kuroe
08-tabela|-smokeDoc projects/kuroe/smoke-tabela.md -smokeCell 1.2
09-imagem-sumiu|-smokeDoc projects/kuroe/smoke-sumiu.md
10-imagens-vao-junto|-smokeDoc human/smoke-privada.md -smokeSheet expose
11-prints-para-tras|-smokeDoc $V -smokeBanner YES
12-guardar-print|-smokeDoc $V -smokeSheet print
13-selecao-multipla|-smokeDoc projects/kuroe/smoke-multi.md -smokeSelect Revisar -smokeSelectTo aprovado
14-leitura|-smokeDoc projects/kuroe/smoke-leitura.md
15-abas-recolhidas|-smokeTabs $R,$V,$D,projects/kuroe/smoke-leitura.md -smokeCollapse YES -smokeDoc projects/kuroe/smoke-leitura.md
16-cor-da-tag|-smokeDoc $D -smokeProps YES -smokeColor release
17-filtros|-smokeFolder projects/kuroe -smokeFilter release
18-atalhos|-smokeTab atalhos
21-mapa|-smokeLinks YES -smokeSection map
22-mapa-projeto|-smokeLinks YES -smokeSection map -smokeProject kuroe
23-mapa-selecionado|-smokeLinks YES -smokeSection map -smokeNode projects/kuroe/smoke-ligacoes.md
24-ligacoes-nota|-smokeLinks YES -smokeDoc projects/kuroe/smoke-ligacoes.md
25-versao-antiga|-smokeStale YES
26-ligacoes-tarefa|-smokeTask build-mac -smokeScroll YES
21-alteracoes|-smokeDest changes
27-pagina-tarefa|-smokeLinks YES -smokePage build-mac
29-agenda-dia|-smokeAgenda today
30-agenda-lista|-smokeAgenda list
36-habitos|-smokeSection habits
38-habitos-mes|-smokeSection habits -smokeMonth YES
39-habitos-dia-passado|-smokeSection habits -smokeHabitDay YES
37-agenda-semana|-smokeAgenda week
31-temas|-smokeThemes YES
32-tabela-puxadores|-smokeDoc projects/kuroe/smoke-tabela.md -smokeTableMenu hover
33-tabela-coluna|-smokeDoc projects/kuroe/smoke-tabela.md -smokeTableMenu column
34-tabela-linha|-smokeDoc projects/kuroe/smoke-tabela.md -smokeTableMenu row
35-tabela-opcoes|-smokeDoc projects/kuroe/smoke-tabela.md -smokeTableMenu table
42-tabela-pagina|-smokeDoc projects/kuroe/smoke-tabela.md -smokeTablePage YES -smokeTableMenu hover -note.rail NO
L
}
iphone_shots() {
cat <<L
28-tarefa-pagina-iphone|-smokeTask build-mac -smokeDetent YES
19-abas-folha|-smokeTabs $R,$V,$D -smokeGroup YES -smokeDoc $D -smokeTabsSheet YES
20-abas-folha-recolhida|-smokeTabs $R,$V,$D,projects/kuroe/smoke-leitura.md -smokeCollapse YES -smokeDoc projects/kuroe/smoke-leitura.md -smokeTabsSheet YES
L
}
only_shots() {
  if [ -z "$ONLY" ]; then cat; return; fi
  # Valida contra todas as cenas conhecidas (não falha no Mac se ONLY tiver só cena do iPhone)
  known=$( { common_shots; iphone_shots; } | cut -d'|' -f1 | tr '\n' ',' )
  IFS=',' read -r -a req <<< "$ONLY"
  for item in "${req[@]}"; do
    [ -z "$item" ] && continue
    case ",$known" in
      *",$item,"*) ;;
      *) echo "::error::ONLY contém cena desconhecida: '$item'" >&2; exit 1 ;;
    esac
  done
  awk -F'|' -v only=",$ONLY," 'index(only, "," $1 ",")'
}
