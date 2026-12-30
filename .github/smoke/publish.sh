# publica os PNGs (só dados Demo) num ramo temporário órfão
set -e
cd /tmp/shots
git init -q && git checkout -q -b png
git config user.name github-actions
git config user.email github-actions@users.noreply.github.com
git add . && git commit -qm "smoke: capturas Demo (temporário)"
header=$(git -C "$GITHUB_WORKSPACE" config --get http.https://github.com/.extraheader)
git -c http.https://github.com/.extraheader="$header" push -qf "https://github.com/$GITHUB_REPOSITORY" png:$1
