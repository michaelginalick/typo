#!/usr/bin/env bash

set -euo pipefail

HUGO_VERSION="${HUGO_VERSION:-0.147.9}"

main() {
    if command -v hugo &>/dev/null; then
        echo "Using system Hugo: $(hugo version)"
    else
        echo "Installing Hugo ${HUGO_VERSION}..."
        curl -fsSL "https://github.com/gohugoio/hugo/releases/download/v${HUGO_VERSION}/hugo_${HUGO_VERSION}_Linux-64bit.tar.gz" \
            | tar -xz -C /tmp hugo
        export PATH="/tmp:${PATH}"
        echo "Installed Hugo: $(hugo version)"
    fi

    hugo --gc --minify
}

set -euo pipefail
main "$@"
