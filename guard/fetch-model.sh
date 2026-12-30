#!/bin/sh
# Gets the learned model: fetch-model.sh OUT [NAME]. It is EMBER2024 (Apache-2.0), made by the Laboratory for Physical
# Sciences and others, see https://arxiv.org/abs/2506.05074. The Dockerfile checks its fingerprint.
set -e
name=${2:-EMBER2024_PE}
curl -fsSL --retry 3 -o "$1.part" "https://huggingface.co/joyce8/EMBER2024-benchmark-models/resolve/main/$name.model"
mv "$1.part" "$1"
