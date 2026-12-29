emit() {
  w=$3; q=40
  while :; do
    sips -Z "$w" -s format jpeg -s formatOptions $q "$2" --out /tmp/$1.jpg >/dev/null
    base64 -i /tmp/$1.jpg | tr -d '\n' | fold -w 4000 > /tmp/$1.b64
    test $(wc -c < /tmp/$1.b64) -le 38000 && break
    w=$((w * 85 / 100))
  done
  n=0
  while read -r part || [ -n "$part" ]; do echo "::notice title=$1.$n::$part"; n=$((n+1)); done < /tmp/$1.b64
}
