#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 <version> <output-file>" >&2
}

if [[ $# -ne 2 ]]; then
  usage
  exit 1
fi

VERSION="$1"
OUTPUT_FILE="$2"
CHANGELOG_FILE="${CHANGELOG_FILE:-CHANGELOG.md}"

if [[ -z "$VERSION" ]]; then
  echo "::error::Version cannot be empty." >&2
  exit 1
fi

if [[ ! -f "$CHANGELOG_FILE" ]]; then
  echo "::error::Changelog file '$CHANGELOG_FILE' not found." >&2
  exit 1
fi

# Strip pre-release and build metadata to find the base version heading.
BASE_VERSION="${VERSION%%[-+]*}"
if [[ "$VERSION" == *-* ]]; then
  PRERELEASE="true"
else
  PRERELEASE="false"
fi

extract_changelog() {
  local target="$1"
  awk -v heading="## [$target]" '
    index($0, heading) == 1 { flag=1; started=0; next }
    /^## \[/ { flag=0; started=0 }
    flag && NF { started=1 }
    flag && started { print }
  ' "$CHANGELOG_FILE"
}

CONTENT="$(extract_changelog "$VERSION")"
# A pre-release without its own section uses the section of its base version.
if [[ -z "$CONTENT" && "$VERSION" != "$BASE_VERSION" ]]; then
  CONTENT="$(extract_changelog "$BASE_VERSION")"
fi

if [[ -z "$CONTENT" ]]; then
  echo "::error::No changelog section found for '$VERSION' (or base '$BASE_VERSION') in '$CHANGELOG_FILE'." >&2
  exit 1
fi

mkdir -p "$(dirname "$OUTPUT_FILE")"

{
  echo "## TimeLyr v${VERSION}"
  echo ""
  echo "### 📝 Cambios en esta versión"
  echo ""
  if [[ "$PRERELEASE" == "true" ]]; then
    echo "> ⚠️ **Pre-release** — \`${VERSION}\` es una versión de prueba publicada antes de \`${BASE_VERSION}\`. Puede contener fallos; informa cualquier problema encontrado."
    echo ""
    echo "---"
    echo ""
  fi
  echo "$CONTENT"
  echo ""
  echo "---"
  echo ""
  echo "### 📥 Descarga"
  echo ""
  echo "Descarga el APK correspondiente a la arquitectura de tu dispositivo y sigue las instrucciones de instalación del README."
  echo ""
  echo "### 📋 Requisitos"
  echo ""
  echo "- Un dispositivo Android con espacio libre suficiente para tu biblioteca musical y las letras"
  echo "- Los APK están separados por arquitectura (\`arm64-v8a\`, \`armeabi-v7a\` y \`x86_64\`)"
  echo ""
  echo "### 🔧 Instalación"
  echo ""
  echo "1. Descarga el APK correspondiente a la arquitectura de tu dispositivo (normalmente \`arm64-v8a\` en teléfonos modernos)"
  echo "2. Habilita \"Instalar desde fuentes desconocidas\" en tu dispositivo"
  echo "3. Abre el APK e instala"
  echo "4. Concede los permisos necesarios al abrir la app"
  echo ""
  echo "### 📝 Notas"
  echo ""
  echo "- Primera instalación: la app escaneará tu biblioteca para detectar canciones y letras"
  echo "- Las actualizaciones posteriores mantendrán tu configuración y las letras descargadas"
  echo ""
  echo "---"
  echo ""
  echo "**Instalación completa**: [Ver README](https://github.com/cvc953/TimeLyr/blob/main/README.md)"
} > "$OUTPUT_FILE"
