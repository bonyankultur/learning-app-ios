#!/bin/bash
# pack.sh <products folder> <new folder> : packs what iphone-build.yml gives back, and encrypts it.
#
# Everybody can download what a public repository stores. So each file is encrypted with certificate.pem, which holds a public key
# only. The private key is not on GitHub and never was, so no secret is necessary there, and only its owner can open the files.
# To use your own key: openssl req -x509 -newkey rsa:4096 -sha256 -nodes -days 3650 -subj "/CN=build results" -keyout key.pem -out certificate.pem
# To open a file: openssl cms -decrypt -binary -inform DER -inkey key.pem -in app.zip.cms -out app.zip
#
# The log gets a line "RESULT <name> <SHA-256> <bytes>" for each file before the encryption. The person who opens a file compares it.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); products=$1
mkdir "$2"; out=$(cd "$2" && pwd); work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The openssl of macOS itself is LibreSSL, which has not all of the options.
openssl=${OPENSSL:-openssl}

pack() { # <name> <file or folder in the products folder>...
  local name=$1 file="$work/$1"; shift
  local thing
  # zip only warns about a missing file, and goes on without it.
  for thing in "$@"; do
    [[ -d "$products/$thing" ]] || { echo "::error::$thing is missing for $name"; exit 1; }
  done
  # Without -y a link would become a second copy of its file. An iPhone app has none, so one is a fault.
  if [[ -n "$(cd "$products" && find "$@" -type l | head -1)" ]]; then echo "::error::A link is in $name"; exit 1; fi
  (cd "$products" && zip -qrX "$file" "$@")
  "$openssl" cms -encrypt -binary -stream -aes-256-gcm -outform DER -in "$file" -out "$out/$name.cms" \
    -recip "$here/certificate.pem" -keyopt rsa_padding_mode:oaep -keyopt rsa_oaep_md:sha256
  echo "RESULT $name $("$openssl" dgst -sha256 -r "$file" | cut -d' ' -f1) $(wc -c < "$file" | tr -d ' ')"
}

case "$(basename "$products")" in
  *-iphoneos)
    pack iphone.zip Student.app
    # The names of the code for each program that is in the app, also of the packages. Xcode makes one dSYM for each.
    symbols=()
    for part in "$products"/Student.app "$products"/Student.app/Frameworks/*.framework "$products"/Student.app/PlugIns/*.appex; do
      if [[ -d "$part" ]]; then symbols+=("$(basename "$part").dSYM"); fi
    done
    pack symbols.zip "${symbols[@]}" ;;
  *-iphonesimulator)
    pack simulator.zip Student.app ;;
  *) echo "::error::Unknown products folder"; exit 1 ;;
esac
